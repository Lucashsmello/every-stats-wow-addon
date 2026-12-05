local _, ESFN = ...
ESFN = ESFN or {}

local Formatter = {}
ESFN.Formatter = Formatter

function Formatter.ShortNumber(n, decimals)
    if not n or n ~= n then return "0" end
    local sign = n < 0 and "-" or ""
    local absN = math.abs(n)
    if absN == math.huge then return sign .. "inf" end
    decimals = decimals or 1
    local fmt = "%." .. decimals .. "f"
    if absN >= 1e9 then
        return sign .. string.format(fmt, absN / 1e9) .. "B"
    elseif absN >= 1e6 then
        return sign .. string.format(fmt, absN / 1e6) .. "M"
    elseif absN >= 1e4 then
        return sign .. string.format(fmt, absN / 1e3) .. "k"
    elseif absN >= 1e3 then
        return sign .. string.format("%.2f", absN / 1e3) .. "k"
    else
        if absN == math.floor(absN) then
            return sign .. tostring(math.floor(absN))
        end
        return sign .. string.format(fmt, absN)
    end
end

function Formatter.Duration(seconds)
    if not seconds or seconds ~= seconds or seconds < 0 then return "0s" end
    if seconds == math.huge then return "∞" end
    local s = math.floor(seconds + 0.5)
    local d = math.floor(s / 86400)
    s = s % 86400
    local h = math.floor(s / 3600)
    s = s % 3600
    local m = math.floor(s / 60)
    s = s % 60
    if d > 0 then
        return string.format("%dd %dh", d, h)
    elseif h > 0 then
        return string.format("%dh %dm", h, m)
    elseif m > 0 then
        return string.format("%dm %ds", m, s)
    else
        return string.format("%ds", s)
    end
end

function Formatter.Gold(copper, compact)
    if not copper or copper ~= copper then return "0c" end
    local sign = copper < 0 and "-" or ""
    if math.abs(copper) == math.huge then return sign .. "inf g" end
    local absC = math.floor(math.abs(copper) + 0.5)
    local g = math.floor(absC / 10000)
    local s = math.floor((absC % 10000) / 100)
    local c = absC % 100
    if compact then
        if g >= 100 then
            return string.format("%s%sg", sign, Formatter.ShortNumber(g, 1))
        elseif g > 0 then
            return string.format("%s%dg %ds", sign, g, s)
        elseif s > 0 then
            return string.format("%s%ds %dc", sign, s, c)
        else
            return string.format("%s%dc", sign, c)
        end
    else
        if g > 0 then
            return string.format("%s|cffffd100%dg|r |cffc7c7cf%ds|r |cffeda55f%dc|r", sign, g, s, c)
        elseif s > 0 then
            return string.format("%s|cffc7c7cf%ds|r |cffeda55f%dc|r", sign, s, c)
        else
            return string.format("%s|cffeda55f%dc|r", sign, c)
        end
    end
end

function Formatter.Distance(yards)
    if not yards or yards ~= yards or yards < 0 then return "0 yds" end
    -- 1 yard = 0.9144 meters
    local meters = yards * 0.9144
    if meters >= 1000 then
        return string.format("%.2f km", meters / 1000)
    else
        return string.format("%d yds", math.floor(yards + 0.5))
    end
end

function Formatter.Percent(value, decimals)
    if not value or value ~= value then return "0.0%" end
    decimals = decimals or 1
    return string.format("%." .. decimals .. "f%%", value)
end

function Formatter.ZScore(z)
    if not z or z ~= z then return "0.00σ" end
    local sign = z >= 0 and "+" or ""
    return string.format("%s%.2fσ", sign, z)
end

function Formatter.OneIn(oneIn)
    if not oneIn or oneIn ~= oneIn then return "1 in 1" end
    if oneIn == math.huge or oneIn > 1e9 then return ">1 in 1B" end
    if oneIn >= 1e6 then
        return string.format("1 in %.1fM", oneIn / 1e6)
    elseif oneIn >= 1e3 then
        return string.format("1 in %.1fk", oneIn / 1e3)
    else
        return string.format("1 in %d", math.max(1, math.floor(oneIn + 0.5)))
    end
end

-- CI-aware rate formatter: e.g. "42.5k ± 3.1k" or "42.5k"
function Formatter.WithRateCI(value, ci, showCI, unitSuffix, decimals)
    local base = Formatter.ShortNumber(value, decimals or 1)
    if showCI and ci and ci.ready and ci.margin and ci.margin > 0 then
        base = base .. " ± " .. Formatter.ShortNumber(ci.margin, decimals or 1)
    end
    if unitSuffix and unitSuffix ~= "" then
        return base .. unitSuffix
    end
    return base
end

-- CI-aware proportion formatter (expects 0..100 pct or 0..1 ci): e.g. "24.8% ± 2.9%"
function Formatter.WithPercentCI(pct, wilsonCI, showCI, decimals)
    decimals = decimals or 1
    local base = Formatter.Percent(pct, decimals)
    if showCI and wilsonCI and wilsonCI.ready and wilsonCI.margin and wilsonCI.margin > 0 then
        return base .. " ± " .. Formatter.Percent(wilsonCI.margin * 100, decimals)
    end
    return base
end

-- CI-aware duration formatter: e.g. "1h 12m ± 8m"
function Formatter.WithDurationCI(seconds, etaCI, showCI)
    local base = Formatter.Duration(seconds)
    if showCI and etaCI and etaCI.ready and etaCI.margin and etaCI.margin > 1 then
        return base .. " ± " .. Formatter.Duration(etaCI.margin)
    end
    return base
end

-- Colorize helper
function Formatter.Colorize(text, r, g, b)
    local hex = string.format("%02x%02x%02x",
        math.floor(math.max(0, math.min(1, r or 1)) * 255 + 0.5),
        math.floor(math.max(0, math.min(1, g or 1)) * 255 + 0.5),
        math.floor(math.max(0, math.min(1, b or 1)) * 255 + 0.5)
    )
    return "|cff" .. hex .. tostring(text) .. "|r"
end

return Formatter
