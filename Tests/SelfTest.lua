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
    end

    local summary = string.format("SelfTest complete: |cff00ff00%d passed|r, |cffff4444%d failed|r.", passed, failed)
    if ESFN.Print then ESFN:Print(summary) else print(summary) end
    for i = 1, #failures do
        local msg = "  FAIL: " .. failures[i]
        if ESFN.Print then ESFN:Print("|cffff4444" .. msg .. "|r") else print(msg) end
    end
    return failed == 0
end
