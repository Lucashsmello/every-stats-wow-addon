local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua Statistical Confidence Interval Engine.
-- Supports 90%, 95%, and 99% confidence levels across:
--   1. Rate metrics via bucketed Standard Error (XP/hr, DPS, Gold/hr, APM, etc.)
--   2. Proportion metrics via Wilson Score Interval (Crit %, Hit %, Drop %, GCD Uptime %)
--   3. Propagated ETA bounds from rate CIs
local StatsMath = {}
ESFN.StatsMath = StatsMath

StatsMath.Z_TABLE = {
    [90] = 1.6448536,
    [95] = 1.9599640,
    [99] = 2.5758293,
}

function StatsMath.GetZ(level)
    return StatsMath.Z_TABLE[level] or StatsMath.Z_TABLE[95]
end

-- Abramowitz & Stegun 7.1.26 Normal CDF approximation (max error < 7.5e-8)
function StatsMath.NormalCDF(z)
    if z == nil then return 0.5 end
    local sign = 1
    if z < 0 then
        sign = -1
        z = -z
    end
    local x = z / math.sqrt(2)
    local t = 1.0 / (1.0 + 0.3275911 * x)
    local a1 = 0.254829592
    local a2 = -0.284496736
    local a3 = 1.421413741
    local a4 = -1.453152027
    local a5 = 1.061405429
    local erf = 1.0 - (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) * t * math.exp(-x * x)
    return 0.5 * (1.0 + sign * erf)
end

-- Sample mean & standard deviation for an array of numbers
function StatsMath.SampleMeanStd(values)
    local n = values and #values or 0
    if n == 0 then return 0, 0, 0 end
    local sum = 0
    for i = 1, n do
        sum = sum + values[i]
    end
    local mean = sum / n
    if n < 2 then return mean, 0, n end
    local sq = 0
    for i = 1, n do
        local d = values[i] - mean
        sq = sq + d * d
    end
    local std = math.sqrt(sq / (n - 1))
    return mean, std, n
end

-- Non-parametric Percentile Bootstrap Confidence Interval for rate metrics.
-- Uses B resamples with replacement from bucketRates.
function StatsMath.BootstrapRateCI(bucketRates, level, clampMinZero, resamples)
    level = level or 95
    resamples = math.max(50, math.min(3000, tonumber(resamples) or 400))
    local mean, std, n = StatsMath.SampleMeanStd(bucketRates)
    if n < 3 then
        return {
            value = mean, low = mean, high = mean, margin = 0,
            std = std, n = n, level = level, ready = false, method = "bootstrap", resamples = resamples,
        }
    end

    local bootMeans = {}
    local invN = 1 / n
    for b = 1, resamples do
        local sum = 0
        for i = 1, n do
            sum = sum + bucketRates[math.random(1, n)]
        end
        bootMeans[b] = sum * invN
    end
    table.sort(bootMeans)

    local alpha = (100 - level) / 100
    local lowIdx = math.max(1, math.floor((alpha * 0.5) * resamples + 0.5))
    local highIdx = math.min(resamples, math.ceil((1 - alpha * 0.5) * resamples))
    local low = bootMeans[lowIdx]
    local high = bootMeans[highIdx]
    if clampMinZero and low < 0 then low = 0 end

    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = std,
        n = n,
        level = level,
        ready = true,
        method = "bootstrap",
        resamples = resamples,
    }
end

-- Simple per-callsite cache to keep bootstrap CPU usage bounded by cacheTTL
local bootstrapCache = setmetatable({}, { __mode = "k" })

-- Bucketed Confidence Interval for rate metrics (XP/hr, DPS, Gold/hr, Kills/hr, APM)
-- Automatically switches to Bootstrap CI when ProfileManager has bootstrapping enabled.
-- Returns table: { value, low, high, margin, std, n, level, ready }
function StatsMath.RateCI(bucketRates, level, clampMinZero)
    level = level or 95
    local pm = ESFN.ProfileManager
    local bootCfg = pm and pm.GetBootstrapConfig and pm:GetBootstrapConfig()
    if bootCfg and bootCfg.enabled then
        local now = GetTime and GetTime() or 0
        local ttl = bootCfg.cacheTTL or 1.5
        local resamples = bootCfg.resamples or 400
        local key = tostring(#(bucketRates or {})) .. ":" .. tostring(level) .. ":" .. tostring(resamples)
        local entry = bootstrapCache[bucketRates]
        if entry and entry.key == key and (now - entry.at) < ttl then
            return entry.result
        end
        local res = StatsMath.BootstrapRateCI(bucketRates, level, clampMinZero, resamples)
        if type(bucketRates) == "table" then
            bootstrapCache[bucketRates] = { key = key, at = now, result = res }
        end
        return res
    end

    local mean, std, n = StatsMath.SampleMeanStd(bucketRates)
    if n < 3 then
        return {
            value = mean,
            low = mean,
            high = mean,
            margin = 0,
            std = std,
            n = n,
            level = level,
            ready = false,
            method = "parametric",
        }
    end
    local z = StatsMath.GetZ(level)
    local se = std / math.sqrt(n)
    local margin = z * se
    local low = mean - margin
    if clampMinZero and low < 0 then low = 0 end
    local high = mean + margin
    return {
        value = mean,
        low = low,
        high = high,
        margin = margin,
        std = std,
        n = n,
        level = level,
        ready = true,
        method = "parametric",
    }
end

-- Wilson Score Confidence Interval for proportions (k successes out of n trials)
-- Returns probabilities in [0, 1]: { p, low, high, margin, n, level, ready }
function StatsMath.WilsonCI(k, n, level)
    level = level or 95
    if not n or n <= 0 then
        return { p = 0, low = 0, high = 0, margin = 0, n = 0, level = level, ready = false }
    end
    k = math.max(0, math.min(k or 0, n))
    local p = k / n
    if n < 3 then
        return { p = p, low = p, high = p, margin = 0, n = n, level = level, ready = false }
    end
    local z = StatsMath.GetZ(level)
    local z2 = z * z
    local denom = 1 + z2 / n
    local center = (p + z2 / (2 * n)) / denom
    local half = (z * math.sqrt((p * (1 - p) / n) + (z2 / (4 * n * n)))) / denom
    local low = math.max(0, center - half)
    local high = math.min(1, center + half)
    return {
        p = p,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        n = n,
        level = level,
        ready = true,
    }
end

-- Propagate an XP/hr CI into an ETA (seconds) CI for remainingXP
function StatsMath.ETACI(remainingXP, xpRateCI)
    if not remainingXP or remainingXP <= 0 or not xpRateCI or xpRateCI.value <= 0 then
        return { value = 0, low = 0, high = 0, margin = 0, n = 0, level = xpRateCI and xpRateCI.level or 95, ready = false }
    end
    local eta = (remainingXP / xpRateCI.value) * 3600
    if not xpRateCI.ready or xpRateCI.low <= 0 then
        return { value = eta, low = eta, high = eta, margin = 0, n = xpRateCI.n, level = xpRateCI.level, ready = false }
    end
    local fast = (remainingXP / xpRateCI.high) * 3600
    local slow = (remainingXP / xpRateCI.low) * 3600
    return {
        value = eta,
        low = fast,
        high = slow,
        margin = (slow - fast) * 0.5,
        n = xpRateCI.n,
        level = xpRateCI.level,
        ready = true,
    }
end

return StatsMath
