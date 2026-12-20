local _, ESFN = ...
local M = ESFN.Metrics
local F = ESFN.Formatter
local CAT_COMBAT = ESFN.L["CAT_COMBAT"]
local CAT_LEVEL = ESFN.L["CAT_LEVELING"]

-- === PvP & World-PvP Telemetry ===

M:Register({
    id = "pvp.honor_hr", name = "Honor / Hour", shortLabel = "Honor/h", category = CAT_COMBAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local pe = ESFN.PvPEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local rate, ci
        if tf == "live" then
            rate = pe.honorStream:GetExponentialRate(3600, ESFN.LevelingEconomyEngine.LIVE_HALF_LIFE)
            ci = pe.honorStream:GetRateCI(3600, ciLevel, true, 120)
        elseif tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            local subWin = ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf)
            rate = pe.honorStream:GetRate(3600, nil, subWin)
            ci = pe.honorStream:GetRateCI(3600, ciLevel, true, subWin)
        elseif tf == "session" then
            rate = (b.elapsed > 0) and ((b.honorGained or 0) / b.elapsed * 3600) or 0
            ci = pe.honorStream:GetSessionRateCI(3600, ciLevel, true)
        else
            rate = (b.elapsed > 0) and ((b.honorGained or 0) / b.elapsed * 3600) or 0
            ci = nil
        end
        return F.WithRateCI(rate, ci, showCI, "", 0), 1.0, 0.78, 0.25, rate
    end,
    sparkline = function(tf)
        local subWin = ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf)
        return ESFN.PvPEngine.honorStream:GetSparklineBins(3600, 12, subWin)
    end,
    tooltip = function(tf, _, ciLevel)
        local pe = ESFN.PvPEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local subWin = ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf)
        local ci = (tf == "session") and pe.honorStream:GetSessionRateCI(3600, ciLevel, true) or pe.honorStream:GetRateCI(3600, ciLevel, true, (tf == "alltime" or tf == "account") and 900 or subWin)
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        local lines = {
            { "Total Honor (" .. tf .. ")", F.ShortNumber(b.honorGained or 0, 0) },
            { "5m Rolling Honor/hr", F.ShortNumber(pe.honorStream:GetRate(3600, nil, 300), 0) },
            { "15m Rolling Honor/hr", F.ShortNumber(pe.honorStream:GetRate(3600, nil, 900), 0) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]", F.ShortNumber(ci.low, 0), F.ShortNumber(ci.high, 0)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Honor/hr = Honor Gained / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.PvPEngine.honorStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Honor (" .. tf .. ")", value = F.ShortNumber(b.honorGained or 0, 0) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "pvp.streak", name = "PvP Kill Streak", shortLabel = "PvP Streak", category = CAT_COMBAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return string.format("%d (best %d)", b.pvpCurrentStreak or 0, b.pvpBestStreak or 0), 1.0, 0.35, 0.35, b.pvpCurrentStreak or 0
    end,
})

M:Register({
    id = "pvp.nemesis", name = "Player Nemesis", shortLabel = "PvP Nem", category = CAT_COMBAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.pvpKilledBy, 1)
        if not top[1] then return "None", 0.5, 0.9, 0.5 end
        return string.format("%s (%d)", top[1].key, top[1].value), 1.0, 0.25, 0.25
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.pvpKilledBy, 10)
        local lines = { { "--- Top Player Nemeses (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            lines[#lines + 1] = { string.format("%d. %s", i, top[i].key), tostring(top[i].value) .. " deaths" }
        end
        return lines
    end,
})

M:Register({
    id = "pvp.class_breakdown", name = "PvP Kills by Class (Top)", shortLabel = "Top Class", category = CAT_COMBAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top = ESFN.DataStore.GetTopN(b.pvpKillsByClass, 1)
        if not top[1] then return "None", 0.65, 0.65, 0.65 end
        return string.format("%s (%d)", top[1].key, top[1].value), 1.0, 0.82, 0.35
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.pvpKillsByClass, 12)
        local lines = { { "--- PvP Kills by Class (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            local pct = total > 0 and (top[i].value / total * 100) or 0
            lines[#lines + 1] = { top[i].key, string.format("%d (%.1f%%)", top[i].value, pct) }
        end
        return lines
    end,
})

-- === Professions, Gathering & Bag Economy ===

M:Register({
    id = "prof.nodes_hr", name = "Nodes Gathered / Hour", shortLabel = "Nodes/h", category = CAT_LEVEL, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local pe = ESFN.ProfessionsEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local rate, ci
        if tf == "live" then
            rate = pe.nodesStream:GetExponentialRate(3600, ESFN.LevelingEconomyEngine.LIVE_HALF_LIFE)
            ci = pe.nodesStream:GetRateCI(3600, ciLevel, true, 120)
        elseif tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            local subWin = ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf)
            rate = pe.nodesStream:GetRate(3600, nil, subWin)
            ci = pe.nodesStream:GetRateCI(3600, ciLevel, true, subWin)
        elseif tf == "session" then
            rate = (b.elapsed > 0) and ((b.nodesGatheredTotal or 0) / b.elapsed * 3600) or 0
            ci = pe.nodesStream:GetSessionRateCI(3600, ciLevel, true)
        else
            rate = (b.elapsed > 0) and ((b.nodesGatheredTotal or 0) / b.elapsed * 3600) or 0
            ci = nil
        end
        return F.WithRateCI(rate, ci, showCI, "", 1), 0.35, 1.0, 0.55, rate
    end,
    sparkline = function(tf)
        local subWin = ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf)
        return ESFN.ProfessionsEngine.nodesStream:GetSparklineBins(3600, 12, subWin)
    end,
    tooltip = function(tf, _, ciLevel)
        local pe = ESFN.ProfessionsEngine
        local b = ESFN.DataStore:GetBucket(tf)
        local subWin = ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf)
        local ci = (tf == "session") and pe.nodesStream:GetSessionRateCI(3600, ciLevel, true) or pe.nodesStream:GetRateCI(3600, ciLevel, true, (tf == "alltime" or tf == "account") and 900 or subWin)
        local prefix = (tf == "alltime" or tf == "account") and "15m Rolling" or nil
        local top = ESFN.DataStore.GetTopN(b.nodesGathered, 10)
        local lines = { { "Total Nodes (" .. tf .. ")", tostring(b.nodesGatheredTotal or 0) } }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]", F.ShortNumber(ci.low, 1), F.ShortNumber(ci.high, 1)) }
        end
        for i = 1, #top do
            lines[#lines + 1] = { top[i].key, tostring(top[i].value) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 3600,
        unitLabel = "/hr",
        formula = "Nodes/hr = Nodes Gathered / Elapsed Time × 3600s  (Renewal Delta-Method / Pairs BCa)",
        getStream = function() return ESFN.ProfessionsEngine.nodesStream end,
        getSubWindow = function(tf) return ESFN.LevelingEconomyEngine.TimeframeToSeconds(tf) end,
        getInputs = function(tf, b)
            return {
                { label = "Total Nodes (" .. tf .. ")", value = tostring(b.nodesGatheredTotal or 0) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "prof.skill_luck", name = "Profession Skill-Up Rate", shortLabel = "SkillUp", category = CAT_LEVEL, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local att = math.max(1, b.skillAttempts or 0)
        if (b.skillAttempts or 0) == 0 then return "—", 0.65, 0.65, 0.65 end
        local pct = ((b.skillUps or 0) / att) * 100
        local ci = ESFN.StatsMath.WilsonCI(b.skillUps or 0, att, ciLevel)
        return F.WithPercentCI(pct, ci, showCI, 1), 0.45, 0.9, 1.0, pct
    end,
    tooltip = function(tf, _, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local att = b.skillAttempts or 0
        local ups = b.skillUps or 0
        local ci = ESFN.StatsMath.WilsonCI(ups, att, ciLevel)
        local lines = {
            { "Skill-Ups / Attempts", string.format("%d / %d", ups, att) },
        }
        if ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci), string.format("[%.1f%% – %.1f%%]", ci.low * 100, ci.high * 100) }
        end
        return lines
    end,
    inspect = M.MakeWilsonInspect({
        kLabel = "Skill-Ups (k)",
        nLabel = "Attempts (n)",
        formula = "Skill-Up% = Skill-Ups / Craft Attempts  (Wilson Score CI)",
        getCounts = function(_, b)
            return b.skillUps or 0, b.skillAttempts or 0
        end,
    }),
})

M:Register({
    id = "econ.bag_space", name = "Bag Space (Free / Total)", shortLabel = "Bags", category = CAT_LEVEL, defaultTimeframe = "live",
    format = function()
        local s = ESFN.DataStore.session
        local free = s.bagFreeSlots or 0
        local tot = s.bagTotalSlots or 0
        local used = math.max(0, tot - free)
        local pctUsed = tot > 0 and (used / tot * 100) or 0
        return string.format("%d/%d free", free, tot), pctUsed >= 90 and 1.0 or 0.45, pctUsed >= 90 and 0.35 or 1.0, 0.45, free
    end,
    progress = function()
        local s = ESFN.DataStore.session
        local tot = s.bagTotalSlots or 0
        if tot <= 0 then return 0 end
        return math.max(0, math.min(1, (tot - (s.bagFreeSlots or 0)) / tot))
    end,
})

M:Register({
    id = "econ.grey_value", name = "Grey Trash Vendor Value", shortLabel = "Trash", category = CAT_LEVEL, defaultTimeframe = "live",
    format = function()
        local s = ESFN.DataStore.session
        return F.Gold(s.greyTrashValue or 0, true), 0.72, 0.72, 0.72, (s.greyTrashValue or 0) / 10000
    end,
})

M:Register({
    id = "econ.trade_mail_flow", name = "Trade & Mail Gold Flow", shortLabel = "Trade/Mail", category = CAT_LEVEL, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local net = (b.tradeGoldNet or 0) + (b.mailGoldNet or 0)
        return F.Gold(net, true), net >= 0 and 0.4 or 1.0, net >= 0 and 1.0 or 0.4, 0.4
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return {
            { "Trade Net Gold", F.Gold(b.tradeGoldNet or 0, false) },
            { "Mail Net Gold", F.Gold(b.mailGoldNet or 0, false) },
        }
    end,
})

-- === Social, Group & Quirky Nerd Stats ===

M:Register({
    id = "social.group_split", name = "Solo vs Party vs Raid Time", shortLabel = "Group%", category = CAT_COMBAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local tot = math.max(1, (b.timeSolo or 0) + (b.timeParty or 0) + (b.timeRaid or 0))
        return string.format("Solo %.0f%% | Grp %.0f%%", (b.timeSolo or 0) / tot * 100, ((b.timeParty or 0) + (b.timeRaid or 0)) / tot * 100), 0.65, 0.85, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return {
            { "Solo Time", F.Duration(b.timeSolo or 0) },
            { "Party Time", F.Duration(b.timeParty or 0) },
            { "Raid Time", F.Duration(b.timeRaid or 0) },
        }
    end,
})

M:Register({
    id = "social.chat_apm", name = "Chat & Whisper APM", shortLabel = "Chat/m", category = CAT_COMBAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local rate
        if tf == "live" then
            rate = ESFN.SocialQuirkyEngine.chatStream:GetExponentialRate(60, ESFN.LevelingEconomyEngine.LIVE_HALF_LIFE)
        elseif tf == "rolling5m" or tf == "rolling15m" then
            local subWin = (tf == "rolling15m") and 900 or 300
            rate = ESFN.SocialQuirkyEngine.chatStream:GetRate(60, nil, subWin)
        else
            local elapsedMin = (b.elapsed or 0) / 60
            rate = (elapsedMin > 0) and ((b.chatMessagesSent or 0) / elapsedMin) or 0
        end
        return string.format("%.1f/m (%d)", rate, b.chatMessagesSent or 0), 0.9, 0.75, 1.0, rate
    end,
})

M:Register({
    id = "social.emotes", name = "Emotes Used", shortLabel = "Emotes", category = CAT_COMBAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return tostring(b.emotesUsed or 0), 1.0, 0.8, 0.9, b.emotesUsed or 0
    end,
})

M:Register({
    id = "quirky.near_death", name = "Near-Death (<5% HP) Escapes", shortLabel = "Escapes", category = CAT_COMBAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return tostring(b.nearDeathEscapes or 0), 1.0, 0.4, 0.7, b.nearDeathEscapes or 0
    end,
})

M:Register({
    id = "quirky.fall_survives", name = "Fall Damage Survived", shortLabel = "Falls", category = CAT_COMBAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return tostring(b.fallSurvives or 0), 0.8, 0.9, 0.6, b.fallSurvives or 0
    end,
})
