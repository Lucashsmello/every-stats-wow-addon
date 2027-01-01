local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua fine-tick time-bucketed rolling window with multi-horizon sub-window queries,
-- 12-bar timeframe-aware sparkline binning, O(1) session Welford, and O(1) lag-2 Session HAC.
local RollingWindow = {}
RollingWindow.__index = RollingWindow
ESFN.RollingWindow = RollingWindow

local function welfordPush(w, x)
    w.n = w.n + 1
    local delta = x - w.mean
    w.mean = w.mean + delta / w.n
    local delta2 = x - w.mean
    w.m2 = w.m2 + delta * delta2
end

-- Exact O(1) parallel Welford merge of k zero-valued buckets into w
local function welfordPushZeros(w, k)
    if k <= 0 then return end
    if w.n == 0 then
        w.n = k
        w.mean = 0
        w.m2 = 0
        return
    end
    local n = w.n
    local mean = w.mean
    local newN = n + k
    w.m2 = w.m2 + (mean * mean) * (n * k / newN)
    w.mean = (n * mean) / newN
    w.n = newN
end

-- Online lag-2 Session HAC block accumulator (exact O(1) memory)
local function newSessionHAC(blockSeconds)
    return {
        blockSeconds = blockSeconds,
        n = 0,
        sum = 0,
        sumSq = 0,
        sumLag1 = 0,
        sumLag2 = 0,
        prev1 = nil,
        prev2 = nil,
        nextBlockIdx = nil,
    }
end

local function sessionHACPush(h, x)
    h.n = h.n + 1
    h.sum = h.sum + x
    h.sumSq = h.sumSq + x * x
    if h.prev1 ~= nil then
        h.sumLag1 = h.sumLag1 + x * h.prev1
    end
    if h.prev2 ~= nil then
        h.sumLag2 = h.sumLag2 + x * h.prev2
    end
    h.prev2 = h.prev1
    h.prev1 = x
end

local function sessionHACPushZeros(h, k)
    if k <= 0 then return end
    -- Push at most 2 explicit zeros to clear prev1/prev2, then bulk-add remaining zeros in O(1)
    local step = math.min(k, 2)
    for _ = 1, step do
        sessionHACPush(h, 0)
    end
    local rem = k - step
    if rem > 0 then
        h.n = h.n + rem
    end
end

function RollingWindow.New(windowSeconds, bucketSeconds, sessionBlockSeconds)
    local self = setmetatable({}, RollingWindow)
    self.windowSeconds = windowSeconds or 300
    self.bucketSeconds = bucketSeconds or 30
    self.sessionBlockSeconds = sessionBlockSeconds or (self.bucketSeconds < 30 and 30 or self.bucketSeconds)
    self.maxBuckets = math.max(2, math.ceil(self.windowSeconds / self.bucketSeconds))
    self.buckets = {} -- keyed by bucketIndex = math.floor(now / bucketSeconds)
    self.firstEventTime = nil
    self.sessionWelford = { n = 0, mean = 0, m2 = 0, nextCloseIdx = nil }
    self.sessionHAC = newSessionHAC(self.sessionBlockSeconds)
    self._hacBlocks = {}
    self._cacheToken = {}
    return self
end

function RollingWindow:Reset()
    self.buckets = {}
    self.firstEventTime = nil
    self.sessionWelford = { n = 0, mean = 0, m2 = 0, nextCloseIdx = nil }
    self.sessionHAC = newSessionHAC(self.sessionBlockSeconds)
    self._hacBlocks = {}
    self._cacheToken = {}
    self._version = (self._version or 0) + 1
    self._lastPrunedIdx = nil
    self._lastFlushedIdx = nil
    self._lastFlushedBlockIdx = nil
    self._totalCache = nil
end

function RollingWindow:GetBucketSeconds()
    return self.bucketSeconds
end

-- Folds all completed buckets strictly before currentIdx into O(1) sessionWelford
-- and completed sessionBlockSeconds blocks into O(1) sessionHAC.
function RollingWindow:FlushSessionWelford(now)
    now = now or (GetTime and GetTime() or 0)
    local w = self.sessionWelford
    if not self.firstEventTime or not w.nextCloseIdx then return end
    local currentIdx = math.floor(now / self.bucketSeconds)
    local closeTo = currentIdx - 1
    local h = self.sessionHAC
    local curBlock = h and h.nextBlockIdx and math.floor(now / h.blockSeconds) or nil
    local closeBlockTo = curBlock and (curBlock - 1) or nil

    local needWelford = (closeTo >= w.nextCloseIdx) and (self._lastFlushedIdx ~= closeTo)
    local needHAC = (h and h.nextBlockIdx and closeBlockTo >= h.nextBlockIdx) and (self._lastFlushedBlockIdx ~= closeBlockTo)
    if not needWelford and not needHAC then
        return
    end

    if needWelford then
        local nonZero = self._nzScratch
        if not nonZero then
            nonZero = {}
            self._nzScratch = nonZero
        end
        local nzCount = 0
        local nextClose = w.nextCloseIdx
        for idx in pairs(self.buckets) do
            if idx >= nextClose and idx <= closeTo then
                nzCount = nzCount + 1
                nonZero[nzCount] = idx
            end
        end
        for i = #nonZero, nzCount + 1, -1 do
            nonZero[i] = nil
        end
        if nzCount > 1 then
            table.sort(nonZero)
        end

        local cursor = nextClose
        for i = 1, nzCount do
            local idx = nonZero[i]
            if idx > cursor then
                welfordPushZeros(w, idx - cursor)
            end
            welfordPush(w, self.buckets[idx] or 0)
            cursor = idx + 1
        end
        if closeTo >= cursor then
            welfordPushZeros(w, closeTo - cursor + 1)
        end
        w.nextCloseIdx = closeTo + 1
        self._lastFlushedIdx = closeTo
    end

    -- Flush closed sessionHAC blocks (e.g. 30s blocks for 5s fine-tick streams)
    if needHAC then
        local nz = self._nzScratch
        if not nz then
            nz = {}
            self._nzScratch = nz
        end
        local nzCount = 0
        local nextBlock = h.nextBlockIdx
        for bIdx in pairs(self._hacBlocks) do
            if bIdx >= nextBlock and bIdx <= closeBlockTo then
                nzCount = nzCount + 1
                nz[nzCount] = bIdx
            end
        end
        for i = #nz, nzCount + 1, -1 do
            nz[i] = nil
        end
        if nzCount > 1 then
            table.sort(nz)
        end
        local cursor = nextBlock
        for i = 1, nzCount do
            local bIdx = nz[i]
            if bIdx > cursor then
                sessionHACPushZeros(h, bIdx - cursor)
            end
            sessionHACPush(h, self._hacBlocks[bIdx] or 0)
            self._hacBlocks[bIdx] = nil
            cursor = bIdx + 1
        end
        if closeBlockTo >= cursor then
            sessionHACPushZeros(h, closeBlockTo - cursor + 1)
        end
        h.nextBlockIdx = closeBlockTo + 1
        self._lastFlushedBlockIdx = closeBlockTo
    end
end

function RollingWindow:Add(value, now)
    now = now or (GetTime and GetTime() or 0)
    local idx = math.floor(now / self.bucketSeconds)
    local h = self.sessionHAC
    local bIdx = math.floor(now / h.blockSeconds)
    if not self.firstEventTime then
        self.firstEventTime = now
        local remainingFrac = ((idx + 1) * self.bucketSeconds - now) / self.bucketSeconds
        self.sessionWelford.nextCloseIdx = (remainingFrac < 0.5) and (idx + 1) or idx
        local bRemFrac = ((bIdx + 1) * h.blockSeconds - now) / h.blockSeconds
        h.nextBlockIdx = (bRemFrac < 0.5) and (bIdx + 1) or bIdx
    end
    self.buckets[idx] = (self.buckets[idx] or 0) + (value or 0)
    self._hacBlocks[bIdx] = (self._hacBlocks[bIdx] or 0) + (value or 0)
    self._version = (self._version or 0) + 1
    self:Prune(now)
end

function RollingWindow:Prune(now)
    now = now or (GetTime and GetTime() or 0)
    local currentIdx = math.floor(now / self.bucketSeconds)
    if self._lastPrunedIdx == currentIdx then
        return
    end
    self:FlushSessionWelford(now)
    local minIdx = currentIdx - self.maxBuckets + 1
    for idx in pairs(self.buckets) do
        if idx < minIdx then
            self.buckets[idx] = nil
        end
    end
    self._lastPrunedIdx = currentIdx
end

function RollingWindow:GetTotal(now, subWindowSeconds)
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    local currentIdx = math.floor(now / self.bucketSeconds)
    local cacheKey = (not subWindowSeconds or subWindowSeconds >= self.windowSeconds) and 0 or subWindowSeconds
    local tc = self._totalCache
    if not tc then
        tc = {}
        self._totalCache = tc
    end
    local ver = self._version or 0
    local entry = tc[cacheKey]
    if entry and entry.ver == ver and entry.idx == currentIdx then
        return entry.val
    end

    local sum = 0
    if cacheKey == 0 then
        for _, v in pairs(self.buckets) do
            sum = sum + v
        end
    else
        local subBuckets = math.max(1, math.ceil(subWindowSeconds / self.bucketSeconds))
        local minIdx = currentIdx - subBuckets + 1
        for idx, v in pairs(self.buckets) do
            if idx >= minIdx and idx <= currentIdx then
                sum = sum + v
            end
        end
    end
    if entry then
        entry.ver = ver
        entry.idx = currentIdx
        entry.val = sum
    else
        tc[cacheKey] = { ver = ver, idx = currentIdx, val = sum }
    end
    return sum
end

function RollingWindow:GetElapsed(now, subWindowSeconds)
    now = now or (GetTime and GetTime() or 0)
    if not self.firstEventTime then return 0 end
    local win = subWindowSeconds or self.windowSeconds
    local elapsed = now - self.firstEventTime
    if elapsed < 1 then elapsed = 1 end
    if elapsed > win then elapsed = win end
    return elapsed
end

-- Returns rate per unitSeconds (e.g., 3600 for per-hour, 60 for per-minute, 1 for per-second)
function RollingWindow:GetRate(unitSeconds, now, subWindowSeconds)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local total = self:GetTotal(now, subWindowSeconds)
    local elapsed = self:GetElapsed(now, subWindowSeconds)
    if elapsed <= 0 or total == 0 then return 0 end
    return (total / elapsed) * unitSeconds
end

-- Returns an exponentially time-decayed moving rate (EWMA) per unitSeconds with the given half-life.
-- Exact finite-horizon normalization avoids warmup inflation on brand-new sessions.
function RollingWindow:GetExponentialRate(unitSeconds, halfLifeSeconds, now)
    unitSeconds = unitSeconds or 3600
    halfLifeSeconds = halfLifeSeconds or 45
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    if not self.firstEventTime then return 0 end
    local k = 0.6931471805599453 / math.max(1, halfLifeSeconds)
    local elapsed = math.max(1, now - self.firstEventTime)
    local denom = (1 - math.exp(-k * elapsed)) / k
    if denom <= 0 then return 0 end
    local bSec = self.bucketSeconds
    local maxAge = halfLifeSeconds * 8
    local weightedSum = 0
    for idx, v in pairs(self.buckets) do
        if v and v ~= 0 then
            local age = now - ((idx + 0.5) * bSec)
            if age < 0 then age = 0 end
            if age <= maxAge then
                weightedSum = weightedSum + v * math.exp(-k * age)
            end
        end
    end
    if weightedSum == 0 then return 0 end
    return (weightedSum / denom) * unitSeconds
end

-- Serializes this RollingWindow into a SavedVariables-safe table using relative bucket offsets.
function RollingWindow:Serialize(now)
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    if not self.firstEventTime then return nil end

    local currentIdx = math.floor(now / self.bucketSeconds)
    local buckets = {}
    for idx, v in pairs(self.buckets) do
        if v and v ~= 0 then
            buckets[#buckets + 1] = { idx - currentIdx, v }
        end
    end

    local h = self.sessionHAC
    local curBlock = math.floor(now / h.blockSeconds)
    local hacBlocks = {}
    for bIdx, v in pairs(self._hacBlocks) do
        if v and v ~= 0 then
            hacBlocks[#hacBlocks + 1] = { bIdx - curBlock, v }
        end
    end

    local w = self.sessionWelford
    return {
        bSec = self.bucketSeconds,
        wSec = self.windowSeconds,
        sbSec = self.sessionBlockSeconds,
        firstRel = self.firstEventTime - now,
        buckets = buckets,
        hacBlocks = hacBlocks,
        welford = {
            n = w.n or 0,
            mean = w.mean or 0,
            m2 = w.m2 or 0,
            nextCloseOff = w.nextCloseIdx and (w.nextCloseIdx - currentIdx) or nil,
        },
        hac = {
            blockSeconds = h.blockSeconds,
            n = h.n or 0,
            sum = h.sum or 0,
            sumSq = h.sumSq or 0,
            sumLag1 = h.sumLag1 or 0,
            sumLag2 = h.sumLag2 or 0,
            prev1 = h.prev1,
            prev2 = h.prev2,
            nextBlockOff = h.nextBlockIdx and (h.nextBlockIdx - curBlock) or nil,
        },
    }
end

-- Restores a serialized RollingWindow, shifting timestamps back by wallDelta seconds (offline/reload time).
-- When opts.sessionOnly is true (e.g. Pinned Session after >5m logout), short rolling buckets start fresh
-- while sessionWelford and sessionHAC are preserved with paused continuity (zero offline buckets flushed).
function RollingWindow:Restore(data, now, wallDelta, opts)
    if type(data) ~= "table" then return end
    if data.bSec and data.bSec ~= self.bucketSeconds then return end
    now = now or (GetTime and GetTime() or 0)
    wallDelta = math.max(0, wallDelta or 0)
    self:Reset()

    if opts and opts.sessionOnly then
        if type(data.welford) == "table" then
            local dw = data.welford
            self.sessionWelford = {
                n = dw.n or 0,
                mean = dw.mean or 0,
                m2 = dw.m2 or 0,
                nextCloseIdx = nil,
            }
        end
        if type(data.hac) == "table" then
            local dh = data.hac
            local h = self.sessionHAC
            self.sessionHAC = {
                blockSeconds = h.blockSeconds,
                n = dh.n or 0,
                sum = dh.sum or 0,
                sumSq = dh.sumSq or 0,
                sumLag1 = dh.sumLag1 or 0,
                sumLag2 = dh.sumLag2 or 0,
                prev1 = nil,
                prev2 = nil,
                nextBlockIdx = nil,
            }
        end
        self._cacheToken = {}
        return
    end

    if type(data.firstRel) ~= "number" then return end

    local anchorNow = now - wallDelta
    self.firstEventTime = anchorNow + data.firstRel

    local anchorIdx = math.floor(anchorNow / self.bucketSeconds)
    if type(data.buckets) == "table" then
        for i = 1, #data.buckets do
            local pair = data.buckets[i]
            if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number" then
                local idx = anchorIdx + pair[1]
                self.buckets[idx] = (self.buckets[idx] or 0) + pair[2]
            end
        end
    end

    local h = self.sessionHAC
    local anchorBlock = math.floor(anchorNow / h.blockSeconds)
    if type(data.hacBlocks) == "table" then
        for i = 1, #data.hacBlocks do
            local pair = data.hacBlocks[i]
            if type(pair) == "table" and type(pair[1]) == "number" and type(pair[2]) == "number" then
                local bIdx = anchorBlock + pair[1]
                self._hacBlocks[bIdx] = (self._hacBlocks[bIdx] or 0) + pair[2]
            end
        end
    end

    if type(data.welford) == "table" then
        local dw = data.welford
        self.sessionWelford = {
            n = dw.n or 0,
            mean = dw.mean or 0,
            m2 = dw.m2 or 0,
            nextCloseIdx = dw.nextCloseOff and (anchorIdx + dw.nextCloseOff) or nil,
        }
    end

    if type(data.hac) == "table" then
        local dh = data.hac
        self.sessionHAC = {
            blockSeconds = h.blockSeconds,
            n = dh.n or 0,
            sum = dh.sum or 0,
            sumSq = dh.sumSq or 0,
            sumLag1 = dh.sumLag1 or 0,
            sumLag2 = dh.sumLag2 or 0,
            prev1 = dh.prev1,
            prev2 = dh.prev2,
            nextBlockIdx = dh.nextBlockOff and (anchorBlock + dh.nextBlockOff) or nil,
        }
    end

    self._cacheToken = {}
    self:Prune(now)
end

-- Returns an array of per-bucket rates (scaled to unitSeconds) across complete/majority buckets in subWindowSeconds.
-- Excludes partial boundary buckets (<50% covered) at BOTH start and end when other buckets exist.
function RollingWindow:GetBucketRates(unitSeconds, now, subWindowSeconds)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    self._ratesScratch = self._ratesScratch or {}
    local rates = self._ratesScratch
    if not self.firstEventTime then
        for i = #rates, 1, -1 do rates[i] = nil end
        return rates
    end

    local win = subWindowSeconds or self.windowSeconds
    local subMaxBuckets = math.max(2, math.ceil(win / self.bucketSeconds))
    local currentIdx = math.floor(now / self.bucketSeconds)
    local firstIdx = math.floor(self.firstEventTime / self.bucketSeconds)
    local startIdx = math.max(firstIdx, currentIdx - subMaxBuckets + 1)

    -- Exclude the currently-in-progress end bucket if <50% elapsed and we have earlier buckets
    local fracElapsed = (now - currentIdx * self.bucketSeconds) / self.bucketSeconds
    local endIdx = currentIdx
    if fracElapsed < 0.5 and currentIdx > startIdx then
        endIdx = currentIdx - 1
    end

    -- Exclude the partial first bucket if firstEventTime entered past its midpoint (<50% covered)
    if startIdx == firstIdx and endIdx > startIdx then
        local firstRemFrac = ((firstIdx + 1) * self.bucketSeconds - self.firstEventTime) / self.bucketSeconds
        if firstRemFrac < 0.5 then
            startIdx = startIdx + 1
        end
    end

    local scale = unitSeconds / self.bucketSeconds
    local count = 0
    for idx = startIdx, endIdx do
        count = count + 1
        rates[count] = (self.buckets[idx] or 0) * scale
    end
    for i = #rates, count + 1, -1 do
        rates[i] = nil
    end
    return rates
end

-- Returns an autocorrelation-aware Newey-West HAC (or Circular Block BCa Bootstrap) CI over subWindowSeconds.
function RollingWindow:GetHACRateCI(unitSeconds, level, clampMinZero, subWindowSeconds, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local rates = self:GetBucketRates(unitSeconds, now, subWindowSeconds)
    local ci = ESFN.StatsMath.HACRateCI(rates, self.bucketSeconds, level, clampMinZero, self._cacheToken, subWindowSeconds or self.windowSeconds)
    ci.bucketSeconds = self.bucketSeconds
    return ci
end

-- Returns a true session-wide Student's t CI from the O(1) Welford accumulator of all completed buckets.
function RollingWindow:GetSessionRateCI(unitSeconds, level, clampMinZero, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    self:FlushSessionWelford(now)
    local w = self.sessionWelford
    local scale = unitSeconds / self.bucketSeconds
    local ci = ESFN.StatsMath.WelfordRateCI(w.n, w.mean * scale, w.m2 * scale * scale, level, clampMinZero)
    ci.bucketSeconds = self.bucketSeconds
    if ci.se and w.n and w.n > 0 then
        ci.hourlyStd = ci.se * math.sqrt((w.n * self.bucketSeconds) / 3600)
    end
    return ci
end

-- Returns an O(1) session-wide Newey-West HAC CI from completed sessionBlockSeconds blocks.
function RollingWindow:GetSessionHACRateCI(unitSeconds, level, clampMinZero, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    self:FlushSessionWelford(now)
    local h = self.sessionHAC
    local scale = unitSeconds / h.blockSeconds
    local ci = ESFN.StatsMath.SessionHACRateCI(h.n, h.sum * scale, h.sumSq * scale * scale, h.sumLag1 * scale * scale, h.sumLag2 * scale * scale, h.blockSeconds, level, clampMinZero)
    ci.bucketSeconds = h.blockSeconds
    return ci
end

-- Aggregates fine ticks into numBars evenly spaced rate bins across subWindowSeconds for sparklines.
function RollingWindow:GetSparklineBins(unitSeconds, numBars, subWindowSeconds, now)
    unitSeconds = unitSeconds or 3600
    numBars = numBars or 12
    now = now or (GetTime and GetTime() or 0)
    local rates = self:GetBucketRates(unitSeconds, now, subWindowSeconds)
    local n = #rates
    self._sparkScratch = self._sparkScratch or {}
    local out = self._sparkScratch
    if n <= numBars then
        for i = 1, n do out[i] = rates[i] end
        for i = #out, n + 1, -1 do out[i] = nil end
        return out
    end
    for b = 1, numBars do
        local sIdx = math.floor((b - 1) * n / numBars) + 1
        local eIdx = math.floor(b * n / numBars)
        if eIdx < sIdx then eIdx = sIdx end
        local sum = 0
        for j = sIdx, eIdx do
            sum = sum + (rates[j] or 0)
        end
        out[b] = sum / (eIdx - sIdx + 1)
    end
    for i = #out, numBars + 1, -1 do out[i] = nil end
    return out
end

-- Returns a structured snapshot of rolling buckets and session state for metric inspection.
function RollingWindow:GetInspectData(unitSeconds, now, subWindowSeconds)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local win = subWindowSeconds or self.windowSeconds
    self:Prune(now)
    self:FlushSessionWelford(now)
    local ratesCopy = {}
    local rawRates = self:GetBucketRates(unitSeconds, now, win)
    for i = 1, #rawRates do
        ratesCopy[i] = rawRates[i]
    end
    local scale = unitSeconds / self.bucketSeconds
    local w = self.sessionWelford
    local h = self.sessionHAC
    local hScale = unitSeconds / h.blockSeconds
    local hMean = (h.n > 0) and ((h.sum / h.n) * hScale) or 0
    return {
        bucketSeconds = self.bucketSeconds,
        windowSeconds = win,
        maxWindowSeconds = self.windowSeconds,
        maxBuckets = math.max(2, math.ceil(win / self.bucketSeconds)),
        unitSeconds = unitSeconds,
        scale = scale,
        total = self:GetTotal(now, win),
        elapsed = self:GetElapsed(now, win),
        bucketRates = ratesCopy,
        sessionWelford = {
            n = w.n or 0,
            mean = (w.mean or 0) * scale,
            m2 = (w.m2 or 0) * scale * scale,
            std = (w.n and w.n >= 2) and math.sqrt(math.max(0, (w.m2 or 0) * scale * scale) / (w.n - 1)) or 0,
        },
        sessionHAC = {
            n = h.n or 0,
            blockSeconds = h.blockSeconds,
            mean = hMean,
        },
    }
end

return RollingWindow
