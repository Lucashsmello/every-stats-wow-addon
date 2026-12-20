local _, ESFN = ...
local M = ESFN.Metrics
local F = ESFN.Formatter
local CAT = ESFN.L["CAT_LEVELING"]

M:Register({
    id = "xp.per_hour", name = "XP / Hour", shortLabel = "XP/h", category = CAT, defaultTimeframe = "rolling15m", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetXPRateAndCI(tf, ciLevel)
        return F.WithRateCI(rate, ci, showCI, "", 1), 0.72, 0.48, 1.0, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.xpStream:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    progress = function()
        local cur = ESFN.SafeNumber(UnitXP and UnitXP("player"), 0)
        local mx = ESFN.SafeNumber(UnitXPMax and UnitXPMax("player"), 1)
        if mx <= 0 then return 0 end
        return math.max(0, math.min(1, cur / mx))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local rLive = le:GetXPRateAndCI("live", ciLevel)
        local r5 = le:GetXPRateAndCI("rolling5m", ciLevel)
        local r15, ci15 = le:GetXPRateAndCI("rolling15m", ciLevel)
        local r60 = le:GetXPRateAndCI("rolling60m", ciLevel)
        local rSess, ciSess = le:GetXPRateAndCI("session", ciLevel)
        local rMob = le:GetMobXPRateAndCI("session", ciLevel)
        local rQuest = le:GetQuestXPRateAndCI("session", ciLevel)
        local _, activeCI = le:GetXPRateAndCI(tf, ciLevel)
        local b = ESFN.DataStore:GetBucket("session")
        local lines = {
            { "Live XP/hr (EWMA t½=45s)", F.ShortNumber(rLive, 1) },
            { "5m Rolling XP/hr", F.ShortNumber(r5, 1) },
            { "15m Max Rolling XP/hr", F.ShortNumber(r15, 1) },
            { "60m Max Rolling XP/hr", F.ShortNumber(r60, 1) },
            { "Session XP/hr", F.ShortNumber(rSess, 1) },
            { "Mob-Only XP/hr (Session)", F.ShortNumber(rMob, 1) },
            { "Quest-Only XP/hr (Session)", F.ShortNumber(rQuest, 1) },
            { "Session XP Gained", F.ShortNumber(b.xpGained or 0, 1) },
        }
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]", F.ShortNumber(dispCI.low, 1), F.ShortNumber(dispCI.high, 1)) }
        else
            lines[#lines + 1] = { string.format("%d%% CI", ciLevel or 95), "Warming up (collecting events)" }
        end
        if tf ~= "session" and ciSess and ciSess.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ciSess), string.format("[%s – %s]", F.ShortNumber(ciSess.low, 1), F.ShortNumber(ciSess.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "XP/hr = XP Gained / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.LevelingEconomyEngine.xpStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "XP Gained (" .. tf .. ")", value = F.ShortNumber(b.xpGained or 0, 1) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
                { label = "Mob XP / Quest XP", value = string.format("%s / %s", F.ShortNumber(b.killXP or 0, 1), F.ShortNumber(b.questXP or 0, 1)) },
            }
        end,
    }),
})

M:Register({
    id = "xp.mobs_per_hour", name = "Mob-Only XP / Hour", shortLabel = "MobXP/h", category = CAT, defaultTimeframe = "rolling15m", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetMobXPRateAndCI(tf, ciLevel)
        return F.WithRateCI(rate, ci, showCI, "", 1), 0.85, 0.55, 1.0, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.mobXpStream:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local r15, ci15 = le:GetMobXPRateAndCI("rolling15m", ciLevel)
        local rSess = le:GetMobXPRateAndCI("session", ciLevel)
        local _, activeCI = le:GetMobXPRateAndCI(tf, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local lines = {
            { "15m Rolling Mob XP/hr", F.ShortNumber(r15, 1) },
            { "Session Mob XP/hr", F.ShortNumber(rSess, 1) },
            { "Total Mob XP (" .. tf .. ")", F.ShortNumber(b.killXP or 0, 1) },
            { "Avg XP / Mob", (b.killXPCount or 0) > 0 and F.ShortNumber(b.killXP / b.killXPCount, 0) or "—" },
        }
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]", F.ShortNumber(dispCI.low, 1), F.ShortNumber(dispCI.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Mob XP/hr = Mob Kill XP / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.LevelingEconomyEngine.mobXpStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Mob XP (" .. tf .. ")", value = F.ShortNumber(b.killXP or 0, 1) },
                { label = "XP Kills Count", value = tostring(b.killXPCount or 0) },
                { label = "Avg XP / Mob", value = (b.killXPCount or 0) > 0 and F.ShortNumber(b.killXP / b.killXPCount, 0) or "—" },
            }
        end,
    }),
})

M:Register({
    id = "xp.peak_15m", name = "Max XP/h (15m Window)", shortLabel = "Max15m XP/h", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local v = b.peak15m and b.peak15m.xpPerHour or 0
        return F.ShortNumber(v, 1), 0.75, 0.55, 1.0, v
    end,
})

M:Register({
    id = "xp.peak_60m", name = "Max XP/h (60m Window)", shortLabel = "Max60m XP/h", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local v = b.peak60m and b.peak60m.xpPerHour or 0
        return F.ShortNumber(v, 1), 0.65, 0.45, 1.0, v
    end,
})

M:Register({
    id = "xp.quests_per_hour", name = "Quest-Only XP / Hour", shortLabel = "QstXP/h", category = CAT, defaultTimeframe = "rolling15m", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetQuestXPRateAndCI(tf, ciLevel)
        return F.WithRateCI(rate, ci, showCI, "", 1), 1.0, 0.85, 0.35, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.questXpStream:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local r15, ci15 = le:GetQuestXPRateAndCI("rolling15m", ciLevel)
        local rSess = le:GetQuestXPRateAndCI("session", ciLevel)
        local _, activeCI = le:GetQuestXPRateAndCI(tf, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local lines = {
            { "15m Rolling Quest XP/hr", F.ShortNumber(r15, 1) },
            { "Session Quest XP/hr", F.ShortNumber(rSess, 1) },
            { "Total Quest XP (" .. tf .. ")", F.ShortNumber(b.questXP or 0, 1) },
            { "Quests Completed", tostring(b.questsCompleted or 0) },
        }
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]", F.ShortNumber(dispCI.low, 1), F.ShortNumber(dispCI.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Quest XP/hr = Quest XP / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.LevelingEconomyEngine.questXpStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Quest XP (" .. tf .. ")", value = F.ShortNumber(b.questXP or 0, 1) },
                { label = "Quests Completed", value = tostring(b.questsCompleted or 0) },
            }
        end,
    }),
})

M:Register({
    id = "xp.eta", name = "Time to Level (ETA)", shortLabel = "ETA", category = CAT, defaultTimeframe = "rolling15m", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rem = ESFN.SafeNumber(UnitXPMax and UnitXPMax("player"), 0) - ESFN.SafeNumber(UnitXP and UnitXP("player"), 0)
        if rem <= 0 then return "Max", 0.65, 0.65, 0.65 end
        local rate, ci = ESFN.LevelingEconomyEngine:GetXPRateAndCI(tf, ciLevel)
        if rate <= 0 then return "N/A", 0.65, 0.65, 0.65 end
        local etaCI = ESFN.StatsMath.ETACI(rem, ci)
        return F.WithDurationCI((rem / rate) * 3600, etaCI, showCI), 0.72, 0.65, 1.0
    end,
    tooltip = function(tf, _, ciLevel)
        local rem = ESFN.SafeNumber(UnitXPMax and UnitXPMax("player"), 0) - ESFN.SafeNumber(UnitXP and UnitXP("player"), 0)
        local le = ESFN.LevelingEconomyEngine
        local rate, ci = le:GetXPRateAndCI(tf, ciLevel)
        local dispCI = ci
        local prefix = nil
        if tf == "alltime" or tf == "account" then
            _, dispCI = le:GetXPRateAndCI("rolling15m", ciLevel)
            prefix = "15m Rolling ETA"
        end
        local etaCI = ESFN.StatsMath.ETACI(rem, dispCI)
        local lines = {
            { "Remaining XP", F.ShortNumber(rem, 1) },
            { "Point Estimate", rate > 0 and F.Duration((rem / rate) * 3600) or "N/A" },
        }
        if etaCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(etaCI, prefix), string.format("[%s – %s]", F.Duration(etaCI.low), F.Duration(etaCI.high)) }
        end
        return lines
    end,
    inspect = function(tf, ciLevel)
        local cur = ESFN.SafeNumber(UnitXP and UnitXP("player"), 0)
        local mx = ESFN.SafeNumber(UnitXPMax and UnitXPMax("player"), 0)
        local rem = mx - cur
        local le = ESFN.LevelingEconomyEngine
        local rate, ci = le:GetXPRateAndCI(tf, ciLevel)
        if tf == "alltime" or tf == "account" then
            _, ci = le:GetXPRateAndCI("rolling15m", ciLevel)
        end
        local etaCI = ESFN.StatsMath.ETACI(rem, ci)
        return {
            formula = "ETA = (Remaining XP / XP_per_Hour) × 3600s  (CI propagated by inverting XP/hr CI bounds)",
            inputs = {
                { label = "Current XP / Max XP", value = string.format("%s / %s", F.ShortNumber(cur, 1), F.ShortNumber(mx, 1)) },
                { label = "Remaining XP", value = F.ShortNumber(rem, 1) },
                { label = "XP/hr (" .. tf .. ")", value = F.ShortNumber(rate, 1) },
                { label = "Point Estimate", value = rate > 0 and F.Duration((rem / rate) * 3600) or "N/A" },
            },
            ci = etaCI,
            fmtVal = function(v)
                if v == math.huge then return "inf" end
                return F.Duration(v)
            end,
        }
    end,
})

M:Register({
    id = "xp.mobs_to_level", name = "Mobs to Level", shortLabel = "Mobs->Lvl", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local rem = (UnitXPMax and UnitXPMax("player") or 0) - (UnitXP and UnitXP("player") or 0)
        local b = ESFN.DataStore:GetBucket(tf)
        if rem <= 0 or (b.killXPCount or 0) == 0 then return "—", 0.65, 0.65, 0.65 end
        local avg = b.killXP / b.killXPCount
        return string.format("%d mobs", math.ceil(rem / avg)), 0.85, 0.75, 1.0
    end,
})

M:Register({
    id = "grind.kills_per_hour", name = "Kills / Hour", shortLabel = "Kills/h", category = CAT, defaultTimeframe = "rolling15m", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetKillsRateAndCI(tf, ciLevel)
        return F.WithRateCI(rate, ci, showCI, "", 1), 1.0, 0.6, 0.45, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.killsStream:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local r5 = le:GetKillsRateAndCI("rolling5m", ciLevel)
        local r15, ci15 = le:GetKillsRateAndCI("rolling15m", ciLevel)
        local _, activeCI = le:GetKillsRateAndCI(tf, ciLevel)
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        local lines = {
            { "Total Kills (" .. tf .. ")", tostring(b.kills or 0) },
            { "5m Rolling Kills/hr", F.ShortNumber(r5, 1) },
            { "15m Rolling Kills/hr", F.ShortNumber(r15, 1) },
        }
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]", F.ShortNumber(dispCI.low, 1), F.ShortNumber(dispCI.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Kills/hr = Kills / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.LevelingEconomyEngine.killsStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Kills (" .. tf .. ")", value = tostring(b.kills or 0) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "grind.top_mob", name = "Most Killed Mob", shortLabel = "Top Mob", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.mobsKilled, 1)
        if not top[1] then return "None", 0.65, 0.65, 0.65 end
        return string.format("%s (%d)", top[1].key, top[1].value), 1.0, 0.65, 0.45
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.mobsKilled, 10)
        local lines = { { "--- Top 10 Mobs Killed (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            local pct = total > 0 and (top[i].value / total * 100) or 0
            lines[#lines + 1] = { string.format("%d. %s", i, top[i].key), string.format("%d (%.1f%%)", top[i].value, pct) }
        end
        return lines
    end,
})

M:Register({
    id = "grind.top_mob_type", name = "Most Killed Mob Type", shortLabel = "Top Type", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.mobTypesKilled, 1)
        if not top[1] then return "None", 0.65, 0.65, 0.65 end
        local pct = total > 0 and (top[1].value / total * 100) or 0
        return string.format("%s (%.0f%%)", top[1].key, pct), 1.0, 0.78, 0.45
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.mobTypesKilled, 10)
        local lines = { { "--- Mob Types Killed (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            local pct = total > 0 and (top[i].value / total * 100) or 0
            lines[#lines + 1] = { top[i].key, string.format("%d (%.1f%%)", top[i].value, pct) }
        end
        return lines
    end,
})

M:Register({
    id = "grind.downtime", name = "Downtime & Grind Efficiency", shortLabel = "Active", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local down = (b.timeDrinking or 0) + (b.timeBandaging or 0) + (b.timeGhost or 0)
        local tot = math.max(1, (b.combatTime or 0) + down)
        local eff = ((b.combatTime or 0) / tot) * 100
        return string.format("%.0f%% active", eff), eff >= 70 and 0.3 or 1.0, eff >= 70 and 1.0 or 0.65, 0.35
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return {
            { "In Combat", F.Duration(b.combatTime or 0) },
            { "Drinking / Eating", F.Duration(b.timeDrinking or 0) },
            { "Bandaging", F.Duration(b.timeBandaging or 0) },
            { "Ghost Running", F.Duration(b.timeGhost or 0) },
        }
    end,
})

M:Register({
    id = "grind.rep_per_hour", name = "Reputation / Hour", shortLabel = "Rep/h", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetRepRateAndCI(tf, ciLevel)
        return F.WithRateCI(rate, ci, showCI, "", 0), 0.35, 0.9, 0.75, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.repStream:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local r15, ci15 = le:GetRepRateAndCI("rolling15m", ciLevel)
        local _, activeCI = le:GetRepRateAndCI(tf, ciLevel)
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        local lines = {
            { "Total Reputation (" .. tf .. ")", F.ShortNumber(b.repGained or 0, 0) },
            { "15m Rolling Rep/hr", F.ShortNumber(r15, 0) },
        }
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]", F.ShortNumber(dispCI.low, 0), F.ShortNumber(dispCI.high, 0)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Rep/hr = Reputation Gained / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.LevelingEconomyEngine.repStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Reputation (" .. tf .. ")", value = F.ShortNumber(b.repGained or 0, 0) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "grind.quests_hr", name = "Quests / Hour", shortLabel = "Q/h", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local rate = (b.elapsed > 0) and (b.questsCompleted / b.elapsed * 3600) or 0
        return string.format("%.1f (%d)", rate, b.questsCompleted or 0), 1.0, 0.9, 0.3
    end,
})

M:Register({
    id = "econ.gold_per_hour", name = "Gold / Hour", shortLabel = "G/h", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetGoldRateAndCI(tf, ciLevel)
        return F.WithGoldCI(rate, ci, showCI), rate >= 0 and 1.0 or 1.0, rate >= 0 and 0.85 or 0.35, rate >= 0 and 0.2 or 0.35, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.goldWin:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local _, ci15 = le:GetGoldRateAndCI("rolling15m", ciLevel)
        local _, activeCI = le:GetGoldRateAndCI(tf, ciLevel)
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        local lines = {
            { "Net Gold (" .. tf .. ")", F.Gold(b.goldNet or 0, false) },
            { "Looted", F.Gold(b.goldLooted or 0, false) },
            { "Quests", F.Gold(b.goldQuest or 0, false) },
            { "Vendor Sales", F.Gold(b.goldVendor or 0, false) },
            { "Repairs / Spent", F.Gold(-(b.goldSpent or 0), false) },
        }
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]/h", F.Gold(dispCI.low, true), F.Gold(dispCI.high, true)) }
        end
        return lines
    end,
    inspect = M.MakeRollingInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        clampMinZero = false,
        formula = "Gold/hr = Net Copper / Elapsed Time × 3600s  (5s Fine-Tick Newey-West HAC / Circular Block BCa)",
        getWindow = function() return ESFN.LevelingEconomyEngine.goldWin end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        fmtVal = function(v) return F.Gold(v, true) end,
        getInputs = function(tf, b)
            return {
                { label = "Net Gold (" .. tf .. ")", value = F.Gold(b.goldNet or 0, false) },
                { label = "Looted / Quest / Vendor", value = string.format("%s / %s / %s", F.Gold(b.goldLooted or 0, true), F.Gold(b.goldQuest or 0, true), F.Gold(b.goldVendor or 0, true)) },
                { label = "Spent / Repairs", value = F.Gold(b.goldSpent or 0, true) },
            }
        end,
    }),
})

M:Register({
    id = "econ.loot_value_hr", name = "Loot Vendor Value / Hour", shortLabel = "Loot/h", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local rate, ci = ESFN.LevelingEconomyEngine:GetLootValRateAndCI(tf, ciLevel)
        return F.WithGoldCI(rate, ci, showCI), 0.95, 0.82, 0.35, rate
    end,
    sparkline = function(tf)
        local le = ESFN.LevelingEconomyEngine
        return le.lootValStream:GetSparklineBins(3600, 12, le.TimeframeToSeconds(tf))
    end,
    tooltip = function(tf, _, ciLevel)
        local le = ESFN.LevelingEconomyEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local r15, ci15 = le:GetLootValRateAndCI("rolling15m", ciLevel)
        local _, activeCI = le:GetLootValRateAndCI(tf, ciLevel)
        local dispCI = (tf == "alltime" or tf == "account") and ci15 or activeCI
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        local lines = {
            { "Total Loot Vendor Value (" .. tf .. ")", F.Gold(b.lootVendorValue or 0, false) },
            { "15m Rolling Loot/hr", F.Gold(r15, true) },
        }
        if dispCI and dispCI.ready then
            lines[#lines + 1] = { F.CIMethodLabel(dispCI, prefix), string.format("[%s – %s]/h", F.Gold(dispCI.low, true), F.Gold(dispCI.high, true)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Loot/hr = Total Loot Vendor Value / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.LevelingEconomyEngine.lootValStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        fmtVal = function(v) return F.Gold(v, true) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Loot Value (" .. tf .. ")", value = F.Gold(b.lootVendorValue or 0, false) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "econ.repair_burn", name = "Repair Burn / Hour", shortLabel = "Repair/h", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local rate = (b.elapsed > 0) and ((b.durabilityLossCost or 0) / b.elapsed * 3600) or 0
        return F.Gold(rate, true) .. "/h", 1.0, 0.55, 0.35
    end,
})

M:Register({
    id = "econ.consumables", name = "Consumables & Ammo Used", shortLabel = "Cons", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local rate = (b.elapsed > 0) and ((b.consumablesUsed or 0) / b.elapsed * 3600) or 0
        return string.format("%d (%.1f/h)", b.consumablesUsed or 0, rate), 0.4, 0.95, 0.85
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.consumablesByName, 10)
        local lines = { { "--- Top Consumables (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            lines[#lines + 1] = { top[i].key, tostring(top[i].value) }
        end
        return lines
    end,
})

M:Register({
    id = "econ.loot_quality", name = "Loot Quality & Blue/Epic Dry Streak", shortLabel = "LootQ", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local q = b.lootByQuality or {}
        return string.format("|cff1eff00%dG|r |cff0070dd%dB|r |cffa335ee%dE|r", q[2] or 0, q[3] or 0, q[4] or 0), 1, 1, 1
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local q = b.lootByQuality or {}
        return {
            { "|cff9d9d9dPoor (Grey)|r", tostring(q[0] or 0) },
            { "|cffffffffCommon (White)|r", tostring(q[1] or 0) },
            { "|cff1eff00Uncommon (Green)|r", tostring(q[2] or 0) },
            { "|cff0070ddRare (Blue)|r", tostring(q[3] or 0) },
            { "|cffa335eeEpic (Purple)|r", tostring(q[4] or 0) },
            { "Since Last Blue", string.format("%d kills / %s", b.killsSinceBlue or 0, F.Duration(b.timeSinceBlue or 0)) },
            { "Since Last Epic", string.format("%d kills / %s", b.killsSinceEpic or 0, F.Duration(b.timeSinceEpic or 0)) },
        }
    end,
})
