local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua time-bucketed rolling window with O(1) session Welford accumulator.
-- Stores fixed-duration buckets (e.g., 60s buckets over a 15m window, or 5s buckets over 30s)
-- so we can compute BOTH accurate rolling rates/CIs AND true session-wide Student's t CIs.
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

function RollingWindow.New(windowSeconds, bucketSeconds)
    local self = setmetatable({}, RollingWindow)
    self.windowSeconds = windowSeconds or 300
    self.bucketSeconds = bucketSeconds or 30
    self.maxBuckets = math.max(2, math.ceil(self.windowSeconds / self.bucketSeconds))
    self.buckets = {} -- keyed by bucketIndex = math.floor(now / bucketSeconds)
    self.firstEventTime = nil
    self.sessionWelford = { n = 0, mean = 0, m2 = 0, nextCloseIdx = nil }
    return self
end

function RollingWindow:Reset()
    self.buckets = {}
    self.firstEventTime = nil
    self.sessionWelford = { n = 0, mean = 0, m2 = 0, nextCloseIdx = nil }
end

function RollingWindow:GetBucketSeconds()
    return self.bucketSeconds
end

-- Folds all completed buckets strictly before currentIdx into O(1) sessionWelford.
-- Skips the very first bucket if firstEventTime occurred past its midpoint (partial start bucket).
function RollingWindow:FlushSessionWelford(now)
    now = now or (GetTime and GetTime() or 0)
    local w = self.sessionWelford
    if not self.firstEventTime or not w.nextCloseIdx then return end
    local currentIdx = math.floor(now / self.bucketSeconds)
    local closeTo = currentIdx - 1
    if closeTo < w.nextCloseIdx then return end

    -- Collect any non-zero bucket keys in [nextCloseIdx, closeTo] and sort them
    local nonZero = {}
    for idx in pairs(self.buckets) do
        if idx >= w.nextCloseIdx and idx <= closeTo then
            nonZero[#nonZero + 1] = idx
        end
    end
    table.sort(nonZero)

    local cursor = w.nextCloseIdx
    for i = 1, #nonZero do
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
end

function RollingWindow:Add(value, now)
    now = now or (GetTime and GetTime() or 0)
    local idx = math.floor(now / self.bucketSeconds)
    if not self.firstEventTime then
        self.firstEventTime = now
        local remainingFrac = ((idx + 1) * self.bucketSeconds - now) / self.bucketSeconds
        -- Exclude partial first bucket from session Welford if less than 50% of it remained
        self.sessionWelford.nextCloseIdx = (remainingFrac < 0.5) and (idx + 1) or idx
    end
    self.buckets[idx] = (self.buckets[idx] or 0) + (value or 0)
    self:Prune(now)
end

function RollingWindow:Prune(now)
    now = now or (GetTime and GetTime() or 0)
    -- Always flush completed buckets into session Welford before pruning them out of the rolling window
    self:FlushSessionWelford(now)
    local currentIdx = math.floor(now / self.bucketSeconds)
    local minIdx = currentIdx - self.maxBuckets + 1
    for idx in pairs(self.buckets) do
        if idx < minIdx then
            self.buckets[idx] = nil
        end
    end
end

function RollingWindow:GetTotal(now)
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    local sum = 0
    for _, v in pairs(self.buckets) do
        sum = sum + v
    end
    return sum
end

function RollingWindow:GetElapsed(now)
    now = now or (GetTime and GetTime() or 0)
    if not self.firstEventTime then return 0 end
    local elapsed = now - self.firstEventTime
    if elapsed < 1 then elapsed = 1 end
    if elapsed > self.windowSeconds then elapsed = self.windowSeconds end
    return elapsed
end

-- Returns rate per unitSeconds (e.g., 3600 for per-hour, 60 for per-minute, 1 for per-second)
function RollingWindow:GetRate(unitSeconds, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    local total = self:GetTotal(now)
    local elapsed = self:GetElapsed(now)
    if elapsed <= 0 or total == 0 then return 0 end
    return (total / elapsed) * unitSeconds
end

-- Returns an array of per-bucket rates (scaled to unitSeconds) across complete/majority buckets in window.
-- Excludes partial boundary buckets (<50% covered) at BOTH start and end when other buckets exist.
function RollingWindow:GetBucketRates(unitSeconds, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    self:Prune(now)
    self._ratesScratch = self._ratesScratch or {}
    local rates = self._ratesScratch
    if not self.firstEventTime then
        for i = #rates, 1, -1 do rates[i] = nil end
        return rates
    end

    local currentIdx = math.floor(now / self.bucketSeconds)
    local firstIdx = math.floor(self.firstEventTime / self.bucketSeconds)
    local startIdx = math.max(firstIdx, currentIdx - self.maxBuckets + 1)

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

-- Returns a true session-wide Student's t CI from the O(1) Welford accumulator of all completed buckets.
function RollingWindow:GetSessionRateCI(unitSeconds, level, clampMinZero, now)
    unitSeconds = unitSeconds or 3600
    now = now or (GetTime and GetTime() or 0)
    self:FlushSessionWelford(now)
    local w = self.sessionWelford
    local scale = unitSeconds / self.bucketSeconds
    local ci = ESFN.StatsMath.WelfordRateCI(w.n, w.mean * scale, w.m2 * scale * scale, level, clampMinZero)
    ci.bucketSeconds = self.bucketSeconds
    return ci
end

return RollingWindow
