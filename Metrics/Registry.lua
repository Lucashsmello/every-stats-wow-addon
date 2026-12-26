local _, ESFN = ...

local Registry = {}
ESFN.Metrics = Registry

Registry.byId = {}
Registry.ordered = {}
Registry.byCategory = {}

function Registry:Register(def)
    if not def or not def.id then return end
    self.byId[def.id] = def
    table.insert(self.ordered, def)
    local cat = def.category or "Other"
    self.byCategory[cat] = self.byCategory[cat] or {}
    table.insert(self.byCategory[cat], def)
end

function Registry:Get(id)
    return self.byId[id]
end

function Registry:GetAll()
    return self.ordered
end

function Registry:GetCategories()
    return {
        ESFN.L["CAT_MOVEMENT"],
        ESFN.L["CAT_LEVELING"],
        ESFN.L["CAT_LUCK"],
        ESFN.L["CAT_COMBAT"],
    }
end

function Registry:GetByCategory(cat)
    return self.byCategory[cat] or {}
end

local function parseThresholdNumber(text)
    local clean = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local numStr, suffix = clean:match("([%-]?%d+%.?%d*)%s*([kKmMbB]?)")
    local v = tonumber(numStr)
    if not v then return nil end
    if suffix == "k" or suffix == "K" then
        v = v * 1e3
    elseif suffix == "m" or suffix == "M" then
        v = v * 1e6
    elseif suffix == "b" or suffix == "B" then
        v = v * 1e9
    end
    return v
end

Registry.TIMEFRAME_BADGES = {
    live       = { tag = "[L]",   color = "00e5ff" },
    rolling5m  = { tag = "[5m]",  color = "66d9ff" },
    rolling15m = { tag = "[15m]", color = "80ff80" },
    rolling60m = { tag = "[60m]", color = "ffd100" },
    session    = { tag = "[S]",   color = "ffb347" },
    custom     = { tag = "[C]",   color = "33f28c" },
    alltime    = { tag = "[All]", color = "c792ea" },
    account    = { tag = "[Acc]", color = "ff80bf" },
}

function Registry:FormatWindowBadge(tf)
    local info = tf and self.TIMEFRAME_BADGES[tf]
    if not info then return "" end
    return "|cff" .. info.color .. info.tag .. "|r"
end

function Registry:ComputeDuplicateWindowIds(metrics)
    local seen = {}
    local dupIds = {}
    if type(metrics) ~= "table" then return dupIds end
    for i = 1, #metrics do
        local slot = metrics[i]
        if slot and slot.id then
            local def = self.byId[slot.id]
            local tf = slot.timeframe or (def and def.defaultTimeframe) or "session"
            local entry = seen[slot.id]
            if not entry then
                seen[slot.id] = { count = 1, tfs = { [tf] = true }, distinct = 1 }
            else
                entry.count = entry.count + 1
                if not entry.tfs[tf] then
                    entry.tfs[tf] = true
                    entry.distinct = entry.distinct + 1
                end
                if entry.count >= 2 and entry.distinct >= 2 then
                    dupIds[slot.id] = true
                end
            end
        end
    end
    return dupIds
end

-- Evaluates a metric slot and returns: displayText, r, g, b, sparkValues, barRatio
function Registry:Evaluate(slot, overrideTf, opts)
    local def = self.byId[slot.id]
    if not def then
        return "?", 1, 0.3, 0.3, nil, nil
    end
    local tf = overrideTf or slot.timeframe or def.defaultTimeframe or "session"
    local showCI = ESFN.ProfileManager and ESFN.ProfileManager:ResolveMetricShowCI(slot) or false
    local ciLevel = ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel() or 95

    local ok, text, r, g, b, numVal = pcall(def.format, tf, showCI, ciLevel)
    if not ok then
        return "ERR", 1, 0.2, 0.2, nil, nil
    end

    -- Per-slot Color Thresholds override (if enabled and metric exposes numeric value or parsed number)
    if slot.colorMode == "custom" and slot.color then
        r, g, b = slot.color[1] or 1, slot.color[2] or 1, slot.color[3] or 1
    elseif slot.thresholds and slot.thresholds.enabled then
        local v = (type(numVal) == "number") and numVal or parseThresholdNumber(text)
        if v then
            local th = slot.thresholds
            local invert = th.invert
            if invert == nil then invert = def.invertThresholds end
            if invert then
                if v <= (th.low or 0) then
                    r, g, b = 0.2, 1.0, 0.45
                elseif v <= (th.high or 0) then
                    r, g, b = 1.0, 0.85, 0.2
                else
                    r, g, b = 1.0, 0.3, 0.3
                end
            else
                if v >= (th.high or 0) then
                    r, g, b = 0.2, 1.0, 0.45
                elseif v >= (th.low or 0) then
                    r, g, b = 1.0, 0.85, 0.2
                else
                    r, g, b = 1.0, 0.3, 0.3
                end
            end
        end
    end

    local labelMode = slot.labelMode or "short"
    local label = slot.label
    if labelMode == "none" then
        label = ""
    elseif labelMode == "full" then
        label = def.name
    elseif label == nil then
        label = def.shortLabel or def.name
    end

    local badge = ""
    if opts and opts.showWindowBadge and not overrideTf then
        local configuredTf = slot.timeframe or def.defaultTimeframe or "session"
        badge = self:FormatWindowBadge(configuredTf)
    end

    if label and label ~= "" then
        if badge ~= "" then
            text = "|cffaaaaaa" .. label .. "|r " .. badge .. "|cffaaaaaa:|r " .. ESFN.Formatter.Colorize(text, r or 1, g or 1, b or 1)
        else
            text = "|cffaaaaaa" .. label .. ":|r " .. ESFN.Formatter.Colorize(text, r or 1, g or 1, b or 1)
        end
    else
        if badge ~= "" then
            text = badge .. " " .. ESFN.Formatter.Colorize(text, r or 1, g or 1, b or 1)
        else
            text = ESFN.Formatter.Colorize(text, r or 1, g or 1, b or 1)
        end
    end

    local sparkValues = nil
    if slot.showSparkline and def.sparkline then
        local okS, resS = pcall(def.sparkline, tf)
        if okS then sparkValues = resS end
    end
    local barRatio = nil
    if slot.showBar and def.progress then
        local okB, resB = pcall(def.progress, tf)
        if okB then barRatio = resB end
    end
    return text, r or 1, g or 1, b or 1, sparkValues, barRatio
end

function Registry:BuildCISteps(ci, fmtVal)
    if not ci then return nil end
    local F = ESFN.Formatter
    fmtVal = fmtVal or function(v)
        if v == math.huge then return "inf" end
        return F.ShortNumber(v, 1)
    end

    local steps = {}
    local method = ci.method or "student_t"
    local level = ci.level or 95
    local n = ci.n or 0

    local methodLabel = F.CIMethodLabel and F.CIMethodLabel(ci) or string.format("%d%% CI", level)
    steps[#steps + 1] = { label = "CI Method", value = methodLabel }
    steps[#steps + 1] = { label = "Sample Count (n)", value = tostring(n) }

    if not ci.ready then
        local needN = (method == "compound_poisson" or method == "renewal_delta" or method == "session_renewal_delta") and 2 or 3
        steps[#steps + 1] = { label = "Status", value = string.format("Warming up (need n >= %d, currently %d)", needN, n) }
        return steps
    end

    if method == "wilson" then
        local p = ci.p or 0
        local k = ci.k or math.floor(p * n + 0.5)
        steps[#steps + 1] = { label = "Successes / Trials (k/n)", value = string.format("%d / %d (p = %.4f)", k, n, p) }
        if ci.z then
            steps[#steps + 1] = { label = string.format("Normal z (%d%%)", level), value = string.format("%.4f", ci.z) }
        end
        if ci.center and ci.half then
            steps[#steps + 1] = { label = "Wilson Center ± Half", value = string.format("%.4f ± %.4f", ci.center, ci.half) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%.2f%% – %.2f%%] (±%.2f%%)", (ci.low or 0) * 100, (ci.high or 0) * 100, (ci.margin or 0) * 100),
        }
    elseif method == "renewal_delta" or method == "renewal_delta_fallback" or method == "session_renewal_delta" then
        if ci.meanX and ci.stdX then
            steps[#steps + 1] = { label = "Yield per Burst (x̄ ± s_x)", value = string.format("%s ± %s", fmtVal(ci.meanX), fmtVal(ci.stdX)) }
        end
        if ci.meanT and ci.stdT then
            steps[#steps + 1] = { label = "Inter-Event Interval (τ̄ ± s_τ)", value = string.format("%.2fs ± %.2fs", ci.meanT, ci.stdT) }
        end
        if ci.covXT ~= nil then
            steps[#steps + 1] = { label = "Yield–Interval Cov (s_x,τ)", value = string.format("%.2f", ci.covXT) }
        end
        if ci.se then
            steps[#steps + 1] = { label = "Delta-Method SE", value = fmtVal(ci.se) }
        end
        if ci.tCrit and ci.df then
            steps[#steps + 1] = { label = string.format("t-critical (df=%d, %d%%)", ci.df, level), value = string.format("%.4f", ci.tCrit) }
        end
        if ci.rawMargin then
            steps[#steps + 1] = { label = "Margin (t × SE)", value = "±" .. fmtVal(ci.rawMargin) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    elseif method == "renewal_bootstrap_bca" then
        if ci.meanX and ci.meanT then
            steps[#steps + 1] = { label = "Renewal Ratio (x̄ / τ̄)", value = string.format("%s / %.2fs = %s", fmtVal(ci.meanX), ci.meanT, fmtVal(ci.value or 0)) }
        end
        steps[#steps + 1] = { label = "Pairs Resamples (B)", value = tostring(ci.resamples or 400) }
        if ci.z0 and ci.accel then
            steps[#steps + 1] = { label = "BCa Bias (z0) / LOO Accel (a)", value = string.format("z0 = %.3f, a = %.4f", ci.z0, ci.accel) }
        end
        if ci.a1 and ci.a2 then
            steps[#steps + 1] = { label = "Adjusted Quantiles", value = string.format("%.2f%% .. %.2f%% (idx %d..%d)", ci.a1 * 100, ci.a2 * 100, ci.lowIdx or 1, ci.highIdx or 1) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    elseif method == "compound_poisson" then
        steps[#steps + 1] = { label = "Observed Rate", value = fmtVal(ci.value or 0) }
        if ci.sumX2 and ci.elapsedSeconds then
            steps[#steps + 1] = { label = "Compound Poisson sqrt(Σx²) / T", value = string.format("%s over %s", F.ShortNumber(math.sqrt(ci.sumX2), 1), F.Duration(ci.elapsedSeconds)) }
        end
        if ci.se and ci.z then
            steps[#steps + 1] = { label = string.format("z(%d%%) × SE", level), value = string.format("%.4f × %s = ±%s", ci.z, fmtVal(ci.se), fmtVal(ci.rawMargin or 0)) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    elseif method == "hac_t" or method == "hac_t_fallback" or method == "session_hac_t" then
        steps[#steps + 1] = { label = "Sample Mean ± SD", value = string.format("%s ± %s", fmtVal(ci.value or 0), fmtVal(ci.std or 0)) }
        if ci.lag ~= nil and ci.vif ~= nil then
            steps[#steps + 1] = { label = "Bartlett Lag (L) / Autocorr VIF", value = string.format("L = %d, VIF = %.2fx (n_eff = %.1f)", ci.lag, ci.vif, ci.nEff or n) }
        end
        if ci.se then
            steps[#steps + 1] = { label = "Newey-West HAC SE", value = fmtVal(ci.se) }
        end
        if ci.tCrit and ci.df then
            steps[#steps + 1] = { label = string.format("t-critical (df=%d, %d%%)", ci.df, level), value = string.format("%.4f", ci.tCrit) }
        end
        if ci.rawMargin then
            steps[#steps + 1] = { label = "Margin (t × SE)", value = "±" .. fmtVal(ci.rawMargin) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    elseif method == "block_bootstrap_bca" then
        steps[#steps + 1] = { label = "Sample Mean ± SD", value = string.format("%s ± %s", fmtVal(ci.value or 0), fmtVal(ci.std or 0)) }
        steps[#steps + 1] = { label = "Circular Block Length (b) / Resamples (B)", value = string.format("b = %d ticks (%ds), B = %d", ci.blockLen or 2, (ci.blockLen or 2) * (ci.tickSeconds or 1), ci.resamples or 400) }
        if ci.z0 and ci.accel then
            steps[#steps + 1] = { label = "BCa Bias (z0) / Block Accel (a)", value = string.format("z0 = %.3f, a = %.4f", ci.z0, ci.accel) }
        end
        if ci.a1 and ci.a2 then
            steps[#steps + 1] = { label = "Adjusted Quantiles", value = string.format("%.2f%% .. %.2f%% (idx %d..%d)", ci.a1 * 100, ci.a2 * 100, ci.lowIdx or 1, ci.highIdx or 1) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    elseif method == "bootstrap_bca" then
        steps[#steps + 1] = { label = "Sample Mean ± SD", value = string.format("%s ± %s", fmtVal(ci.value or 0), fmtVal(ci.std or 0)) }
        steps[#steps + 1] = { label = "Resamples (B)", value = tostring(ci.resamples or 400) }
        if ci.z0 and ci.accel then
            steps[#steps + 1] = { label = "BCa Bias (z0) / Accel (a)", value = string.format("z0 = %.3f, a = %.4f", ci.z0, ci.accel) }
        end
        if ci.a1 and ci.a2 then
            steps[#steps + 1] = { label = "Adjusted Quantiles", value = string.format("%.2f%% .. %.2f%% (idx %d..%d)", ci.a1 * 100, ci.a2 * 100, ci.lowIdx or 1, ci.highIdx or 1) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    elseif method == "uniform_z" then
        steps[#steps + 1] = { label = "Mean (Uniform 1..M)", value = string.format("%.2f (M = %.1f)", ci.value or 0, ci.avgMax or 100) }
        if ci.var and ci.se then
            steps[#steps + 1] = { label = "Theoretical Var / SE", value = string.format("Var = %.1f, SE = %.3f", ci.var, ci.se) }
        end
        if ci.z and ci.rawMargin then
            steps[#steps + 1] = { label = string.format("z(%d%%) × SE", level), value = string.format("%.4f × %.3f = ±%.2f", ci.z, ci.se or 0, ci.rawMargin) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%.2f – %.2f]%s", ci.low or 0, ci.high or 0, ci.clamped and " (clamped)" or ""),
        }
    elseif ci.rateCI then
        local rci = ci.rateCI
        steps[#steps + 1] = { label = "Remaining XP", value = F.ShortNumber(ci.remainingXP or 0, 1) }
        steps[#steps + 1] = {
            label = "Rate CI Bounds",
            value = string.format("[%s – %s]/hr", F.ShortNumber(rci.low or 0, 1), F.ShortNumber(rci.high or 0, 1)),
        }
        steps[#steps + 1] = {
            label = "Propagated ETA Bounds",
            value = string.format("[%s – %s]", fmtVal(ci.low or 0), ci.unboundedHigh and "inf" or fmtVal(ci.high or 0)),
        }
    else
        -- Student's t (bucketed or session Welford)
        steps[#steps + 1] = { label = "Sample Mean ± SD", value = string.format("%s ± %s", fmtVal(ci.value or 0), fmtVal(ci.std or 0)) }
        if ci.se then
            steps[#steps + 1] = { label = "Standard Error (SD/sqrt(n))", value = fmtVal(ci.se) }
        end
        if ci.tCrit and ci.df then
            steps[#steps + 1] = { label = string.format("t-critical (df=%d, %d%%)", ci.df, level), value = string.format("%.4f", ci.tCrit) }
        end
        if ci.rawMargin then
            steps[#steps + 1] = { label = "Margin (t × SE)", value = "±" .. fmtVal(ci.rawMargin) }
        end
        steps[#steps + 1] = {
            label = "Interval",
            value = string.format("[%s – %s]%s", fmtVal(ci.low or 0), fmtVal(ci.high or 0), ci.clamped and " (clamped >= 0)" or ""),
        }
    end
    return steps
end

function Registry:Inspect(metricId, tf, ciLevel)
    local def = self.byId[metricId]
    if not def then return nil end

    tf = tf or def.defaultTimeframe or "session"
    ciLevel = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95

    local okFmt, text, _, _, _, numVal = pcall(def.format, tf, true, ciLevel)
    local currentValue = okFmt and tostring(text or "") or "ERR"

    local data
    if def.inspect then
        local ok, res = pcall(def.inspect, tf, ciLevel)
        if ok and type(res) == "table" then
            data = res
        end
    end

    if not data then
        -- Generic fallback: expose relevant DataStore bucket fields + tooltip rows
        local inputs = {}
        local b = ESFN.DataStore and ESFN.DataStore:GetBucket(tf)
        if type(b) == "table" then
            local keys = {}
            for k, v in pairs(b) do
                if type(v) == "number" or type(v) == "string" or type(v) == "boolean" then
                    keys[#keys + 1] = k
                end
            end
            table.sort(keys)
            for i = 1, math.min(#keys, 12) do
                local k = keys[i]
                local v = b[k]
                local vStr = (type(v) == "number") and ESFN.Formatter.ShortNumber(v, 2) or tostring(v)
                inputs[#inputs + 1] = { label = "bucket." .. k, value = vStr }
            end
        end
        if def.tooltip then
            local okT, tLines = pcall(def.tooltip, tf, true, ciLevel)
            if okT and type(tLines) == "table" then
                for i = 1, #tLines do
                    local row = tLines[i]
                    if row[1] and row[2] and row[2] ~= "" then
                        inputs[#inputs + 1] = { label = tostring(row[1]), value = tostring(row[2]) }
                    end
                end
            end
        end
        data = {
            formula = def.supportsCI and "Computed from tracked DataStore counters & rolling window" or "Direct counter / ratio from DataStore (" .. tf .. ")",
            inputs = inputs,
            isGenericFallback = true,
        }
    end

    data.metricId = def.id
    data.name = def.name or def.id
    data.category = def.category or "Other"
    data.timeframe = tf
    data.ciLevel = ciLevel
    data.supportsCI = def.supportsCI and true or false
    data.currentValue = currentValue
    data.numValue = numVal
    if data.ci and not data.ciSteps then
        data.ciSteps = self:BuildCISteps(data.ci, data.fmtVal)
    end
    return data
end

-- Helper to build inspect providers for EventStream-backed discrete rate metrics.
function Registry.MakeEventInspect(opts)
    return function(tf, ciLevel)
        local F = ESFN.Formatter
        local stream = opts.getStream and opts.getStream(tf)
        local subWin = opts.getSubWindow and opts.getSubWindow(tf) or nil
        local unitSeconds = opts.unitSeconds or 3600
        local unitLabel = opts.unitLabel or (unitSeconds == 1 and "/s" or (unitSeconds == 60 and "/m" or "/hr"))
        local clampZero = (opts.clampMinZero == nil) and true or opts.clampMinZero
        local fmtVal = opts.fmtVal or function(v)
            if v == math.huge then return "inf" end
            return F.ShortNumber(v, 1)
        end

        local snap = stream and stream:GetInspectData(unitSeconds, subWin) or nil
        local b = ESFN.DataStore and ESFN.DataStore:GetBucket(tf) or {}
        local ci
        if opts.getCI then
            ci = opts.getCI(tf, ciLevel, snap)
        elseif stream then
            if tf == "session" then
                ci = stream:GetSessionRateCI(unitSeconds, ciLevel, clampZero)
            elseif tf == "alltime" or tf == "account" then
                ci = nil
            else
                ci = stream:GetRateCI(unitSeconds, ciLevel, clampZero, subWin)
            end
        end

        local inputs = opts.getInputs and opts.getInputs(tf, b, snap) or {}
        if snap then
            local coalStr = (snap.coalesceSeconds and snap.coalesceSeconds > 0)
                and string.format("%.1fs burst coalesce", snap.coalesceSeconds)
                or "uncoalesced"
            inputs[#inputs + 1] = {
                label = string.format("EventStream (%ds, %s)", snap.windowSeconds, coalStr),
                value = string.format("Total = %s over %s (%d raw -> %d bursts)", fmtVal(snap.total), F.Duration(snap.elapsed), snap.rawCount or 0, snap.burstCount or 0),
            }
            if snap.tailGap and snap.tailGap > 0 then
                inputs[#inputs + 1] = {
                    label = "Time Since Last Event",
                    value = F.Duration(snap.tailGap),
                }
            end
            if tf == "session" and snap.sessionRenewal then
                local sr = snap.sessionRenewal
                inputs[#inputs + 1] = {
                    label = "Session Bivariate Welford",
                    value = string.format("n=%d intervals, mean=%s / %.1fs", sr.n, fmtVal(sr.meanX), sr.meanT),
                }
            end
        end

        local samples = nil
        if snap and snap.pairs and #snap.pairs > 0 and tf ~= "alltime" and tf ~= "account" then
            local maxShow = 30
            local startIdx = math.max(1, #snap.pairs - maxShow + 1)
            local displayVals = {}
            for i = startIdx, #snap.pairs do
                local p = snap.pairs[i]
                local rateV = (p.dt and p.dt > 0) and ((p.val / p.dt) * unitSeconds) or 0
                displayVals[#displayVals + 1] = rateV
            end
            local labelSuffix = (#snap.pairs > maxShow) and string.format(" (last %d of %d)", maxShow, #snap.pairs) or ""
            samples = {
                label = string.format("Renewal Burst Rates (%s)%s", unitLabel, labelSuffix),
                values = displayVals,
                fmtVal = fmtVal,
            }
        end

        return {
            formula = opts.formula or ("Rate = Total / Elapsed × " .. tostring(unitSeconds) .. "s  (Renewal Delta-Method / Pairs BCa)"),
            inputs = inputs,
            samples = samples,
            ci = ci,
            fmtVal = fmtVal,
            notes = opts.notes,
        }
    end
end

-- Helper to build inspect providers for fine-tick RollingWindow-backed rate metrics without duplicating logic.
function Registry.MakeRollingInspect(opts)
    return function(tf, ciLevel)
        local F = ESFN.Formatter
        local win = opts.getWindow and opts.getWindow(tf)
        local subWin = opts.getSubWindow and opts.getSubWindow(tf) or nil
        local unitSeconds = opts.unitSeconds or 3600
        local unitLabel = opts.unitLabel or (unitSeconds == 1 and "/s" or (unitSeconds == 60 and "/m" or "/hr"))
        local clampZero = (opts.clampMinZero == nil) and true or opts.clampMinZero
        local fmtVal = opts.fmtVal or function(v)
            if v == math.huge then return "inf" end
            return F.ShortNumber(v, 1)
        end

        local snap = win and win:GetInspectData(unitSeconds, nil, subWin) or nil
        local b = ESFN.DataStore and ESFN.DataStore:GetBucket(tf) or {}
        local ci
        if opts.getCI then
            ci = opts.getCI(tf, ciLevel, snap)
        elseif win then
            if tf == "session" then
                ci = win:GetSessionHACRateCI(unitSeconds, ciLevel, clampZero)
            elseif tf == "alltime" or tf == "account" then
                ci = nil
            else
                ci = win:GetHACRateCI(unitSeconds, ciLevel, clampZero, subWin)
            end
        end

        local inputs = opts.getInputs and opts.getInputs(tf, b, snap) or {}
        if snap then
            inputs[#inputs + 1] = {
                label = string.format("Fine-Tick Window (%ds, %ds ticks)", snap.windowSeconds, snap.bucketSeconds),
                value = string.format("Total = %s over %s (%d ticks)", fmtVal(snap.total), F.Duration(snap.elapsed), snap.bucketRates and #snap.bucketRates or 0),
            }
            if tf == "session" and snap.sessionHAC and snap.sessionHAC.n > 0 then
                inputs[#inputs + 1] = {
                    label = string.format("Session HAC Accumulator (%ds blocks)", snap.sessionHAC.blockSeconds),
                    value = string.format("n=%d completed blocks, mean=%s%s", snap.sessionHAC.n, fmtVal(snap.sessionHAC.mean), unitLabel),
                }
            elseif tf == "session" and snap.sessionWelford then
                inputs[#inputs + 1] = {
                    label = "Session Welford Accumulator",
                    value = string.format("n=%d completed buckets, mean=%s%s", snap.sessionWelford.n, fmtVal(snap.sessionWelford.mean), unitLabel),
                }
            end
        end

        local samples = nil
        if snap and snap.bucketRates and #snap.bucketRates > 0 and tf ~= "alltime" and tf ~= "account" then
            local raw = snap.bucketRates
            local vals = raw
            local labelSuffix = ""
            if #raw > 36 and win and win.GetSparklineBins then
                local bins = win:GetSparklineBins(unitSeconds, 12, subWin)
                vals = {}
                for i = 1, #bins do vals[i] = bins[i] end
                labelSuffix = string.format(" (12 summary bins from %d ticks)", #raw)
            end
            samples = {
                label = string.format("%ds Tick Rates (%s)%s", snap.bucketSeconds, unitLabel, labelSuffix),
                values = vals,
                fmtVal = fmtVal,
            }
        end

        return {
            formula = opts.formula or ("Rate = Total / Elapsed × " .. tostring(unitSeconds) .. "s  (Newey-West HAC / Circular Block BCa)"),
            inputs = inputs,
            samples = samples,
            ci = ci,
            fmtVal = fmtVal,
            notes = opts.notes,
        }
    end
end

-- Helper to build inspect providers for Wilson Score proportion metrics (k successes / n trials).
function Registry.MakeWilsonInspect(opts)
    return function(tf, ciLevel)
        local b = ESFN.DataStore and ESFN.DataStore:GetBucket(tf) or {}
        local k, n, extra = opts.getCounts(tf, b)
        k = k or 0
        n = n or 0
        local ci = ESFN.StatsMath.WilsonCI(k, n, ciLevel)
        local inputs = {
            { label = opts.kLabel or "Successes (k)", value = tostring(k) },
            { label = opts.nLabel or "Trials (n)", value = tostring(n) },
            { label = "Observed Rate (k / n)", value = n > 0 and string.format("%.2f%%", (k / n) * 100) or "0.00%" },
        }
        if extra then
            for i = 1, #extra do
                inputs[#inputs + 1] = extra[i]
            end
        end
        return {
            formula = opts.formula or "p = k / n  (Wilson Score Interval for binomial proportion)",
            inputs = inputs,
            ci = ci,
            fmtVal = function(v) return string.format("%.2f%%", (v or 0) * 100) end,
        }
    end
end
