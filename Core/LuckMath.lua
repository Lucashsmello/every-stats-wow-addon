local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua Statistical Luck & RNG Engine.
-- Computes Poisson-Binomial Z-scores for Crits/Procs, Uniform Z-scores for /roll & Loot Rolls,
-- and Stouffer's Combined Z-score for the overall Composite Luck Index.
local LuckMath = {}
ESFN.LuckMath = LuckMath

local function getNormalCDF(z)
    if ESFN.StatsMath and ESFN.StatsMath.NormalCDF then
        return ESFN.StatsMath.NormalCDF(z)
    end
    return 0.5
end

-- Poisson-Binomial Z-score:
--   observed: total successes (e.g. crits)
--   expectedSum: sum(p_i) across all eligible events
--   varianceSum: sum(p_i * (1 - p_i)) across all eligible events
--   n: total eligible events
function LuckMath.PoissonBinomialZ(observed, expectedSum, varianceSum, n)
    if not n or n < 5 or not varianceSum or varianceSum <= 1e-9 then
        return 0, 50, false
    end
    local z = (observed - expectedSum) / math.sqrt(varianceSum)
    local pct = getNormalCDF(z) * 100
    return z, pct, true
end

-- Uniform Z-score for /roll 1-maxVal (default maxVal = 100):
--   sumRolls: sum of all roll outcomes
--   n: number of rolls
--   maxVal: roll upper bound (default 100)
function LuckMath.UniformRollZ(sumRolls, n, maxVal)
    maxVal = maxVal or 100
    if not n or n < 3 then
        return 0, 50, false
    end
    local mean = sumRolls / n
    local mu = (maxVal + 1) * 0.5
    local var = (maxVal * maxVal - 1) / 12
    local se = math.sqrt(var / n)
    if se <= 1e-9 then return 0, 50, false end
    local z = (mean - mu) / se
    local pct = getNormalCDF(z) * 100
    return z, pct, true
end

-- Stouffer's Weighted Z-Score Method:
-- channels = { { z = number, weight = number, ready = boolean }, ... }
function LuckMath.StoufferCombine(channels)
    local num = 0
    local denomSq = 0
    local activeCount = 0
    for i = 1, #channels do
        local c = channels[i]
        if c and c.ready then
            local w = c.weight or 1
            num = num + w * c.z
            denomSq = denomSq + w * w
            activeCount = activeCount + 1
        end
    end
    if activeCount == 0 or denomSq <= 0 then
        return 0, 50, false
    end
    local z = num / math.sqrt(denomSq)
    local pct = getNormalCDF(z) * 100
    return z, pct, true
end

-- Map a Z-score to a human-readable Luck Tier + RGB color
function LuckMath.GetTier(z, ready)
    if not ready then
        return "Warming Up", 0.65, 0.65, 0.65
    end
    if z >= 2.0 then
        return "Blessed", 0.0, 0.90, 1.0 -- Cyan/Gold vibe
    elseif z >= 0.75 then
        return "Lucky", 0.20, 1.0, 0.35 -- Bright green
    elseif z > -0.75 then
        return "Average", 0.95, 0.95, 0.95 -- White
    elseif z > -2.0 then
        return "Unlucky", 1.0, 0.60, 0.15 -- Orange
    else
        return "Cursed", 1.0, 0.22, 0.22 -- Red
    end
end

return LuckMath
