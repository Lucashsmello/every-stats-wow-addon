local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua time-bucketed rolling window.
-- Stores fixed-duration buckets (e.g., 60s buckets over a 15m window, or 5s buckets over 60s)
-- so we can compute BOTH accurate rolling rates AND bucket-to-bucket variance for Confidence Intervals.
local RollingWindow = {}
RollingWindow.__index = RollingWindow
ESFN.RollingWindow = RollingWindow

function RollingWindow.New(windowSeconds, bucketSeconds)
    local self = setmetatable({}, RollingWindow)
    self.windowSeconds = windowSeconds or 300
    self.bucketSeconds = bucketSeconds or 30
    self.maxBuckets = math.max(2, math.ceil(self.windowSeconds / self.bucketSeconds))
    self.buckets = {} -- keyed by bucketIndex = math.floor(now / bucketSeconds)
    self.firstEventTime = nil
    return self
end

function RollingWindow:Reset()
    self.buckets = {}
    self.firstEventTime = nil
end

function RollingWindow:Add(value, now)
    now = now or (GetTime and GetTime() or 0)
    if not self.firstEventTime then
        self.firstEventTime = now
    end
    local idx = math.floor(now / self.bucketSeconds)
    self.buckets[idx] = (self.buckets[idx] or 0) + (value or 0)
    self:Prune(now)
end

function RollingWindow:Prune(now)
    now = now or (GetTime and GetTime() or 0)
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

-- Returns an array of per-bucket rates (scaled to unitSeconds) across all active buckets in window.
-- Used by StatsMath:RateCI to compute bucketed Standard Error & Confidence Intervals.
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
    local startIdx = math.max(
        math.floor(self.firstEventTime / self.bucketSeconds),
        currentIdx - self.maxBuckets + 1
    )

    -- Exclude the currently-in-progress bucket if it is less than 50% elapsed and we have completed buckets
    local fracElapsed = (now - currentIdx * self.bucketSeconds) / self.bucketSeconds
    local endIdx = currentIdx
    if fracElapsed < 0.5 and currentIdx > startIdx then
        endIdx = currentIdx - 1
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

return RollingWindow
