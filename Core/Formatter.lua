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

-- Returns true when [low, high] is meaningfully asymmetric around value (e.g. Wilson near 0%/100%,
-- skewed BCa bootstrap, zero-clamped rate, or nonlinear ETA).
function Formatter.IsAsymmetricCI(value, low, high, clamped)
    if clamped then return true end
    if not value or not low or not high then return false end
    if high == math.huge or low == math.huge or low == -math.huge then return true end
    local width = high - low
    if width <= 1e-12 then return false end
    if value < low or value > high then return true end
    local upper = high - value
    local lower = value - low
    return (math.abs(upper - lower) / width) > 0.15
end

-- Standardized tooltip label describing CI level, method, and sample size
function Formatter.CIMethodLabel(ci, prefix)
    local lvl = (ci and ci.level) or 95
    local n = (ci and ci.n) or 0
    local pre = (prefix and prefix ~= "") and (prefix .. " ") or ""
    local method = ci and ci.method or "student_t"
    local minN = ESFN.StatsMath and ESFN.StatsMath.BOOTSTRAP_MIN_N or 8
    if method == "renewal_bootstrap_bca" then
        return string.format("%s%d%% Renewal BCa CI (n=%d, B=%d)", pre, lvl, n, ci.resamples or 400)
    elseif method == "renewal_delta_fallback" then
        return string.format("%s%d%% Renewal Delta CI (n=%d, BCa min n=%d)", pre, lvl, n, minN)
    elseif method == "renewal_delta" then
        return string.format("%s%d%% Renewal Delta CI (n=%d)", pre, lvl, n)
    elseif method == "compound_poisson" then
        return string.format("%s%d%% Compound Poisson CI (n=%d)", pre, lvl, n)
    elseif method == "session_renewal_delta" then
        return string.format("%s%d%% Session Renewal CI (n=%d)", pre, lvl, n)
    elseif method == "block_bootstrap_bca" then
        return string.format("%s%d%% Block BCa CI (n=%d, b=%d, B=%d)", pre, lvl, n, ci.blockLen or 2, ci.resamples or 400)
    elseif method == "hac_t_fallback" then
        return string.format("%s%d%% Newey-West HAC CI (n=%d, L=%d, Block BCa min n=%d)", pre, lvl, n, ci.lag or 1, minN)
    elseif method == "hac_t" then
        return string.format("%s%d%% Newey-West HAC CI (n=%d, L=%d)", pre, lvl, n, ci.lag or 1)
    elseif method == "session_hac_t" then
        return string.format("%s%d%% Session HAC CI (n=%d)", pre, lvl, n)
    elseif method == "bootstrap_bca" then
        return string.format("%s%d%% BCa Bootstrap CI (n=%d, B=%d)", pre, lvl, n, ci.resamples or 400)
    elseif method == "student_t_fallback" then
        return string.format("%s%d%% Student-t CI (n=%d, BCa min n=%d)", pre, lvl, n, minN)
    elseif method == "session_student_t" then
        return string.format("%s%d%% Session Student-t CI (n=%d)", pre, lvl, n)
    elseif method == "wilson" then
        return string.format("%s%d%% Wilson CI (n=%d)", pre, lvl, n)
    elseif method == "uniform_z" then
        return string.format("%s%d%% Uniform CI (n=%d)", pre, lvl, n)
    else
        return string.format("%s%d%% Student-t CI (n=%d)", pre, lvl, n)
    end
end

-- CI-aware rate formatter: adaptive "42.5k ± 3.1k" (symmetric) or "42.5k [37.0k–51.2k]" (asymmetric)
function Formatter.WithRateCI(value, ci, showCI, unitSuffix, decimals)
    local d = decimals or 1
    local base = Formatter.ShortNumber(value, d)
    if showCI and ci and ci.ready and ci.low ~= nil and ci.high ~= nil and (ci.high > ci.low or ci.high == math.huge) then
        if Formatter.IsAsymmetricCI(value, ci.low, ci.high, ci.clamped) then
            base = base .. " [" .. Formatter.ShortNumber(ci.low, d) .. "–" .. Formatter.ShortNumber(ci.high, d) .. "]"
        elseif ci.margin and ci.margin > 0 then
            base = base .. " ± " .. Formatter.ShortNumber(ci.margin, d)
        end
    end
    if unitSuffix and unitSuffix ~= "" then
        return base .. unitSuffix
    end
    return base
end

-- CI-aware proportion formatter (expects 0..100 pct and 0..1 wilsonCI)
function Formatter.WithPercentCI(pct, wilsonCI, showCI, decimals)
    local d = decimals or 1
    local base = Formatter.Percent(pct, d)
    if showCI and wilsonCI and wilsonCI.ready and wilsonCI.low ~= nil and wilsonCI.high ~= nil and wilsonCI.high > wilsonCI.low then
        local lowPct = wilsonCI.low * 100
        local highPct = wilsonCI.high * 100
        if Formatter.IsAsymmetricCI(pct, lowPct, highPct, wilsonCI.clamped) then
            return base .. " [" .. Formatter.Percent(lowPct, d) .. "–" .. Formatter.Percent(highPct, d) .. "]"
        elseif wilsonCI.margin and wilsonCI.margin > 0 then
            return base .. " ± " .. Formatter.Percent(wilsonCI.margin * 100, d)
        end
    end
    return base
end

-- CI-aware duration formatter: adaptive "1h 12m ± 8m" or "1h 12m [58m–1h 31m]" / "1h 12m [58m–∞]"
function Formatter.WithDurationCI(seconds, etaCI, showCI)
    local base = Formatter.Duration(seconds)
    if showCI and etaCI and etaCI.ready and etaCI.low ~= nil and etaCI.high ~= nil then
        if etaCI.unboundedHigh or etaCI.high == math.huge or Formatter.IsAsymmetricCI(seconds, etaCI.low, etaCI.high, etaCI.clamped) then
            return base .. " [" .. Formatter.Duration(etaCI.low) .. "–" .. Formatter.Duration(etaCI.high) .. "]"
        elseif etaCI.margin and etaCI.margin > 1 then
            return base .. " ± " .. Formatter.Duration(etaCI.margin)
        end
    end
    return base
end

-- CI-aware gold rate formatter
function Formatter.WithGoldCI(copper, ci, showCI)
    local base = Formatter.Gold(copper, true)
    if showCI and ci and ci.ready and ci.low ~= nil and ci.high ~= nil and (ci.high > ci.low or ci.high == math.huge) then
        if Formatter.IsAsymmetricCI(copper, ci.low, ci.high, ci.clamped) then
            return base .. " [" .. Formatter.Gold(ci.low, true) .. "–" .. Formatter.Gold(ci.high, true) .. "]"
        elseif ci.margin and ci.margin > 0 then
            return base .. " ± " .. Formatter.Gold(ci.margin, true)
        end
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
