local _, ESFN = ...

local Dashboard = {}
ESFN.Dashboard = Dashboard

local TABS = {
    { id = "overview", label = "Overview" },
    { id = "movement", label = "Movement" },
    { id = "mobs",     label = "Mobs & XP" },
    { id = "spells",   label = "Combat & PvP" },
    { id = "luck",     label = "Luck & Probs" },
    { id = "economy",  label = "Econ & Prof" },
    { id = "history",  label = "History" },
    { id = "heatmap",  label = "Heatmap" },
    { id = "account",  label = "Account" },
}

local function styleDarkPanel(f)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.95)
        f:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
    end
end

local function makeButton(parent, label, w, h, onClick, opts)
    return ESFN.CreateStyledButton(parent, label, w, h, onClick, opts)
end

function Dashboard:Init()
    self.activeTab = "overview"
    self.activeTimeframe = "session"
    self.frame = nil

    if ESFN.DataStore and ESFN.DataStore.OnCustomWindowChanged then
        ESFN.DataStore:OnCustomWindowChanged(function()
            self:Refresh()
        end)
    end
end

function Dashboard:CreateFrame()
    if self.frame then return self.frame end

    local f = ESFN.CreateBackdropFrame("Frame", "ESFN_DashboardFrame", UIParent)
    f:SetSize(740, 520)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if UISpecialFrames then table.insert(UISpecialFrames, "ESFN_DashboardFrame") end
    styleDarkPanel(f)

    -- Title bar
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("|cff00d4ffEverything Stats For Nerds|r — Dashboard")

    local closeBtn = makeButton(f, "X", 24, 22, function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -10)

    local configBtn = makeButton(f, "Customize HUD", 105, 22, function()
        f:Hide()
        if ESFN.OptionsFrame then
            local of = ESFN.OptionsFrame:CreateFrame()
            of:Show()
            ESFN.OptionsFrame:Refresh()
        end
    end)
    configBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)

    local ciBtn = makeButton(f, "CI: ON (95%)", 95, 22, function()
        local pm = ESFN.ProfileManager
        pm:SetShowCI(not pm:GetShowCI())
        self:Refresh()
    end)
    ciBtn:SetPoint("RIGHT", configBtn, "LEFT", -6, 0)
    f.ciBtn = ciBtn

    local resetBtn = makeButton(f, "Reset Session", 92, 22, function()
        self:ShowResetConfirmModal()
    end, { style = "danger" })
    resetBtn:SetPoint("RIGHT", ciBtn, "LEFT", -6, 0)

    local inspectBtn = makeButton(f, "Inspect", 68, 22, function()
        if ESFN.MetricInspector then
            ESFN.MetricInspector:Open(nil, self.activeTimeframe)
        end
    end)
    inspectBtn:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)

    -- Timeframe bar
    f.tfButtons = {}
    local tfs = {
        { id = "session", label = "Session" },
        { id = "custom",  label = "Custom Window" },
        { id = "alltime", label = "All-Time (Char)" },
        { id = "account", label = "Account-Wide" },
    }
    for i, tf in ipairs(tfs) do
        local tb = makeButton(f, tf.label, 102, 20, function()
            self.activeTimeframe = tf.id
            self:Refresh()
        end)
        tb:SetPoint("TOPLEFT", 14 + (i - 1) * 108, -40)
        f.tfButtons[tf.id] = tb
    end

    local winResetBtn = makeButton(f, "Reset Win", 74, 20, function()
        if ESFN.DataStore then
            ESFN.DataStore:ResetCustomWindow()
        end
        self:Refresh()
    end)
    winResetBtn:SetPoint("TOPRIGHT", -14, -40)
    f.winResetBtn = winResetBtn

    local winBtn = makeButton(f, "Start Window", 118, 20, function()
        if ESFN.DataStore then
            ESFN.DataStore:ToggleCustomWindow()
        end
        self:Refresh()
    end)
    winBtn:SetPoint("RIGHT", winResetBtn, "LEFT", -6, 0)
    f.winBtn = winBtn

    -- Category Tabs (compact fit for 9 tabs across 740px)
    f.tabButtons = {}
    for i, tab in ipairs(TABS) do
        local btn = makeButton(f, tab.label, 76, 24, function()
            self.activeTab = tab.id
            self:Refresh()
        end)
        btn:SetPoint("TOPLEFT", 14 + (i - 1) * 79, -68)
        f.tabButtons[tab.id] = btn
    end

    -- Scrollable content area
    local scroll = CreateFrame("ScrollFrame", "ESFN_DashboardScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -100)
    scroll:SetPoint("BOTTOMRIGHT", -34, 42)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(670, 900)
    scroll:SetScrollChild(content)
    f.content = content

    f.bodyText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bodyText:SetPoint("TOPLEFT", 4, -4)
    f.bodyText:SetWidth(660)
    f.bodyText:SetJustifyH("LEFT")
    f.bodyText:SetJustifyV("TOP")
    f.bodyText:SetSpacing(3)

    -- Bottom quick Drop Target Pinner bar
    local pinLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pinLabel:SetPoint("BOTTOMLEFT", 14, 14)
    pinLabel:SetText("Pin Drop Odds:")

    local itemEdit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    itemEdit:SetSize(180, 20)
    itemEdit:SetPoint("LEFT", pinLabel, "RIGHT", 10, 0)
    itemEdit:SetAutoFocus(false)
    itemEdit:SetText("Linen Cloth")
    itemEdit:SetScript("OnEscapePressed", itemEdit.ClearFocus)

    local rateEdit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    rateEdit:SetSize(55, 20)
    rateEdit:SetPoint("LEFT", itemEdit, "RIGHT", 10, 0)
    rateEdit:SetAutoFocus(false)
    rateEdit:SetText("35")
    rateEdit:SetScript("OnEscapePressed", rateEdit.ClearFocus)

    local pctLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pctLbl:SetPoint("LEFT", rateEdit, "RIGHT", 4, 0)
    pctLbl:SetText("%")

    local pinBtn = makeButton(f, "Track Drop", 85, 22, function()
        local name = itemEdit:GetText()
        local pct = tonumber(rateEdit:GetText())
        if name and name ~= "" and pct and pct > 0 and pct <= 100 then
            ESFN.LuckEngine:TrackDropTarget(name, pct / 100)
            ESFN:Print(string.format(ESFN.L["TRACK_ADDED_MSG"], name, pct))
            self:Refresh()
        end
    end)
    pinBtn:SetPoint("LEFT", pctLbl, "RIGHT", 10, 0)

    local exportBtn = makeButton(f, "Export Recap", 96, 22, function()
        self:ShowExportModal()
    end)
    exportBtn:SetPoint("BOTTOMRIGHT", -14, 14)

    f:SetScript("OnHide", function()
        if f.resetModal then f.resetModal:Hide() end
    end)

    f:Hide()
    self.frame = f
    return f
end

function Dashboard:ShowResetConfirmModal()
    local f = self:CreateFrame()
    if not f.resetModal then
        local overlay = ESFN.CreateBackdropFrame("Frame", nil, f)
        overlay:SetAllPoints(f)
        overlay:SetFrameLevel(f:GetFrameLevel() + 20)
        overlay:EnableMouse(true)
        if overlay.SetBackdrop then
            overlay:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
            overlay:SetBackdropColor(0, 0, 0, 0.65)
        end

        local box = ESFN.CreateBackdropFrame("Frame", nil, overlay)
        box:SetSize(400, 140)
        box:SetPoint("CENTER")
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            box:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            box:SetBackdropBorderColor(0.85, 0.3, 0.25, 0.95)
        end

        local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -14)
        title:SetText("|cffff6666Reset Session Statistics?|r")

        local body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        body:SetPoint("TOPLEFT", 16, -42)
        body:SetPoint("TOPRIGHT", -16, -42)
        body:SetJustifyH("LEFT")
        body:SetWordWrap(true)
        body:SetText("This will clear all current session counters and timers. All-Time (Character) and Account-Wide totals will not be affected.")

        local confirmBtn = makeButton(box, "Reset Session", 120, 24, function()
            overlay:Hide()
            ESFN.DataStore:ResetSession()
            ESFN:Print(ESFN.L["SESSION_RESET_MSG"])
            self:Refresh()
        end, { style = "danger" })
        confirmBtn:SetPoint("BOTTOMLEFT", 16, 14)

        local cancelBtn = makeButton(box, "Cancel", 80, 24, function()
            overlay:Hide()
        end)
        cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

        f.resetModal = overlay
    end
    f.resetModal:Show()
end

function Dashboard:FormatRecap(fmt)
    local F = ESFN.Formatter
    local s = ESFN.DataStore.session
    local dur = F.Duration(s.elapsed or 0)
    local xph = (s.elapsed and s.elapsed > 0) and ((s.xpGained or 0) / s.elapsed * 3600) or 0
    local critPct = (s.critAttempts and s.critAttempts > 0) and ((s.critHits or 0) / s.critAttempts * 100) or 0
    local luck = ESFN.LuckEngine and ESFN.LuckEngine:GetCompositeLuck("session") or { tier = "Average", z = 0 }

    if fmt == "csv" then
        return "duration_sec,xp_gained,xp_per_hour,gold_net_copper,kills,deaths,crit_pct,luck_z,rogues_killed\n" ..
            string.format("%d,%d,%.1f,%d,%d,%d,%.2f,%.2f,%d",
                math.floor(s.elapsed or 0), s.xpGained or 0, xph, s.goldNet or 0,
                s.kills or 0, s.deaths or 0, critPct, luck.z or 0, s.roguesKilled or 0)
    elseif fmt == "markdown" then
        return table.concat({
            "### EverythingStatsForNerds - Session Recap",
            "- **Duration:** " .. dur,
            "- **XP/hr:** " .. F.ShortNumber(xph, 1) .. " (" .. F.ShortNumber(s.xpGained or 0, 1) .. " total)",
            "- **Net Gold:** " .. F.Gold(s.goldNet or 0, true),
            string.format("- **Kills / Deaths:** %d / %d (Rogues: %d)", s.kills or 0, s.deaths or 0, s.roguesKilled or 0),
            string.format("- **Crit:** %.1f%% | **Luck:** %s (%s)", critPct, luck.tier, F.ZScore(luck.z or 0)),
        }, "\n")
    else
        return string.format("[ESFN] %s | XP/h: %s | Gold: %s | Kills: %d (Rogues: %d) | Crit: %.1f%% | Luck: %s (%s)",
            dur, F.ShortNumber(xph, 1), F.Gold(s.goldNet or 0, true), s.kills or 0, s.roguesKilled or 0, critPct, luck.tier, F.ZScore(luck.z or 0))
    end
end

function Dashboard:ShowExportModal()
    if not self.exportModal then
        local m = ESFN.CreateBackdropFrame("Frame", "ESFN_ExportModal", UIParent)
        m:SetSize(480, 240)
        m:SetPoint("CENTER")
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        m:SetClampedToScreen(true)
        if UISpecialFrames then table.insert(UISpecialFrames, "ESFN_ExportModal") end
        styleDarkPanel(m)
        local t = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t:SetPoint("TOPLEFT", 12, -10)
        t:SetText("Export Session Recap (Ctrl+C to Copy)")
        local x = makeButton(m, "X", 22, 20, function() m:Hide() end)
        x:SetPoint("TOPRIGHT", -8, -8)

        local eb = CreateFrame("EditBox", nil, m)
        eb:SetMultiLine(true)
        eb:SetFontObject(GameFontHighlightSmall)
        eb:SetPoint("TOPLEFT", 14, -40)
        eb:SetPoint("BOTTOMRIGHT", -14, 42)
        eb:SetAutoFocus(false)
        eb:SetScript("OnEscapePressed", eb.ClearFocus)
        m.eb = eb

        local function selectExportFormat(fmt)
            self.exportFormat = fmt
            eb:SetText(self:FormatRecap(fmt))
            eb:HighlightText()
            eb:SetFocus()
            if m.fmtBtns then
                for k, btn in pairs(m.fmtBtns) do
                    ESFN.SetButtonStyle(btn, k == fmt and "selected" or "default")
                end
            end
        end
        m.selectExportFormat = selectExportFormat

        local b1 = makeButton(m, "Chat", 70, 22, function() selectExportFormat("chat") end)
        b1:SetPoint("BOTTOMLEFT", 14, 10)
        local b2 = makeButton(m, "Markdown", 85, 22, function() selectExportFormat("markdown") end)
        b2:SetPoint("LEFT", b1, "RIGHT", 6, 0)
        local b3 = makeButton(m, "CSV", 65, 22, function() selectExportFormat("csv") end)
        b3:SetPoint("LEFT", b2, "RIGHT", 6, 0)
        m.fmtBtns = { chat = b1, markdown = b2, csv = b3 }
        self.exportModal = m
    end
    self.exportModal:Show()
    self.exportModal.selectExportFormat(self.exportFormat or "chat")
end

local function appendLeaderboard(lines, title, mapTable, limit, valueFormatter)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cff00d4ff=== " .. title .. " ===|r"
    local top, total = ESFN.DataStore.GetTopN(mapTable, limit or 25)
    if #top == 0 then
        lines[#lines + 1] = "  |cff888888No data recorded yet.|r"
        return
    end
    for i = 1, #top do
        local pct = total > 0 and (top[i].value / total * 100) or 0
        local valStr = valueFormatter and valueFormatter(top[i].value) or tostring(top[i].value)
        lines[#lines + 1] = string.format("  |cffffd100%2d.|r %-32s  %s  (|cffaaaaaa%.1f%%|r)", i, top[i].key, valStr, pct)
    end
end

function Dashboard:BuildTabText()
    local F = ESFN.Formatter
    local tf = (self.activeTab == "account") and "account" or self.activeTimeframe
    local b = ESFN.DataStore:GetBucket(tf)
    local showCI = ESFN.ProfileManager:GetShowCI()
    local ciLevel = ESFN.ProfileManager:GetCILevel()
    local lines = {}

    local function metricLine(id)
        local def = ESFN.Metrics:Get(id)
        if not def then return end
        local txt = ESFN.Metrics:Evaluate({ id = id, timeframe = tf, showCI = "inherit", colorMode = "dynamic" })
        lines[#lines + 1] = "  " .. txt
    end

    if self.activeTab == "overview" then
        lines[#lines + 1] = "|cff00d4ff=== Core Telemetry Highlights (" .. tf .. ") ===|r"
        metricLine("move.speed_pct")
        metricLine("move.distance")
        metricLine("move.top_zone")
        metricLine("xp.per_hour")
        metricLine("xp.mobs_per_hour")
        metricLine("xp.quests_per_hour")
        metricLine("xp.eta")
        metricLine("econ.gold_per_hour")
        metricLine("luck.composite")
        metricLine("prob.streak_rarity")
        metricLine("prob.death_before_ding")
        metricLine("combat.dps")
        metricLine("combat.apm")
        metricLine("combat.top_spell")
        metricLine("grind.top_mob")
        metricLine("grind.top_mob_type")
    elseif self.activeTab == "movement" then
        lines[#lines + 1] = "|cff00d4ff=== Movement & Travel Telemetry (" .. tf .. ") ===|r"
        metricLine("move.speed_pct")
        metricLine("move.speed_avg")
        metricLine("move.speed_peak")
        metricLine("move.distance")
        metricLine("move.distance_per_level")
        metricLine("move.jumps")
        metricLine("move.time_walking")
        metricLine("move.time_mounted")
        metricLine("move.time_flying")
        metricLine("move.taxi_stats")
        metricLine("move.zones_visited")
        appendLeaderboard(lines, "Time Played by Map / Zone", b.zones, 30, F.Duration)
    elseif self.activeTab == "mobs" then
        lines[#lines + 1] = "|cff00d4ff=== Leveling, Grinding & Downtime (" .. tf .. ") ===|r"
        metricLine("xp.per_hour")
        metricLine("xp.mobs_per_hour")
        metricLine("xp.quests_per_hour")
        metricLine("xp.eta")
        metricLine("xp.mobs_to_level")
        metricLine("grind.kills_per_hour")
        metricLine("grind.downtime")
        metricLine("grind.quests_hr")
        metricLine("grind.rep_per_hour")
        local p15 = b.peak15m or {}
        local p60 = b.peak60m or {}
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ff=== Peak Rates (" .. tf .. " — Best 15m & 60m Windows) ===|r"
        lines[#lines + 1] = string.format("  XP / Hour:         Max 15m: |cffffd100%s|r   |   Max 60m: |cffffd100%s|r", F.ShortNumber(p15.xpPerHour or 0, 1), F.ShortNumber(p60.xpPerHour or 0, 1))
        lines[#lines + 1] = string.format("  Mob-Only XP/h:     Max 15m: |cffffd100%s|r   |   Max 60m: |cffffd100%s|r", F.ShortNumber(p15.mobXpPerHour or 0, 1), F.ShortNumber(p60.mobXpPerHour or 0, 1))
        lines[#lines + 1] = string.format("  Quest-Only XP/h:   Max 15m: |cffffd100%s|r   |   Max 60m: |cffffd100%s|r", F.ShortNumber(p15.questXpPerHour or 0, 1), F.ShortNumber(p60.questXpPerHour or 0, 1))
        lines[#lines + 1] = string.format("  Kills / Hour:      Max 15m: |cffffd100%s|r   |   Max 60m: |cffffd100%s|r", F.ShortNumber(p15.killsPerHour or 0, 1), F.ShortNumber(p60.killsPerHour or 0, 1))
        lines[#lines + 1] = string.format("  Gold / Hour:       Max 15m: %s   |   Max 60m: %s", F.Gold(p15.goldPerHour or 0, true), F.Gold(p60.goldPerHour or 0, true))
        lines[#lines + 1] = string.format("  Honor / Hour:      Max 15m: |cffffd100%s|r   |   Max 60m: |cffffd100%s|r", F.ShortNumber(p15.honorPerHour or 0, 0), F.ShortNumber(p60.honorPerHour or 0, 0))
        lines[#lines + 1] = string.format("  Nodes / Hour:      Max 15m: |cffffd100%s|r   |   Max 60m: |cffffd100%s|r", F.ShortNumber(p15.nodesPerHour or 0, 1), F.ShortNumber(p60.nodesPerHour or 0, 1))
        appendLeaderboard(lines, "Most Killed Mob Types", b.mobTypesKilled, 15)
        appendLeaderboard(lines, "Most Killed Mobs (Top 30)", b.mobsKilled, 30)
    elseif self.activeTab == "spells" then
        lines[#lines + 1] = "|cff00d4ff=== Combat, Tempo, Records & Nemesis (" .. tf .. ") ===|r"
        metricLine("combat.dps")
        metricLine("combat.hps")
        metricLine("combat.dtps")
        metricLine("combat.overkill")
        metricLine("combat.overheal")
        metricLine("combat.uptime")
        metricLine("combat.apm")
        metricLine("combat.gcd_uptime")
        metricLine("combat.mana_eff")
        metricLine("combat.survival")
        metricLine("combat.kd_ratio")
        metricLine("combat.rogues_killed")
        metricLine("combat.rogues_killed_today")
        metricLine("pvp.streak")
        metricLine("pvp.honor_hr")
        metricLine("pvp.nemesis")
        metricLine("social.group_split")
        metricLine("social.chat_apm")
        metricLine("social.emotes")
        metricLine("quirky.near_death")
        metricLine("quirky.fall_survives")
        metricLine("combat.nemesis")
        metricLine("combat.records")
        appendLeaderboard(lines, "All Spells Used (Top 40)", b.spellsUsed, 40)
        appendLeaderboard(lines, "Killed By (Nemesis Table)", b.killedBy, 15)
    elseif self.activeTab == "luck" then
        lines[#lines + 1] = "|cff00d4ff=== Statistical Luck & Live Probabilities (" .. tf .. ") ===|r"
        metricLine("luck.composite")
        metricLine("luck.crit")
        metricLine("luck.crit_streak")
        metricLine("luck.rolls")
        metricLine("luck.avoidance")
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ff=== Live Probability Calculators ===|r"
        metricLine("prob.streak_rarity")
        metricLine("prob.drop_odds")
        metricLine("prob.ding_odds")
        metricLine("prob.death_before_ding")
        metricLine("prob.roll_odds")
        metricLine("prob.next_cast")
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ff=== Pinned Drop Targets ===|r"
        local hasAny = false
        for name, info in pairs(b.dropTargets or {}) do
            hasAny = true
            local odds = ESFN.ProbabilityMath.DropOdds(info.rate, info.dryKills or 0)
            lines[#lines + 1] = string.format("  |cffffd100%s|r (%.2f%%): %d drops / %d kills | Dry: %d (%.1f%% would have it | 50%%/90%%/99%% = %d/%d/%d kills)",
                name, info.rate * 100, info.drops or 0, info.kills or 0, info.dryKills or 0,
                odds.chanceByNow * 100, odds.kills50, odds.kills90, odds.kills99)
        end
        if not hasAny then
            lines[#lines + 1] = "  |cff888888No drop targets pinned yet. Use the bar below or /esfn track <Item> <Drop%>|r"
        end
    elseif self.activeTab == "economy" then
        lines[#lines + 1] = "|cff00d4ff=== Economy, Professions & Bags (" .. tf .. ") ===|r"
        metricLine("econ.gold_per_hour")
        metricLine("econ.loot_value_hr")
        metricLine("econ.repair_burn")
        metricLine("econ.trade_mail_flow")
        metricLine("econ.bag_space")
        metricLine("econ.grey_value")
        metricLine("prof.nodes_hr")
        metricLine("prof.skill_luck")
        metricLine("econ.consumables")
        metricLine("econ.loot_quality")
        appendLeaderboard(lines, "Nodes Gathered", b.nodesGathered, 10)
        appendLeaderboard(lines, "Consumables Used", b.consumablesByName, 20)
    elseif self.activeTab == "history" then
        local best = ESFN.DataStore:GetPersonalBests()
        lines[#lines + 1] = "|cff00d4ff=== Personal Bests (Archived Sessions) ===|r"
        lines[#lines + 1] = string.format("  Best XP/hr: %s | Best Gold: %s | Most Kills: %d | Longest: %s",
            F.ShortNumber(best.xpPerHour, 1), F.Gold(best.goldNet, true), best.kills or 0, F.Duration(best.duration or 0))
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ff=== Session History (Last 20) ===|r"
        local hist = ESFN.DataStore.history or {}
        if #hist == 0 then
            lines[#lines + 1] = "  |cff888888No archived sessions yet (sessions >= 60s archive on /esfn reset or logout).|r"
        else
            for i, h in ipairs(hist) do
                lines[#lines + 1] = string.format("  |cffffd100#%2d|r %s %s | %s | XP/h: %s | Gold: %s | Kills: %d | Crit: %.1f%% | Luck: %s",
                    i, h.date or "?", h.time or "", F.Duration(h.duration or 0),
                    F.ShortNumber(h.xpPerHour or 0, 1), F.Gold(h.goldNet or 0, true),
                    h.kills or 0, h.critPct or 0, F.ZScore(h.luckZ or 0))
            end
        end
    elseif self.activeTab == "heatmap" then
        lines[#lines + 1] = "|cff00d4ff=== 24h x 7d Playtime Heatmap (Minutes Played) ===|r"
        local days = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
        local hm = ESFN.DataStore.heatmap or {}
        lines[#lines + 1] = "  Day  | 00-05  | 06-11  | 12-17  | 18-23  | Total"
        for d = 1, 7 do
            local row = hm[d] or {}
            local buckets = { 0, 0, 0, 0 }
            local tot = 0
            for hr = 0, 23 do
                local sec = row[hr] and row[hr].seconds or 0
                local bi = math.floor(hr / 6) + 1
                buckets[bi] = buckets[bi] + sec
                tot = tot + sec
            end
            lines[#lines + 1] = string.format("  %-4s | %4dm  | %4dm  | %4dm  | %4dm  | %s",
                days[d], math.floor(buckets[1] / 60), math.floor(buckets[2] / 60),
                math.floor(buckets[3] / 60), math.floor(buckets[4] / 60), F.Duration(tot))
        end
    elseif self.activeTab == "account" then
        local a = ESFN.DataStore.account
        lines[#lines + 1] = "|cff00d4ff=== Account-Wide Lifetime Totals ===|r"
        lines[#lines + 1] = "  Total Tracked Time: " .. F.Duration(a.elapsed or 0)
        lines[#lines + 1] = "  Total Distance: " .. F.Distance(a.distanceYards or 0)
        lines[#lines + 1] = "  Total Jumps: " .. F.ShortNumber(a.jumps or 0, 0)
        lines[#lines + 1] = "  Total Time On Foot / Mounted / Flying: " .. F.Duration(a.timeOnFoot) .. " / " .. F.Duration(a.timeMounted) .. " / " .. F.Duration(a.timeFlying)
        lines[#lines + 1] = "  Total Mobs Killed: " .. F.ShortNumber(a.kills or 0, 0)
        lines[#lines + 1] = "  Total XP Gained: " .. F.ShortNumber(a.xpGained or 0, 1)
        lines[#lines + 1] = "  Total Net Gold: " .. F.Gold(a.goldNet or 0, false)
        lines[#lines + 1] = "  Total Deaths: " .. tostring(a.deaths or 0)
        lines[#lines + 1] = string.format("  Confidence Intervals: %s (%d%% CI)", showCI and "ON" or "OFF", ciLevel)
        appendLeaderboard(lines, "Account Top 15 Spells", a.spellsUsed, 15)
        appendLeaderboard(lines, "Account Top 15 Mobs Killed", a.mobsKilled, 15)
        appendLeaderboard(lines, "Account Top 15 Zones", a.zones, 15, F.Duration)
    end

    return table.concat(lines, "\n")
end

function Dashboard:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    local pm = ESFN.ProfileManager
    local showCI = pm:GetShowCI()
    self.frame.ciBtn.fs:SetText(string.format("CI: %s (%d%%)", showCI and "ON" or "OFF", pm:GetCILevel()))
    ESFN.SetButtonStyle(self.frame.ciBtn, showCI and "positive" or "negative")

    for id, btn in pairs(self.frame.tabButtons) do
        ESFN.SetButtonStyle(btn, id == self.activeTab and "selected" or "default")
    end
    local effectiveTf = (self.activeTab == "account") and "account" or self.activeTimeframe
    for id, btn in pairs(self.frame.tfButtons) do
        ESFN.SetButtonStyle(btn, id == effectiveTf and "selected_gold" or "default")
    end

    if self.frame.winBtn and ESFN.DataStore then
        local st = ESFN.DataStore:GetCustomWindowState()
        if st.active then
            local dur = ESFN.Formatter and ESFN.Formatter.Duration(st.elapsed) or (tostring(math.floor(st.elapsed or 0)) .. "s")
            self.frame.winBtn.fs:SetText("Stop [" .. dur .. "]")
            ESFN.SetButtonStyle(self.frame.winBtn, "positive")
        elseif (st.elapsed or 0) > 0 then
            local dur = ESFN.Formatter and ESFN.Formatter.Duration(st.elapsed) or (tostring(math.floor(st.elapsed or 0)) .. "s")
            self.frame.winBtn.fs:SetText("Start (" .. dur .. ")")
            ESFN.SetButtonStyle(self.frame.winBtn, "default")
        else
            self.frame.winBtn.fs:SetText("Start Window")
            ESFN.SetButtonStyle(self.frame.winBtn, "default")
        end
    end

    self.frame.bodyText:SetText(self:BuildTabText())
    self.frame.content:SetHeight(math.max(360, (self.frame.bodyText:GetStringHeight() or 400) + 24))
end

function Dashboard:Toggle()
    local f = self:CreateFrame()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
        self:Refresh()
    end
end
