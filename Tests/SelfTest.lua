local _, ESFN = ...
ESFN = ESFN or {}

local SelfTest = {}
ESFN.SelfTest = SelfTest

local function approxEqual(a, b, eps)
    eps = eps or 1e-3
    return math.abs((a or 0) - (b or 0)) <= eps
end

function SelfTest:RunAll()
    local passed, failed = 0, 0
    local failures = {}

    local function check(name, cond, detail)
        if cond then
            passed = passed + 1
        else
            failed = failed + 1
            table.insert(failures, name .. (detail and (": " .. tostring(detail)) or ""))
        end
    end

    -- 1. StatsMath: NormalCDF, NormalInvCDF, GetT, RateCI, BootstrapRateCI, WelfordRateCI, WilsonCI, RollMeanCI, ETACI
    local SM = ESFN.StatsMath
    check("NormalCDF(0) == 0.5", approxEqual(SM.NormalCDF(0), 0.5, 1e-5))
    check("NormalCDF(1.96) ~= 0.975", approxEqual(SM.NormalCDF(1.96), 0.975, 1e-3))
    check("NormalCDF(-1.96) ~= 0.025", approxEqual(SM.NormalCDF(-1.96), 0.025, 1e-3))
    check("NormalInvCDF round-trip (+1.96)", approxEqual(SM.NormalInvCDF(SM.NormalCDF(1.96)), 1.96, 1e-4))
    check("NormalInvCDF round-trip (-2.5)", approxEqual(SM.NormalInvCDF(SM.NormalCDF(-2.5)), -2.5, 1e-4))

    check("GetT(95, 2) ~= 4.3027", approxEqual(SM.GetT(95, 2), 4.30265, 1e-4))
    check("GetT(95, 5) ~= 2.5706", approxEqual(SM.GetT(95, 5), 2.57058, 1e-4))
    check("GetT(95, 100) ~= 1.9840", approxEqual(SM.GetT(95, 100), 1.98397, 1e-3))

    local sample5 = { 100, 110, 90, 105, 95 }
    local rci = SM.ParametricRateCI(sample5, 95, true)
    check("RateCI ready & student_t", rci.ready == true and rci.method == "student_t")
    check("RateCI mean == 100", approxEqual(rci.value, 100, 1e-3))
    local expectedTMargin = SM.GetT(95, 4) * (rci.std / math.sqrt(5))
    check("RateCI uses Student-t margin", approxEqual(rci.margin, expectedTMargin, 1e-3))
    check("RateCI wider than normal z at n=5", rci.margin > SM.GetZ(95) * (rci.std / math.sqrt(5)))

    -- Small-n bootstrap auto-falls back to Student's t for n < 8
    local bciSmall = SM.BootstrapRateCI({ 100, 120, 80, 110, 90 }, 95, true, 300)
    check("BootstrapRateCI falls back to Student-t for n<8", bciSmall.ready == true and bciSmall.method == "student_t_fallback")

    -- n >= 8 uses BCa bootstrap
    local bci = SM.BootstrapRateCI({ 100, 120, 80, 110, 90, 130, 70, 105, 95, 115 }, 95, true, 400)
    check("BootstrapRateCI uses BCa for n>=8", bci.ready == true and bci.method == "bootstrap_bca")
    check("BootstrapRateCI bounds surround mean", bci.low < bci.value and bci.high > bci.value)

    -- Zero-clamping marks clamped=true and updates margin
    local clampedCI = SM.ParametricRateCI({ 0, 0, 100, 0, 50 }, 95, true)
    check("Clamped RateCI sets low==0 and clamped==true", clampedCI.ready == true and clampedCI.low == 0 and clampedCI.clamped == true)
    check("Clamped RateCI margin matches half-width", approxEqual(clampedCI.margin, (clampedCI.high - clampedCI.low) * 0.5, 1e-4))

    local wci = SM.WilsonCI(25, 100, 95)
    check("WilsonCI ready & method", wci.ready == true and wci.method == "wilson")
    check("WilsonCI p == 0.25", approxEqual(wci.p, 0.25, 1e-4))
    check("WilsonCI bounds in (0.17, 0.35)", wci.low > 0.17 and wci.high < 0.35)

    local rollCI = SM.RollMeanCI(50.5, 10, 100, 95)
    check("RollMeanCI ready & discrete uniform", rollCI.ready == true and rollCI.method == "uniform_z" and rollCI.low < 50.5 and rollCI.high > 50.5)

    local eci = SM.ETACI(1000, { value = 1000, low = 800, high = 1200, n = 5, level = 95, ready = true })
    check("ETACI point == 3600s", approxEqual(eci.value, 3600, 1))
    check("ETACI fast < point < slow", eci.low < eci.value and eci.high > eci.value)

    local eciUnbounded = SM.ETACI(1000, { value = 500, low = 0, high = 1200, n = 5, level = 95, ready = true, clamped = true })
    check("ETACI unbounded high when rate low==0", eciUnbounded.ready == true and eciUnbounded.unboundedHigh == true and eciUnbounded.high == math.huge and eciUnbounded.low < eciUnbounded.value)

    -- 2. LuckMath: Poisson-Binomial Z, Uniform Roll Z, Stouffer Combine, Tiers
    local LM = ESFN.LuckMath
    local cz, cpct, cready = LM.PoissonBinomialZ(30, 20, 16, 100) -- (30-20)/sqrt(16) = +2.5
    check("PoissonBinomialZ == +2.5", cready and approxEqual(cz, 2.5, 1e-4))
    check("PoissonBinomialZ pct > 99%", cpct > 99.0)

    local rz, _, rready = LM.UniformRollZ(505, 10, 100) -- mean 50.5 -> Z == 0
    check("UniformRollZ(mean 50.5) == 0", rready and approxEqual(rz, 0, 1e-4))

    local sz, _, sready = LM.StoufferCombine({
        { z = 2.0, weight = 1, ready = true },
        { z = 2.0, weight = 1, ready = true },
    })
    check("StoufferCombine(2, 2) ~= 2.828", sready and approxEqual(sz, math.sqrt(8), 1e-3))
    local tier = LM.GetTier(2.5, true)
    check("GetTier(+2.5) == Blessed", tier == "Blessed")
    local tier2 = LM.GetTier(-2.5, true)
    check("GetTier(-2.5) == Cursed", tier2 == "Cursed")

    -- 3. ProbabilityMath: Streak, DropOdds, Ding, DeathBeforeDing, GroupRoll, NextCast
    local PM = ESFN.ProbabilityMath
    local sr = PM.StreakRarity(0.25, 3, true) -- 0.25^3 = 1/64
    check("StreakRarity(0.25, 3) == 1 in 64", approxEqual(sr.oneIn, 64, 0.01))

    local drop = PM.DropOdds(0.05, 50)
    check("DropOdds(5%, 50 kills) chanceByNow ~= 92.3%", approxEqual(drop.chanceByNow, 1 - (0.95 ^ 50), 1e-4))
    check("DropOdds(5%) kills50 == 14", drop.kills50 == 14)
    check("DropOdds(5%) kills90 == 45", drop.kills90 == 45)

    local pDie = PM.DeathBeforeDing(0.5, 2.0) -- 1 - exp(-1) ~= 0.6321
    check("DeathBeforeDing(0.5/h, 2h) ~= 0.6321", approxEqual(pDie, 1 - math.exp(-1), 1e-4))

    local nc = PM.NextCastOdds(0.2, 0.05, 3) -- 1 - 0.8^3 = 0.488
    check("NextCastOdds(20%, 3 casts) == 0.488", approxEqual(nc.atLeastOneCrit, 0.488, 1e-4))

    -- DingProbability bucket scaling: 60s bucket std is scaled down by sqrt(60/3600) vs 3600s bucket
    local pDing60 = PM.DingProbability(8000, 10000, 6000, 1.0, 60)
    local pDing3600 = PM.DingProbability(8000, 10000, 6000, 1.0, 3600)
    check("DingProbability scales bucket std properly", pDing60 > 0.99 and pDing3600 < 0.70)

    -- 4. RollingWindow: boundary trimming + O(1) session Welford
    local rw = ESFN.RollingWindow.New(300, 60)
    rw:Add(100, 65)   -- bucket 1 (nearly full: 55s remaining >= 30s)
    rw:Add(200, 125)  -- bucket 2
    rw:Add(300, 185)  -- bucket 3
    check("RollingWindow total == 600", rw:GetTotal(230) == 600)
    local rates = rw:GetBucketRates(3600, 235) -- bucket 3 is 55/60 elapsed -> included
    check("RollingWindow returns 3 bucket rates", #rates == 3)

    -- Partial first bucket (<50% covered) is excluded from GetBucketRates
    local rwPart = ESFN.RollingWindow.New(300, 60)
    rwPart:Add(50, 110)  -- bucket 1 has only 10s left (<30s) -> excluded
    rwPart:Add(100, 125) -- bucket 2
    rwPart:Add(200, 185) -- bucket 3
    rwPart:Add(300, 245) -- bucket 4
    local partRates = rwPart:GetBucketRates(3600, 295)
    check("RollingWindow excludes partial first bucket", #partRates == 3 and approxEqual(partRates[1], 6000, 1e-3))

    -- Session Welford matches exact SampleMeanStd across closed buckets including idle zero gaps
    local rwSess = ESFN.RollingWindow.New(180, 60)
    rwSess:Add(10, 60)  -- bucket 1 = 10
    rwSess:Add(20, 120) -- bucket 2 = 20
    -- bucket 3 = 0 (idle gap)
    rwSess:Add(50, 240) -- bucket 4 = 50
    local sessCI = rwSess:GetSessionRateCI(60, 95, true, 300) -- closes buckets 1, 2, 3, 4
    local expMean, expStd = SM.SampleMeanStd({ 10, 20, 0, 50 })
    check("Session Welford n==4", sessCI.ready == true and sessCI.n == 4 and sessCI.method == "session_student_t")
    check("Session Welford mean & std exact", approxEqual(sessCI.value, expMean, 1e-4) and approxEqual(sessCI.std, expStd, 1e-4))

    -- 5. Formatter: adaptive symmetric ± vs asymmetric [low-high]
    local F = ESFN.Formatter
    check("Formatter.ShortNumber(42500) == 42.5k", F.ShortNumber(42500, 1) == "42.5k")
    check("Formatter.Duration(3665) == 1h 1m", F.Duration(3665) == "1h 1m")
    check("Formatter.OneIn(412) == 1 in 412", F.OneIn(412) == "1 in 412")
    local wZero = SM.WilsonCI(0, 10, 95)
    local fmtZero = F.WithPercentCI(0, wZero, true, 1)
    check("Wilson at 0/10 formats asymmetrically as [0.0%–...]", fmtZero:find("%[0%.0%%") ~= nil and fmtZero:find("±") == nil, fmtZero)
    local fmtSym = F.WithRateCI(100, rci, true, "", 1)
    check("Symmetric RateCI formats with ±", fmtSym:find("±") ~= nil, fmtSym)
    local fmtEtaInf = F.WithDurationCI(7200, eciUnbounded, true)
    check("Unbounded ETACI formats with ∞", fmtEtaInf:find("∞") ~= nil and fmtEtaInf:find("%[") ~= nil, fmtEtaInf)

    -- 6. Serializer round-trip & checksum tamper detection
    local sample = {
        locked = true,
        ciLevel = 95,
        panels = {
            top = { name = "Top Bar", layout = "HORIZONTAL", metrics = { { id = "move.speed_pct", timeframe = "live" } } },
        },
    }
    local encoded = ESFN.Serializer.Export(sample)
    local decoded, err = ESFN.Serializer.Import(encoded)
    check("Serializer round-trip succeeds", decoded ~= nil and err == nil, err)
    check("Serializer preserves nested fields", decoded and decoded.panels.top.name == "Top Bar" and decoded.ciLevel == 95)

    local tampered = encoded:sub(1, -3) .. "AA"
    local badDec = ESFN.Serializer.Import(tampered)
    check("Serializer rejects tampered payload", badDec == nil)

    -- 7. v2 Sparkline normalization
    if ESFN.SparklineRenderer then
        local norm = ESFN.SparklineRenderer.Normalize({ 10, 20, 40 }, 5)
        check("SparklineRenderer pads to 5 bars", #norm == 5)
        check("SparklineRenderer normalizes max to 1.0", norm[1] == 0 and approxEqual(norm[5], 1.0, 1e-4))
    end

    -- 8. v2 Session History FIFO & Heatmap
    if ESFN.DataStore and ESFN.DataStore.ArchiveCurrentSession then
        local origHist = ESFN.DataStore.history
        ESFN.DataStore.history = {}
        for i = 1, 23 do
            ESFN.DataStore.session.elapsed = 120
            ESFN.DataStore.session._archivedThisRun = false
            ESFN.DataStore:ArchiveCurrentSession(true)
        end
        check("SessionHistory caps at 20 entries", #ESFN.DataStore.history == 20)
        ESFN.DataStore.history = origHist
        if ESFN.DataStore.charDB then ESFN.DataStore.charDB.sessionHistory = origHist end
    end

    -- 9. ProfileManager preset backup, undo, and ApplyPresetAsNew
    if ESFN.ProfileManager and ESFN.DataStore and ESFN.DataStore.globalDB then
        local pm = ESFN.ProfileManager
        local db = ESFN.DataStore.globalDB
        local origProfileName = pm.activeProfileName
        local origBackup = db.lastBackup

        local testName = "__SelfTestProfile"
        pm:CreateProfile(testName)
        pm.profile.panels["panel_top_bar"].name = "Custom Test Bar"

        pm:ApplyPreset("Gatherer")
        check("ApplyPreset saves undo backup", pm:CanUndoProfileChange() == true)
        check("ApplyPreset updates active profile", pm.profile.panels["panel_top_bar"].name == "Gatherer Bar")

        local undoOk, restoredName = pm:UndoProfileChange()
        check("UndoProfileChange succeeds", undoOk == true and restoredName == testName)
        check("UndoProfileChange restores previous panel name", pm.profile.panels["panel_top_bar"].name == "Custom Test Bar")
        check("UndoProfileChange clears backup", pm:CanUndoProfileChange() == false)

        local newPresetName = pm:ApplyPresetAsNew("PvP Hunter")
        check("ApplyPresetAsNew creates and switches profile", pm.activeProfileName == newPresetName and newPresetName ~= testName)
        check("ApplyPresetAsNew leaves previous profile intact", db.profiles[testName].panels["panel_top_bar"].name == "Custom Test Bar")

        local renamedName = "__SelfTestRenamed"
        pm:SwitchProfile(testName)
        local renameOk = pm:RenameProfile(testName, renamedName)
        check("RenameProfile succeeds and updates activeProfileName", renameOk == true and pm.activeProfileName == renamedName)
        check("RenameProfile removes old key", db.profiles[testName] == nil and db.profiles[renamedName] ~= nil)

        local defaultRenameOk = pm:RenameProfile("Default", "Nope")
        check("RenameProfile protects Default", defaultRenameOk == false)

        local newPanelId = pm:AddPanel("Temp Panel", "HORIZONTAL")
        check("AddPanel creates panel", type(newPanelId) == "string" and pm.profile.panels[newPanelId] ~= nil)
        local rpOk, rpRes = pm:RenamePanel(newPanelId, "  Renamed HUD Panel  ")
        check("RenamePanel trims and updates name", rpOk == true and rpRes == "Renamed HUD Panel" and pm.profile.panels[newPanelId].name == "Renamed HUD Panel")
        local rpEmptyOk = pm:RenamePanel(newPanelId, "   ")
        check("RenamePanel rejects empty name", rpEmptyOk == false and pm.profile.panels[newPanelId].name == "Renamed HUD Panel")
        local rpMissingOk = pm:RenamePanel("__missing_panel__", "Test")
        check("RenamePanel rejects missing panelId", rpMissingOk == false)
        local dupId = pm:DuplicatePanel(newPanelId)
        check("DuplicatePanel clones panel", type(dupId) == "string" and dupId ~= newPanelId and pm.profile.panels[dupId] ~= nil and pm.profile.panels[dupId].name == "Renamed HUD Panel (Copy)")
        pm.profile.panels[dupId].anchor.x = 123
        check("ResetPanelPosition centers anchor", pm:ResetPanelPosition(dupId) == true and pm.profile.panels[dupId].anchor.x == 0 and pm.profile.panels[dupId].anchor.y == 0)
        check("DeletePanel removes duplicated panel", pm:DeletePanel(dupId) == true and pm.profile.panels[dupId] == nil)
        check("DeletePanel removes panel", pm:DeletePanel(newPanelId) == true and pm.profile.panels[newPanelId] == nil)

        check("ValidateImport rejects invalid string", pm:ValidateImport("not-valid") == false)
        local expStr = pm:ExportActiveProfile()
        check("ValidateImport accepts valid exported profile", pm:ValidateImport(expStr) == true)

        pm:DeleteProfile(newPresetName)
        pm:DeleteProfile(renamedName)
        if origProfileName and db.profiles[origProfileName] then
            pm:SwitchProfile(origProfileName)
        end
        db.lastBackup = origBackup

        -- Validate all starter presets, metadata, and metric IDs
        local presetNames = pm.GetStarterPresetNames()
        check("GetStarterPresetNames has rich variety (>= 8)", type(presetNames) == "table" and #presetNames >= 8)
        local hasLeveling = false
        for _, pName in ipairs(presetNames) do
            if pName == "Leveling Sprint" then hasLeveling = true end
            local meta = pm.GetStarterPresetMeta and pm.GetStarterPresetMeta(pName)
            check("Preset has metadata & description: " .. pName, meta ~= nil and type(meta.desc) == "string" and meta.desc ~= "")
            local built = pm.CreatePresetProfile(pName)
            local enabledPanels = 0
            local allMetricsValid = true
            local missingMetric = nil
            if built and type(built.panels) == "table" then
                for _, pCfg in pairs(built.panels) do
                    if pCfg.enabled then enabledPanels = enabledPanels + 1 end
                    if type(pCfg.metrics) == "table" and ESFN.Metrics and ESFN.Metrics.Get then
                        for _, mCfg in ipairs(pCfg.metrics) do
                            if not ESFN.Metrics:Get(mCfg.id) then
                                allMetricsValid = false
                                missingMetric = mCfg.id
                            end
                        end
                    end
                end
            end
            check("Preset builds >= 1 enabled panel: " .. pName, enabledPanels >= 1)
            check("Preset metrics all registered: " .. pName, allMetricsValid, missingMetric)
        end
        check("Leveling Sprint preset exists", hasLeveling)
    end

    -- 11. Metric Inspection & CI Diagnostics
    local pDiag = SM.ParametricRateCI({ 100, 200, 300, 400 }, 95, true)
    check("ParametricRateCI exposes se/tCrit/df", pDiag.ready and pDiag.se and pDiag.se > 0 and pDiag.tCrit and pDiag.df == 3)
    local wDiag = SM.WilsonCI(25, 100, 95)
    check("WilsonCI exposes k/z/center/half", wDiag.ready and wDiag.k == 25 and wDiag.z and wDiag.center and wDiag.half)

    local rwDiagWin = ESFN.RollingWindow.New(120, 30)
    rwDiagWin:Add(300, 0)
    rwDiagWin:Add(600, 30)
    rwDiagWin:Add(900, 60)
    local snap = rwDiagWin:GetInspectData(1, 95)
    check("RollingWindow:GetInspectData returns buckets and Welford", snap and type(snap.bucketRates) == "table" and #snap.bucketRates >= 2 and snap.sessionWelford ~= nil)

    if ESFN.Metrics and ESFN.Metrics.Inspect then
        local inspDps = ESFN.Metrics:Inspect("combat.dps", "live", 95)
        check("Registry:Inspect(combat.dps) returns formula & inputs", inspDps and inspDps.formula ~= nil and type(inspDps.inputs) == "table" and #inspDps.inputs > 0)
        local inspCrit = ESFN.Metrics:Inspect("luck.crit", "session", 95)
        check("Registry:Inspect(luck.crit) returns CI steps", inspCrit and inspCrit.ciSteps ~= nil and #inspCrit.ciSteps >= 2)
        local inspGen = ESFN.Metrics:Inspect("combat.overkill", "session", 95)
        check("Registry:Inspect generic fallback works", inspGen and inspGen.isGenericFallback == true and type(inspGen.inputs) == "table")
        if ESFN.MetricInspector and ESFN.MetricInspector.FormatPlainText then
            local plain = ESFN.MetricInspector:FormatPlainText(inspDps)
            check("MetricInspector:FormatPlainText strips colors", type(plain) == "string" and #plain > 20 and not plain:find("|c"))
        end
    end

    -- 12. Hybrid EventStream, Renewal Delta/BCa, Compound-Poisson, Newey-West HAC & Block Bootstrap
    if ESFN.EventStream then
        -- Multi-horizon single stream (5m / 15m / 60m)
        local es = ESFN.EventStream.New(3600, 1.5)
        es:Add(100, 100)   -- 3500s ago at now=3600 (only in 60m)
        es:Add(200, 2900)  -- 700s ago (in 15m & 60m)
        es:Add(300, 3500)  -- 100s ago (in 5m, 15m & 60m)
        check("EventStream 5m total == 300", es:GetTotal(300, 3600) == 300)
        check("EventStream 15m total == 500", es:GetTotal(900, 3600) == 500)
        check("EventStream 60m total == 600", es:GetTotal(3600, 3600) == 600)

        -- Micro-burst coalescing (1.5s merges AoE kills into 1 burst while preserving raw total)
        local esAoe = ESFN.EventStream.New(900, 1.5)
        esAoe:Add(1, 10.0)
        esAoe:Add(1, 10.2)
        esAoe:Add(1, 10.4)
        esAoe:Add(1, 10.6)
        esAoe:Add(1, 10.8)
        local _, fbAoe, _, rawCntAoe, burstCntAoe = esAoe:GetRenewalPairs(900, 12.0)
        check("EventStream 1.5s coalesces 5 AoE kills into 1 burst", rawCntAoe == 5 and burstCntAoe == 1 and esAoe:GetTotal(900, 12.0) == 5 and fbAoe[1] == 5)

        local esRaw = ESFN.EventStream.New(900, 0)
        for i = 1, 5 do esRaw:Add(1, 10 + i * 0.5) end
        local _, _, _, rawCnt0, burstCnt0 = esRaw:GetRenewalPairs(900, 14)
        check("EventStream 0s keeps 5 bursts separate", rawCnt0 == 5 and burstCnt0 == 5)

        -- Live trailing idle gap right-censoring
        local esIdle = ESFN.EventStream.New(900, 1.5)
        esIdle:Add(100, 100)
        esIdle:Add(100, 115)
        esIdle:Add(100, 130)
        esIdle:Add(100, 145)
        local ciActive = esIdle:GetRateCI(3600, 95, true, 900, 150) -- tailGap = 5s <= meanDt (15s)
        local ciAfterIdle = esIdle:GetRateCI(3600, 95, true, 900, 265) -- tailGap = 120s >> 15s
        check("EventStream active steady cadence has tight CI", ciActive.ready and approxEqual(ciActive.value, 24000, 1) and ciActive.se < 1)
        check("EventStream overdue idle gap lowers mean & widens CI", ciAfterIdle.ready and ciAfterIdle.value < ciActive.value and ciAfterIdle.se > 1000)

        -- O(1) Session Bivariate Welford matches batch RenewalDeltaCI
        local esSess = ESFN.EventStream.New(3600, 1.5)
        local tCursor = 100
        local testPairs = { { dt = 10, val = 100 }, { dt = 20, val = 180 }, { dt = 15, val = 160 }, { dt = 25, val = 240 } }
        esSess:Add(50, tCursor) -- anchor burst
        for i = 1, #testPairs do
            tCursor = tCursor + testPairs[i].dt
            esSess:Add(testPairs[i].val, tCursor)
        end
        local sessRenCI = esSess:GetSessionRateCI(3600, 95, true, tCursor + 2) -- closes all bursts, tailGap=2s not overdue
        local batchRenCI = SM.RenewalDeltaCI(testPairs, 3600, 95, true)
        check("Session Bivariate Welford matches batch RenewalDeltaCI", sessRenCI.ready and sessRenCI.method == "session_renewal_delta" and approxEqual(sessRenCI.value, batchRenCI.value, 1e-3) and approxEqual(sessRenCI.se, batchRenCI.se, 1e-3))

        -- 12-bar sparkline binning
        local spk = esSess:GetSparklineBins(3600, 12, 300, tCursor + 2)
        check("EventStream GetSparklineBins returns 12 bars", #spk == 12)
    end

    -- Renewal covariance cancellation & sparse Compound-Poisson fallback
    local covPairs = { { dt = 10, val = 100 }, { dt = 20, val = 200 }, { dt = 30, val = 300 }, { dt = 40, val = 400 } }
    local covCI = SM.RenewalDeltaCI(covPairs, 3600, 95, true)
    check("RenewalDeltaCI positive covariance cancels rate variance", covCI.ready and approxEqual(covCI.value, 36000, 1) and covCI.se < 1e-3)

    local burstyPairs = { { dt = 2, val = 100 }, { dt = 28, val = 100 }, { dt = 2, val = 100 }, { dt = 28, val = 100 } }
    local burstyCI = SM.RenewalDeltaCI(burstyPairs, 3600, 95, true)
    check("RenewalDeltaCI widens for bursty inter-arrival intervals", burstyCI.ready and burstyCI.se > 5000)

    local sparseCI = SM.RenewalDeltaCI({ { dt = 15, val = 100 } }, 3600, 95, true, { 100, 100 }, 30)
    check("RenewalDeltaCI falls back to Compound Poisson for n=2", sparseCI.ready and sparseCI.method == "compound_poisson" and sparseCI.se > 0)

    -- Renewal Pairs BCa Bootstrap (n >= 8) and small-n fallback
    local bootPairs = {
        { dt = 10, val = 110 }, { dt = 14, val = 130 }, { dt = 9, val = 95 }, { dt = 18, val = 160 },
        { dt = 12, val = 120 }, { dt = 20, val = 190 }, { dt = 11, val = 105 }, { dt = 15, val = 150 },
    }
    local rBootCI = SM.RenewalBootstrapRateCI(bootPairs, 3600, 95, true, 300)
    check("RenewalBootstrapRateCI uses renewal_bootstrap_bca for n>=8", rBootCI.ready and rBootCI.method == "renewal_bootstrap_bca" and rBootCI.low < rBootCI.value and rBootCI.high > rBootCI.value)
    local rBootSmall = SM.RenewalBootstrapRateCI({ bootPairs[1], bootPairs[2], bootPairs[3], bootPairs[4] }, 3600, 95, true, 300)
    check("RenewalBootstrapRateCI falls back to renewal_delta_fallback for n<8", rBootSmall.ready and rBootSmall.method == "renewal_delta_fallback")

    -- Newey-West HAC: positive autocorrelation widens CI (VIF > 1), negative alternation tightens CI (VIF < 1)
    local posCorr = { 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40 }
    local hacPos = SM.HACParametricRateCI(posCorr, 5, 95, true)
    local iidPos = SM.ParametricRateCI(posCorr, 95, true)
    check("HAC widens positively autocorrelated series (VIF > 1.2)", hacPos.ready and hacPos.method == "hac_t" and hacPos.vif > 1.2 and hacPos.se > iidPos.se)

    local altCast = { 0, 0, 300, 0, 0, 300, 0, 0, 300, 0, 0, 300, 0, 0, 300, 0, 0, 300 }
    local hacAlt = SM.HACParametricRateCI(altCast, 1, 95, true)
    check("HAC tightens negatively autocorrelated spell-cast series (VIF < 1)", hacAlt.ready and hacAlt.vif < 1.0)

    -- Circular Block BCa Bootstrap (prefix-sum accelerated)
    local blkBoot = SM.BlockBootstrapRateCI(posCorr, 5, 95, true, 300)
    check("BlockBootstrapRateCI uses block_bootstrap_bca with blockLen>=2", blkBoot.ready and blkBoot.method == "block_bootstrap_bca" and blkBoot.blockLen >= 2 and blkBoot.low < blkBoot.value and blkBoot.high > blkBoot.value)

    -- Bucket-invariant DingProbability using hourlyStd
    local pDingH1 = PM.DingProbability(8000, 10000, 99999, 1.0, 60, 1000)
    local pDingH2 = PM.DingProbability(8000, 10000, 1, 1.0, 3600, 1000)
    check("DingProbability hourlyStd is bucket-size invariant", approxEqual(pDingH1, pDingH2, 1e-6) and pDingH1 > 0.95)

    -- CombatEngine per-fight Session Renewal CI aligns with combatTime (not wall-clock idle time)
    if ESFN.CombatEngine and ESFN.CombatEngine.RecordFightSample and ESFN.CombatEngine.GetSessionCombatCI then
        local origRenew = ESFN.CombatEngine.sessionFightRenewal
        ESFN.CombatEngine.sessionFightRenewal = {
            dps = { n = 0, meanX = 0, meanT = 0, m2X = 0, m2T = 0, coM2XT = 0, sumX = 0, sumX2 = 0, totalT = 0 },
            hps = { n = 0, meanX = 0, meanT = 0, m2X = 0, m2T = 0, coM2XT = 0, sumX = 0, sumX2 = 0, totalT = 0 },
            dtps = { n = 0, meanX = 0, meanT = 0, m2X = 0, m2T = 0, coM2XT = 0, sumX = 0, sumX2 = 0, totalT = 0 },
        }
        ESFN.CombatEngine:RecordFightSample("dps", 10, 1000)
        ESFN.CombatEngine:RecordFightSample("dps", 20, 2200)
        ESFN.CombatEngine:RecordFightSample("dps", 15, 1350)
        local fci = ESFN.CombatEngine:GetSessionCombatCI("dps", 95)
        check("CombatEngine session fight Renewal CI centers on damage/combatTime", fci.ready and fci.method == "session_renewal_delta" and approxEqual(fci.value, 4550 / 45, 0.1))
        ESFN.CombatEngine.sessionFightRenewal = origRenew
    end

    -- MetricInspector sanity on new EventStream, FineTick, and fixed move.speed_avg metrics
    if ESFN.Metrics and ESFN.Metrics.Inspect then
        local inspXp = ESFN.Metrics:Inspect("xp.per_hour", "rolling15m", 95)
        check("Registry:Inspect(xp.per_hour) works on EventStream", inspXp and inspXp.formula and #inspXp.inputs > 0)
        local inspGold = ESFN.Metrics:Inspect("econ.gold_per_hour", "rolling5m", 95)
        check("Registry:Inspect(econ.gold_per_hour) works on 5s FineTick", inspGold and inspGold.formula and #inspGold.inputs > 0)
        local inspSpd = ESFN.Metrics:Inspect("move.speed_avg", "rolling5m", 95)
        check("Registry:Inspect(move.speed_avg) works without errors", inspSpd and inspSpd.formula and #inspSpd.inputs > 0)
    end

    -- Custom Time Window lifecycle & Metrics:Evaluate overrideTf
    if ESFN.DataStore and ESFN.DataStore.StartCustomWindow then
        local ds = ESFN.DataStore
        local prevCW = ds.charDB and ds.charDB.customWindow
        local prevKillsSession = ds.session and ds.session.kills or 0
        local prevKillsLifetime = ds.lifetime and ds.lifetime.kills or 0
        local prevKillsAccount = ds.account and ds.account.kills or 0

        ds:ResetCustomWindow()
        check("Custom window starts inactive with 0 kills", not ds:IsCustomWindowActive() and (ds:GetBucket("custom").kills or 0) == 0)

        ds:StartCustomWindow()
        check("StartCustomWindow activates recording", ds:IsCustomWindowActive())
        ds:AddScalar("kills", 3)
        ds:AddScalar("elapsed", 36)
        ds:AddMapCount("mobsKilled", "Test Kobold", 3)
        check("AddScalar writes to custom while active", (ds:GetBucket("custom").kills or 0) == 3 and (ds:GetBucket("custom").mobsKilled["Test Kobold"] or 0) == 3)

        ds:StopCustomWindow()
        check("StopCustomWindow stops recording and preserves data", not ds:IsCustomWindowActive() and (ds:GetBucket("custom").kills or 0) == 3)
        ds:AddScalar("kills", 5)
        check("AddScalar does not write to custom when stopped", (ds:GetBucket("custom").kills or 0) == 3)

        if ESFN.Metrics and ESFN.Metrics.Evaluate then
            local slot = { id = "grind.kills_per_hour", timeframe = "live", labelMode = "none" }
            local customTxt = ESFN.Metrics:Evaluate(slot, "custom")
            check("Metrics:Evaluate(slot, 'custom') uses override without mutating slot", slot.timeframe == "live" and type(customTxt) == "string" and customTxt ~= "ERR")
        end

        -- Window badge tags & duplicate detection
        if ESFN.Metrics and ESFN.Metrics.FormatWindowBadge and ESFN.Metrics.ComputeDuplicateWindowIds then
            local expectedTfs = { "live", "rolling5m", "rolling15m", "rolling60m", "session", "custom", "alltime" }
            local allBadgesOk = true
            for _, tfKey in ipairs(expectedTfs) do
                local b = ESFN.Metrics:FormatWindowBadge(tfKey)
                if type(b) ~= "string" or b == "" or not b:find("%[.-%]") then
                    allBadgesOk = false
                end
            end
            check("Metrics:FormatWindowBadge returns tags for all 7 timeframes", allBadgesOk)

            local dupDiff = ESFN.Metrics:ComputeDuplicateWindowIds({
                { id = "xp.per_hour", timeframe = "rolling5m", label = "XP A" },
                { id = "xp.per_hour", timeframe = "session", label = "XP B" },
                { id = "combat.dps", timeframe = "live" },
            })
            check("ComputeDuplicateWindowIds flags duplicate id with distinct timeframes (ignores custom labels)", dupDiff["xp.per_hour"] == true and not dupDiff["combat.dps"])

            local dupSame = ESFN.Metrics:ComputeDuplicateWindowIds({
                { id = "xp.per_hour", timeframe = "session" },
                { id = "xp.per_hour", timeframe = "session" },
            })
            check("ComputeDuplicateWindowIds ignores duplicate id with identical timeframes", not dupSame["xp.per_hour"])

            local labeledTxt = ESFN.Metrics:Evaluate({ id = "xp.per_hour", timeframe = "rolling5m", label = "XP/h" }, nil, { showWindowBadge = true })
            check("Evaluate inserts badge between label and colon", labeledTxt:find("XP/h") ~= nil and labeledTxt:find("%[5m%]") ~= nil and labeledTxt:find(":|r ") ~= nil)

            local noLblTxt = ESFN.Metrics:Evaluate({ id = "xp.per_hour", timeframe = "rolling5m", labelMode = "none" }, nil, { showWindowBadge = true })
            check("Evaluate prefixes badge when labelMode is none", noLblTxt:find("%[5m%]") ~= nil)

            local ovTxt = ESFN.Metrics:Evaluate({ id = "xp.per_hour", timeframe = "rolling5m", label = "XP/h" }, "session", { showWindowBadge = true })
            check("Evaluate hides slot badge when overrideTf is active", ovTxt:find("%[5m%]") == nil and ovTxt:find("%[S%]") == nil)

            local defaultTxt = ESFN.Metrics:Evaluate({ id = "xp.per_hour", timeframe = "rolling5m", label = "XP/h" })
            check("Evaluate omits badge by default without opts", defaultTxt:find("%[5m%]") == nil)
        end

        -- Restore original customWindow and test counters
        if ds.session then ds.session.kills = prevKillsSession; if ds.session.mobsKilled then ds.session.mobsKilled["Test Kobold"] = nil end end
        if ds.lifetime then ds.lifetime.kills = prevKillsLifetime; if ds.lifetime.mobsKilled then ds.lifetime.mobsKilled["Test Kobold"] = nil end end
        if ds.account then ds.account.kills = prevKillsAccount; if ds.account.mobsKilled then ds.account.mobsKilled["Test Kobold"] = nil end end
        if ds.charDB then
            ds.charDB.customWindow = prevCW
            ds.customWindow = prevCW
            ds.custom = prevCW and prevCW.bucket or nil
        end
    end

    -- EWMA (exponential weighting) & reload persistence round-trip tests
    do
        local rwEwma = ESFN.RollingWindow.New(3600, 5, 30)
        rwEwma:Add(100, 100)
        rwEwma:Add(100, 400)
        local rFlat = rwEwma:GetRate(3600, 405, 3600)
        local rExp = rwEwma:GetExponentialRate(3600, 45, 405)
        check("RollingWindow EWMA reacts strongly to recent burst", rExp > rFlat * 1.5, string.format("exp=%.1f flat=%.1f", rExp, rFlat))
        local rExpLater = rwEwma:GetExponentialRate(3600, 45, 450)
        check("RollingWindow EWMA decays over one half-life", rExpLater < rExp * 0.65 and rExpLater > rExp * 0.35, string.format("later=%.1f init=%.1f", rExpLater, rExp))

        local rwSnap = rwEwma:Serialize(405)
        local rwRestored = ESFN.RollingWindow.New(3600, 5, 30)
        rwRestored:Restore(rwSnap, 1005, 5) -- simulated reload 5s later with new GetTime base
        check("RollingWindow Serialize/Restore preserves total", approxEqual(rwRestored:GetTotal(1005, 3600), 200, 1e-4))
        check("RollingWindow Serialize/Restore preserves sessionWelford count", rwRestored.sessionWelford.n > 0 and rwRestored.sessionWelford.n == rwEwma.sessionWelford.n)

        local esEwma = ESFN.EventStream.New(3600, 0)
        esEwma:Add(50, 100)
        esEwma:Add(50, 400)
        local eFlat = esEwma:GetRate(3600, 405, 3600)
        local eExp = esEwma:GetExponentialRate(3600, 45, 405)
        check("EventStream EWMA reacts strongly to recent burst", eExp > eFlat * 1.5, string.format("exp=%.1f flat=%.1f", eExp, eFlat))
        local eExpLater = esEwma:GetExponentialRate(3600, 45, 450)
        check("EventStream EWMA decays over one half-life", eExpLater < eExp * 0.65 and eExpLater > eExp * 0.35, string.format("later=%.1f init=%.1f", eExpLater, eExp))

        local esSnap = esEwma:Serialize(405)
        local esRestored = ESFN.EventStream.New(3600, 0)
        esRestored:Restore(esSnap, 2005, 5)
        check("EventStream Serialize/Restore preserves total", approxEqual(esRestored:GetTotal(3600, 2005), 100, 1e-4))
        check("EventStream Serialize/Restore shifts timestamps by wallDelta", approxEqual(esRestored.rawT[esRestored.rawTail], 1995, 1e-4))

        if ESFN.LevelingEconomyEngine and ESFN.LevelingEconomyEngine.xpStream and ESFN.DataStore and ESFN.DataStore.SaveRunningState then
            local le = ESFN.LevelingEconomyEngine
            local ds = ESFN.DataStore
            local prevRS = ds.charDB and ds.charDB.runningState
            local now = GetTime and GetTime() or 1000
            le.xpStream:Add(123, now)
            ds:SaveRunningState()
            local savedXP = le.xpStream:GetTotal(3600, now)
            le:ResetRolling()
            check("ResetRolling clears xpStream before restore", le.xpStream:GetTotal(3600, now) == 0)
            ds:RestoreRunningState()
            check("DataStore Save/RestoreRunningState survives reload", le.xpStream:GetTotal(3600, now) >= savedXP and savedXP >= 123)
            -- Stale (>300s) state should be skipped and cleared
            if ds.charDB and ds.charDB.runningState then
                ds.charDB.runningState.savedAt = (time and time() or 0) - 600
                le:ResetRolling()
                ds:RestoreRunningState()
                check("RestoreRunningState ignores stale >5m state", ds.charDB.runningState == nil and le.xpStream:GetTotal(3600, now) == 0)
                ds.charDB.runningState = prevRS
            end
        end
    end

    -- APM auto-action spell filtering (wand Shoot, Auto Shot, melee Attack)
    if ESFN.CombatEngine and ESFN.CombatEngine.IsAutoActionSpell then
        local ce = ESFN.CombatEngine
        check("IsAutoActionSpell detects Wand Shoot (5019)", ce:IsAutoActionSpell(5019) == true)
        check("IsAutoActionSpell detects Auto Shot (75)", ce:IsAutoActionSpell(75) == true)
        check("IsAutoActionSpell detects Melee Attack (6603)", ce:IsAutoActionSpell(6603) == true)
        check("IsAutoActionSpell allows manual spell (133 Fireball)", ce:IsAutoActionSpell(133) == false)

        if ESFN.DataStore and ESFN.DataStore.session and ESFN.EventBus and ESFN.EventBus.Fire then
            local origCount = ESFN.DataStore.session.actionsCount or 0
            local origLastSpell = ce._lastSpellName
            local origGcdEnd = ce.gcdEndTime
            ESFN.EventBus:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 5019)
            ESFN.EventBus:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 75)
            ESFN.EventBus:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", 6603)
            check("UNIT_SPELLCAST_SUCCEEDED ignores auto spells for APM actionsCount", (ESFN.DataStore.session.actionsCount or 0) == origCount)
            ce._lastSpellName = origLastSpell
            ce.gcdEndTime = origGcdEnd
        end
    end

    -- Pinned Session Mode (playtime-only cross-logout persistence) & Full-Snapshot Archive Viewer
    if ESFN.DataStore and ESFN.DataStore.SetSessionPinned then
        local ds = ESFN.DataStore
        local origPinned = ds:IsSessionPinned()
        local origSession = ds.charDB and ds.charDB.session
        local origHist = ds.history
        local origLastSaved = ds.charDB and ds.charDB.lastSavedAt
        local origRS = ds.charDB and ds.charDB.runningState
        local origCW = ds.charDB and ds.charDB.customWindow
        local origActiveArch = ds.activeArchiveId

        -- Isolate history & session for clean testing
        ds.history = {}
        if ds.charDB then ds.charDB.sessionHistory = ds.history end
        ds:SetSessionPinned(true)
        check("SetSessionPinned(true) persists in charDB", ds:IsSessionPinned() == true and ds.charDB.sessionPinned == true)

        -- Simulate 2-hour (7200s) logout while pinned: session must NOT reset
        ds.session.elapsed = 1800
        ds.session.kills = 42
        ds.session.xpGained = 24000
        ds.session.mobsKilled = ds.session.mobsKilled or {}
        ds.session.mobsKilled["Test Orc"] = 42
        ds.charDB.lastSavedAt = (time and time() or 10000) - 7200
        ds:OnEnteringWorld(true, false)
        check("Pinned Session survives 2h logout without resetting", ds.session.elapsed == 1800 and ds.session.kills == 42)

        -- Simulate SaveRunningState + 2h logout + RestoreRunningState while pinned
        if ESFN.LevelingEconomyEngine and ESFN.CombatEngine and ESFN.MovementEngine then
            local le = ESFN.LevelingEconomyEngine
            local ce = ESFN.CombatEngine
            local me = ESFN.MovementEngine
            local now = GetTime and GetTime() or 5000
            le.xpStream:Reset()
            le.xpStream:Add(500, now - 120)
            le.xpStream:Add(600, now - 60)
            le.xpStream:Add(700, now - 10)
            le.xpStream:FlushSession(now)
            le.goldWin:Reset()
            le.goldWin:Add(1000, now - 120)
            le.goldWin:Add(2000, now - 60)
            le.goldWin:FlushSessionWelford(now)
            ce:RecordFightSample("dps", 20, 4000)
            me.movingSpeedHAC = { n = 4, sum = 28, sumSq = 196, sumLag1 = 147, sumLag2 = 98, prev1 = 7, prev2 = 7, bucketIdx = nil, bucketDist = 0, bucketTime = 0 }

            ds:SaveRunningState()
            ds.charDB.runningState.savedAt = (time and time() or 10000) - 7200
            le:ResetRolling()
            ce:ResetRolling()
            me:ResetRolling()
            ds:RestoreRunningState()

            check("Pinned 2h restore expires short rolling xpStream", le.xpStream:GetTotal(3600, now) == 0)
            check("Pinned 2h restore preserves sessionRenewal without tailGap", le.xpStream.sessionRenewal.n >= 1 and le.xpStream.sessionRenewal.lastSealedTime == nil)
            check("Pinned 2h restore preserves RollingWindow sessionHAC with paused lag", le.goldWin.sessionHAC.n >= 1 and le.goldWin.sessionHAC.prev1 == nil and le.goldWin.sessionHAC.nextBlockIdx == nil)
            check("Pinned 2h restore preserves CombatEngine sessionFightRenewal", ce.sessionFightRenewal.dps.n >= 1)
            check("Pinned 2h restore preserves MovementEngine movingSpeedHAC with paused lag", me.movingSpeedHAC.n == 4 and me.movingSpeedHAC.prev1 == nil)
        end

        -- Archive & Reset with custom name while pinned
        local archived = ds:ResetSession({ name = "Level 40-45" })
        check("ResetSession archives full pinned snapshot with name",
            archived ~= nil and archived.name == "Level 40-45" and archived.kind == "pinned" and archived.protected == true
            and type(archived.bucket) == "table" and archived.bucket.kills == 42 and archived.bucket.mobsKilled["Test Orc"] == 42)
        check("ResetSession clears live session and keeps Pin Session ON", ds.session.kills == 0 and ds.session.elapsed == 0 and ds:IsSessionPinned() == true)

        -- Mutating live session must not mutate archived snapshot
        ds.session.kills = 999
        check("Archived bucket is immutable deep copy", archived.bucket.kills == 42)

        -- Protected retention: 25 auto archives must NOT evict protected pinned archive
        ds:SetSessionPinned(false)
        for i = 1, 25 do
            ds.session.elapsed = 120
            ds.session._archivedThisRun = false
            ds:ArchiveCurrentSession(true, { kind = "auto", protected = false })
        end
        local foundProtected = ds:FindHistoryEntry(archived.sessionId)
        local autoCount = #ds:GetHistory("auto")
        check("Protected archive survives 25 auto-session archives", foundProtected ~= nil and autoCount == 20)

        -- Unpinned 2h logout resets session normally
        ds.session.elapsed = 300
        ds.session.kills = 15
        ds.charDB.lastSavedAt = (time and time() or 10000) - 7200
        ds:OnEnteringWorld(true, false)
        check("Unpinned Session still resets after 2h logout", ds.session.kills == 0 and ds.session.elapsed == 0)

        -- Archive Custom Window
        ds:ResetCustomWindow()
        ds:StartCustomWindow()
        ds.custom.elapsed = 600
        ds.custom.kills = 18
        ds.custom.xpGained = 9000
        ds:StopCustomWindow()
        local cwEntry = ds:ArchiveCustomWindow("SM Armory Run")
        check("ArchiveCustomWindow saves protected kind='custom' snapshot",
            cwEntry ~= nil and cwEntry.kind == "custom" and cwEntry.protected == true and cwEntry.name == "SM Armory Run" and cwEntry.bucket.kills == 18)

        -- Interactive Archive Viewer via GetBucket("archive") & Metrics:Evaluate
        ds:SetActiveArchive(archived.sessionId)
        local archBucket = ds:GetBucket("archive")
        check("GetBucket('archive') returns active archived bucket", archBucket and archBucket.kills == 42 and archBucket.mobsKilled["Test Orc"] == 42)
        if ESFN.Metrics and ESFN.Metrics.Evaluate then
            local mobTxt = ESFN.Metrics:Evaluate({ id = "grind.top_mob", timeframe = "archive", labelMode = "none" })
            check("Metrics:Evaluate works against 'archive' timeframe", type(mobTxt) == "string" and mobTxt:find("Test Orc", 1, true) ~= nil, mobTxt)
        end

        -- Rename & Delete archive entries
        check("RenameHistoryEntry updates name", ds:RenameHistoryEntry(archived.sessionId, "Renamed Grind") and archived.name == "Renamed Grind")
        check("DeleteHistoryEntry removes entry and clears activeArchiveId", ds:DeleteHistoryEntry(archived.sessionId) and ds:FindHistoryEntry(archived.sessionId) == nil and ds.activeArchiveId == nil)

        -- Restore original DB state cleanly
        if ds.charDB then
            ds.charDB.sessionPinned = origPinned
            ds.charDB.session = origSession
            ds.session = origSession
            ds.charDB.sessionHistory = origHist
            ds.history = origHist
            ds.charDB.lastSavedAt = origLastSaved
            ds.charDB.runningState = origRS
            ds.charDB.customWindow = origCW
            ds.customWindow = origCW
            ds.custom = origCW and origCW.bucket or nil
        end
        ds.activeArchiveId = origActiveArch
        ds:_SyncWriteBuckets()
    end

    local summary = string.format("SelfTest complete: |cff00ff00%d passed|r, |cffff4444%d failed|r.", passed, failed)
    if ESFN.Print then ESFN:Print(summary) else print(summary) end
    for i = 1, #failures do
        local msg = "  FAIL: " .. failures[i]
        if ESFN.Print then ESFN:Print("|cffff4444" .. msg .. "|r") else print(msg) end
    end
    return failed == 0
end
