local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua Statistical Confidence Interval Engine.
-- Supports 90%, 95%, and 99% confidence levels across:
--   1. Rate metrics via Student's t Standard Error or BCa Bootstrap (n >= 8, Student's t fallback for 3 <= n < 8)
--   2. Session-wide rate metrics via O(1) Welford online variance + Student's t
--   3. Proportion metrics via Wilson Score Interval (Crit %, Miss %, SkillUp %)
--   4. Propagated ETA bounds from rate CIs (including unbounded upper bound [fast - inf])
--   5. Discrete uniform roll mean CIs (/roll)
local StatsMath = {}
ESFN.StatsMath = StatsMath

StatsMath.Z_TABLE = {
    [90] = 1.6448536,
    [95] = 1.9599640,
    [99] = 2.5758293,
}

-- Exact two-tailed Student's t critical values for df = 1..30
StatsMath.T_TABLE = {
    [90] = {
        6.31375, 2.91999, 2.35336, 2.13185, 2.01505,
        1.94318, 1.89458, 1.85955, 1.83311, 1.81246,
        1.79588, 1.78229, 1.77093, 1.76131, 1.75305,
        1.74588, 1.73961, 1.73406, 1.72913, 1.72472,
        1.72074, 1.71714, 1.71387, 1.71088, 1.70814,
        1.70562, 1.70329, 1.70113, 1.69913, 1.69726,
    },
    [95] = {
        12.70620, 4.30265, 3.18245, 2.77645, 2.57058,
        2.44691, 2.36462, 2.30600, 2.26216, 2.22814,
        2.20099, 2.17881, 2.16037, 2.14479, 2.13145,
        2.11991, 2.10982, 2.10092, 2.09302, 2.08596,
        2.07961, 2.07387, 2.06866, 2.06390, 2.05954,
        2.05553, 2.05183, 2.04841, 2.04523, 2.04227,
    },
    [99] = {
        63.65674, 9.92484, 5.84091, 4.60409, 4.03214,
        3.70743, 3.49948, 3.35539, 3.24984, 3.16927,
        3.10581, 3.05454, 3.01228, 2.97684, 2.94671,
        2.92078, 2.89823, 2.87844, 2.86093, 2.84534,
        2.83136, 2.81876, 2.80734, 2.79694, 2.78744,
        2.77871, 2.77068, 2.76326, 2.75639, 2.75000,
    },
}

StatsMath.BOOTSTRAP_MIN_N = 8

function StatsMath.GetZ(level)
    return StatsMath.Z_TABLE[level] or StatsMath.Z_TABLE[95]
end

-- Two-tailed Student's t critical value for confidence level (90/95/99) and degrees of freedom df >= 1.
-- Uses exact lookup table for df <= 30 and 3-term Cornish-Fisher expansion for df > 30.
function StatsMath.GetT(level, df)
    df = math.floor(tonumber(df) or 1)
    if df < 1 then df = 1 end
    local tbl = StatsMath.T_TABLE[level] or StatsMath.T_TABLE[95]
    if df <= 30 then
        return tbl[df]
    end
    local z = StatsMath.GetZ(level)
    local z2 = z * z
    local z3 = z2 * z
    local z5 = z3 * z2
    local z7 = z5 * z2
    local v = df
    return z
        + (z3 + z) / (4 * v)
        + (5 * z5 + 16 * z3 + 3 * z) / (96 * v * v)
        + (3 * z7 + 19 * z5 + 17 * z3 - 15 * z) / (384 * v * v * v)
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

-- Peter Acklam's inverse Normal CDF approximation (max error < 1.15e-9)
function StatsMath.NormalInvCDF(p)
    if not p or p ~= p then return 0 end
    if p <= 1e-12 then p = 1e-12 end
    if p >= 1 - 1e-12 then p = 1 - 1e-12 end

    local a1 = -3.969683028665376e+01
    local a2 =  2.209460984245205e+02
    local a3 = -2.759285104469687e+02
    local a4 =  1.383577518672690e+02
    local a5 = -3.066479806614716e+01
    local a6 =  2.506628277459239e+00

    local b1 = -5.447609879822406e+01
    local b2 =  1.615858368580409e+02
    local b3 = -1.556989798598866e+02
    local b4 =  6.680131188771972e+01
    local b5 = -1.328068155288572e+01

    local c1 = -7.784894002430293e-03
    local c2 = -3.223964580411365e-01
    local c3 = -2.400758277161838e+00
    local c4 = -2.549732539343734e+00
    local c5 =  4.374664141464968e+00
    local c6 =  2.938163982698783e+00

    local d1 =  7.784695709041462e-03
    local d2 =  3.224671290700398e-01
    local d3 =  2.445134137142996e+00
    local d4 =  3.754408661907416e+00

    local pLow = 0.02425
    local pHigh = 1 - pLow

    if p < pLow then
        local q = math.sqrt(-2 * math.log(p))
        return (((((c1 * q + c2) * q + c3) * q + c4) * q + c5) * q + c6)
             / ((((d1 * q + d2) * q + d3) * q + d4) * q + 1)
    elseif p <= pHigh then
        local q = p - 0.5
        local r = q * q
        return (((((a1 * r + a2) * r + a3) * r + a4) * r + a5) * r + a6) * q
             / (((((b1 * r + b2) * r + b3) * r + b4) * r + b5) * r + 1)
    else
        local q = math.sqrt(-2 * math.log(1 - p))
        return -(((((c1 * q + c2) * q + c3) * q + c4) * q + c5) * q + c6)
              / ((((d1 * q + d2) * q + d3) * q + d4) * q + 1)
    end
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

-- Parametric Student's t Confidence Interval for rate metrics.
function StatsMath.ParametricRateCI(bucketRates, level, clampMinZero)
    level = level or 95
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
            clamped = false,
            method = "student_t",
        }
    end
    local tCrit = StatsMath.GetT(level, n - 1)
    local se = std / math.sqrt(n)
    local rawMargin = tCrit * se
    local low = mean - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = mean + rawMargin
    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = std,
        se = se,
        tCrit = tCrit,
        df = n - 1,
        rawMargin = rawMargin,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "student_t",
    }
end

-- Parametric Student's t Confidence Interval from O(1) Welford accumulators (n, mean, m2).
function StatsMath.WelfordRateCI(n, mean, m2, level, clampMinZero)
    level = level or 95
    n = n or 0
    mean = mean or 0
    m2 = math.max(0, m2 or 0)
    if n < 3 then
        local std = (n >= 2) and math.sqrt(m2 / (n - 1)) or 0
        return {
            value = mean,
            low = mean,
            high = mean,
            margin = 0,
            std = std,
            n = n,
            level = level,
            ready = false,
            clamped = false,
            method = "session_student_t",
        }
    end
    local std = math.sqrt(m2 / (n - 1))
    local tCrit = StatsMath.GetT(level, n - 1)
    local se = std / math.sqrt(n)
    local rawMargin = tCrit * se
    local low = mean - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = mean + rawMargin
    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = std,
        se = se,
        tCrit = tCrit,
        df = n - 1,
        rawMargin = rawMargin,
        m2 = m2,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "session_student_t",
    }
end

-- Non-parametric BCa (Bias-Corrected and Accelerated) Bootstrap CI for rate metrics.
-- Automatically falls back to Student's t when n < BOOTSTRAP_MIN_N (8) to avoid small-sample undercoverage.
function StatsMath.BootstrapRateCI(bucketRates, level, clampMinZero, resamples)
    level = level or 95
    resamples = math.max(50, math.min(3000, tonumber(resamples) or 400))
    local mean, std, n = StatsMath.SampleMeanStd(bucketRates)
    if n < 3 then
        return {
            value = mean, low = mean, high = mean, margin = 0,
            std = std, n = n, level = level, ready = false, clamped = false,
            method = "student_t_fallback", resamples = resamples,
        }
    end
    if n < StatsMath.BOOTSTRAP_MIN_N then
        local fb = StatsMath.ParametricRateCI(bucketRates, level, clampMinZero)
        fb.method = "student_t_fallback"
        fb.resamples = resamples
        return fb
    end

    -- Degenerate zero-variance sample: exact point mass
    if std <= 1e-12 then
        local low = (clampMinZero and mean < 0) and 0 or mean
        return {
            value = mean, low = low, high = mean, margin = (mean - low) * 0.5,
            std = 0, n = n, level = level, ready = true, clamped = (low ~= mean),
            method = "bootstrap_bca", resamples = resamples,
        }
    end

    local bootMeans = {}
    local invN = 1 / n
    local lessCount = 0
    for b = 1, resamples do
        local sum = 0
        for i = 1, n do
            sum = sum + bucketRates[math.random(1, n)]
        end
        local m = sum * invN
        bootMeans[b] = m
        if m < mean then
            lessCount = lessCount + 1
        end
    end
    table.sort(bootMeans)

    -- Exact O(n) jackknife acceleration for the sample mean:
    -- LOO influence is proportional to (x_i - mean), so a = sum(d^3) / (6 * (sum(d^2))^(3/2))
    local s2, s3 = 0, 0
    for i = 1, n do
        local d = bucketRates[i] - mean
        local d2 = d * d
        s2 = s2 + d2
        s3 = s3 + d2 * d
    end
    local accel = (s2 > 1e-12) and (s3 / (6 * (s2 ^ 1.5))) or 0

    local alpha = (100 - level) / 100
    local pLow = alpha * 0.5
    local pHigh = 1 - pLow

    -- Bias-correction z0 (clamped away from 0 and 1)
    local propLess = math.max(0.5 / resamples, math.min(1 - 0.5 / resamples, lessCount / resamples))
    local z0 = StatsMath.NormalInvCDF(propLess)
    local zLow = StatsMath.NormalInvCDF(pLow)
    local zHigh = StatsMath.NormalInvCDF(pHigh)

    local denomLow = 1 - accel * (z0 + zLow)
    local denomHigh = 1 - accel * (z0 + zHigh)
    local a1 = (denomLow > 1e-6) and StatsMath.NormalCDF(z0 + (z0 + zLow) / denomLow) or pLow
    local a2 = (denomHigh > 1e-6) and StatsMath.NormalCDF(z0 + (z0 + zHigh) / denomHigh) or pHigh

    local lowIdx = math.max(1, math.min(resamples, math.floor(a1 * resamples + 0.5)))
    local highIdx = math.max(lowIdx, math.min(resamples, math.ceil(a2 * resamples)))
    local low = bootMeans[lowIdx]
    local high = bootMeans[highIdx]
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end

    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = std,
        se = std / math.sqrt(n),
        z0 = z0,
        accel = accel,
        a1 = a1,
        a2 = a2,
        lowIdx = lowIdx,
        highIdx = highIdx,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "bootstrap_bca",
        resamples = resamples,
    }
end

-- Simple per-callsite cache to keep bootstrap CPU usage bounded by cacheTTL
local bootstrapCache = setmetatable({}, { __mode = "k" })

-- Helper to read or populate bootstrapCache keyed by a table token + string key
local function cachedBootstrap(cacheToken, key, computeFn)
    local pm = ESFN.ProfileManager
    local bootCfg = pm and pm.GetBootstrapConfig and pm:GetBootstrapConfig()
    if not (bootCfg and bootCfg.enabled) then
        return nil, bootCfg
    end
    local now = GetTime and GetTime() or 0
    local ttl = bootCfg.cacheTTL or 1.5
    if type(cacheToken) == "table" then
        local entry = bootstrapCache[cacheToken]
        if entry and entry.key == key and (now - entry.at) < ttl then
            return entry.result, bootCfg
        end
    end
    local res = computeFn(bootCfg.resamples or 400)
    if type(cacheToken) == "table" then
        bootstrapCache[cacheToken] = { key = key, at = now, result = res }
    end
    return res, bootCfg
end

-- Bucketed Confidence Interval for rate metrics (XP/hr, DPS, Gold/hr, Kills/hr, APM)
-- Automatically switches to BCa Bootstrap CI when ProfileManager has bootstrapping enabled (with Student's t fallback for n < 8).
function StatsMath.RateCI(bucketRates, level, clampMinZero)
    level = level or 95
    local pm = ESFN.ProfileManager
    local bootCfg = pm and pm.GetBootstrapConfig and pm:GetBootstrapConfig()
    if bootCfg and bootCfg.enabled then
        local resamples = bootCfg.resamples or 400
        local key = "iid:" .. tostring(#(bucketRates or {})) .. ":" .. tostring(level) .. ":" .. tostring(resamples) .. ":" .. (clampMinZero and "1" or "0")
        local res = cachedBootstrap(bucketRates, key, function(B)
            return StatsMath.BootstrapRateCI(bucketRates, level, clampMinZero, B)
        end)
        if res then return res end
    end

    return StatsMath.ParametricRateCI(bucketRates, level, clampMinZero)
end

-- === HYBRID EVENT-STREAM ESTIMATORS (Compound Poisson, Renewal Delta-Method, Pairs BCa Bootstrap) ===

-- Closed-form Compound Poisson CI from pre-aggregated totals (exact for memoryless arrivals).
function StatsMath.CompoundPoissonTotalsCI(sumX, sumX2, n, elapsedSeconds, unitSeconds, level, clampMinZero)
    level = level or 95
    unitSeconds = unitSeconds or 3600
    n = n or 0
    sumX = sumX or 0
    sumX2 = math.max(0, sumX2 or 0)
    if n < 2 or not elapsedSeconds or elapsedSeconds <= 0 then
        local val = (elapsedSeconds and elapsedSeconds > 0) and (sumX / elapsedSeconds * unitSeconds) or 0
        return {
            value = val, low = val, high = val, margin = 0, std = 0,
            n = n, level = level, ready = false, clamped = false, method = "compound_poisson",
        }
    end
    local scale = unitSeconds / elapsedSeconds
    local rate = sumX * scale
    local se = math.sqrt(sumX2) * scale
    local z = StatsMath.GetZ(level)
    local rawMargin = z * se
    local low = rate - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = rate + rawMargin
    local hourlyStd = se * math.sqrt(elapsedSeconds / 3600)
    return {
        value = rate,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = se,
        se = se,
        z = z,
        rawMargin = rawMargin,
        sumX = sumX,
        sumX2 = sumX2,
        elapsedSeconds = elapsedSeconds,
        hourlyStd = hourlyStd,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "compound_poisson",
    }
end

function StatsMath.CompoundPoissonCI(values, elapsedSeconds, unitSeconds, level, clampMinZero)
    local n = values and #values or 0
    local sumX, sumX2 = 0, 0
    for i = 1, n do
        local v = values[i] or 0
        sumX = sumX + v
        sumX2 = sumX2 + v * v
    end
    return StatsMath.CompoundPoissonTotalsCI(sumX, sumX2, n, elapsedSeconds, unitSeconds, level, clampMinZero)
end

-- Renewal Process Delta-Method CI on (dt, val) pairs.
-- Captures inter-arrival regularity, burstiness, and yield-duration covariance; falls back to Compound Poisson when sparse.
function StatsMath.RenewalDeltaCI(pairs, unitSeconds, level, clampMinZero, fallbackValues, elapsedSeconds)
    level = level or 95
    unitSeconds = unitSeconds or 3600
    local n = pairs and #pairs or 0
    if n < 3 then
        if fallbackValues and #fallbackValues >= 2 and elapsedSeconds and elapsedSeconds > 0 then
            return StatsMath.CompoundPoissonCI(fallbackValues, elapsedSeconds, unitSeconds, level, clampMinZero)
        end
        return {
            value = 0, low = 0, high = 0, margin = 0, std = 0,
            n = n, level = level, ready = false, clamped = false, method = "renewal_delta",
        }
    end

    local sumX, sumT = 0, 0
    for i = 1, n do
        sumX = sumX + (pairs[i].val or 0)
        sumT = sumT + (pairs[i].dt or 0)
    end
    local meanX = sumX / n
    local meanT = sumT / n
    if meanT <= 1e-9 then
        if fallbackValues and #fallbackValues >= 2 and elapsedSeconds and elapsedSeconds > 0 then
            return StatsMath.CompoundPoissonCI(fallbackValues, elapsedSeconds, unitSeconds, level, clampMinZero)
        end
        return {
            value = 0, low = 0, high = 0, margin = 0, std = 0,
            n = n, level = level, ready = false, clamped = false, method = "renewal_delta",
        }
    end

    local rPerSec = meanX / meanT
    local rate = rPerSec * unitSeconds
    local m2X, m2T, coM2XT = 0, 0, 0
    for i = 1, n do
        local dx = (pairs[i].val or 0) - meanX
        local dt = (pairs[i].dt or 0) - meanT
        m2X = m2X + dx * dx
        m2T = m2T + dt * dt
        coM2XT = coM2XT + dx * dt
    end
    local invDf = 1 / (n - 1)
    local varX = m2X * invDf
    local varT = m2T * invDf
    local covXT = coM2XT * invDf
    local deltaVar = math.max(0, varX - 2 * rPerSec * covXT + rPerSec * rPerSec * varT)
    local sePerSec = math.sqrt(deltaVar / (n * meanT * meanT))
    local se = sePerSec * unitSeconds
    local tCrit = StatsMath.GetT(level, n - 1)
    local rawMargin = tCrit * se
    local low = rate - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = rate + rawMargin
    local hourlyStd = se * math.sqrt(sumT / 3600)

    return {
        value = rate,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = se * math.sqrt(n),
        se = se,
        tCrit = tCrit,
        df = n - 1,
        rawMargin = rawMargin,
        meanX = meanX,
        stdX = math.sqrt(math.max(0, varX)),
        meanT = meanT,
        stdT = math.sqrt(math.max(0, varT)),
        covXT = covXT,
        sumT = sumT,
        hourlyStd = hourlyStd,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "renewal_delta",
    }
end

-- Exact O(1) Session Renewal Delta-Method CI from a bivariate Welford accumulator.
function StatsMath.BivariateWelfordRenewalCI(w, unitSeconds, level, clampMinZero)
    level = level or 95
    unitSeconds = unitSeconds or 3600
    local n = w and w.n or 0
    if n < 3 or not w or (w.meanT or 0) <= 1e-9 then
        local rate = (w and (w.totalT or 0) > 0) and (((w.sumX or 0) / w.totalT) * unitSeconds) or 0
        return {
            value = rate, low = rate, high = rate, margin = 0, std = 0,
            n = n, level = level, ready = false, clamped = false, method = "session_renewal_delta",
        }
    end
    local meanX = w.meanX or 0
    local meanT = w.meanT or 0
    local rPerSec = meanX / meanT
    local rate = rPerSec * unitSeconds
    local invDf = 1 / (n - 1)
    local varX = math.max(0, w.m2X or 0) * invDf
    local varT = math.max(0, w.m2T or 0) * invDf
    local covXT = (w.coM2XT or 0) * invDf
    local deltaVar = math.max(0, varX - 2 * rPerSec * covXT + rPerSec * rPerSec * varT)
    local sePerSec = math.sqrt(deltaVar / (n * meanT * meanT))
    local se = sePerSec * unitSeconds
    local tCrit = StatsMath.GetT(level, n - 1)
    local rawMargin = tCrit * se
    local low = rate - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = rate + rawMargin
    local totalT = math.max(1, w.totalT or (n * meanT))
    local hourlyStd = se * math.sqrt(totalT / 3600)

    return {
        value = rate,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = se * math.sqrt(n),
        se = se,
        tCrit = tCrit,
        df = n - 1,
        rawMargin = rawMargin,
        meanX = meanX,
        stdX = math.sqrt(varX),
        meanT = meanT,
        stdT = math.sqrt(varT),
        covXT = covXT,
        sumT = totalT,
        hourlyStd = hourlyStd,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "session_renewal_delta",
    }
end

-- Non-parametric Pairs BCa Bootstrap CI for Renewal (dt, val) pairs with exact O(n) jackknife acceleration.
function StatsMath.RenewalBootstrapRateCI(pairs, unitSeconds, level, clampMinZero, resamples, fallbackValues, elapsedSeconds)
    level = level or 95
    unitSeconds = unitSeconds or 3600
    resamples = math.max(50, math.min(3000, tonumber(resamples) or 400))
    local n = pairs and #pairs or 0
    if n < StatsMath.BOOTSTRAP_MIN_N then
        local fb = StatsMath.RenewalDeltaCI(pairs, unitSeconds, level, clampMinZero, fallbackValues, elapsedSeconds)
        if fb.method == "renewal_delta" then
            fb.method = "renewal_delta_fallback"
        end
        fb.resamples = resamples
        return fb
    end

    local deltaCI = StatsMath.RenewalDeltaCI(pairs, unitSeconds, level, clampMinZero, fallbackValues, elapsedSeconds)
    if not deltaCI.ready then
        deltaCI.resamples = resamples
        return deltaCI
    end
    if (deltaCI.se or 0) <= 1e-12 then
        local low = (clampMinZero and deltaCI.value < 0) and 0 or deltaCI.value
        return {
            value = deltaCI.value, low = low, high = deltaCI.value, margin = (deltaCI.value - low) * 0.5,
            std = 0, se = 0, hourlyStd = 0, meanX = deltaCI.meanX, meanT = deltaCI.meanT, covXT = deltaCI.covXT,
            n = n, level = level, ready = true, clamped = (low ~= deltaCI.value),
            method = "renewal_bootstrap_bca", resamples = resamples,
        }
    end

    local sumX, sumT = 0, 0
    for i = 1, n do
        sumX = sumX + (pairs[i].val or 0)
        sumT = sumT + (pairs[i].dt or 0)
    end
    local obsRate = deltaCI.value

    local bootRates = {}
    local lessCount = 0
    for b = 1, resamples do
        local sx, st = 0, 0
        for _ = 1, n do
            local p = pairs[math.random(1, n)]
            sx = sx + (p.val or 0)
            st = st + (p.dt or 0)
        end
        local r = (st > 1e-9) and ((sx / st) * unitSeconds) or obsRate
        bootRates[b] = r
        if r < obsRate then
            lessCount = lessCount + 1
        end
    end
    table.sort(bootRates)

    -- Exact O(n) leave-one-out jackknife for nonlinear ratio estimator R = U * (sumX / sumT)
    local loo = {}
    local looSum = 0
    for i = 1, n do
        local lt = sumT - (pairs[i].dt or 0)
        local rLoo = (lt > 1e-9) and (((sumX - (pairs[i].val or 0)) / lt) * unitSeconds) or obsRate
        loo[i] = rLoo
        looSum = looSum + rLoo
    end
    local looMean = looSum / n
    local s2, s3 = 0, 0
    for i = 1, n do
        local d = looMean - loo[i]
        local d2 = d * d
        s2 = s2 + d2
        s3 = s3 + d2 * d
    end
    local accel = (s2 > 1e-12) and (s3 / (6 * (s2 ^ 1.5))) or 0

    local alpha = (100 - level) / 100
    local pLow = alpha * 0.5
    local pHigh = 1 - pLow
    local propLess = math.max(0.5 / resamples, math.min(1 - 0.5 / resamples, lessCount / resamples))
    local z0 = StatsMath.NormalInvCDF(propLess)
    local zLow = StatsMath.NormalInvCDF(pLow)
    local zHigh = StatsMath.NormalInvCDF(pHigh)

    local denomLow = 1 - accel * (z0 + zLow)
    local denomHigh = 1 - accel * (z0 + zHigh)
    local a1 = (denomLow > 1e-6) and StatsMath.NormalCDF(z0 + (z0 + zLow) / denomLow) or pLow
    local a2 = (denomHigh > 1e-6) and StatsMath.NormalCDF(z0 + (z0 + zHigh) / denomHigh) or pHigh

    local lowIdx = math.max(1, math.min(resamples, math.floor(a1 * resamples + 0.5)))
    local highIdx = math.max(lowIdx, math.min(resamples, math.ceil(a2 * resamples)))
    local low = bootRates[lowIdx]
    local high = bootRates[highIdx]
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end

    return {
        value = obsRate,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = deltaCI.std,
        se = deltaCI.se,
        meanX = deltaCI.meanX,
        stdX = deltaCI.stdX,
        meanT = deltaCI.meanT,
        stdT = deltaCI.stdT,
        covXT = deltaCI.covXT,
        hourlyStd = deltaCI.hourlyStd,
        z0 = z0,
        accel = accel,
        a1 = a1,
        a2 = a2,
        lowIdx = lowIdx,
        highIdx = highIdx,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "renewal_bootstrap_bca",
        resamples = resamples,
    }
end

function StatsMath.EventRateCI(pairs, unitSeconds, level, clampMinZero, fallbackValues, elapsedSeconds, cacheToken, cacheTag)
    level = level or 95
    local pm = ESFN.ProfileManager
    local bootCfg = pm and pm.GetBootstrapConfig and pm:GetBootstrapConfig()
    if bootCfg and bootCfg.enabled then
        local resamples = bootCfg.resamples or 400
        local key = "ev:" .. tostring(cacheTag or "") .. ":" .. tostring(#(pairs or {})) .. ":" .. tostring(#(fallbackValues or {})) .. ":" .. tostring(level) .. ":" .. tostring(resamples) .. ":" .. (clampMinZero and "1" or "0")
        local res = cachedBootstrap(cacheToken or pairs, key, function(B)
            return StatsMath.RenewalBootstrapRateCI(pairs, unitSeconds, level, clampMinZero, B, fallbackValues, elapsedSeconds)
        end)
        if res then return res end
    end
    return StatsMath.RenewalDeltaCI(pairs, unitSeconds, level, clampMinZero, fallbackValues, elapsedSeconds)
end

-- === HYBRID FINE-TICK ESTIMATORS (Newey-West HAC, Circular Block BCa Bootstrap, Session HAC) ===

-- Parametric Newey-West HAC Student's t CI (Bartlett kernel) for autocorrelated fine-tick series.
function StatsMath.HACParametricRateCI(tickRates, tickSeconds, level, clampMinZero)
    level = level or 95
    tickSeconds = tickSeconds or 1
    local n = tickRates and #tickRates or 0
    if n < 3 then
        local mean = (n > 0) and (StatsMath.SampleMeanStd(tickRates)) or 0
        return {
            value = mean, low = mean, high = mean, margin = 0, std = 0,
            n = n, level = level, ready = false, clamped = false, method = "hac_t",
        }
    end

    local sum = 0
    for i = 1, n do
        sum = sum + (tickRates[i] or 0)
    end
    local mean = sum / n

    local sq = 0
    for i = 1, n do
        local d = (tickRates[i] or 0) - mean
        sq = sq + d * d
    end
    local gamma0 = sq / n
    local sampleVar = sq / (n - 1)
    local std = math.sqrt(math.max(0, sampleVar))

    local L = math.min(n - 2, math.max(1, math.floor(1.5 * (n ^ (1 / 3)))), 12)
    local omega = gamma0
    for k = 1, L do
        local s = 0
        for t = k + 1, n do
            s = s + ((tickRates[t] or 0) - mean) * ((tickRates[t - k] or 0) - mean)
        end
        local gk = s / n
        local w = 1 - k / (L + 1)
        omega = omega + 2 * w * gk
    end

    -- Finite-sample adjustment + safeguard against tiny-sample negative oscillation
    local adj = n / (n - 1)
    omega = omega * adj
    local minOmega = 0.1 * sampleVar
    if omega < minOmega then omega = minOmega end

    local vif = (sampleVar > 1e-12) and (omega / sampleVar) or 1.0
    local nEff = n / math.max(1.0, vif)
    local df = math.max(1, math.floor(nEff + 0.5) - 1)
    local se = math.sqrt(math.max(0, omega) / n)
    local tCrit = StatsMath.GetT(level, df)
    local rawMargin = tCrit * se
    local low = mean - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = mean + rawMargin
    local hourlyStd = se * math.sqrt((n * tickSeconds) / 3600)

    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = std,
        se = se,
        tCrit = tCrit,
        df = df,
        rawMargin = rawMargin,
        lag = L,
        vif = vif,
        nEff = nEff,
        tickSeconds = tickSeconds,
        hourlyStd = hourlyStd,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "hac_t",
    }
end

local _prefScratch = { [0] = 0 }
local _bootScratch = {}
local _looScratch = {}

-- Non-parametric Circular Block BCa Bootstrap CI with O(1) prefix-sum block resampling.
function StatsMath.BlockBootstrapRateCI(tickRates, tickSeconds, level, clampMinZero, resamples)
    level = level or 95
    tickSeconds = tickSeconds or 1
    resamples = math.max(50, math.min(3000, tonumber(resamples) or 400))
    local n = tickRates and #tickRates or 0
    if n < StatsMath.BOOTSTRAP_MIN_N then
        local fb = StatsMath.HACParametricRateCI(tickRates, tickSeconds, level, clampMinZero)
        fb.method = "hac_t_fallback"
        fb.resamples = resamples
        return fb
    end

    local hacCI = StatsMath.HACParametricRateCI(tickRates, tickSeconds, level, clampMinZero)
    if (hacCI.std or 0) <= 1e-12 then
        local low = (clampMinZero and hacCI.value < 0) and 0 or hacCI.value
        return {
            value = hacCI.value, low = low, high = hacCI.value, margin = (hacCI.value - low) * 0.5,
            std = 0, se = 0, hourlyStd = 0, blockLen = 2, tickSeconds = tickSeconds,
            n = n, level = level, ready = true, clamped = (low ~= hacCI.value),
            method = "block_bootstrap_bca", resamples = resamples,
        }
    end

    local b = math.max(2, math.min(math.floor(n / 3), math.floor((n ^ (1 / 3)) + 0.5)))
    -- Circular prefix sums for O(1) block totals (reused scratch buffer)
    local pref = _prefScratch
    pref[0] = 0
    for i = 1, n + b do
        local idx = ((i - 1) % n) + 1
        pref[i] = pref[i - 1] + (tickRates[idx] or 0)
    end
    local totalSum = pref[n]
    local mean = hacCI.value
    local invN = 1 / n
    local numFull = math.floor(n / b)
    local rem = n - numFull * b

    local bootMeans = _bootScratch
    local lessCount = 0
    local mrand = math.random
    local b1 = b - 1
    local rem1 = rem - 1
    for r = 1, resamples do
        local s = 0
        for _ = 1, numFull do
            local st = mrand(1, n)
            s = s + (pref[st + b1] - pref[st - 1])
        end
        if rem > 0 then
            local st = mrand(1, n)
            s = s + (pref[st + rem1] - pref[st - 1])
        end
        local m = s * invN
        bootMeans[r] = m
        if m < mean then
            lessCount = lessCount + 1
        end
    end
    if #bootMeans > resamples then
        for i = #bootMeans, resamples + 1, -1 do
            bootMeans[i] = nil
        end
    end
    table.sort(bootMeans)

    -- Block-jackknife acceleration over non-overlapping blocks of length b
    local numBlocks = math.max(2, math.floor(n / b))
    local loo = _looScratch
    local looSum = 0
    for j = 1, numBlocks do
        local sIdx = (j - 1) * b + 1
        local eIdx = (j == numBlocks) and n or (j * b)
        local bLen = eIdx - sIdx + 1
        local bSum = pref[eIdx] - pref[sIdx - 1]
        local rLoo = (n > bLen) and ((totalSum - bSum) / (n - bLen)) or mean
        loo[j] = rLoo
        looSum = looSum + rLoo
    end
    local looMean = looSum / numBlocks
    local s2, s3 = 0, 0
    for j = 1, numBlocks do
        local d = looMean - loo[j]
        local d2 = d * d
        s2 = s2 + d2
        s3 = s3 + d2 * d
    end
    local accel = (s2 > 1e-12) and (s3 / (6 * (s2 ^ 1.5))) or 0

    local alpha = (100 - level) / 100
    local pLow = alpha * 0.5
    local pHigh = 1 - pLow
    local propLess = math.max(0.5 / resamples, math.min(1 - 0.5 / resamples, lessCount / resamples))
    local z0 = StatsMath.NormalInvCDF(propLess)
    local zLow = StatsMath.NormalInvCDF(pLow)
    local zHigh = StatsMath.NormalInvCDF(pHigh)

    local denomLow = 1 - accel * (z0 + zLow)
    local denomHigh = 1 - accel * (z0 + zHigh)
    local a1 = (denomLow > 1e-6) and StatsMath.NormalCDF(z0 + (z0 + zLow) / denomLow) or pLow
    local a2 = (denomHigh > 1e-6) and StatsMath.NormalCDF(z0 + (z0 + zHigh) / denomHigh) or pHigh

    local lowIdx = math.max(1, math.min(resamples, math.floor(a1 * resamples + 0.5)))
    local highIdx = math.max(lowIdx, math.min(resamples, math.ceil(a2 * resamples)))
    local low = bootMeans[lowIdx]
    local high = bootMeans[highIdx]
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end

    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = hacCI.std,
        se = hacCI.se,
        vif = hacCI.vif,
        lag = hacCI.lag,
        blockLen = b,
        tickSeconds = tickSeconds,
        hourlyStd = hacCI.hourlyStd,
        z0 = z0,
        accel = accel,
        a1 = a1,
        a2 = a2,
        lowIdx = lowIdx,
        highIdx = highIdx,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "block_bootstrap_bca",
        resamples = resamples,
    }
end

function StatsMath.HACRateCI(tickRates, tickSeconds, level, clampMinZero, cacheToken, cacheTag)
    level = level or 95
    tickSeconds = tickSeconds or 1
    local pm = ESFN.ProfileManager
    local bootCfg = pm and pm.GetBootstrapConfig and pm:GetBootstrapConfig()
    if bootCfg and bootCfg.enabled then
        local resamples = bootCfg.resamples or 400
        local key = "hac:" .. tostring(cacheTag or "") .. ":" .. tostring(#(tickRates or {})) .. ":" .. tostring(level) .. ":" .. tostring(resamples) .. ":" .. (clampMinZero and "1" or "0")
        local res = cachedBootstrap(cacheToken or tickRates, key, function(B)
            return StatsMath.BlockBootstrapRateCI(tickRates, tickSeconds, level, clampMinZero, B)
        end)
        if res then return res end
    end
    return StatsMath.HACParametricRateCI(tickRates, tickSeconds, level, clampMinZero)
end

-- Online O(1) Session Newey-West HAC CI (lag-2 Bartlett kernel over closed session blocks).
function StatsMath.SessionHACRateCI(n, sum, sumSq, sumLag1, sumLag2, blockSeconds, level, clampMinZero)
    level = level or 95
    blockSeconds = blockSeconds or 30
    n = n or 0
    if n < 3 then
        local mean = (n > 0) and ((sum or 0) / n) or 0
        return {
            value = mean, low = mean, high = mean, margin = 0, std = 0,
            n = n, level = level, ready = false, clamped = false, method = "session_hac_t",
        }
    end
    local mean = (sum or 0) / n
    local m2 = math.max(0, (sumSq or 0) - n * mean * mean)
    local sampleVar = m2 / (n - 1)
    local gamma0 = m2 / n
    local std = math.sqrt(math.max(0, sampleVar))

    local omega = gamma0
    local lagUsed = 0
    if n >= 4 and gamma0 > 1e-12 then
        local cov1 = ((sumLag1 or 0) - (n - 1) * mean * mean) / n
        if cov1 > gamma0 then cov1 = gamma0 elseif cov1 < -gamma0 then cov1 = -gamma0 end
        local cov2 = ((sumLag2 or 0) - (n - 2) * mean * mean) / n
        if cov2 > gamma0 then cov2 = gamma0 elseif cov2 < -gamma0 then cov2 = -gamma0 end
        omega = gamma0 + 2 * (2 / 3) * cov1 + 2 * (1 / 3) * cov2
        lagUsed = 2
    end
    omega = omega * (n / (n - 1))
    local minOmega = 0.1 * sampleVar
    if omega < minOmega then omega = minOmega end

    local vif = (sampleVar > 1e-12) and (omega / sampleVar) or 1.0
    local nEff = n / math.max(1.0, vif)
    local df = math.max(1, math.floor(nEff + 0.5) - 1)
    local se = math.sqrt(math.max(0, omega) / n)
    local tCrit = StatsMath.GetT(level, df)
    local rawMargin = tCrit * se
    local low = mean - rawMargin
    local clamped = false
    if clampMinZero and low < 0 then
        low = 0
        clamped = true
    end
    local high = mean + rawMargin
    local hourlyStd = se * math.sqrt((n * blockSeconds) / 3600)

    return {
        value = mean,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        std = std,
        se = se,
        tCrit = tCrit,
        df = df,
        rawMargin = rawMargin,
        lag = lagUsed,
        vif = vif,
        nEff = nEff,
        blockSeconds = blockSeconds,
        hourlyStd = hourlyStd,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "session_hac_t",
    }
end

-- Wilson Score Confidence Interval for proportions (k successes out of n trials)
-- Returns probabilities in [0, 1]: { p, low, high, margin, n, level, ready, method }
function StatsMath.WilsonCI(k, n, level)
    level = level or 95
    if not n or n <= 0 then
        return { p = 0, low = 0, high = 0, margin = 0, n = 0, level = level, ready = false, method = "wilson" }
    end
    k = math.max(0, math.min(k or 0, n))
    local p = k / n
    if n < 3 then
        return { p = p, low = p, high = p, margin = 0, n = n, level = level, ready = false, method = "wilson" }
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
        k = k,
        z = z,
        denom = denom,
        center = center,
        half = half,
        n = n,
        level = level,
        ready = true,
        method = "wilson",
    }
end

-- Known-variance discrete Uniform(1..M) Confidence Interval for /roll average
function StatsMath.RollMeanCI(avg, n, avgMax, level)
    level = level or 95
    avg = avg or 0
    n = n or 0
    avgMax = math.max(1, avgMax or 100)
    if n < 3 then
        return {
            value = avg, low = avg, high = avg, margin = 0,
            n = n, level = level, ready = false, clamped = false, method = "uniform_z",
        }
    end
    local z = StatsMath.GetZ(level)
    local var = math.max(0, (avgMax * avgMax - 1) / 12)
    local se = math.sqrt(var / n)
    local rawMargin = z * se
    local low = avg - rawMargin
    local high = avg + rawMargin
    local clamped = false
    if low < 1 then
        low = 1
        clamped = true
    end
    if high > avgMax then
        high = avgMax
        clamped = true
    end
    return {
        value = avg,
        low = low,
        high = high,
        margin = (high - low) * 0.5,
        avgMax = avgMax,
        z = z,
        var = var,
        se = se,
        rawMargin = rawMargin,
        n = n,
        level = level,
        ready = true,
        clamped = clamped,
        method = "uniform_z",
    }
end

-- Propagate an XP/hr CI into an ETA (seconds) CI for remainingXP.
-- When xpRateCI.low <= 0 (clamped), keeps ready = true with high = math.huge ([fast - inf]).
function StatsMath.ETACI(remainingXP, xpRateCI)
    if not remainingXP or remainingXP <= 0 or not xpRateCI or (xpRateCI.value or 0) <= 0 then
        return {
            value = 0, low = 0, high = 0, margin = 0, n = 0,
            level = xpRateCI and xpRateCI.level or 95, ready = false, method = xpRateCI and xpRateCI.method or "student_t",
        }
    end
    local eta = (remainingXP / xpRateCI.value) * 3600
    if not xpRateCI.ready or not xpRateCI.high or xpRateCI.high <= 0 then
        return {
            value = eta, low = eta, high = eta, margin = 0,
            n = xpRateCI.n or 0, level = xpRateCI.level or 95, ready = false, method = xpRateCI.method or "student_t",
        }
    end
    local fast = (remainingXP / xpRateCI.high) * 3600
    if (xpRateCI.low or 0) <= 0 then
        return {
            value = eta,
            low = fast,
            high = math.huge,
            margin = math.huge,
            remainingXP = remainingXP,
            rateCI = xpRateCI,
            n = xpRateCI.n,
            level = xpRateCI.level,
            ready = true,
            unboundedHigh = true,
            clamped = true,
            method = xpRateCI.method or "student_t",
        }
    end
    local slow = (remainingXP / xpRateCI.low) * 3600
    return {
        value = eta,
        low = fast,
        high = slow,
        margin = (slow - fast) * 0.5,
        remainingXP = remainingXP,
        rateCI = xpRateCI,
        n = xpRateCI.n,
        level = xpRateCI.level,
        ready = true,
        unboundedHigh = false,
        clamped = false,
        method = xpRateCI.method or "student_t",
    }
end

return StatsMath
