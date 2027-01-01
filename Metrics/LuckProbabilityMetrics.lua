local _, ESFN = ...
local M = ESFN.Metrics
local F = ESFN.Formatter
local CAT = ESFN.L["CAT_LUCK"]

M:Register({
    id = "luck.composite", name = "Composite Luck Rating", shortLabel = "Luck", category = CAT, defaultTimeframe = "live",
    format = function(tf)
        local res = ESFN.LuckEngine:GetCompositeLuck(tf)
        if not res.ready then
            return res.tier, res.r, res.g, res.b
        end
        return string.format("%s %s (%.0f%%)", res.tier, F.ZScore(res.z), res.pct), res.r, res.g, res.b
    end,
    tooltip = function(tf)
        local live = ESFN.LuckEngine:GetCompositeLuck("live")
        local sess = ESFN.LuckEngine:GetCompositeLuck("session")
        local all = ESFN.LuckEngine:GetCompositeLuck("alltime")
        local active = (tf == "live") and live or ((tf == "alltime" or tf == "account") and all or sess)
        return {
            { "How Lucky I Am (Live)", live.ready and string.format("%s %s (%.1f%%)", live.tier, F.ZScore(live.z), live.pct) or "Warming Up" },
            { "How Lucky I Was (Session)", sess.ready and string.format("%s %s (%.1f%%)", sess.tier, F.ZScore(sess.z), sess.pct) or "Warming Up" },
            { "All-Time Luck", all.ready and string.format("%s %s (%.1f%%)", all.tier, F.ZScore(all.z), all.pct) or "Warming Up" },
            { "--- Active Channels (" .. tf .. ") ---", "" },
            { "Crit Channel Z", active.critReady and F.ZScore(active.critZ) or "n < 5" },
            { "/roll Channel Z", active.rollReady and F.ZScore(active.rollZ) or "n < 3" },
        }
    end,
    inspect = function(tf)
        local active = ESFN.LuckEngine:GetCompositeLuck(tf)
        return {
            formula = "Composite Z = Weighted combination of Crit Poisson-Binomial Z and /roll Uniform Z",
            inputs = {
                { label = "Tier", value = tostring(active.tier or "Warming Up") },
                { label = "Composite Z-Score", value = active.ready and string.format("%s (%.1f%%ile)", F.ZScore(active.z), active.pct) or "Warming up" },
                { label = "Crit Channel Z", value = active.critReady and F.ZScore(active.critZ) or "n < 5 (inactive)" },
                { label = "/roll Channel Z", value = active.rollReady and F.ZScore(active.rollZ) or "n < 3 (inactive)" },
            },
        }
    end,
})

M:Register({
    id = "luck.crit", name = "Crit Luck (Actual vs Expected)", shortLabel = "Crit", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        if (b.critAttempts or 0) == 0 then return "—", 0.65, 0.65, 0.65 end
        local actual = (b.critHits / b.critAttempts) * 100
        local expected = (b.critExpectedSum / b.critAttempts) * 100
        local diff = actual - expected
        local ci = ESFN.StatsMath.WilsonCI(b.critHits, b.critAttempts, ciLevel)
        local r, g, bc = diff >= 1.5 and 0.25 or (diff <= -1.5 and 1.0 or 0.95), diff >= 1.5 and 1.0 or (diff <= -1.5 and 0.35 or 0.95), 0.35
        return string.format("%s (exp %.1f%%)", F.WithPercentCI(actual, ci, showCI, 1), expected), r, g, bc
    end,
    tooltip = function(tf, _, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local ci = ESFN.StatsMath.WilsonCI(b.critHits, b.critAttempts, ciLevel)
        local z, pct, ready = ESFN.LuckMath.PoissonBinomialZ(b.critHits, b.critExpectedSum, b.critVarianceSum, b.critAttempts)
        local lines = {
            { "Crits / Attempts", string.format("%d / %d", b.critHits or 0, b.critAttempts or 0) },
            { "Expected Crits", string.format("%.1f", b.critExpectedSum or 0) },
            { "Crit Z-Score", ready and string.format("%s (%.1f%%ile)", F.ZScore(z), pct) or "Warming up" },
        }
        if ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci), string.format("[%.1f%% – %.1f%%]", ci.low * 100, ci.high * 100) }
        end
        return lines
    end,
    inspect = M.MakeWilsonInspect({
        kLabel = "Crits (k)",
        nLabel = "Attempts (n)",
        formula = "Observed Crit% = Crits / Attempts  (Wilson Score CI + Poisson-Binomial Z)",
        getCounts = function(tf, b)
            local z, pct, ready = ESFN.LuckMath.PoissonBinomialZ(b.critHits, b.critExpectedSum, b.critVarianceSum, b.critAttempts)
            local expPct = (b.critAttempts or 0) > 0 and ((b.critExpectedSum or 0) / b.critAttempts * 100) or 0
            return b.critHits or 0, b.critAttempts or 0, {
                { label = "Expected Crits (sum p_i)", value = string.format("%.2f (%.2f%%)", b.critExpectedSum or 0, expPct) },
                { label = "Poisson-Binomial Variance", value = string.format("%.2f", b.critVarianceSum or 0) },
                { label = "Crit Z-Score", value = ready and string.format("%s (%.1f%%ile)", F.ZScore(z), pct) or "Warming up (n < 5)" },
            }
        end,
    }),
})

M:Register({
    id = "luck.crit_streak", name = "Crit Streak / Non-Crit Drought", shortLabel = "Streak", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local s = b.critCurrentStreak or 0
        if s > 0 then
            return string.format("+%d crits", s), 0.25, 1.0, 0.45
        elseif s < 0 then
            return string.format("%d dry", -s), 1.0, 0.45, 0.3
        end
        return "0", 0.7, 0.7, 0.7
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return {
            { "Current Streak", tostring(b.critCurrentStreak or 0) },
            { "Best Crit Streak (" .. tf .. ")", tostring(b.critBestStreak or 0) },
            { "Worst Non-Crit Drought (" .. tf .. ")", tostring(b.critWorstDrought or 0) },
        }
    end,
})

M:Register({
    id = "luck.rolls", name = "/roll & Loot Roll Luck", shortLabel = "Rolls", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local n = b.rollCount or 0
        if n == 0 then return "No rolls", 0.65, 0.65, 0.65, 0 end
        local avg = b.rollSum / n
        local avgMax = (b.rollMaxSum and b.rollMaxSum > 0) and (b.rollMaxSum / n) or 100
        local z, _, ready = ESFN.LuckMath.UniformRollZ(b.rollSum, n, avgMax)
        local _, r, g, bc = ESFN.LuckMath.GetTier(z, ready)
        local ci = ESFN.StatsMath.RollMeanCI(avg, n, avgMax, ciLevel)
        if showCI and ci.ready then
            if F.IsAsymmetricCI(avg, ci.low, ci.high, ci.clamped) then
                return string.format("Avg %.1f [%.1f–%.1f] (%d)", avg, ci.low, ci.high, n), r, g, bc, avg
            end
            return string.format("Avg %.1f ± %.1f (%d)", avg, ci.margin, n), r, g, bc, avg
        end
        return string.format("Avg %.1f (%d)", avg, n), r, g, bc, avg
    end,
    tooltip = function(tf, _, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local n = b.rollCount or 0
        local avgMax = (n > 0 and b.rollMaxSum and b.rollMaxSum > 0) and (b.rollMaxSum / n) or 100
        local avg = n > 0 and (b.rollSum / n) or 0
        local z, pct, ready = ESFN.LuckMath.UniformRollZ(b.rollSum, n, avgMax)
        local ci = ESFN.StatsMath.RollMeanCI(avg, n, avgMax, ciLevel)
        local lines = {
            { "Total Rolls", tostring(n) },
            { string.format("Average vs Expected (%.1f)", (avgMax + 1) * 0.5), n > 0 and string.format("%.2f vs %.1f", avg, (avgMax + 1) * 0.5) or "—" },
            { "Roll Z-Score", ready and string.format("%s (%.1f%%ile)", F.ZScore(z), pct) or "n < 3" },
            { "Group Wins vs Expected", string.format("%d vs %.1f", b.groupRollWins or 0, b.groupRollExpectedWins or 0) },
        }
        if ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci), string.format("[%.1f – %.1f]", ci.low, ci.high) }
        end
        return lines
    end,
    inspect = function(tf, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local n = b.rollCount or 0
        local avgMax = (n > 0 and b.rollMaxSum and b.rollMaxSum > 0) and (b.rollMaxSum / n) or 100
        local avg = n > 0 and (b.rollSum / n) or 0
        local z, pct, ready = ESFN.LuckMath.UniformRollZ(b.rollSum, n, avgMax)
        local ci = ESFN.StatsMath.RollMeanCI(avg, n, avgMax, ciLevel)
        return {
            formula = "Mean = rollSum / rollCount  (CI uses exact Discrete Uniform(1..M) variance (M^2 - 1)/12)",
            inputs = {
                { label = "Roll Count (n)", value = tostring(n) },
                { label = "Roll Sum", value = tostring(b.rollSum or 0) },
                { label = "Observed Mean vs Expected", value = string.format("%.2f vs %.1f", avg, (avgMax + 1) * 0.5) },
                { label = "Average Roll Max (M)", value = string.format("%.1f", avgMax) },
                { label = "Uniform Z-Score", value = ready and string.format("%s (%.1f%%ile)", F.ZScore(z), pct) or "Warming up (n < 3)" },
            },
            ci = ci,
            fmtVal = function(v) return string.format("%.2f", v or 0) end,
        }
    end,
})

M:Register({
    id = "luck.avoidance", name = "Miss / Dodge / Parry / Resist", shortLabel = "Miss%", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        if (b.avoidAttempts or 0) == 0 then return "0.0%", 0.7, 0.7, 0.7 end
        local totalAvoid = (b.avoidMisses or 0) + (b.avoidDodges or 0) + (b.avoidParries or 0) + (b.avoidResists or 0)
        local pct = (totalAvoid / b.avoidAttempts) * 100
        local ci = ESFN.StatsMath.WilsonCI(totalAvoid, b.avoidAttempts, ciLevel)
        return F.WithPercentCI(pct, ci, showCI, 1), 1.0, 0.65, 0.35
    end,
    tooltip = function(tf, _, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local totalAvoid = (b.avoidMisses or 0) + (b.avoidDodges or 0) + (b.avoidParries or 0) + (b.avoidResists or 0)
        local ci = ESFN.StatsMath.WilsonCI(totalAvoid, b.avoidAttempts or 0, ciLevel)
        local lines = {
            { "Attempts", tostring(b.avoidAttempts or 0) },
            { "Misses", tostring(b.avoidMisses or 0) },
            { "Dodges", tostring(b.avoidDodges or 0) },
            { "Parries", tostring(b.avoidParries or 0) },
            { "Resists", tostring(b.avoidResists or 0) },
        }
        if ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci), string.format("[%.1f%% – %.1f%%]", ci.low * 100, ci.high * 100) }
        end
        return lines
    end,
    inspect = M.MakeWilsonInspect({
        kLabel = "Avoided Attacks (k)",
        nLabel = "Total Attempts (n)",
        formula = "Avoidance% = (Miss + Dodge + Parry + Resist) / Attempts  (Wilson Score CI)",
        getCounts = function(_, b)
            local totalAvoid = (b.avoidMisses or 0) + (b.avoidDodges or 0) + (b.avoidParries or 0) + (b.avoidResists or 0)
            return totalAvoid, b.avoidAttempts or 0, {
                { label = "Miss / Dodge / Parry / Resist", value = string.format("%d / %d / %d / %d", b.avoidMisses or 0, b.avoidDodges or 0, b.avoidParries or 0, b.avoidResists or 0) },
            }
        end,
    }),
})

M:Register({
    id = "luck.procs", name = "Proc & Drop Rate", shortLabel = "Drops", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local name, info = ESFN.LuckEngine:GetPrimaryDropTarget(tf)
        if not name then return "None pinned", 0.65, 0.65, 0.65 end
        return string.format("%s: %d/%d", name, info.drops or 0, info.kills or 0), 0.4, 0.9, 1.0
    end,
})

-- === 6 LIVE PROBABILITY CALCULATORS ===

M:Register({
    id = "prob.streak_rarity", name = "P(Current Streak or Worse)", shortLabel = "Rarity", category = CAT, defaultTimeframe = "live",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket((tf and tf ~= "live") and tf or "session")
        local s = b.critCurrentStreak or 0
        if s == 0 then return "1 in 1", 0.7, 0.7, 0.7 end
        local p = (b.critAttempts > 0) and (b.critExpectedSum / b.critAttempts) or ESFN.LuckEngine:GetExpectedCritProb(false, false)
        local res = ESFN.ProbabilityMath.StreakRarity(p, math.abs(s), s > 0)
        local tag = s > 0 and "[Hot]" or "[Dry]"
        return string.format("%s %s (%.1f%%)", tag, F.OneIn(res.oneIn), res.prob * 100), s > 0 and 0.25 or 1.0, s > 0 and 1.0 or 0.4, 0.45
    end,
})

M:Register({
    id = "prob.drop_odds", name = "P(Drop By Now / Dry-Streak Odds)", shortLabel = "DropOdds", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local name, info = ESFN.LuckEngine:GetPrimaryDropTarget(tf)
        if not name or not info then return "/esfn track", 0.65, 0.65, 0.65 end
        local odds = ESFN.ProbabilityMath.DropOdds(info.rate, info.dryKills or 0)
        return string.format("%.1f%% (%d dry)", odds.chanceByNow * 100, info.dryKills or 0), odds.chanceByNow >= 0.9 and 1.0 or 0.45, odds.chanceByNow >= 0.9 and 0.35 or 0.95, 0.45
    end,
    tooltip = function(tf)
        local name, info = ESFN.LuckEngine:GetPrimaryDropTarget(tf)
        if not name or not info then
            return { { "No Drop Target Pinned", "Use /esfn track <Item> <Drop%>" } }
        end
        local odds = ESFN.ProbabilityMath.DropOdds(info.rate, info.dryKills or 0)
        return {
            { "Tracked Item", name .. string.format(" (%.2f%%)", info.rate * 100) },
            { "Dry Streak", string.format("%d kills since last drop", info.dryKills or 0) },
            { "Should Have It By Now", string.format("%.2f%% of players", odds.chanceByNow * 100) },
            { "Dry-Streak Rarity", F.OneIn(odds.oneIn) },
            { "Kills for 50% / 90% / 99%", string.format("%d / %d / %d", odds.kills50, odds.kills90, odds.kills99) },
        }
    end,
})

M:Register({
    id = "prob.ding_odds", name = "P(Ding Within 1 Hour)", shortLabel = "P(Ding 1h)", category = CAT, defaultTimeframe = "rolling15m",
    format = function(tf)
        local rem = (UnitXPMax and UnitXPMax("player") or 0) - (UnitXP and UnitXP("player") or 0)
        if rem <= 0 then return "Max", 0.65, 0.65, 0.65 end
        local rate, ci = ESFN.LevelingEconomyEngine:GetXPRateAndCI(tf)
        if rate <= 0 then return "0.0%", 0.65, 0.65, 0.65 end
        local p1h = ESFN.ProbabilityMath.DingProbability(rem, rate, ci.std, 1.0, ci.bucketSeconds or 60, ci.hourlyStd)
        return F.Percent(p1h * 100, 1), 0.7, 0.55, 1.0
    end,
    tooltip = function(tf)
        local rem = (UnitXPMax and UnitXPMax("player") or 0) - (UnitXP and UnitXP("player") or 0)
        local rate, ci = ESFN.LevelingEconomyEngine:GetXPRateAndCI(tf)
        local bSec = ci.bucketSeconds or 60
        local p30 = ESFN.ProbabilityMath.DingProbability(rem, rate, ci.std, 0.5, bSec, ci.hourlyStd)
        local p60 = ESFN.ProbabilityMath.DingProbability(rem, rate, ci.std, 1.0, bSec, ci.hourlyStd)
        local p120 = ESFN.ProbabilityMath.DingProbability(rem, rate, ci.std, 2.0, bSec, ci.hourlyStd)
        return {
            { "Ding within 30 min", F.Percent(p30 * 100, 1) },
            { "Ding within 1 hour", F.Percent(p60 * 100, 1) },
            { "Ding within 2 hours", F.Percent(p120 * 100, 1) },
        }
    end,
})

M:Register({
    id = "prob.death_before_ding", name = "P(Death Before Next Level)", shortLabel = "P(Die)", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local rem = (UnitXPMax and UnitXPMax("player") or 0) - (UnitXP and UnitXP("player") or 0)
        local xpRate = ESFN.LevelingEconomyEngine:GetXPRateAndCI("rolling15m")
        local dph = (b.elapsed > 0) and ((b.deaths or 0) / b.elapsed * 3600) or 0
        local etaH = (xpRate > 0 and rem > 0) and (rem / xpRate) or 1
        local pDie = ESFN.ProbabilityMath.DeathBeforeDing(dph, etaH)
        return F.Percent(pDie * 100, 1), pDie >= 0.3 and 1.0 or 0.4, pDie >= 0.3 and 0.3 or 0.95, 0.35
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local dph = (b.elapsed > 0) and ((b.deaths or 0) / b.elapsed * 3600) or 0
        local burst = ESFN.CombatEngine:GetLethalBurstRisk()
        return {
            { "Observed Death Rate (λ)", string.format("%.2f deaths/hr", dph) },
            { "3-Hit Lethal Burst Risk", F.Percent(burst * 100, 1) },
        }
    end,
})

M:Register({
    id = "prob.roll_odds", name = "Group Roll & Tail Odds", shortLabel = "RollOdds", category = CAT, defaultTimeframe = "live",
    format = function(tf)
        local gSize = GetNumGroupMembers and math.max(1, GetNumGroupMembers()) or 1
        local b = ESFN.DataStore:GetBucket((tf and tf ~= "live") and tf or "session")
        local last = b.lastRoll
        local odds = ESFN.ProbabilityMath.GroupRollOdds(gSize, last, 100)
        return string.format("Win %.0f%%", odds.expectedWin * 100), 0.5, 0.9, 1.0
    end,
    tooltip = function(tf)
        local gSize = GetNumGroupMembers and math.max(1, GetNumGroupMembers()) or 1
        local b = ESFN.DataStore:GetBucket((tf and tf ~= "live") and tf or "session")
        local last = b.lastRoll
        local odds = ESFN.ProbabilityMath.GroupRollOdds(gSize, last, 100)
        return {
            { "Group Size", tostring(gSize) },
            { "Expected Win Chance (1/N)", F.Percent(odds.expectedWin * 100, 1) },
            { "Last Roll", last and tostring(last) or "None" },
            { "P(Beat Last Roll)", last and F.Percent(odds.beatLast * 100, 1) or "—" },
        }
    end,
})

M:Register({
    id = "prob.next_cast", name = "Next-Cast Burst Crit Odds", shortLabel = "P(Crit3)", category = CAT, defaultTimeframe = "live",
    format = function()
        local p = ESFN.LuckEngine:GetExpectedCritProb(false, false)
        local odds = ESFN.ProbabilityMath.NextCastOdds(p, 0.05, 3)
        return F.Percent(odds.atLeastOneCrit * 100, 1), 1.0, 0.85, 0.3
    end,
    tooltip = function()
        local p = ESFN.LuckEngine:GetExpectedCritProb(false, false)
        local odds = ESFN.ProbabilityMath.NextCastOdds(p, 0.05, 3)
        return {
            { "Current Sheet Crit", F.Percent(p * 100, 1) },
            { "P(>=1 Crit in Next 3 Hits)", F.Percent(odds.atLeastOneCrit * 100, 1) },
            { "P(Back-to-Back Double Crit)", F.Percent(odds.doubleCrit * 100, 2) },
            { "P(Triple Crit)", F.Percent(odds.tripleCrit * 100, 2) },
            { "P(Double Miss @ 5%)", F.Percent(odds.doubleMiss * 100, 2) },
        }
    end,
})
