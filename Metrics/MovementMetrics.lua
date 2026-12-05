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
        local ci = ESFN.StatsMath.RateCI(ESFN.MovementEngine.speedSamples:GetBucketRates(1), ciLevel, true)
        if showCI and ci.ready then
            return string.format("%.0f%% ± %.0f%%", avgPct, (ci.margin / 7.0) * 100), 0.7, 0.95, 1
        end
        return string.format("%.0f%%", avgPct), 0.7, 0.95, 1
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
        local jpm = ESFN.MovementEngine.jumpWindow5m:GetRate(60)
        local ci = ESFN.StatsMath.RateCI(ESFN.MovementEngine.jumpWindow5m:GetBucketRates(60), ciLevel, true)
        if tf == "live" or tf == "rolling5m" then
            return F.WithRateCI(jpm, ci, showCI, "/m", 1), 1.0, 0.9, 0.4
        end
        return string.format("%s (%.1f/m)", F.ShortNumber(b.jumps or 0, 0), jpm), 1.0, 0.9, 0.4
    end,
})

M:Register({
    id = "move.time_flying", name = "Time Flying (Taxi)", shortLabel = "Flying", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = (b.elapsed > 0) and ((b.timeFlying / b.elapsed) * 100) or 0
        return string.format("%s (%.0f%%)", F.Duration(b.timeFlying), pct), 0.45, 0.85, 1.0
    end,
})

M:Register({
    id = "move.time_walking", name = "Time Walking / On Foot", shortLabel = "On Foot", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = (b.elapsed > 0) and ((b.timeOnFoot / b.elapsed) * 100) or 0
        return string.format("%s (%.0f%%)", F.Duration(b.timeOnFoot), pct), 0.65, 1.0, 0.65
    end,
})

M:Register({
    id = "move.time_mounted", name = "Time Mounted (Ground)", shortLabel = "Mounted", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local pct = (b.elapsed > 0) and ((b.timeMounted / b.elapsed) * 100) or 0
        return string.format("%s (%.0f%%)", F.Duration(b.timeMounted), pct), 1.0, 0.82, 0.35
    end,
})

M:Register({
    id = "move.state_split", name = "Travel State Breakdown", shortLabel = "Travel", category = CAT, defaultTimeframe = "session",
    format = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local tot = math.max(1, b.elapsed or 1)
        return string.format("F:%.0f%% M:%.0f%% Fly:%.0f%%", (b.timeOnFoot / tot) * 100, (b.timeMounted / tot) * 100, (b.timeFlying / tot) * 100), 0.9, 0.9, 1.0
    end,
    tooltip = function(tf)
        local b = ESFN.DataStore:GetBucket(tf)
        local tot = math.max(1, b.elapsed or 1)
        return {
            { "Walking / Running (On Foot)", string.format("%s (%.1f%%)", F.Duration(b.timeOnFoot), (b.timeOnFoot / tot) * 100) },
            { "Mounted (Ground)", string.format("%s (%.1f%%)", F.Duration(b.timeMounted), (b.timeMounted / tot) * 100) },
            { "Flying (Flight Path / Taxi)", string.format("%s (%.1f%%)", F.Duration(b.timeFlying), (b.timeFlying / tot) * 100) },
            { "Swimming", string.format("%s (%.1f%%)", F.Duration(b.timeSwimming), (b.timeSwimming / tot) * 100) },
            { "Idle / AFK", string.format("%s (%.1f%%)", F.Duration(b.timeIdle), (b.timeIdle / tot) * 100) },
            { "Dead / Ghost", string.format("%s (%.1f%%)", F.Duration(b.timeDead), (b.timeDead / tot) * 100) },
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
