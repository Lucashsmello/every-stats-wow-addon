local _, ESFN = ...
local M = ESFN.Metrics
local F = ESFN.Formatter
local CAT = ESFN.L["CAT_MOVEMENT"]

local function speedColor(pct)
    if pct <= 1 then return 0.65, 0.65, 0.65 end
    if pct >= 195 then return 0.0, 0.90, 1.0 end
    if pct >= 150 then return 0.25, 1.0, 0.45 end
    if pct >= 105 then return 0.85, 1.0, 0.35 end
    if pct < 95 then return 1.0, 0.45, 0.25 end
    return 1, 1, 1
end

M:Register({
    id = "move.speed_pct", name = "Movement Speed (%)", shortLabel = "SPD", category = CAT, defaultTimeframe = "live",
    format = function()
        local pct = ESFN.MovementEngine.currentSpeedPct or 0
        local r, g, b = speedColor(pct)
        return string.format("%.0f%%", pct), r, g, b
    end,
    tooltip = function(tf)
        local me = ESFN.MovementEngine
        local b = ESFN.DataStore:GetBucket(tf)
        return {
            { "Current Speed", string.format("%.1f%% (%.2f yds/s)", me.currentSpeedPct or 0, me.currentSpeed or 0) },
            { "Peak Speed (" .. tf .. ")", string.format("%.1f%% (%.2f yds/s)", (b.peakSpeed or 0) / 7 * 100, b.peakSpeed or 0) },
            { "Total Distance", F.Distance(b.distanceYards) },
        }
    end,
})

M:Register({
    id = "move.speed_yps", name = "Movement Speed (yds/s)", shortLabel = "Yds/s", category = CAT, defaultTimeframe = "live",
    format = function()
        local spd = ESFN.MovementEngine.currentSpeed or 0
        local r, g, b = speedColor(ESFN.MovementEngine.currentSpeedPct or 0)
        return string.format("%.2f yds/s", spd), r, g, b
    end,
})

M:Register({
    id = "move.speed_avg", name = "Average Moving Speed", shortLabel = "Avg SPD", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local avgYps = (b.timeMoving > 0) and (b.distanceYards / b.timeMoving) or 0
        local avgPct = (avgYps / 7.0) * 100
        local ci = ESFN.MovementEngine:GetAvgMovingSpeedCI(tf, ciLevel)
        if showCI and ci and ci.ready then
            local lowPct = (ci.low / 7.0) * 100
            local highPct = (ci.high / 7.0) * 100
            if F.IsAsymmetricCI(avgPct, lowPct, highPct, ci.clamped) then
                return string.format("%.0f%% [%.0f%%–%.0f%%]", avgPct, lowPct, highPct), 0.7, 0.95, 1
            end
            return string.format("%.0f%% ± %.0f%%", avgPct, (ci.margin / 7.0) * 100), 0.7, 0.95, 1
        end
        return string.format("%.0f%%", avgPct), 0.7, 0.95, 1
    end,
    tooltip = function(tf, _, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local avgYps = (b.timeMoving > 0) and (b.distanceYards / b.timeMoving) or 0
        local avgPct = (avgYps / 7.0) * 100
        local ci = ESFN.MovementEngine:GetAvgMovingSpeedCI(tf, ciLevel)
        local prefix = nil
        if tf == "alltime" or tf == "account" then
            ci = ESFN.MovementEngine:GetAvgMovingSpeedCI("rolling5m", ciLevel)
            prefix = "5m Rolling"
        end
        local lines = {
            { "Avg Moving Speed (" .. tf .. ")", string.format("%.1f%% (%.2f yds/s)", avgPct, avgYps) },
            { "Time Moving", F.Duration(b.timeMoving or 0) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%.0f%% – %.0f%%]", (ci.low / 7.0) * 100, (ci.high / 7.0) * 100) }
        end
        return lines
    end,
    inspect = function(tf, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local me = ESFN.MovementEngine
        local avgYps = (b.timeMoving and b.timeMoving > 0) and (b.distanceYards / b.timeMoving) or 0
        local avgPct = (avgYps / 7.0) * 100
        local ci = me:GetAvgMovingSpeedCI(tf, ciLevel)
        local speedSamples = me:GetMovingSpeedInspectSamples()
        if tf == "alltime" or tf == "account" then
            ci = me:GetAvgMovingSpeedCI("rolling5m", ciLevel)
        end
        return {
            formula = "Avg Speed = (Distance Yards / Time Moving) / 7.0 yds/s × 100%  (5s Fine-Tick HAC / Block BCa)",
            inputs = {
                { label = "Distance (" .. tf .. ")", value = F.ShortNumber(b.distanceYards or 0, 1) .. " yds" },
                { label = "Time Moving (" .. tf .. ")", value = F.Duration(b.timeMoving or 0) },
                { label = "Avg Speed", value = string.format("%.1f%% (%.2f yds/s)", avgPct, avgYps) },
            },
            samples = speedSamples and #speedSamples > 0 and {
                label = "5m Rolling 5s Active Speed Samples",
                values = speedSamples,
                fmtVal = function(v) return string.format("%.0f%%", ((v or 0) / 7.0) * 100) end,
            } or nil,
            ci = ci,
            fmtVal = function(v) return string.format("%.0f%%", ((v or 0) / 7.0) * 100) end,
        }
    end,
})

M:Register({
    id = "move.speed_peak", name = "Peak Movement Speed", shortLabel = "Peak SPD", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = ((b.peakSpeed or 0) / 7.0) * 100
        return string.format("%.0f%%", pct), 0.0, 0.9, 1.0
    end,
})

M:Register({
    id = "move.distance", name = "Distance Traveled", shortLabel = "Dist", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return F.Distance(b.distanceYards), 0.85, 0.95, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local miles = (b.distanceYards or 0) / 1760
        return {
            { "Yards", F.ShortNumber(b.distanceYards or 0, 1) .. " yds" },
            { "Kilometers", string.format("%.3f km", (b.distanceYards or 0) * 0.0009144) },
            { "Miles", string.format("%.3f mi", miles) },
            { "This Level", F.Distance(b.distanceCurrentLevel or 0) },
        }
    end,
})

M:Register({
    id = "move.distance_per_level", name = "Distance per Level", shortLabel = "Dist/Lvl", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local lvls = math.max(1, b.levelsGained or 0)
        local perLvl = (b.levelsGained and b.levelsGained > 0) and (b.distanceYards / lvls) or (b.distanceCurrentLevel or 0)
        return F.Distance(perLvl) .. "/lvl", 0.7, 0.9, 1.0
    end,
})

M:Register({
    id = "move.jumps", name = "Jumps & Jumps/Min", shortLabel = "Jumps", category = CAT, defaultTimeframe = "session", supportsCI = true,
    format = function(tf, showCI, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local me = ESFN.MovementEngine
        local jpm
        if tf == "live" then
            jpm = me.jumpStream:GetExponentialRate(60, 30)
            local ci = me.jumpStream:GetRateCI(60, ciLevel, true, 60)
            return F.WithRateCI(jpm, ci, showCI, "/m", 1), 1.0, 0.9, 0.4, jpm
        elseif tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
            jpm = me.jumpStream:GetRate(60)
            local ci = me.jumpStream:GetRateCI(60, ciLevel, true)
            return F.WithRateCI(jpm, ci, showCI, "/m", 1), 1.0, 0.9, 0.4, jpm
        elseif tf == "session" then
            local elapsedMin = (b.elapsed or 0) / 60
            jpm = (elapsedMin > 0) and ((b.jumps or 0) / elapsedMin) or 0
            local ci = me.jumpStream:GetSessionRateCI(60, ciLevel, true)
            return string.format("%s (%s)", F.ShortNumber(b.jumps or 0, 0), F.WithRateCI(jpm, ci, showCI, "/m", 1)), 1.0, 0.9, 0.4, jpm
        end
        local elapsedMin = (b.elapsed or 0) / 60
        jpm = (elapsedMin > 0) and ((b.jumps or 0) / elapsedMin) or 0
        return string.format("%s (%.1f/m)", F.ShortNumber(b.jumps or 0, 0), jpm), 1.0, 0.9, 0.4, jpm
    end,
    tooltip = function(tf, _, ciLevel)
        local b = ESFN.DataStore:GetBucket(tf)
        local me = ESFN.MovementEngine
        local ci = (tf == "session") and me.jumpStream:GetSessionRateCI(60, ciLevel, true) or me.jumpStream:GetRateCI(60, ciLevel, true)
        local prefix = (tf == "alltime" or tf == "account") and "5m Rolling" or nil
        local lines = {
            { "Total Jumps (" .. tf .. ")", tostring(b.jumps or 0) },
            { "5m Rolling Jumps/min", string.format("%.1f/m", me.jumpStream:GetRate(60)) },
        }
        if ci and ci.ready then
            lines[#lines + 1] = { F.CIMethodLabel(ci, prefix), string.format("[%s – %s]/m", F.ShortNumber(ci.low, 1), F.ShortNumber(ci.high, 1)) }
        end
        return lines
    end,
    inspect = M.MakeEventInspect({
        unitSeconds = 60,
        unitLabel = "/m",
        formula = "Jumps/min = Total Jumps / Elapsed Minutes  (Uncoalesced EventStream Renewal)",
        getStream = function() return ESFN.MovementEngine.jumpStream end,
        getInputs = function(tf, b)
            return {
                { label = "Total Jumps (" .. tf .. ")", value = tostring(b.jumps or 0) },
                { label = "Elapsed Time (" .. tf .. ")", value = F.Duration(b.elapsed or 0) },
            }
        end,
    }),
})

M:Register({
    id = "move.time_flying", name = "Time Flying (Taxi)", shortLabel = "Flying", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local t = b.timeFlying or 0
        local el = b.elapsed or 0
        local pct = (el > 0) and ((t / el) * 100) or 0
        return string.format("%s (%.0f%%)", F.Duration(t), pct), 0.45, 0.85, 1.0
    end,
})

M:Register({
    id = "move.time_walking", name = "Time Walking / On Foot", shortLabel = "On Foot", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local t = b.timeOnFoot or 0
        local el = b.elapsed or 0
        local pct = (el > 0) and ((t / el) * 100) or 0
        return string.format("%s (%.0f%%)", F.Duration(t), pct), 0.65, 1.0, 0.65
    end,
})

M:Register({
    id = "move.time_mounted", name = "Time Mounted (Ground)", shortLabel = "Mounted", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local t = b.timeMounted or 0
        local el = b.elapsed or 0
        local pct = (el > 0) and ((t / el) * 100) or 0
        return string.format("%s (%.0f%%)", F.Duration(t), pct), 1.0, 0.82, 0.35
    end,
})

M:Register({
    id = "move.state_split", name = "Travel State Breakdown", shortLabel = "Travel", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local tot = math.max(1, b.elapsed or 1)
        return string.format("F:%.0f%% M:%.0f%% Fly:%.0f%%", ((b.timeOnFoot or 0) / tot) * 100, ((b.timeMounted or 0) / tot) * 100, ((b.timeFlying or 0) / tot) * 100), 0.9, 0.9, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local tot = math.max(1, b.elapsed or 1)
        local tFoot, tMount, tFly = b.timeOnFoot or 0, b.timeMounted or 0, b.timeFlying or 0
        local tSwim, tIdle, tDead = b.timeSwimming or 0, b.timeIdle or 0, b.timeDead or 0
        return {
            { "Walking / Running (On Foot)", string.format("%s (%.1f%%)", F.Duration(tFoot), (tFoot / tot) * 100) },
            { "Mounted (Ground)", string.format("%s (%.1f%%)", F.Duration(tMount), (tMount / tot) * 100) },
            { "Flying (Flight Path / Taxi)", string.format("%s (%.1f%%)", F.Duration(tFly), (tFly / tot) * 100) },
            { "Swimming", string.format("%s (%.1f%%)", F.Duration(tSwim), (tSwim / tot) * 100) },
            { "Idle / AFK", string.format("%s (%.1f%%)", F.Duration(tIdle), (tIdle / tot) * 100) },
            { "Dead / Ghost", string.format("%s (%.1f%%)", F.Duration(tDead), (tDead / tot) * 100) },
        }
    end,
})

M:Register({
    id = "move.top_zone", name = "Most Played Map / Zone", shortLabel = "Top Zone", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.zones, 1)
        if not top[1] then return "None", 0.7, 0.7, 0.7 end
        local pct = total > 0 and (top[1].value / total * 100) or 0
        return string.format("%s (%.0f%%)", top[1].key, pct), 0.55, 0.9, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local top, total = ESFN.DataStore.GetTopN(b.zones, 10)
        local lines = { { "--- Top 10 Zones (" .. tf .. ") ---", "" } }
        for i = 1, #top do
            local pct = total > 0 and (top[i].value / total * 100) or 0
            lines[#lines + 1] = { string.format("%d. %s", i, top[i].key), string.format("%s (%.1f%%)", F.Duration(top[i].value), pct) }
        end
        return lines
    end,
})

M:Register({
    id = "move.coords_zone", name = "Current Zone & Coords", shortLabel = "Loc", category = CAT, defaultTimeframe = "live",
    format = function()
        local me = ESFN.MovementEngine
        local x, y = me:GetCoords()
        if x and y then
            return string.format("%s (%.1f, %.1f)", me.currentZone or "?", x, y), 0.9, 0.9, 0.9
        end
        return me.currentZone or "?", 0.9, 0.9, 0.9
    end,
    tooltip = function()
        local me = ESFN.MovementEngine
        return {
            { "Current Zone", me.currentZone or "?" },
            { "Time in Current Visit", F.Duration(me:GetTimeInCurrentZone()) },
        }
    end,
})

M:Register({
    id = "move.taxi_stats", name = "Taxi & Hearthstone Stats", shortLabel = "Travel+", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return string.format("%d flights (%s)", b.taxisTaken or 0, F.Gold(b.taxiGoldSpent or 0, true)), 0.75, 0.9, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        return {
            { "Flight Paths Taken", tostring(b.taxisTaken or 0) },
            { "Total Taxi Gold Spent", F.Gold(b.taxiGoldSpent or 0, false) },
            { "Time on Flight Paths", F.Duration(b.timeFlying or 0) },
            { "Hearthstones Used", tostring(b.hearthstonesUsed or 0) },
        }
    end,
})

M:Register({
    id = "move.zones_visited", name = "Unique Zones Visited", shortLabel = "Zones", category = CAT, defaultTimeframe = "alltime",
    format = function(tf)
        return tostring(ESFN.MovementEngine:GetUniqueZonesCount(tf)) .. " zones", 0.65, 0.95, 0.85
    end,
})
