local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua timestamped EventStream with micro-burst coalescing, multi-horizon rolling queries
-- (5m / 15m / 60m from a single buffer), timeframe-aware sparkline binning, and an O(1)
-- bivariate Welford Renewal accumulator for multi-hour session CIs.
local EventStream = {}
EventStream.__index = EventStream
ESFN.EventStream = EventStream

local function bivariateWelfordPush(w, dt, x)
    if not dt or dt <= 0 then return end
    local n = w.n + 1
    local dx = x - w.meanX
    local dtDiff = dt - w.meanT
    w.meanX = w.meanX + dx / n
    w.meanT = w.meanT + dtDiff / n
    local dx2 = x - w.meanX
    local dt2 = dt - w.meanT
    w.m2X = w.m2X + dx * dx2
    w.m2T = w.m2T + dtDiff * dt2
    w.coM2XT = w.coM2XT + dx * dt2
    w.sumX = w.sumX + x
    w.sumX2 = w.sumX2 + x * x
    w.totalT = w.totalT + dt
    w.n = n
end

local function newSessionRenewal()
    return {
        n = 0,
        meanX = 0,
        meanT = 0,
        m2X = 0,
        m2T = 0,
        coM2XT = 0,
        sumX = 0,
        sumX2 = 0,
        totalT = 0,
        lastSealedTime = nil,
        flushedUpTo = 0,
        allBurstCount = 0,
        allSumX = 0,
        allSumX2 = 0,
    }
end

function EventStream.New(maxWindowSeconds, coalesceSeconds, maxEvents)
    local self = setmetatable({}, EventStream)
    self.windowSeconds = maxWindowSeconds or 3600
    self.coalesceSeconds = coalesceSeconds
    if self.coalesceSeconds == nil then self.coalesceSeconds = 1.5 end
    self.maxEvents = maxEvents or 5000
    self:Reset()
    return self
end

function EventStream:Reset()
    self.rawT = {}
    self.rawV = {}
    self.rawHead = 1
    self.rawTail = 0

    self.bStart = {}
    self.bEnd = {}
    self.bVal = {}
    self.bCount = {}
    self.bHead = 1
    self.bTail = 0

    self.firstEventTime = nil
    self.sessionRenewal = newSessionRenewal()
    self._cacheToken = {}
end

function EventStream:_SealBurst(idx)
    local w = self.sessionRenewal
    if idx <= w.flushedUpTo then return end
    local tEnd = self.bEnd[idx]
    local val = self.bVal[idx] or 0
    if not tEnd then return end

    w.allBurstCount = w.allBurstCount + 1
    w.allSumX = w.allSumX + val
    w.allSumX2 = w.allSumX2 + val * val

    if w.lastSealedTime == nil then
        w.lastSealedTime = tEnd
    else
        local dt = tEnd - w.lastSealedTime
        if dt > 1e-4 then
            bivariateWelfordPush(w, dt, val)
            w.lastSealedTime = tEnd
        else
            -- Simultaneous burst (e.g. uncoalesced same-timestamp events): fold value into total
            w.sumX = w.sumX + val
            w.sumX2 = w.sumX2 + val * val
            if w.n > 0 then
                w.meanX = w.sumX / w.n
            end
        end
    end
    w.flushedUpTo = idx
end

-- Flushes all permanently sealed bursts into the O(1) session bivariate Welford accumulator.
function EventStream:FlushSession(now)
    now = now or (GetTime and GetTime() or 0)
    if self.bTail < self.bHead then return end
    local w = self.sessionRenewal
    local startIdx = math.max(self.bHead, w.flushedUpTo + 1)
    for i = startIdx, self.bTail do
        if i < self.bTail or (now - self.bEnd[i]) > self.coalesceSeconds then
            self:_SealBurst(i)
        end
    end
end

function EventStream:Add(value, now)
    now = now or (GetTime and GetTime() or 0)
    value = value or 0
    if not self.firstEventTime then
        self.firstEventTime = now
    end

    -- 1. Append to exact raw ring
    local rt = self.rawTail + 1
    self.rawTail = rt
    self.rawT[rt] = now
    self.rawV[rt] = value

    -- 2. Merge into tail burst if within coalesceSeconds, otherwise start a new burst
    if self.coalesceSeconds > 0 and self.bTail >= self.bHead and (now - self.bEnd[self.bTail]) <= self.coalesceSeconds then
        local bt = self.bTail
        self.bEnd[bt] = now
        self.bVal[bt] = self.bVal[bt] + value
        self.bCount[bt] = self.bCount[bt] + 1
    else
        -- Seal previous burst before opening the new one
        if self.bTail >= self.bHead then
            self:_SealBurst(self.bTail)
        end
        local bt = self.bTail + 1
        self.bTail = bt
        self.bStart[bt] = now
        self.bEnd[bt] = now
        self.bVal[bt] = value
        self.bCount[bt] = 1
    end

    self:Prune(now)
end

function EventStream:Prune(now)
    now = now or (GetTime and GetTime() or 0)
    self:FlushSession(now)
    local cutoff = now - self.windowSeconds

    while self.rawHead <= self.rawTail and (self.rawT[self.rawHead] < cutoff or (self.rawTail - self.rawHead + 1) > self.maxEvents) do
        self.rawT[self.rawHead] = nil
        self.rawV[self.rawHead] = nil
        self.rawHead = self.rawHead + 1
    end

    -- Keep one predecessor burst just before cutoff when available so the first in-window burst has a clean dt
    while self.bHead < self.bTail and (self.bEnd[self.bHead + 1] < cutoff or (self.bTail - self.bHead + 1) > self.maxEvents) do
        self:_SealBurst(self.bHead)
        self.bStart[self.bHead] = nil
        self.bEnd[self.bHead] = nil
        self.bVal[self.bHead] = nil
        self.bCount[self.bHead] = nil
        self.bHead = self.bHead + 1
    end
    if self.bHead == self.bTail and self.bEnd[self.bHead] and self.bEnd[self.bHead] < cutoff - self.windowSeconds then
        self:_SealBurst(self.bHead)
        self.bStart[self.bHead] = nil
        self.bEnd[self.bHead] = nil
        self.bVal[self.bHead] = nil
        self.bCount[self.bHead] = nil
        self.bHead = self.bHead + 1
    end
end

function EventStream:GetTotal(subWindowSeconds, now)
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    local win = subWindowSeconds or self.windowSeconds
    local cutoff = now - win
    local sum = 0
    for i = self.rawTail, self.rawHead, -1 do
        local t = self.rawT[i]
        if not t or t < cutoff then break end
        sum = sum + (self.rawV[i] or 0)
    end
    return sum
end

function EventStream:GetElapsed(subWindowSeconds, now)
    now = now or (GetTime and GetTime() or 0)
    if not self.firstEventTime then return 0 end
    local win = subWindowSeconds or self.windowSeconds
    local elapsed = now - self.firstEventTime
    if elapsed < 1 then elapsed = 1 end
    if elapsed > win then elapsed = win end
    return elapsed
end

function EventStream:GetRate(unitSeconds, now, subWindowSeconds)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local total = self:GetTotal(subWindowSeconds, now)
    local elapsed = self:GetElapsed(subWindowSeconds, now)
    if elapsed <= 0 or total == 0 then return 0 end
    return (total / elapsed) * unitSeconds
end

-- Returns an exponentially time-decayed moving rate (EWMA) per unitSeconds with the given half-life.
-- Exact finite-horizon normalization avoids warmup inflation on brand-new sessions.
function EventStream:GetExponentialRate(unitSeconds, halfLifeSeconds, now)
    unitSeconds = unitSeconds or 3600
    halfLifeSeconds = halfLifeSeconds or 45
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    if not self.firstEventTime or self.rawTail < self.rawHead then return 0 end
    local k = 0.6931471805599453 / math.max(1, halfLifeSeconds)
    local elapsed = math.max(1, now - self.firstEventTime)
    local denom = (1 - math.exp(-k * elapsed)) / k
    if denom <= 0 then return 0 end
    local cutoff = now - (halfLifeSeconds * 8)
    local weightedSum = 0
    for i = self.rawTail, self.rawHead, -1 do
        local t = self.rawT[i]
        if not t or t < cutoff then break end
        local dt = math.max(0, now - t)
        weightedSum = weightedSum + (self.rawV[i] or 0) * math.exp(-k * dt)
    end
    if weightedSum == 0 then return 0 end
    return (weightedSum / denom) * unitSeconds
end

-- Serializes this EventStream into a SavedVariables-safe table using relative timestamps.
function EventStream:Serialize(now)
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    if not self.firstEventTime then return nil end

    local raw = {}
    for i = self.rawHead, self.rawTail do
        local t = self.rawT[i]
        local v = self.rawV[i]
        if t and v ~= nil then
            raw[#raw + 1] = { t - now, v }
        end
    end

    local bursts = {}
    local flushedRel = 0
    for i = self.bHead, self.bTail do
        local idx = #bursts + 1
        bursts[idx] = {
            (self.bStart[i] or now) - now,
            (self.bEnd[i] or now) - now,
            self.bVal[i] or 0,
            self.bCount[i] or 1,
        }
        if i <= (self.sessionRenewal.flushedUpTo or 0) then
            flushedRel = idx
        end
    end

    local w = self.sessionRenewal
    return {
        wSec = self.windowSeconds,
        cSec = self.coalesceSeconds,
        firstRel = self.firstEventTime - now,
        raw = raw,
        bursts = bursts,
        renewal = {
            n = w.n or 0,
            meanX = w.meanX or 0,
            meanT = w.meanT or 0,
            m2X = w.m2X or 0,
            m2T = w.m2T or 0,
            coM2XT = w.coM2XT or 0,
            sumX = w.sumX or 0,
            sumX2 = w.sumX2 or 0,
            totalT = w.totalT or 0,
            lastSealedRel = w.lastSealedTime and (w.lastSealedTime - now) or nil,
            flushedUpTo = flushedRel,
            allBurstCount = w.allBurstCount or 0,
            allSumX = w.allSumX or 0,
            allSumX2 = w.allSumX2 or 0,
        },
    }
end

-- Restores a serialized EventStream, shifting timestamps back by wallDelta seconds (offline/reload time).
function EventStream:Restore(data, now, wallDelta)
    if type(data) ~= "table" then return end
    now = now or (GetTime and GetTime() or 0)
    wallDelta = math.max(0, wallDelta or 0)
    self:Reset()
    if type(data.firstRel) ~= "number" then return end

    local anchorNow = now - wallDelta
    self.firstEventTime = anchorNow + data.firstRel

    if type(data.raw) == "table" then
        for i = 1, #data.raw do
            local entry = data.raw[i]
            if type(entry) == "table" and type(entry[1]) == "number" and type(entry[2]) == "number" then
                local rt = self.rawTail + 1
                self.rawTail = rt
                self.rawT[rt] = anchorNow + entry[1]
                self.rawV[rt] = entry[2]
            end
        end
    end

    if type(data.bursts) == "table" then
        for i = 1, #data.bursts do
            local b = data.bursts[i]
            if type(b) == "table" and type(b[1]) == "number" and type(b[2]) == "number" then
                local bt = self.bTail + 1
                self.bTail = bt
                self.bStart[bt] = anchorNow + b[1]
                self.bEnd[bt] = anchorNow + b[2]
                self.bVal[bt] = b[3] or 0
                self.bCount[bt] = b[4] or 1
            end
        end
    end

    if type(data.renewal) == "table" then
        local dw = data.renewal
        self.sessionRenewal = {
            n = dw.n or 0,
            meanX = dw.meanX or 0,
            meanT = dw.meanT or 0,
            m2X = dw.m2X or 0,
            m2T = dw.m2T or 0,
            coM2XT = dw.coM2XT or 0,
            sumX = dw.sumX or 0,
            sumX2 = dw.sumX2 or 0,
            totalT = dw.totalT or 0,
            lastSealedTime = dw.lastSealedRel and (anchorNow + dw.lastSealedRel) or nil,
            flushedUpTo = dw.flushedUpTo or 0,
            allBurstCount = dw.allBurstCount or 0,
            allSumX = dw.allSumX or 0,
            allSumX2 = dw.allSumX2 or 0,
        }
    end

    self._cacheToken = {}
    self:Prune(now)
end

-- Returns renewal pairs ({ dt, val, count, censored }), fallback burst values, elapsed, rawCount, burstCount, tailGap
function EventStream:GetRenewalPairs(subWindowSeconds, now)
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    local win = subWindowSeconds or self.windowSeconds
    local cutoff = now - win
    local elapsed = self:GetElapsed(win, now)

    local pairsOut = {}
    local fallbackVals = {}

    if self.bTail < self.bHead or not self.firstEventTime then
        return pairsOut, fallbackVals, elapsed, 0, 0, 0
    end

    -- Find first burst inside [cutoff, now]
    local firstIn = nil
    for i = self.bHead, self.bTail do
        if self.bEnd[i] >= cutoff then
            firstIn = i
            break
        end
    end

    if not firstIn then
        return pairsOut, fallbackVals, elapsed, 0, 0, math.max(0, now - self.bEnd[self.bTail])
    end

    local rawCount = 0
    local burstCount = self.bTail - firstIn + 1
    for i = firstIn, self.bTail do
        fallbackVals[#fallbackVals + 1] = self.bVal[i] or 0
        rawCount = rawCount + (self.bCount[i] or 1)
    end

    local sumT = 0
    -- If there is a predecessor burst just before cutoff, use it to form a full inter-arrival pair for firstIn
    if firstIn > self.bHead then
        local dt0 = self.bEnd[firstIn] - self.bEnd[firstIn - 1]
        if dt0 > 1e-4 then
            pairsOut[#pairsOut + 1] = { dt = dt0, val = self.bVal[firstIn] or 0, count = self.bCount[firstIn] or 1 }
            sumT = sumT + dt0
        end
    end

    for i = firstIn + 1, self.bTail do
        local dt = self.bEnd[i] - self.bEnd[i - 1]
        local val = self.bVal[i] or 0
        local cnt = self.bCount[i] or 1
        if dt > 1e-4 then
            pairsOut[#pairsOut + 1] = { dt = dt, val = val, count = cnt }
            sumT = sumT + dt
        elseif #pairsOut > 0 then
            -- Same-timestamp uncoalesced event: merge yield into previous pair to keep dt > 0
            local prev = pairsOut[#pairsOut]
            prev.val = prev.val + val
            prev.count = prev.count + cnt
        end
    end

    local lastEnd = self.bEnd[self.bTail]
    local tailGap = math.max(0, now - lastEnd)
    if #pairsOut >= 1 then
        local meanDt = sumT / #pairsOut
        if tailGap > math.max(meanDt, 5.0) then
            pairsOut[#pairsOut + 1] = { dt = tailGap, val = 0, count = 0, censored = true }
        end
    end

    return pairsOut, fallbackVals, elapsed, rawCount, burstCount, tailGap
end

function EventStream:GetRateCI(unitSeconds, level, clampMinZero, subWindowSeconds, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local pairsOut, fallbackVals, elapsed, rawCount, burstCount, tailGap = self:GetRenewalPairs(subWindowSeconds, now)
    local ci = ESFN.StatsMath.EventRateCI(pairsOut, unitSeconds, level, clampMinZero, fallbackVals, elapsed, self._cacheToken, subWindowSeconds or self.windowSeconds)
    ci.rawCount = rawCount
    ci.burstCount = burstCount
    ci.coalesceSeconds = self.coalesceSeconds
    ci.tailGap = tailGap
    return ci
end

function EventStream:GetSessionRateCI(unitSeconds, level, clampMinZero, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    self:FlushSession(now)
    local w = self.sessionRenewal
    local elapsed = self.firstEventTime and math.max(1, now - self.firstEventTime) or 0

    -- Build a virtual copy that includes an overdue open trailing idle gap without mutating w
    local effW = {
        n = w.n,
        meanX = w.meanX,
        meanT = w.meanT,
        m2X = w.m2X,
        m2T = w.m2T,
        coM2XT = w.coM2XT,
        sumX = w.sumX,
        sumX2 = w.sumX2,
        totalT = w.totalT,
    }
    local tailGap = w.lastSealedTime and math.max(0, now - w.lastSealedTime) or 0
    if effW.n >= 1 and tailGap > math.max(effW.meanT, 5.0) then
        bivariateWelfordPush(effW, tailGap, 0)
    end

    if effW.n >= 3 then
        local ci = ESFN.StatsMath.BivariateWelfordRenewalCI(effW, unitSeconds, level, clampMinZero)
        ci.coalesceSeconds = self.coalesceSeconds
        ci.tailGap = tailGap
        return ci
    elseif w.allBurstCount >= 2 and elapsed > 0 then
        local ci = ESFN.StatsMath.CompoundPoissonTotalsCI(w.allSumX, w.allSumX2, w.allBurstCount, elapsed, unitSeconds, level, clampMinZero)
        ci.coalesceSeconds = self.coalesceSeconds
        ci.tailGap = tailGap
        return ci
    end

    return {
        value = (elapsed > 0) and ((w.allSumX or 0) / elapsed * unitSeconds) or 0,
        low = 0,
        high = 0,
        margin = 0,
        std = 0,
        n = effW.n,
        level = level or 95,
        ready = false,
        clamped = false,
        method = "session_renewal_delta",
        coalesceSeconds = self.coalesceSeconds,
        tailGap = tailGap,
    }
end

-- Aggregates raw events into numBars evenly spaced rate bins across subWindowSeconds for sparklines.
function EventStream:GetSparklineBins(unitSeconds, numBars, subWindowSeconds, now)
    unitSeconds = unitSeconds or 3600
    numBars = numBars or 12
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)

    self._sparkScratch = self._sparkScratch or {}
    local bins = self._sparkScratch
    for i = 1, numBars do bins[i] = 0 end
    for i = #bins, numBars + 1, -1 do bins[i] = nil end

    if not self.firstEventTime or self.rawTail < self.rawHead then
        return bins
    end

    local win = subWindowSeconds or self.windowSeconds
    local span = math.max(1, math.min(win, now - self.firstEventTime))
    local startT = now - span
    local binSec = span / numBars
    local scale = unitSeconds / binSec

    for i = self.rawTail, self.rawHead, -1 do
        local t = self.rawT[i]
        if not t or t < startT then break end
        local idx = math.floor((t - startT) / binSec) + 1
        if idx < 1 then idx = 1 elseif idx > numBars then idx = numBars end
        bins[idx] = bins[idx] + (self.rawV[i] or 0) * scale
    end
    return bins
end

function EventStream:GetInspectData(unitSeconds, subWindowSeconds, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local win = subWindowSeconds or self.windowSeconds
    local pairsOut, fallbackVals, elapsed, rawCount, burstCount, tailGap = self:GetRenewalPairs(win, now)
    local w = self.sessionRenewal
    return {
        windowSeconds = win,
        maxWindowSeconds = self.windowSeconds,
        coalesceSeconds = self.coalesceSeconds,
        unitSeconds = unitSeconds,
        total = self:GetTotal(win, now),
        elapsed = elapsed,
        rawCount = rawCount,
        burstCount = burstCount,
        tailGap = tailGap,
        pairs = pairsOut,
        fallbackValues = fallbackVals,
        sessionRenewal = {
            n = w.n or 0,
            meanX = w.meanX or 0,
            meanT = w.meanT or 0,
            totalT = w.totalT or 0,
            allBurstCount = w.allBurstCount or 0,
        },
    }
end

return EventStream
