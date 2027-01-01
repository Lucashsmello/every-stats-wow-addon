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
    self.historyFilter = "all"
    self.viewedArchiveId = nil
    self.frame = nil

    if ESFN.DataStore and ESFN.DataStore.OnCustomWindowChanged then
        ESFN.DataStore:OnCustomWindowChanged(function()
            self:Refresh()
        end)
    end
    if ESFN.DataStore and ESFN.DataStore.OnSessionPinChanged then
        ESFN.DataStore:OnSessionPinChanged(function()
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
            local tf = self.viewedArchiveId and "archive" or self.activeTimeframe
            ESFN.MetricInspector:Open(nil, tf)
        end
    end)
    inspectBtn:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)

    -- Timeframe bar (left: timeframe tabs, right: Pin Session + Custom Window controls)
    f.tfButtons = {}
    local tfs = {
        { id = "session", label = "Session",         w = 76 },
        { id = "custom",  label = "Custom Win",      w = 88 },
        { id = "alltime", label = "All-Time (Char)", w = 96 },
        { id = "account", label = "Account",         w = 68 },
    }
    local tfX = 14
    for _, tf in ipairs(tfs) do
        local tb = makeButton(f, tf.label, tf.w, 20, function()
            self:ExitArchiveView(false)
            self.activeTimeframe = tf.id
            self:Refresh()
        end)
        tb:SetPoint("TOPLEFT", tfX, -40)
        tfX = tfX + tf.w + 4
        f.tfButtons[tf.id] = tb
    end

    local winResetBtn = makeButton(f, "Reset Win", 64, 20, function()
        if ESFN.DataStore then
            ESFN.DataStore:ResetCustomWindow()
        end
        self:Refresh()
    end)
    winResetBtn:SetPoint("TOPRIGHT", -14, -40)
    f.winResetBtn = winResetBtn

    local winSaveBtn = makeButton(f, "Save Win", 60, 20, function()
        self:ShowSaveCustomModal()
    end)
    winSaveBtn:SetPoint("RIGHT", winResetBtn, "LEFT", -4, 0)
    winSaveBtn:HookScript("OnEnter", function(btn)
        if GameTooltip then
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(ESFN.L["SAVE_CUSTOM_MODAL_TITLE"], 0, 0.85, 1)
            GameTooltip:AddLine(ESFN.L["SAVE_CUSTOM_MODAL_BODY"], 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    winSaveBtn:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.winSaveBtn = winSaveBtn

    local winBtn = makeButton(f, "Start Win", 98, 20, function()
        if ESFN.DataStore then
            ESFN.DataStore:ToggleCustomWindow()
        end
        self:Refresh()
    end)
    winBtn:SetPoint("RIGHT", winSaveBtn, "LEFT", -4, 0)
    f.winBtn = winBtn

    local pinBtn = makeButton(f, ESFN.L["PIN_SESSION_BTN"], 84, 20, function()
        if ESFN.DataStore then
            local pinned = ESFN.DataStore:ToggleSessionPinned()
            ESFN:Print(pinned and ESFN.L["SESSION_PINNED_ON_MSG"] or ESFN.L["SESSION_PINNED_OFF_MSG"])
        end
        self:Refresh()
    end)
    pinBtn:SetPoint("RIGHT", winBtn, "LEFT", -6, 0)
    pinBtn:HookScript("OnEnter", function(btn)
        if GameTooltip then
            local pinned = ESFN.DataStore and ESFN.DataStore:IsSessionPinned()
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(ESFN.L["PIN_SESSION_TIP_TITLE"], 0, 0.85, 1)
            GameTooltip:AddLine(pinned and ESFN.L["PIN_SESSION_TIP_ON"] or ESFN.L["PIN_SESSION_TIP_OFF"], 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    pinBtn:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.pinBtn = pinBtn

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

    -- Archive viewer banner (shown when inspecting a saved session from History)
    local archiveBanner = ESFN.CreateBackdropFrame("Frame", nil, f)
    archiveBanner:SetPoint("TOPLEFT", 14, -96)
    archiveBanner:SetPoint("TOPRIGHT", -14, -96)
    archiveBanner:SetHeight(24)
    if archiveBanner.SetBackdrop then
        archiveBanner:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        archiveBanner:SetBackdropColor(0.07, 0.16, 0.24, 0.96)
        archiveBanner:SetBackdropBorderColor(0.00, 0.85, 1.00, 0.95)
    end
    archiveBanner.label = archiveBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    archiveBanner.label:SetPoint("LEFT", 8, 0)
    archiveBanner.label:SetPoint("RIGHT", -104, 0)
    archiveBanner.label:SetJustifyH("LEFT")
    if archiveBanner.label.SetWordWrap then archiveBanner.label:SetWordWrap(false) end

    archiveBanner.backBtn = makeButton(archiveBanner, ESFN.L["HISTORY_BACK_TO_LIVE"], 92, 18, function()
        self:ExitArchiveView(true)
    end, { style = "primary" })
    archiveBanner.backBtn:SetPoint("RIGHT", -4, 0)
    archiveBanner:Hide()
    f.archiveBanner = archiveBanner

    -- Scrollable content area
    local scroll = CreateFrame("ScrollFrame", "ESFN_DashboardScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -100)
    scroll:SetPoint("BOTTOMRIGHT", -34, 42)
    f.scroll = scroll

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

    -- Interactive History list container (shown only on the History tab)
    local historyPanel = CreateFrame("Frame", nil, content)
    historyPanel:SetPoint("TOPLEFT", 4, -48)
    historyPanel:SetWidth(660)
    historyPanel:SetHeight(400)
    historyPanel:Hide()
    f.historyPanel = historyPanel

    f.histFilterBtns = {}
    local histFilters = {
        { id = "all",   label = ESFN.L["HISTORY_FILTER_ALL"],   w = 78 },
        { id = "saved", label = ESFN.L["HISTORY_FILTER_SAVED"], w = 90 },
        { id = "auto",  label = ESFN.L["HISTORY_FILTER_AUTO"],  w = 82 },
    }
    local hfX = 0
    for _, hf in ipairs(histFilters) do
        local fb = makeButton(historyPanel, hf.label, hf.w, 20, function()
            self.historyFilter = hf.id
            self:Refresh()
        end)
        fb:SetPoint("TOPLEFT", hfX, 0)
        hfX = hfX + hf.w + 6
        f.histFilterBtns[hf.id] = fb
    end

    local histHint = historyPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    histHint:SetPoint("TOPRIGHT", -4, -4)
    histHint:SetText("Click View on any run to browse all Dashboard tabs")
    f.histHint = histHint

    f.histEmptyText = historyPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.histEmptyText:SetPoint("TOPLEFT", 4, -30)
    f.histEmptyText:SetWidth(650)
    f.histEmptyText:SetJustifyH("LEFT")
    f.histEmptyText:SetTextColor(0.6, 0.65, 0.72)
    f.histEmptyText:Hide()

    f.historyRows = {}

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
        if f.saveCustomModal then f.saveCustomModal:Hide() end
        if f.renameModal then f.renameModal:Hide() end
    end)

    f:Hide()
    self.frame = f
    return f
end

function Dashboard:ViewArchive(sessionId)
    if not ESFN.DataStore then return end
    local entry = ESFN.DataStore:SetActiveArchive(sessionId)
    if not entry then return end
    self.viewedArchiveId = entry.sessionId
    if self.activeTab == "history" or self.activeTab == "heatmap" or self.activeTab == "account" then
        self.activeTab = "overview"
    end
    self:Refresh()
end

function Dashboard:ExitArchiveView(shouldRefresh)
    self.viewedArchiveId = nil
    if ESFN.DataStore and ESFN.DataStore.ClearActiveArchive then
        ESFN.DataStore:ClearActiveArchive()
    end
    if shouldRefresh then
        self:Refresh()
    end
end

function Dashboard:OpenToTab(tabId)
    local f = self:CreateFrame()
    if tabId then
        self.activeTab = tabId
    end
    f:Show()
    self:Refresh()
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
        box:SetSize(436, 198)
        box:SetPoint("CENTER")
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            box:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            box:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end

        local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -14)
        box.title = title

        local body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        body:SetPoint("TOPLEFT", 16, -42)
        body:SetPoint("TOPRIGHT", -16, -42)
        body:SetJustifyH("LEFT")
        body:SetWordWrap(true)
        box.body = body

        local nameLbl = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameLbl:SetPoint("BOTTOMLEFT", 16, 74)
        nameLbl:SetText(ESFN.L["ARCHIVE_MODAL_NAME_LABEL"])

        local nameEdit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
        nameEdit:SetSize(396, 22)
        nameEdit:SetPoint("BOTTOMLEFT", 20, 48)
        nameEdit:SetAutoFocus(false)
        nameEdit:SetScript("OnEscapePressed", function() overlay:Hide() end)
        box.nameEdit = nameEdit

        local function doArchiveReset()
            local nameText = nameEdit:GetText()
            overlay:Hide()
            local entry = ESFN.DataStore:ResetSession({ name = nameText })
            if entry then
                local label = entry.name or (entry.date .. " " .. entry.time)
                ESFN:Print(string.format(ESFN.L["SESSION_ARCHIVED_MSG"], label))
            else
                ESFN:Print(ESFN.L["SESSION_RESET_MSG"])
            end
            self:Refresh()
        end

        nameEdit:SetScript("OnEnterPressed", doArchiveReset)

        local archiveBtn = makeButton(box, ESFN.L["ARCHIVE_MODAL_BTN_ARCHIVE"], 128, 24, doArchiveReset, { style = "primary" })
        archiveBtn:SetPoint("BOTTOMLEFT", 16, 14)

        local discardBtn = makeButton(box, ESFN.L["ARCHIVE_MODAL_BTN_DISCARD"], 84, 24, function()
            overlay:Hide()
            ESFN.DataStore:ResetSession({ skipArchive = true })
            ESFN:Print(ESFN.L["SESSION_DISCARDED_MSG"])
            self:Refresh()
        end, { style = "danger" })
        discardBtn:SetPoint("LEFT", archiveBtn, "RIGHT", 8, 0)

        local cancelBtn = makeButton(box, "Cancel", 76, 24, function()
            overlay:Hide()
        end)
        cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

        overlay.box = box
        f.resetModal = overlay
    end

    local modal = f.resetModal
    local box = modal.box
    local ds = ESFN.DataStore
    local F = ESFN.Formatter
    local s = ds and ds.session or {}
    local pinned = ds and ds:IsSessionPinned()
    box.title:SetText("|cff00d4ff" .. (pinned and ESFN.L["ARCHIVE_MODAL_TITLE_PINNED"] or ESFN.L["ARCHIVE_MODAL_TITLE"]) .. "|r")
    local summary = string.format("Playtime: |cffffd100%s|r  |  XP: |cffb088ff%s|r  |  Kills: |cffffaa66%d|r  |  Gold: %s",
        F.Duration(s.elapsed or 0), F.ShortNumber(s.xpGained or 0, 1), s.kills or 0, F.Gold(s.goldNet or 0, true))
    local note = pinned
        and "\nSaves a full snapshot to protected History and starts a fresh run (Pin Session stays ON)."
        or "\nSaves a full snapshot to History before clearing session counters (All-Time & Account totals are untouched)."
    box.body:SetText(summary .. note)
    box.nameEdit:SetText("")
    modal:Show()
    box.nameEdit:SetFocus()
end

function Dashboard:ShowSaveCustomModal()
    local ds = ESFN.DataStore
    if not ds then return end
    local cb = ds:GetCustomBucket()
    local hasData = cb and ((cb.elapsed or 0) > 0 or (cb.kills or 0) > 0 or (cb.xpGained or 0) > 0 or (cb.goldNet or 0) ~= 0 or (cb.distanceYards or 0) > 0)
    if not hasData then
        ESFN:Print(ESFN.L["CUSTOM_ARCHIVE_EMPTY_MSG"])
        return
    end

    local f = self:CreateFrame()
    if not f.saveCustomModal then
        local overlay = ESFN.CreateBackdropFrame("Frame", nil, f)
        overlay:SetAllPoints(f)
        overlay:SetFrameLevel(f:GetFrameLevel() + 20)
        overlay:EnableMouse(true)
        if overlay.SetBackdrop then
            overlay:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
            overlay:SetBackdropColor(0, 0, 0, 0.65)
        end

        local box = ESFN.CreateBackdropFrame("Frame", nil, overlay)
        box:SetSize(436, 190)
        box:SetPoint("CENTER")
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            box:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            box:SetBackdropBorderColor(0.20, 0.85, 0.55, 0.95)
        end

        local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -14)
        title:SetText("|cff33f28c" .. ESFN.L["SAVE_CUSTOM_MODAL_TITLE"] .. "|r")

        local body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        body:SetPoint("TOPLEFT", 16, -42)
        body:SetPoint("TOPRIGHT", -16, -42)
        body:SetJustifyH("LEFT")
        body:SetWordWrap(true)
        box.body = body

        local nameLbl = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameLbl:SetPoint("BOTTOMLEFT", 16, 74)
        nameLbl:SetText(ESFN.L["ARCHIVE_MODAL_NAME_LABEL"])

        local nameEdit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
        nameEdit:SetSize(396, 22)
        nameEdit:SetPoint("BOTTOMLEFT", 20, 48)
        nameEdit:SetAutoFocus(false)
        nameEdit:SetScript("OnEscapePressed", function() overlay:Hide() end)
        box.nameEdit = nameEdit

        local function doSave(resetAfter)
            local nameText = nameEdit:GetText()
            overlay:Hide()
            local entry = ESFN.DataStore:ArchiveCustomWindow(nameText)
            if entry then
                local label = entry.name or (entry.date .. " " .. entry.time)
                ESFN:Print(string.format(ESFN.L["CUSTOM_ARCHIVED_MSG"], label))
                if resetAfter then
                    ESFN.DataStore:ResetCustomWindow()
                end
            else
                ESFN:Print(ESFN.L["CUSTOM_ARCHIVE_EMPTY_MSG"])
            end
            self:Refresh()
        end

        nameEdit:SetScript("OnEnterPressed", function() doSave(false) end)

        local saveBtn = makeButton(box, ESFN.L["SAVE_CUSTOM_BTN_SAVE"], 118, 24, function() doSave(false) end, { style = "primary" })
        saveBtn:SetPoint("BOTTOMLEFT", 16, 14)

        local saveResetBtn = makeButton(box, ESFN.L["SAVE_CUSTOM_BTN_SAVE_RESET"], 108, 24, function() doSave(true) end, { style = "selected_gold" })
        saveResetBtn:SetPoint("LEFT", saveBtn, "RIGHT", 8, 0)

        local cancelBtn = makeButton(box, "Cancel", 76, 24, function() overlay:Hide() end)
        cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

        overlay.box = box
        f.saveCustomModal = overlay
    end

    local modal = f.saveCustomModal
    local F = ESFN.Formatter
    local summary = string.format("Playtime: |cffffd100%s|r  |  XP: |cffb088ff%s|r  |  Kills: |cffffaa66%d|r  |  Gold: %s\n",
        F.Duration(cb.elapsed or 0), F.ShortNumber(cb.xpGained or 0, 1), cb.kills or 0, F.Gold(cb.goldNet or 0, true))
    modal.box.body:SetText(summary .. ESFN.L["SAVE_CUSTOM_MODAL_BODY"])
    modal.box.nameEdit:SetText("")
    modal:Show()
    modal.box.nameEdit:SetFocus()
end

function Dashboard:ShowRenameArchiveModal(sessionId)
    local ds = ESFN.DataStore
    local entry = ds and ds:FindHistoryEntry(sessionId)
    if not entry then return end

    local f = self:CreateFrame()
    if not f.renameModal then
        local overlay = ESFN.CreateBackdropFrame("Frame", nil, f)
        overlay:SetAllPoints(f)
        overlay:SetFrameLevel(f:GetFrameLevel() + 20)
        overlay:EnableMouse(true)
        if overlay.SetBackdrop then
            overlay:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
            overlay:SetBackdropColor(0, 0, 0, 0.65)
        end

        local box = ESFN.CreateBackdropFrame("Frame", nil, overlay)
        box:SetSize(400, 160)
        box:SetPoint("CENTER")
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            box:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            box:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end

        local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -14)
        title:SetText("|cff00d4ff" .. ESFN.L["HISTORY_RENAME_TITLE"] .. "|r")

        local body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        body:SetPoint("TOPLEFT", 16, -42)
        body:SetPoint("TOPRIGHT", -16, -42)
        body:SetJustifyH("LEFT")
        body:SetWordWrap(true)
        body:SetText(ESFN.L["HISTORY_RENAME_BODY"])

        local nameEdit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
        nameEdit:SetSize(360, 22)
        nameEdit:SetPoint("BOTTOMLEFT", 20, 48)
        nameEdit:SetAutoFocus(false)
        nameEdit:SetScript("OnEscapePressed", function() overlay:Hide() end)
        box.nameEdit = nameEdit

        local function doRename()
            local targetId = overlay._sessionId
            local newName = nameEdit:GetText()
            overlay:Hide()
            if targetId and ESFN.DataStore then
                ESFN.DataStore:RenameHistoryEntry(targetId, newName)
                self:Refresh()
            end
        end

        nameEdit:SetScript("OnEnterPressed", doRename)

        local saveBtn = makeButton(box, "Save Name", 104, 24, doRename, { style = "primary" })
        saveBtn:SetPoint("BOTTOMLEFT", 16, 14)

        local cancelBtn = makeButton(box, "Cancel", 76, 24, function() overlay:Hide() end)
        cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

        overlay.box = box
        f.renameModal = overlay
    end

    local modal = f.renameModal
    modal._sessionId = sessionId
    modal.box.nameEdit:SetText(entry.name or "")
    modal:Show()
    modal.box.nameEdit:SetFocus()
    modal.box.nameEdit:HighlightText()
end

function Dashboard:FormatRecap(fmt)
    local F = ESFN.Formatter
    local ds = ESFN.DataStore
    local archEntry = self.viewedArchiveId and ds and ds:GetActiveArchive() or nil
    local tf = archEntry and "archive" or "session"
    local s = archEntry and ds:GetArchiveBucket(archEntry) or ds.session
    local titleSuffix = archEntry and (" — " .. (archEntry.name or ((archEntry.date or "") .. " " .. (archEntry.time or "")))) or ""
    local dur = F.Duration(s.elapsed or 0)
    local xph = (s.elapsed and s.elapsed > 0) and ((s.xpGained or 0) / s.elapsed * 3600) or 0
    local critPct = (s.critAttempts and s.critAttempts > 0) and ((s.critHits or 0) / s.critAttempts * 100) or 0
    local luck = ESFN.LuckEngine and ESFN.LuckEngine:GetCompositeLuck(tf) or { tier = "Average", z = 0 }

    if fmt == "csv" then
        return "duration_sec,xp_gained,xp_per_hour,gold_net_copper,kills,deaths,crit_pct,luck_z,rogues_killed\n" ..
            string.format("%d,%d,%.1f,%d,%d,%d,%.2f,%.2f,%d",
                math.floor(s.elapsed or 0), s.xpGained or 0, xph, s.goldNet or 0,
                s.kills or 0, s.deaths or 0, critPct, luck.z or 0, s.roguesKilled or 0)
    elseif fmt == "markdown" then
        return table.concat({
            "### EverythingStatsForNerds - Session Recap" .. titleSuffix,
            "- **Duration:** " .. dur,
            "- **XP/hr:** " .. F.ShortNumber(xph, 1) .. " (" .. F.ShortNumber(s.xpGained or 0, 1) .. " total)",
            "- **Net Gold:** " .. F.Gold(s.goldNet or 0, true),
            string.format("- **Kills / Deaths:** %d / %d (Rogues: %d)", s.kills or 0, s.deaths or 0, s.roguesKilled or 0),
            string.format("- **Crit:** %.1f%% | **Luck:** %s (%s)", critPct, luck.tier, F.ZScore(luck.z or 0)),
        }, "\n")
    else
        return string.format("[ESFN%s] %s | XP/h: %s | Gold: %s | Kills: %d (Rogues: %d) | Crit: %.1f%% | Luck: %s (%s)",
            titleSuffix, dur, F.ShortNumber(xph, 1), F.Gold(s.goldNet or 0, true), s.kills or 0, s.roguesKilled or 0, critPct, luck.tier, F.ZScore(luck.z or 0))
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
    local ds = ESFN.DataStore
    local archEntry = self.viewedArchiveId and ds and ds:GetActiveArchive() or nil
    local tf
    if self.activeTab == "account" then
        tf = "account"
    elseif archEntry and self.activeTab ~= "history" and self.activeTab ~= "heatmap" then
        tf = "archive"
    else
        tf = self.activeTimeframe
    end
    local tfDisplay = tf
    if tf == "archive" and archEntry then
        tfDisplay = "Archive: " .. (archEntry.name or ((archEntry.date or "?") .. " " .. (archEntry.time or "")))
    elseif tf == "session" and ds and ds:IsSessionPinned() then
        tfDisplay = "session • Pinned"
    end
    local b = ds:GetBucket(tf)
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
        lines[#lines + 1] = "|cff00d4ff=== Core Telemetry Highlights (" .. tfDisplay .. ") ===|r"
        if tf == "archive" and archEntry and type(archEntry.bucket) ~= "table" then
            lines[#lines + 1] = "  |cffffd100Note: Legacy summary-only entry (only top-level counters were saved).|r"
        end
        lines[#lines + 1] = "  |cffaaaaaaPlaytime:|r " .. F.Duration(b.elapsed or 0)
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
        lines[#lines + 1] = "|cff00d4ff=== Movement & Travel Telemetry (" .. tfDisplay .. ") ===|r"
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
        lines[#lines + 1] = "|cff00d4ff=== Leveling, Grinding & Downtime (" .. tfDisplay .. ") ===|r"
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
        lines[#lines + 1] = "|cff00d4ff=== Peak Rates (" .. tfDisplay .. " — Best 15m & 60m Windows) ===|r"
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
        lines[#lines + 1] = "|cff00d4ff=== Combat, Tempo, Records & Nemesis (" .. tfDisplay .. ") ===|r"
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
        lines[#lines + 1] = "|cff00d4ff=== Statistical Luck & Live Probabilities (" .. tfDisplay .. ") ===|r"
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
        lines[#lines + 1] = "|cff00d4ff=== Economy, Professions & Bags (" .. tfDisplay .. ") ===|r"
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
        local best = ds:GetPersonalBests()
        lines[#lines + 1] = "|cff00d4ff=== Personal Bests (Archived Sessions) ===|r"
        lines[#lines + 1] = string.format("  Best XP/hr: %s | Best Gold: %s | Most Kills: %d | Longest: %s",
            F.ShortNumber(best.xpPerHour, 1), F.Gold(best.goldNet, true), best.kills or 0, F.Duration(best.duration or 0))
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

function Dashboard:RefreshHistoryList()
    local f = self.frame
    if not f or not f.historyPanel then return 0 end
    local ds = ESFN.DataStore
    local F = ESFN.Formatter
    local panel = f.historyPanel

    local allList = ds and ds:GetHistory("all") or {}
    local savedList = ds and ds:GetHistory("saved") or {}
    local autoList = ds and ds:GetHistory("auto") or {}

    local counts = { all = #allList, saved = #savedList, auto = #autoList }
    local labels = {
        all = ESFN.L["HISTORY_FILTER_ALL"],
        saved = ESFN.L["HISTORY_FILTER_SAVED"],
        auto = ESFN.L["HISTORY_FILTER_AUTO"],
    }
    for id, btn in pairs(f.histFilterBtns) do
        btn.fs:SetText(string.format("%s (%d)", labels[id] or id, counts[id] or 0))
        ESFN.SetButtonStyle(btn, id == self.historyFilter and "selected" or "default")
    end

    local list = (self.historyFilter == "saved") and savedList
        or ((self.historyFilter == "auto") and autoList or allList)

    for _, row in ipairs(f.historyRows) do
        row:Hide()
    end

    if #list == 0 then
        local msg
        if self.historyFilter == "saved" then
            msg = "No saved Pinned Sessions or Custom Windows yet. Pin a session or save a Custom Window, then click Reset Session / Save Win."
        elseif self.historyFilter == "auto" then
            msg = "No auto-archived login sessions yet (unpinned sessions >= 60s archive automatically on logout/reset)."
        else
            msg = "No archived sessions yet. Archive & Reset a session, save a Custom Window, or log out after >= 60s."
        end
        f.histEmptyText:SetText(msg)
        f.histEmptyText:Show()
        panel:SetHeight(70)
        return 70
    end
    f.histEmptyText:Hide()

    local y = -28
    for i, h in ipairs(list) do
        local row = f.historyRows[i]
        if not row then
            row = ESFN.CreateBackdropFrame("Button", nil, panel)
            row:SetSize(656, 28)
            if row.SetBackdrop then
                row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            end

            row.fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.fs:SetPoint("LEFT", 8, 0)
            row.fs:SetPoint("RIGHT", -124, 0)
            row.fs:SetJustifyH("LEFT")
            if row.fs.SetWordWrap then row.fs:SetWordWrap(false) end

            row.delBtn = makeButton(row, "X", 22, 20, function()
                local sid = row._sessionId
                if sid and ESFN.DataStore then
                    if self.viewedArchiveId == sid then
                        self:ExitArchiveView(false)
                    end
                    ESFN.DataStore:DeleteHistoryEntry(sid)
                    self:Refresh()
                end
            end, { style = "danger" })
            row.delBtn:SetPoint("RIGHT", -4, 0)

            row.renBtn = makeButton(row, "Ren", 36, 20, function()
                local sid = row._sessionId
                if sid then self:ShowRenameArchiveModal(sid) end
            end)
            row.renBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -4, 0)

            row.viewBtn = makeButton(row, "View", 46, 20, function()
                local sid = row._sessionId
                if sid then self:ViewArchive(sid) end
            end, { style = "primary" })
            row.viewBtn:SetPoint("RIGHT", row.renBtn, "LEFT", -4, 0)

            row:SetScript("OnClick", function()
                if row._sessionId then self:ViewArchive(row._sessionId) end
            end)
            row:SetScript("OnEnter", function(r)
                if r.SetBackdropBorderColor then r:SetBackdropBorderColor(0.00, 0.85, 1.00, 1.00) end
                local entry = r._entry
                if GameTooltip and entry then
                    GameTooltip:SetOwner(r, "ANCHOR_TOP")
                    GameTooltip:ClearLines()
                    GameTooltip:AddLine(entry.name or ((entry.date or "?") .. " " .. (entry.time or "")), 0, 0.85, 1)
                    GameTooltip:AddDoubleLine("Date:", (entry.date or "?") .. " " .. (entry.time or ""), 0.7, 0.7, 0.7, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Playtime:", F.Duration(entry.duration or 0), 0.7, 0.7, 0.7, 1, 0.85, 0.2)
                    GameTooltip:AddDoubleLine("XP / Hour:", F.ShortNumber(entry.xpPerHour or 0, 1) .. " (" .. F.ShortNumber(entry.xpGained or 0, 1) .. " total)", 0.7, 0.7, 0.7, 0.8, 0.65, 1)
                    GameTooltip:AddDoubleLine("Net Gold:", F.Gold(entry.goldNet or 0, true), 0.7, 0.7, 0.7, 1, 0.85, 0.2)
                    GameTooltip:AddDoubleLine("Kills / Deaths:", string.format("%d / %d", entry.kills or 0, entry.deaths or 0), 0.7, 0.7, 0.7, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Crit / Luck:", string.format("%.1f%% | %s", entry.critPct or 0, F.ZScore(entry.luckZ or 0)), 0.7, 0.7, 0.7, 0.5, 1, 0.7)
                    GameTooltip:AddDoubleLine("Snapshot:", type(entry.bucket) == "table" and "|cff00ff00Full Bucket|r" or "|cffaaaaaaLegacy Summary|r", 0.7, 0.7, 0.7, 1, 1, 1)
                    GameTooltip:AddLine("Click to browse all Dashboard tabs for this session.", 0.2, 1, 0.4)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function(r)
                if GameTooltip then GameTooltip:Hide() end
                if r.SetBackdropBorderColor then
                    local active = (r._sessionId ~= nil and r._sessionId == self.viewedArchiveId)
                    if active then
                        r:SetBackdropBorderColor(1.0, 0.82, 0.20, 1.0)
                    else
                        r:SetBackdropBorderColor(0.22, 0.30, 0.40, 0.85)
                    end
                end
            end)

            f.historyRows[i] = row
        end

        row._sessionId = h.sessionId
        row._entry = h
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, y)

        local isViewing = (h.sessionId ~= nil and h.sessionId == self.viewedArchiveId)
        if row.SetBackdropColor then
            if isViewing then
                row:SetBackdropColor(0.10, 0.20, 0.28, 0.96)
                row:SetBackdropBorderColor(1.0, 0.82, 0.20, 1.0)
            elseif h.protected then
                row:SetBackdropColor(0.08, 0.11, 0.16, 0.94)
                row:SetBackdropBorderColor(0.22, 0.36, 0.50, 0.90)
            else
                row:SetBackdropColor(0.07, 0.08, 0.12, 0.90)
                row:SetBackdropBorderColor(0.20, 0.24, 0.32, 0.80)
            end
        end

        local tag
        if h.kind == "pinned" then
            tag = "|cff00d4ff[PIN]|r"
        elseif h.kind == "custom" then
            tag = "|cff33f28c[REC]|r"
        elseif h.protected then
            tag = "|cffffd100[SAVED]|r"
        else
            tag = "|cff888888[AUTO]|r"
        end

        local titlePart
        if h.name and h.name ~= "" then
            titlePart = string.format("|cffffd100%s|r |cff888888(%s)|r", h.name, h.date or "?")
        else
            titlePart = string.format("%s %s", h.date or "?", h.time or "")
        end

        row.fs:SetText(string.format("%s %s | %s | XP/h: %s | %s | %d kills | %s",
            tag, titlePart, F.Duration(h.duration or 0),
            F.ShortNumber(h.xpPerHour or 0, 1), F.Gold(h.goldNet or 0, true),
            h.kills or 0, F.ZScore(h.luckZ or 0)))

        ESFN.SetButtonStyle(row.viewBtn, isViewing and "selected_gold" or "primary")
        row:Show()
        y = y - 32
    end

    local hTotal = math.abs(y) + 8
    panel:SetHeight(hTotal)
    return hTotal
end

function Dashboard:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    local f = self.frame
    local pm = ESFN.ProfileManager
    local ds = ESFN.DataStore
    local F = ESFN.Formatter
    local showCI = pm:GetShowCI()
    f.ciBtn.fs:SetText(string.format("CI: %s (%d%%)", showCI and "ON" or "OFF", pm:GetCILevel()))
    ESFN.SetButtonStyle(f.ciBtn, showCI and "positive" or "negative")

    local archEntry = self.viewedArchiveId and ds and ds:GetActiveArchive() or nil
    if self.viewedArchiveId and not archEntry then
        self.viewedArchiveId = nil
    end

    for id, btn in pairs(f.tabButtons) do
        ESFN.SetButtonStyle(btn, id == self.activeTab and "selected" or "default")
    end

    local pinned = ds and ds:IsSessionPinned()
    if f.tfButtons["session"] then
        f.tfButtons["session"].fs:SetText(pinned and "Session *" or "Session")
    end
    local effectiveTf = (self.activeTab == "account") and "account" or (archEntry and "archive" or self.activeTimeframe)
    for id, btn in pairs(f.tfButtons) do
        ESFN.SetButtonStyle(btn, id == effectiveTf and "selected_gold" or "default")
    end

    if f.pinBtn then
        f.pinBtn.fs:SetText(pinned and ESFN.L["PINNED_SESSION_BTN"] or ESFN.L["PIN_SESSION_BTN"])
        ESFN.SetButtonStyle(f.pinBtn, pinned and "selected_gold" or "default")
    end

    if f.winBtn and ds then
        local st = ds:GetCustomWindowState()
        local hasCW = (st.elapsed or 0) > 0
        if st.active then
            local dur = F and F.Duration(st.elapsed) or (tostring(math.floor(st.elapsed or 0)) .. "s")
            f.winBtn.fs:SetText("Stop [" .. dur .. "]")
            ESFN.SetButtonStyle(f.winBtn, "positive")
        elseif hasCW then
            local dur = F and F.Duration(st.elapsed) or (tostring(math.floor(st.elapsed or 0)) .. "s")
            f.winBtn.fs:SetText("Start (" .. dur .. ")")
            ESFN.SetButtonStyle(f.winBtn, "default")
        else
            f.winBtn.fs:SetText("Start Win")
            ESFN.SetButtonStyle(f.winBtn, "default")
        end
        if f.winSaveBtn then
            ESFN.SetButtonEnabled(f.winSaveBtn, hasCW, 0.35)
        end
    end

    -- Archive banner visibility & scroll top offset
    if f.archiveBanner and f.scroll then
        if archEntry then
            local label = archEntry.name or ((archEntry.date or "?") .. " " .. (archEntry.time or ""))
            f.archiveBanner.label:SetText(string.format("|cff00d4ff%s|r |cffffd100%s|r |cffaaaaaa(%s playtime)|r",
                ESFN.L["HISTORY_VIEWING_PREFIX"], label, F.Duration(archEntry.duration or 0)))
            f.archiveBanner:Show()
            f.scroll:ClearAllPoints()
            f.scroll:SetPoint("TOPLEFT", 14, -124)
            f.scroll:SetPoint("BOTTOMRIGHT", -34, 42)
        else
            f.archiveBanner:Hide()
            f.scroll:ClearAllPoints()
            f.scroll:SetPoint("TOPLEFT", 14, -100)
            f.scroll:SetPoint("BOTTOMRIGHT", -34, 42)
        end
    end

    f.bodyText:SetText(self:BuildTabText())
    local bodyH = (f.bodyText:GetStringHeight() or 40) + 16

    if self.activeTab == "history" and f.historyPanel then
        f.historyPanel:ClearAllPoints()
        f.historyPanel:SetPoint("TOPLEFT", 4, -(bodyH + 2))
        f.historyPanel:Show()
        local listH = self:RefreshHistoryList()
        f.content:SetHeight(math.max(360, bodyH + listH + 20))
    else
        if f.historyPanel then f.historyPanel:Hide() end
        f.content:SetHeight(math.max(360, bodyH + 12))
    end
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
