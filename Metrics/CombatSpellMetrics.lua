local _, ESFN = ...
local M = ESFN.Metrics
local F = ESFN.Formatter
local CAT = ESFN.L["CAT_COMBAT"]

M:Register({
    id = "combat.dps", name = "DPS", shortLabel = "DPS", category = CAT, defaultTimeframe = "live", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local rate, ci
        if tf == "live" then
            if (ce.lastFightDPS or 0) > 0 and not ce.inCombat then
                rate = ce.lastFightDPS
                ci = ce:GetLastFightDPSCI(ciLevel)
            else
                rate = ce.dpsWin:GetExponentialRate(1, ce.LIVE_HALF_LIFE or 6)
                ci = ce.dpsWin:GetHACRateCI(1, ciLevel, true)
            end
        elseif tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            rate = ce.dpsWin:GetRate(1)
            ci = ce.dpsWin:GetHACRateCI(1, ciLevel, true)
        elseif tf == "session" then
            rate = ((b.combatTime or 0) > 0) and ((b.damageDealt or 0) / b.combatTime) or 0
            ci = ce:GetSessionCombatCI("dps", ciLevel)
        else
            rate = ((b.combatTime or 0) > 0) and ((b.damageDealt or 0) / b.combatTime) or 0
            ci = nil
        end
        return F.WithRateCI(rate, ci, showCI, "", 1), 1.0, 0.38, 0.38, rate
    end,
    sparkline = function()
        return ESFN.CombatEngine.dpsWin:GetSparklineBins(1, 12)
    end,
    tooltip = function(tf, _, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local ci, prefix
        if tf == "live" and (ce.lastFightDPS or 0) > 0 and not ce.inCombat then
            ci = ce:GetLastFightDPSCI(ciLevel)
            prefix = "Last Fight"
        elseif tf == "session" then
            ci = ce:GetSessionCombatCI("dps", ciLevel)
            prefix = "Per-Fight"
        else
            ci = ce.dpsWin:GetHACRateCI(1, ciLevel, true)
            if tf == "alltime" or tf == "account" then prefix = "30s Live" end
        end
        local cbt = b.combatTime or 0
        local dmg = b.damageDealt or 0
        local lines = {
            { "Last Fight DPS", F.ShortNumber(ce.lastFightDPS or 0, 1) },
            { "Live DPS (EWMA t½=6s)", F.ShortNumber(ce.dpsWin:GetExponentialRate(1, ce.LIVE_HALF_LIFE or 6), 1) },
            { "Live 30s DPS", F.ShortNumber(ce.dpsWin:GetRate(1), 1) },
            { "Combat DPS (" .. tf .. ")", cbt > 0 and F.ShortNumber(dmg / cbt, 1) or "0" },
            { "Total Damage (" .. tf .. ")", F.ShortNumber(dmg, 1) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]", F.ShortNumber(ci.low, 1), F.ShortNumber(ci.high, 1)) }
        else
            lines[#lines + 1] = { string.format("%d%% CI", ciLevel or 95), "Warming up (collecting ticks)" }
        end
        return lines
    end,
    inspect = M.MakeRollingInspect({
        unitSeconds = 1,
        unitLabel = "/s",
        formula = "DPS = Total Damage / Combat Time  (Live: 1s Newey-West HAC / Block BCa; Session: Per-Fight Renewal)",
        getWindow = function() return ESFN.CombatEngine.dpsWin end,
        getCI = function(tf, ciLevel)
            local ce = ESFN.CombatEngine
            if tf == "live" and (ce.lastFightDPS or 0) > 0 and not ce.inCombat then
                return ce:GetLastFightDPSCI(ciLevel)
            elseif tf == "session" then
                return ce:GetSessionCombatCI("dps", ciLevel)
            elseif tf == "alltime" or tf == "account" then
                return nil
            end
            return ce.dpsWin:GetHACRateCI(1, ciLevel, true)
        end,
        getInputs = function(tf, b)
            local ce = ESFN.CombatEngine
            local fN = ce.sessionFightRenewal and ce.sessionFightRenewal.dps and ce.sessionFightRenewal.dps.n or 0
            return {
                { label = "Total Damage (" .. tf .. ")", value = F.ShortNumber(b.damageDealt or 0, 1) },
                { label = "Combat Time (" .. tf .. ")", value = F.Duration(b.combatTime or 0) },
                { label = "Last Fight DPS / Session Fights", value = string.format("%s (%d fights)", F.ShortNumber(ce.lastFightDPS or 0, 1), fN) },
            }
        end,
    }),
})

M:Register({
    id = "combat.hps", name = "Effective HPS", shortLabel = "HPS", category = CAT, defaultTimeframe = "live", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local rate, ci
        if tf == "live" then
            rate = ce.hpsWin:GetExponentialRate(1, ce.LIVE_HALF_LIFE or 6)
            ci = ce.hpsWin:GetHACRateCI(1, ciLevel, true)
        elseif tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            rate = ce.hpsWin:GetRate(1)
            ci = ce.hpsWin:GetHACRateCI(1, ciLevel, true)
        elseif tf == "session" then
            rate = (b.combatTime > 0) and (b.healingDone / b.combatTime) or 0
            ci = ce:GetSessionCombatCI("hps", ciLevel)
        else
            rate = (b.combatTime > 0) and (b.healingDone / b.combatTime) or 0
            ci = nil
        end
        return F.WithRateCI(rate, ci, showCI, "", 1), 0.3, 1.0, 0.45
    end,
    tooltip = function(tf, _, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local ci = (tf == "session") and ce:GetSessionCombatCI("hps", ciLevel) or ce.hpsWin:GetHACRateCI(1, ciLevel, true)
        local prefix = (tf == "session") and "Per-Fight" or ((tf == "alltime" or tf == "account") and "30s Live" or nil)
        local lines = {
            { "Live HPS (EWMA t½=6s)", F.ShortNumber(ce.hpsWin:GetExponentialRate(1, ce.LIVE_HALF_LIFE or 6), 1) },
            { "Live 30s HPS", F.ShortNumber(ce.hpsWin:GetRate(1), 1) },
            { "Total Healing (" .. tf .. ")", F.ShortNumber(b.healingDone or 0, 1) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]", F.ShortNumber(ci.low, 1), F.ShortNumber(ci.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeRollingInspect({
        unitSeconds = 1,
        unitLabel = "/s",
        formula = "HPS = Effective Healing / Combat Time  (Live: 1s HAC / Block BCa; Session: Per-Fight Renewal)",
        getWindow = function() return ESFN.CombatEngine.hpsWin end,
        getCI = function(tf, ciLevel)
            local ce = ESFN.CombatEngine
            if tf == "session" then return ce:GetSessionCombatCI("hps", ciLevel) end
            if tf == "alltime" or tf == "account" then return nil end
            return ce.hpsWin:GetHACRateCI(1, ciLevel, true)
        end,
        getInputs = function(tf, b)
            return {
                { label = "Total Healing (" .. tf .. ")", value = F.ShortNumber(b.healingDone or 0, 1) },
                { label = "Combat Time (" .. tf .. ")", value = F.Duration(b.combatTime or 0) },
            }
        end,
    }),
})

M:Register({
    id = "combat.dtps", name = "Damage Taken / Sec (DTPS)", shortLabel = "DTPS", category = CAT, defaultTimeframe = "live", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local rate, ci
        if tf == "live" then
            rate = ce.dtpsWin:GetExponentialRate(1, ce.LIVE_HALF_LIFE or 6)
            ci = ce.dtpsWin:GetHACRateCI(1, ciLevel, true)
        elseif tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            rate = ce.dtpsWin:GetRate(1)
            ci = ce.dtpsWin:GetHACRateCI(1, ciLevel, true)
        elseif tf == "session" then
            rate = (b.combatTime > 0) and (b.damageTaken / b.combatTime) or 0
            ci = ce:GetSessionCombatCI("dtps", ciLevel)
        else
            rate = (b.combatTime > 0) and (b.damageTaken / b.combatTime) or 0
            ci = nil
        end
        return F.WithRateCI(rate, ci, showCI, "", 1), 1.0, 0.55, 0.25
    end,
    tooltip = function(tf, _, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local ci = (tf == "session") and ce:GetSessionCombatCI("dtps", ciLevel) or ce.dtpsWin:GetHACRateCI(1, ciLevel, true)
        local prefix = (tf == "session") and "Per-Fight" or ((tf == "alltime" or tf == "account") and "30s Live" or nil)
        local lines = {
            { "Live 30s DTPS", F.ShortNumber(ce.dtpsWin:GetRate(1), 1) },
            { "Total Damage Taken (" .. tf .. ")", F.ShortNumber(b.damageTaken or 0, 1) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]", F.ShortNumber(ci.low, 1), F.ShortNumber(ci.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeRollingInspect({
        unitSeconds = 1,
        unitLabel = "/s",
        formula = "DTPS = Damage Taken / Combat Time  (Live: 1s HAC / Block BCa; Session: Per-Fight Renewal)",
        getWindow = function() return ESFN.CombatEngine.dtpsWin end,
        getCI = function(tf, ciLevel)
            local ce = ESFN.CombatEngine
            if tf == "session" then return ce:GetSessionCombatCI("dtps", ciLevel) end
            if tf == "alltime" or tf == "account" then return nil end
            return ce.dtpsWin:GetHACRateCI(1, ciLevel, true)
        end,
        getInputs = function(tf, b)
            return {
                { label = "Damage Taken (" .. tf .. ")", value = F.ShortNumber(b.damageTaken or 0, 1) },
                { label = "Combat Time (" .. tf .. ")", value = F.Duration(b.combatTime or 0) },
            }
        end,
    }),
})

M:Register({
    id = "combat.overkill", name = "Overkill %", shortLabel = "OK%", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = (b.damageDealt > 0) and ((b.overkill / b.damageDealt) * 100) or 0
        return F.Percent(pct, 1), 1.0, 0.65, 0.45
    end,
})

M:Register({
    id = "combat.overheal", name = "Overheal %", shortLabel = "OH%", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local raw = (b.healingDone or 0) + (b.overhealing or 0)
        local pct = (raw > 0) and ((b.overhealing / raw) * 100) or 0
        return F.Percent(pct, 1), 0.55, 1.0, 0.65
    end,
})

M:Register({
    id = "combat.uptime", name = "Combat Uptime %", shortLabel = "Cbt%", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = (b.elapsed > 0) and ((b.combatTime / b.elapsed) * 100) or 0
        return F.Percent(pct, 1), 1.0, 0.75, 0.35
    end,
})

M:Register({
    id = "combat.apm", name = "Actions Per Minute (APM)", shortLabel = "APM", category = CAT, defaultTimeframe = "live", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local rate, ci
        if tf == "live" or tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            rate = ce.apmStream:GetRate(60)
            ci = ce.apmStream:GetRateCI(60, ciLevel, true)
        elseif tf == "session" then
            rate = (b.elapsed > 0) and (b.actionsCount / b.elapsed * 60) or 0
            ci = ce.apmStream:GetSessionRateCI(60, ciLevel, true)
        else
            rate = (b.elapsed > 0) and (b.actionsCount / b.elapsed * 60) or 0
            ci = nil
        end
        return F.WithRateCI(rate, ci, showCI, "", 1), 0.35, 0.9, 1.0, rate
    end,
    tooltip = function(tf, _, ciLevel)
        local ce = ESFN.CombatEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local ci = (tf == "session") and ce.apmStream:GetSessionRateCI(60, ciLevel, true) or ce.apmStream:GetRateCI(60, ciLevel, true)
        local prefix = (tf == "alltime" or tf == "account") and "2m Live" or nil
        local lines = {
            { "Live 2m APM", F.ShortNumber(ce.apmStream:GetRate(60), 1) },
            { "Total Actions (" .. tf .. ")", tostring(b.actionsCount or 0) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]", F.ShortNumber(ci.low, 1), F.ShortNumber(ci.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 60,
        unitLabel = "/m",
        formula = "APM = Actions Count / Elapsed Time × 60s  (Uncoalesced EventStream Renewal)",
        getStream = function() return ESFN.CombatEngine.apmStream end,
        getInputs = function(tf, b)
            return {
                { label = "Total Actions (" .. tf .. ")", value = tostring(b.actionsCount or 0) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "combat.gcd_uptime", name = "GCD Uptime % (ABC)", shortLabel = "GCD%", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = (b.combatTime > 0) and math.min(100, (b.gcdActiveTime / b.combatTime) * 100) or 0
        return F.Percent(pct, 1), pct >= 75 and 0.3 or 1.0, pct >= 75 and 1.0 or 0.75, 0.35
    end,
})

M:Register({
    id = "combat.top_spell", name = "Most Used Spell (All Spell Counts)", shortLabel = "Top Spell", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.spellsUsed, 1)
        if not top[1] then return "None", 0.65, 0.65, 0.65 end
        return string.format("%s (%d)", top[1].key, top[1].value), 0.55, 0.85, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.spellsUsed, 10)
        local lines = { { "--- Top 10 Spells Used (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            local pct = total > 0 and (top[i].value / total * 100) or 0
            lines[#lines + 1] = { string.format("%d. %s", i, top[i].key), string.format("%d (%.1f%%)", top[i].value, pct) }
        end
        return lines
    end,
})

M:Register({
    id = "combat.mana_eff", name = "Mana Efficiency & 5SR", shortLabel = "Mana", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        if (b.manaSpent or 0) == 0 then return "N/A", 0.65, 0.65, 0.65 end
        local dpm = ((b.damageDealt or 0) + (b.healingDone or 0)) / b.manaSpent
        return string.format("%.2f/mana", dpm), 0.35, 0.65, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local tot5 = math.max(1, (b.timeIn5SR or 0) + (b.timeOut5SR or 0))
        local mp5 = (b.elapsed > 0) and ((b.manaRegenObserved or 0) / b.elapsed * 5) or 0
        return {
            { "Total Mana Spent", F.ShortNumber(b.manaSpent or 0, 1) },
            { "Observed MP5", string.format("%.1f", mp5) },
            { "Time in 5-Second Rule", F.Percent((b.timeIn5SR or 0) / tot5 * 100, 1) },
            { "Time Out of 5SR (Regen)", F.Percent((b.timeOut5SR or 0) / tot5 * 100, 1) },
        }
    end,
})

M:Register({
    id = "combat.survival", name = "Survival Streak", shortLabel = "Alive", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return string.format("%s (%d kills)", F.Duration(b.timeSinceDeath or 0), b.killsSinceDeath or 0), 0.35, 1.0, 0.55
    end,
})

M:Register({
    id = "combat.nemesis", name = "Nemesis Mob", shortLabel = "Nemesis", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.killedBy, 1)
        if not top[1] then return "None (0 deaths)", 0.4, 1.0, 0.5 end
        return string.format("%s (%d)", top[1].key, top[1].value), 1.0, 0.3, 0.3
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.killedBy, 10)
        local lines = { { "--- Killed Most By (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            lines[#lines + 1] = { string.format("%d. %s", i, top[i].key), tostring(top[i].value) .. " deaths" }
        end
        return lines
    end,
})

M:Register({
    id = "combat.kd_ratio", name = "K/D Ratio (PvE & PvP)", shortLabel = "K/D", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local deaths = math.max(1, b.deaths or 0)
        local kd = (b.kills or 0) / deaths
        return string.format("%.1f (%d/%d)", kd, b.kills or 0, b.deaths or 0), 1.0, 0.85, 0.4
    end,
})

M:Register({
    id = "combat.rogues_killed", name = "Rogues Killed", shortLabel = "Rogues", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return tostring(b.roguesKilled or 0), 1.0, 0.96, 0.41 -- Classic Rogue yellow
    end,
    tooltip = function(tf)
        local ds = ESFN.DataStore
        ds:EnsureToday(ds.lifetime)
        ds:EnsureToday(ds.account)
        local b = ds:GetBucket(tf)
        local lines = {
            { "Rogues Killed (Session)", tostring(ds.session.roguesKilled or 0) },
            { "Rogues Killed Today (Char)", tostring(ds.lifetime.roguesKilledToday or 0) },
            { "Rogues Killed (All-Time Char)", tostring(ds.lifetime.roguesKilled or 0) },
            { "Rogues Killed (Account-Wide)", tostring(ds.account.roguesKilled or 0) },
        }
        local top = ds.GetTopN(b.pvpKillsByClass, 10)
        if #top > 0 then
            lines[#lines + 1] = { "--- PvP Kills by Class (" .. tf .. ") ---", "" }
            for i = 1, #top do
                lines[#lines + 1] = { top[i].key, tostring(top[i].value) }
            end
        end
        return lines
    end,
})

M:Register({
    id = "combat.rogues_killed_today", name = "Rogues Killed Today", shortLabel = "Rogues Today", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local ds = ESFN.DataStore
        local b = (tf == "account") and ds.account or ds.lifetime
        ds:EnsureToday(b)
        return tostring(b.roguesKilledToday or 0), 1.0, 0.96, 0.41
    end,
    tooltip = function()
        local ds = ESFN.DataStore
        ds:EnsureToday(ds.lifetime)
        ds:EnsureToday(ds.account)
        return {
            { "Date", ds.lifetime.roguesDayKey or "Today" },
            { "Rogues Killed Today (Char)", tostring(ds.lifetime.roguesKilledToday or 0) },
            { "Rogues Killed Today (Account)", tostring(ds.account.roguesKilledToday or 0) },
            { "Rogues Killed (All-Time Char)", tostring(ds.lifetime.roguesKilled or 0) },
        }
    end,
})

M:Register({
    id = "combat.records", name = "Personal Records (Biggest Hit/Crit)", shortLabel = "MaxCrit", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local rec = b.records and b.records.biggestCrit
        if not rec or (rec.amount or 0) == 0 then return "—", 0.65, 0.65, 0.65 end
        return F.ShortNumber(rec.amount, 1) .. " (" .. (rec.spell or "?") .. ")", 1.0, 0.82, 0.1
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local r = b.records or {}
        local function fmtRec(rec)
            if not rec or (rec.amount or 0) == 0 then return "—" end
            return string.format("%s (%s on %s)", F.ShortNumber(rec.amount, 1), rec.spell or "?", rec.target or rec.source or "?")
        end
        return {
            { "Biggest Hit", fmtRec(r.biggestHit) },
            { "Biggest Crit", fmtRec(r.biggestCrit) },
            { "Biggest Heal", fmtRec(r.biggestHeal) },
            { "Biggest Hit Taken", fmtRec(r.biggestTaken) },
        }
    end,
})
