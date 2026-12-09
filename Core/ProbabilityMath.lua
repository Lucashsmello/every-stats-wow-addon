local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua Live Probability Calculators ("Probabilities of X"):
--   1. Streak / Drought Rarity (exact p^k or (1-p)^k, formatted as 1 in X)
--   2. Drop & Dry-Streak Odds (1 - (1-p)^k + kills for 50%/90%/99%)
--   3. Ding Probability within T hours from XP/hr mean & std
--   4. Death-Before-Ding Poisson Odds (1 - exp(-lambda * ETA))
--   5. Group Roll & Tail Odds (1/N win chance, beat-last-roll odds, streak odds)
--   6. Next-Cast Burst Crit & Double-Miss Odds
local ProbabilityMath = {}
ESFN.ProbabilityMath = ProbabilityMath

local function clampProb(p)
    if not p or p ~= p then return 0 end
    if p < 0 then return 0 end
    if p > 1 then return 1 end
    return p
end

-- 1. Streak / Drought Rarity
-- isCritStreak = true  -> prob of k consecutive hits with prob p: p^k
-- isCritStreak = false -> prob of k consecutive misses/non-crits: (1-p)^k
function ProbabilityMath.StreakRarity(p, streakLen, isSuccessStreak)
    p = clampProb(p)
    streakLen = streakLen or 0
    if streakLen <= 0 then
        return { prob = 1, oneIn = 1 }
    end
    local base = isSuccessStreak and p or (1 - p)
    if base <= 0 then
        return { prob = 0, oneIn = math.huge }
    end
    local prob = base ^ streakLen
    local oneIn = (prob > 0) and (1 / prob) or math.huge
    return {
        prob = prob,
        oneIn = oneIn,
    }
end

-- 2. Drop & Dry-Streak Odds
-- dropRate in (0, 1], killsWithoutDrop >= 0
function ProbabilityMath.DropOdds(dropRate, killsWithoutDrop)
    dropRate = clampProb(dropRate)
    killsWithoutDrop = math.max(0, killsWithoutDrop or 0)
    if dropRate <= 0 then
        return {
            chanceByNow = 0,
            dryProb = 1,
            oneIn = 1,
            kills50 = math.huge,
            kills90 = math.huge,
            kills99 = math.huge,
        }
    end
    if dropRate >= 1 then
        return {
            chanceByNow = killsWithoutDrop > 0 and 1 or 0,
            dryProb = killsWithoutDrop > 0 and 0 or 1,
            oneIn = 1,
            kills50 = 1,
            kills90 = 1,
            kills99 = 1,
        }
    end
    local q = 1 - dropRate
    local dryProb = q ^ killsWithoutDrop
    local chanceByNow = 1 - dryProb
    local logQ = math.log(q)
    return {
        chanceByNow = chanceByNow,
        dryProb = dryProb,
        oneIn = (dryProb > 0) and (1 / dryProb) or math.huge,
        kills50 = math.ceil(math.log(0.50) / logQ),
        kills90 = math.ceil(math.log(0.10) / logQ),
        kills99 = math.ceil(math.log(0.01) / logQ),
    }
end

-- 3. Ding Probability within targetHours (e.g., 0.5 for 30m, 1.0 for 1h)
-- Preferred bucket-invariant mode: pass hourlyStd (from ci.hourlyStd = SE * sqrt(windowHours)),
-- giving stdXP = hourlyStd * sqrt(targetHours) for both Renewal and HAC estimators.
-- Legacy fallback: when hourlyStd is nil, scales per-bucket std by sqrt(targetHours * bucketSeconds / 3600).
function ProbabilityMath.DingProbability(remainingXP, xpMeanPerHour, xpStdPerHour, targetHours, bucketSeconds, hourlyStd)
    targetHours = targetHours or 1.0
    bucketSeconds = bucketSeconds or 60
    if not remainingXP or remainingXP <= 0 then return 1.0 end
    if not xpMeanPerHour or xpMeanPerHour <= 0 or targetHours <= 0 then return 0.0 end

    local expectedXP = xpMeanPerHour * targetHours
    local stdXP
    if hourlyStd ~= nil then
        stdXP = math.max(0, hourlyStd) * math.sqrt(targetHours)
    else
        stdXP = (xpStdPerHour or 0) * math.sqrt(targetHours * (bucketSeconds / 3600))
    end
    if stdXP <= 1e-6 then
        return expectedXP >= remainingXP and 1.0 or 0.0
    end
    local z = (expectedXP - remainingXP) / stdXP
    return ESFN.StatsMath.NormalCDF(z)
end

-- 4. Death-Before-Ding Poisson Probability
-- deathsPerHour: observed lambda, etaHours: expected hours to level
function ProbabilityMath.DeathBeforeDing(deathsPerHour, etaHours)
    if not deathsPerHour or deathsPerHour <= 0 or not etaHours or etaHours <= 0 then
        return 0
    end
    local lambdaT = deathsPerHour * etaHours
    return clampProb(1 - math.exp(-lambdaT))
end

-- 5. Group Roll & Tail Odds
function ProbabilityMath.GroupRollOdds(groupSize, lastRoll, maxRoll)
    groupSize = math.max(1, groupSize or 1)
    maxRoll = maxRoll or 100
    local expectedWin = 1 / groupSize
    local beatLast = 0.5
    if lastRoll and lastRoll >= 1 and lastRoll <= maxRoll then
        beatLast = (maxRoll - lastRoll) / maxRoll
    end
    return {
        expectedWin = expectedWin,
        beatLast = clampProb(beatLast),
        groupSize = groupSize,
    }
end

-- 6. Next-Cast Burst Crit & Double-Miss Odds
-- critProb and missProb in [0, 1]
function ProbabilityMath.NextCastOdds(critProb, missProb, numCasts)
    critProb = clampProb(critProb)
    missProb = clampProb(missProb)
    numCasts = numCasts or 3
    return {
        atLeastOneCrit = clampProb(1 - (1 - critProb) ^ numCasts),
        doubleCrit = clampProb(critProb * critProb),
        tripleCrit = clampProb(critProb ^ 3),
        doubleMiss = clampProb(missProb * missProb),
        numCasts = numCasts,
    }
end

return ProbabilityMath
