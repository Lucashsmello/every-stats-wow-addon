local _, ESFN = ...

local OptionsFrame = {}
ESFN.OptionsFrame = OptionsFrame

local LAYOUT_CYCLE = { "HORIZONTAL", "VERTICAL", "GRID", "FLOATING" }
local VIS_CYCLE = { "ALWAYS", "IN_COMBAT", "OUT_OF_COMBAT", "NON_RESTED", "INSTANCE_ONLY" }
local TF_CYCLE = { "live", "rolling5m", "rolling15m", "rolling60m", "session", "custom", "alltime" }
local CI_CYCLE = { "inherit", "on", "off" }
local BADGE_MODE_CYCLE = { "auto", "always", "off" }
local BADGE_MODE_LABEL_KEYS = {
    auto = "BADGE_MODE_AUTO",
    always = "BADGE_MODE_ALWAYS",
    off = "BADGE_MODE_OFF",
}

local function nextInCycle(list, cur)
    for i = 1, #list do
        if list[i] == cur then return list[(i % #list) + 1] end
    end
    return list[1]
end

local function makeBtn(parent, label, w, h, onClick, opts)
    return ESFN.CreateStyledButton(parent, label, w, h, onClick, opts)
end

function OptionsFrame:Init()
    self.selectedPanelId = nil
    self.selectedCategory = ESFN.L["CAT_MOVEMENT"]
    self.activeTab = "panels"
    self.frame = nil
    self:RegisterBlizzardSettings()
    self:CreateMinimapButton()

    if ESFN.DataStore and ESFN.DataStore.OnSessionPinChanged then
        ESFN.DataStore:OnSessionPinChanged(function()
            self:Refresh()
        end)
    end
end

function OptionsFrame:RegisterBlizzardSettings()
    if self.blizzPanel then return end
    local panel = CreateFrame("Frame", "ESFN_BlizzardSettingsCanvas", UIParent)
    panel:Hide()

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("|cff00d4ffEverything Stats For Nerds|r")

    local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    sub:SetText("Deeply customizable telemetry, statistical confidence intervals, Luck Z-scores, and multi-panel HUD.")

    local dashBtn = makeBtn(panel, "Open Nerd Dashboard", 170, 26, function()
        if ESFN.Dashboard then ESFN.Dashboard:Toggle() end
    end)
    dashBtn:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -20)

    local cfgBtn = makeBtn(panel, "Open HUD Customizer", 170, 26, function()
        self:Toggle()
    end)
    cfgBtn:SetPoint("LEFT", dashBtn, "RIGHT", 12, 0)

    local lockBtn = makeBtn(panel, "Toggle Edit Mode", 150, 26, function()
        local pm = ESFN.ProfileManager
        if pm then
            pm:SetLocked(not pm:IsLocked())
            ESFN:Print(pm:IsLocked() and ESFN.L["LOCKED_MSG"] or ESFN.L["UNLOCKED_MSG"])
        end
    end)
    lockBtn:SetPoint("TOPLEFT", dashBtn, "BOTTOMLEFT", 0, -12)

    local mmBtn = makeBtn(panel, "Minimap Button: ON", 170, 26, function(btn)
        local db = ESFN.DataStore and ESFN.DataStore.globalDB
        if not db then return end
        db.minimap = db.minimap or { hide = false, angle = 220 }
        db.minimap.hide = not db.minimap.hide
        self:UpdateMinimapButton()
        btn.fs:SetText("Minimap Button: " .. (db.minimap.hide and "OFF" or "ON"))
        ESFN.SetButtonStyle(btn, db.minimap.hide and "negative" or "positive")
    end)
    mmBtn:SetPoint("LEFT", lockBtn, "RIGHT", 12, 0)

    local pinSessBtn = makeBtn(panel, "Pin Session: OFF", 170, 26, function(btn)
        if not ESFN.DataStore then return end
        local pinned = ESFN.DataStore:ToggleSessionPinned()
        ESFN:Print(pinned and ESFN.L["SESSION_PINNED_ON_MSG"] or ESFN.L["SESSION_PINNED_OFF_MSG"])
        btn.fs:SetText("Pin Session: " .. (pinned and "ON" or "OFF"))
        ESFN.SetButtonStyle(btn, pinned and "selected_gold" or "default")
    end)
    pinSessBtn:SetPoint("TOPLEFT", lockBtn, "BOTTOMLEFT", 0, -12)

    panel:SetScript("OnShow", function()
        local db = ESFN.DataStore and ESFN.DataStore.globalDB
        local hidden = db and db.minimap and db.minimap.hide
        mmBtn.fs:SetText("Minimap Button: " .. (hidden and "OFF" or "ON"))
        ESFN.SetButtonStyle(mmBtn, hidden and "negative" or "positive")
        local pinned = ESFN.DataStore and ESFN.DataStore:IsSessionPinned()
        pinSessBtn.fs:SetText("Pin Session: " .. (pinned and "ON" or "OFF"))
        ESFN.SetButtonStyle(pinSessBtn, pinned and "selected_gold" or "default")
    end)

    local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", pinSessBtn, "BOTTOMLEFT", 0, -20)
    hint:SetTextColor(0.7, 0.7, 0.7)
    hint:SetText("Slash commands: /esfn stats  |  /esfn config  |  /esfn pin  |  /esfn reset [name]  |  /esfn help")

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, "Everything Stats For Nerds")
        Settings.RegisterAddOnCategory(category)
        self.blizzCategory = category
    elseif InterfaceOptions_AddCategory then
        panel.name = "Everything Stats For Nerds"
        InterfaceOptions_AddCategory(panel)
    end
    self.blizzPanel = panel
end

function OptionsFrame:UpdateMinimapButton()
    local btn = self.minimapBtn
    if not btn then return end
    local db = ESFN.DataStore and ESFN.DataStore.globalDB
    local cfg = db and db.minimap
    if cfg and cfg.hide then
        btn:Hide()
        return
    end
    local angle = (cfg and cfg.angle) or 220
    local rad = math.rad(angle)
    local radius = math.max(80, ((Minimap and Minimap.GetWidth and Minimap:GetWidth() or 140) / 2) + 4)
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
    btn:Show()
end

function OptionsFrame:CreateMinimapButton()
    if self.minimapBtn or not Minimap then return end
    local db = ESFN.DataStore and ESFN.DataStore.globalDB
    if db then
        db.minimap = db.minimap or { hide = false, angle = 220 }
    end

    local btn = CreateFrame("Button", "ESFN_MinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(math.max(8, (Minimap:GetFrameLevel() or 1) + 5))
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", 0, 1)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "RightButton" then
            self:Toggle()
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            local pm = ESFN.ProfileManager
            if pm then
                pm:SetLocked(not pm:IsLocked())
                ESFN:Print(pm:IsLocked() and ESFN.L["LOCKED_MSG"] or ESFN.L["UNLOCKED_MSG"])
                self:Refresh()
            end
        else
            if ESFN.Dashboard then ESFN.Dashboard:Toggle() end
        end
    end)

    btn:SetScript("OnDragStart", function(b)
        b:SetScript("OnUpdate", function()
            local mx, my = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale() or 1
            mx, my = mx / scale, my / scale
            local cx, cy = Minimap:GetCenter()
            if cx and cy then
                local deg = math.deg(math.atan2(my - cy, mx - cx))
                local gDb = ESFN.DataStore and ESFN.DataStore.globalDB
                if gDb then
                    gDb.minimap = gDb.minimap or { hide = false, angle = 220 }
                    gDb.minimap.angle = deg
                end
                self:UpdateMinimapButton()
            end
        end)
    end)
    btn:SetScript("OnDragStop", function(b)
        b:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(b)
        if ESFN.PanelManager and ESFN.PanelManager.ShowWindowBar then
            ESFN.PanelManager:ShowWindowBar(b)
        end
        if not GameTooltip then return end
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOMLEFT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cff00d4ffEverything Stats For Nerds|r")
        GameTooltip:AddLine("|cff00ff00Left-Click:|r Open Nerd Dashboard", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("|cff00ff00Right-Click:|r Open HUD Customizer", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("|cff00ff00Shift+Left-Click:|r Toggle HUD Edit Mode", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("|cff888888Drag to move around Minimap|r")
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        if ESFN.PanelManager and ESFN.PanelManager.ScheduleHideWindowBar then
            ESFN.PanelManager:ScheduleHideWindowBar()
        end
    end)

    self.minimapBtn = btn
    self:UpdateMinimapButton()

    if AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
        AddonCompartmentFrame:RegisterAddon({
            text = "Everything Stats For Nerds",
            icon = "Interface\\Icons\\INV_Misc_Spyglass_03",
            notCheckable = true,
            func = function(_, _, _, _, mouseBtn)
                if mouseBtn == "RightButton" then
                    self:Toggle()
                elseif ESFN.Dashboard then
                    ESFN.Dashboard:Toggle()
                end
            end,
            funcOnEnter = function(menuItem)
                if ESFN.PanelManager and ESFN.PanelManager.ShowWindowBar then
                    ESFN.PanelManager:ShowWindowBar(menuItem)
                end
            end,
            funcOnLeave = function()
                if ESFN.PanelManager and ESFN.PanelManager.ScheduleHideWindowBar then
                    ESFN.PanelManager:ScheduleHideWindowBar()
                end
            end,
        })
    end
end

function OptionsFrame:CreateFrame()
    if self.frame then return self.frame end

    local f = ESFN.CreateBackdropFrame("Frame", "ESFN_OptionsFrame", UIParent)
    f:SetSize(820, 560)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if UISpecialFrames then table.insert(UISpecialFrames, "ESFN_OptionsFrame") end
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.96)
        f:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("|cff00d4ffESFN|r - Multi-Panel & Metric Customizer")

    local closeBtn = makeBtn(f, "X", 24, 22, function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -10)

    f.tabEngineBtn = makeBtn(f, "Engine & Profiles", 122, 22, function()
        self.activeTab = "engine"
        self:Refresh()
    end)
    f.tabEngineBtn:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)

    f.tabPanelsBtn = makeBtn(f, "Panels & Metrics", 118, 22, function()
        self.activeTab = "panels"
        self:Refresh()
    end)
    f.tabPanelsBtn:SetPoint("RIGHT", f.tabEngineBtn, "LEFT", -6, 0)

    local openDashBtn = makeBtn(f, "Dashboard", 86, 22, function()
        f:Hide()
        if ESFN.Dashboard then
            local df = ESFN.Dashboard:CreateFrame()
            df:Show()
            ESFN.Dashboard:Refresh()
        end
    end)
    openDashBtn:SetPoint("RIGHT", f.tabPanelsBtn, "LEFT", -10, 0)

    local panelsView = CreateFrame("Frame", nil, f)
    panelsView:SetAllPoints(f)
    f.panelsView = panelsView

    local engineView = CreateFrame("Frame", nil, f)
    engineView:SetAllPoints(f)
    engineView:Hide()
    f.engineView = engineView

    -- Panels & Metrics View: Top bar
    f.lockBtn = makeBtn(panelsView, "Unlock HUD (Edit Mode)", 148, 22, function()
        local pm = ESFN.ProfileManager
        pm:SetLocked(not pm:IsLocked())
        self:Refresh()
    end)
    f.lockBtn:SetPoint("TOPLEFT", 14, -40)

    local addBarBtn = makeBtn(panelsView, "+ New Panel", 88, 22, function()
        local id = ESFN.ProfileManager:AddPanel("New Panel", "HORIZONTAL")
        self.selectedPanelId = id
        self:Refresh()
    end)
    addBarBtn:SetPoint("LEFT", f.lockBtn, "RIGHT", 8, 0)

    local addFloatBtn = makeBtn(panelsView, "+ Floating Widget", 112, 22, function()
        local id = ESFN.ProfileManager:AddPanel("Floating Widget", "FLOATING")
        self.selectedPanelId = id
        self:Refresh()
    end)
    addFloatBtn:SetPoint("LEFT", addBarBtn, "RIGHT", 6, 0)

    -- Starter Presets row
    local presetLbl = panelsView:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    presetLbl:SetPoint("TOPLEFT", 14, -68)
    presetLbl:SetText("Presets:")

    local presets = ESFN.ProfileManager.GetStarterPresets and ESFN.ProfileManager.GetStarterPresets() or {}
    local prevP = presetLbl
    for _, info in ipairs(presets) do
        if info.quick then
            local pName = info.name
            local pb = makeBtn(panelsView, pName, 112, 18, function()
                self:ShowPresetConfirmModal(pName)
            end)
            pb:HookScript("OnEnter", function(btn)
                if GameTooltip then
                    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
                    GameTooltip:ClearLines()
                    GameTooltip:AddLine(pName, 0, 0.85, 1)
                    if info.desc then
                        GameTooltip:AddLine(info.desc, 0.9, 0.9, 0.9, true)
                    end
                    GameTooltip:AddLine("Click to apply as a new profile or overwrite current (with confirmation).", 0.65, 0.65, 0.65, true)
                    GameTooltip:Show()
                end
            end)
            pb:HookScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)
            pb:SetPoint("LEFT", prevP, "RIGHT", 6, 0)
            prevP = pb
        end
    end

    f.allPresetsBtn = makeBtn(panelsView, "All Presets (" .. tostring(#presets) .. ") v", 118, 18, function()
        self:TogglePresetMenu()
    end)
    f.allPresetsBtn:SetPoint("LEFT", prevP, "RIGHT", 8, 0)

    f.profBtn = makeBtn(panelsView, "Profile: Default v", 140, 22, function()
        self:ToggleProfileMenu()
    end)
    f.profBtn:SetPoint("LEFT", addFloatBtn, "RIGHT", 14, 0)

    local newProfBtn = makeBtn(panelsView, "+ Char Profile", 90, 22, function()
        local pm = ESFN.ProfileManager
        local cKey = ESFN:GetPlayerKey()
        if not pm:SwitchProfile(cKey) then
            pm:CreateProfile(cKey, pm.activeProfileName)
        end
        self.selectedPanelId = nil
        ESFN:Print("Switched to character profile: |cff00ff00" .. cKey .. "|r")
        self:Refresh()
    end)
    newProfBtn:SetPoint("LEFT", f.profBtn, "RIGHT", 6, 0)

    f.undoBtn = makeBtn(panelsView, "Undo", 54, 22, function()
        local pm = ESFN.ProfileManager
        local ok, restoredName = pm:UndoProfileChange()
        if ok then
            self.selectedPanelId = nil
            ESFN:Print(string.format(ESFN.L["PROFILE_UNDO_MSG"], tostring(restoredName)))
            self:Refresh()
        end
    end)
    f.undoBtn:HookScript("OnEnter", function(btn)
        if GameTooltip and ESFN.ProfileManager:CanUndoProfileChange() then
            local pName = ESFN.ProfileManager:GetUndoBackupInfo()
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine("Undo Last Overwrite", 1, 0.82, 0)
            GameTooltip:AddLine("Restore previous layout for profile: " .. tostring(pName), 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    f.undoBtn:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.undoBtn:SetPoint("LEFT", newProfBtn, "RIGHT", 6, 0)

    -- Left column: Panel List
    local pHdr = panelsView:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pHdr:SetPoint("TOPLEFT", 14, -96)
    pHdr:SetText("HUD Panels")

    local panelScroll = CreateFrame("ScrollFrame", "ESFN_PanelListScroll", panelsView, "UIPanelScrollFrameTemplate")
    panelScroll:SetPoint("TOPLEFT", 14, -116)
    panelScroll:SetSize(164, 424)
    f.panelListContainer = CreateFrame("Frame", nil, panelScroll)
    f.panelListContainer:SetSize(160, 424)
    panelScroll:SetScrollChild(f.panelListContainer)
    f.panelRowBtns = {}

    -- Middle column: Selected Panel Settings & Active Metrics
    local mHdr = panelsView:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    mHdr:SetPoint("TOPLEFT", 206, -96)
    mHdr:SetWidth(300)
    mHdr:SetJustifyH("LEFT")
    if mHdr.SetWordWrap then mHdr:SetWordWrap(false) end
    mHdr:SetText("Selected Panel & Placed Metrics")
    f.mHdr = mHdr

    f.panelControls = CreateFrame("Frame", nil, panelsView)
    f.panelControls:SetPoint("TOPLEFT", 206, -116)
    f.panelControls:SetSize(300, 82)

    f.enableBtn = makeBtn(f.panelControls, "Enabled", 64, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.enabled = not p.enabled; ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.enableBtn:SetPoint("TOPLEFT", 0, 0)

    f.layoutBtn = makeBtn(f.panelControls, "HORIZONTAL", 88, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.layout = nextInCycle(LAYOUT_CYCLE, p.layout); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.layoutBtn:SetPoint("LEFT", f.enableBtn, "RIGHT", 4, 0)

    f.renamePanelBtn = makeBtn(f.panelControls, "Rename", 56, 20, function()
        self:PromptRenamePanel(self.selectedPanelId)
    end)
    f.renamePanelBtn:SetPoint("LEFT", f.layoutBtn, "RIGHT", 4, 0)

    f.delPanelBtn = makeBtn(f.panelControls, "Delete", 54, 20, function()
        self:PromptDeletePanel(self.selectedPanelId)
    end, { style = "danger" })
    f.delPanelBtn:SetPoint("LEFT", f.renamePanelBtn, "RIGHT", 4, 0)

    f.visBtn = makeBtn(f.panelControls, "Vis: ALWAYS", 110, 20, function()
        local p = self:GetSelectedPanel()
        if p then
            p.visibility = p.visibility or { mode = "ALWAYS", fadeAlpha = 0.25 }
            p.visibility.mode = nextInCycle(VIS_CYCLE, p.visibility.mode)
            ESFN.ProfileManager:NotifyChange()
            self:Refresh()
        end
    end)
    f.visBtn:SetPoint("TOPLEFT", 0, -25)

    f.bgBtn = makeBtn(f.panelControls, "BG: Dark", 66, 20, function()
        local p = self:GetSelectedPanel()
        if p then
            p.style = p.style or {}
            local curA = p.style.bgColor and p.style.bgColor[4] or 0.75
            if curA > 0.1 then
                p.style.bgColor = { 0, 0, 0, 0 }
                p.style.borderSize = 0
            else
                p.style.bgColor = { 0.05, 0.06, 0.09, 0.78 }
                p.style.borderSize = 1
            end
            ESFN.ProfileManager:NotifyChange()
            self:Refresh()
        end
    end)
    f.bgBtn:SetPoint("LEFT", f.visBtn, "RIGHT", 4, 0)

    f.fontMinusBtn = makeBtn(f.panelControls, "A-", 25, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.style = p.style or {}; p.style.fontSize = math.max(8, (p.style.fontSize or 12) - 1); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.fontMinusBtn:SetPoint("LEFT", f.bgBtn, "RIGHT", 4, 0)

    f.fontPlusBtn = makeBtn(f.panelControls, "A+", 25, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.style = p.style or {}; p.style.fontSize = math.min(24, (p.style.fontSize or 12) + 1); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.fontPlusBtn:SetPoint("LEFT", f.fontMinusBtn, "RIGHT", 2, 0)

    f.scaleMinusBtn = makeBtn(f.panelControls, "S-", 24, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.style = p.style or {}; p.style.scale = math.max(0.6, math.floor(((p.style.scale or 1.0) - 0.1) * 10 + 0.5) / 10); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.scaleMinusBtn:SetPoint("LEFT", f.fontPlusBtn, "RIGHT", 4, 0)

    f.scalePlusBtn = makeBtn(f.panelControls, "S+", 24, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.style = p.style or {}; p.style.scale = math.min(2.0, math.floor(((p.style.scale or 1.0) + 0.1) * 10 + 0.5) / 10); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.scalePlusBtn:SetPoint("LEFT", f.scaleMinusBtn, "RIGHT", 2, 0)

    f.fontFamilyBtn = makeBtn(f.panelControls, "Font: Friz Quadrata", 128, 20, function()
        local p = self:GetSelectedPanel()
        if not p then return end
        local fonts = ESFN:GetAvailableFonts()
        p.style = p.style or {}
        p.style.font = nextInCycle(fonts, p.style.font or "Friz Quadrata")
        ESFN.ProfileManager:NotifyChange()
        self:Refresh()
    end)
    f.fontFamilyBtn:SetPoint("TOPLEFT", 0, -50)

    f.gridColsBtn = makeBtn(f.panelControls, "Cols: 2", 52, 20, function()
        local p = self:GetSelectedPanel()
        if not p then return end
        p.gridCols = ((p.gridCols or 2) % 6) + 1
        ESFN.ProfileManager:NotifyChange()
        self:Refresh()
    end)
    f.gridColsBtn:SetPoint("LEFT", f.fontFamilyBtn, "RIGHT", 4, 0)

    f.badgeModeBtn = makeBtn(f.panelControls, string.format(ESFN.L["BADGE_MODE_LABEL"], ESFN.L["BADGE_MODE_AUTO"]), 74, 20, function()
        local p = self:GetSelectedPanel()
        if not p then return end
        p.windowBadgeMode = nextInCycle(BADGE_MODE_CYCLE, p.windowBadgeMode or "auto")
        ESFN.ProfileManager:NotifyChange()
        self:Refresh()
    end)
    f.badgeModeBtn:SetPoint("LEFT", f.gridColsBtn, "RIGHT", 4, 0)
    f.badgeModeBtn:HookScript("OnEnter", function(selfBtn)
        if GameTooltip then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(ESFN.L["BADGE_MODE_TIP_TITLE"], 0, 0.85, 1)
            GameTooltip:AddLine(ESFN.L["BADGE_MODE_TIP_BODY"], 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    f.badgeModeBtn:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    f.scaleLbl = f.panelControls:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.scaleLbl:SetPoint("LEFT", f.badgeModeBtn, "RIGHT", 6, 0)
    f.scaleLbl:SetText("100%")

    local slotScroll = CreateFrame("ScrollFrame", "ESFN_SlotListScroll", panelsView, "UIPanelScrollFrameTemplate")
    slotScroll:SetPoint("TOPLEFT", 206, -196)
    slotScroll:SetSize(296, 344)
    f.slotContainer = CreateFrame("Frame", nil, slotScroll)
    f.slotContainer:SetSize(294, 344)
    slotScroll:SetScrollChild(f.slotContainer)
    f.slotRows = {}

    f.emptySlotsHint = f.slotContainer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.emptySlotsHint:SetPoint("TOPLEFT", 8, -18)
    f.emptySlotsHint:SetPoint("TOPRIGHT", -8, -18)
    f.emptySlotsHint:SetJustifyH("CENTER")
    f.emptySlotsHint:SetTextColor(0.58, 0.65, 0.74, 1)
    f.emptySlotsHint:SetWordWrap(true)
    f.emptySlotsHint:Hide()

    -- Right column: Metric Picker (click to add to selected panel)
    local aHdr = panelsView:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    aHdr:SetPoint("TOPLEFT", 530, -96)
    aHdr:SetText("Add Metrics (Click to Add)")

    f.catBtns = {}
    local cats = ESFN.Metrics:GetCategories()
    for i, cat in ipairs(cats) do
        local short = (cat:match("^(%S+)") or cat):gsub(",$", "")
        local cb = makeBtn(panelsView, short, 64, 20, function()
            self.selectedCategory = cat
            if f.pickerSearch then f.pickerSearch:SetText("") end
            self:Refresh()
        end)
        cb:SetPoint("TOPLEFT", 530 + (i - 1) * 67, -116)
        f.catBtns[cat] = cb
    end

    f.pickerSearch = CreateFrame("EditBox", nil, panelsView, "InputBoxTemplate")
    f.pickerSearch:SetSize(208, 20)
    f.pickerSearch:SetPoint("TOPLEFT", 534, -142)
    f.pickerSearch:SetAutoFocus(false)
    f.pickerSearch:SetScript("OnEscapePressed", f.pickerSearch.ClearFocus)
    f.pickerSearch:SetScript("OnTextChanged", function()
        self:Refresh()
    end)

    local searchPh = f.pickerSearch:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", 4, 0)
    searchPh:SetText("Search all metrics...")
    f.pickerSearchPh = searchPh

    local clearSearchBtn = makeBtn(panelsView, "Clr", 34, 20, function()
        f.pickerSearch:SetText("")
        f.pickerSearch:ClearFocus()
        self:Refresh()
    end)
    clearSearchBtn:SetPoint("LEFT", f.pickerSearch, "RIGHT", 6, 0)

    local pickerScroll = CreateFrame("ScrollFrame", "ESFN_PickerScroll", panelsView, "UIPanelScrollFrameTemplate")
    pickerScroll:SetPoint("TOPLEFT", 530, -168)
    pickerScroll:SetSize(252, 372)
    local pickerChild = CreateFrame("Frame", nil, pickerScroll)
    pickerChild:SetSize(248, 700)
    pickerScroll:SetScrollChild(pickerChild)
    f.pickerChild = pickerChild
    f.pickerBtns = {}

    -- Engine & Profiles View
    local ciCard = ESFN.CreateBackdropFrame("Frame", nil, engineView)
    ciCard:SetSize(788, 130)
    ciCard:SetPoint("TOPLEFT", 16, -46)
    if ciCard.SetBackdrop then
        ciCard:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        ciCard:SetBackdropColor(0.08, 0.10, 0.14, 0.9)
        ciCard:SetBackdropBorderColor(0.22, 0.30, 0.42, 0.9)
    end

    local ciHdr = ciCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ciHdr:SetPoint("TOPLEFT", 14, -12)
    ciHdr:SetText("Confidence Intervals & Bootstrap Resampling Engine")

    local ciDesc = ciCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ciDesc:SetPoint("TOPLEFT", 14, -32)
    ciDesc:SetText("Hybrid Renewal Delta-Method (events) & Newey-West HAC (fine ticks) CIs + optional Pairs / Circular Block BCa Bootstrap (n >= 8).")

    f.ciToggleBtn = makeBtn(ciCard, "Global CI: ON", 115, 22, function()
        local pm = ESFN.ProfileManager
        pm:SetShowCI(not pm:GetShowCI())
        self:Refresh()
    end)
    f.ciToggleBtn:SetPoint("TOPLEFT", 14, -56)

    f.ciLevelBtn = makeBtn(ciCard, "Level: 95%", 95, 22, function()
        local pm = ESFN.ProfileManager
        local cur = pm:GetCILevel()
        local nxt = (cur == 90 and 95) or (cur == 95 and 99) or 90
        pm:SetCILevel(nxt)
        self:Refresh()
    end)
    f.ciLevelBtn:SetPoint("LEFT", f.ciToggleBtn, "RIGHT", 8, 0)

    f.bootToggleBtn = makeBtn(ciCard, "Bootstrap: OFF", 115, 22, function()
        local pm = ESFN.ProfileManager
        pm:SetBootstrapEnabled(not pm:GetBootstrapConfig().enabled)
        self:Refresh()
    end)
    f.bootToggleBtn:SetPoint("TOPLEFT", 14, -88)

    f.bootLowBtn = makeBtn(ciCard, "Low CPU", 68, 22, function()
        ESFN.ProfileManager:SetBootstrapEnabled(true)
        ESFN.ProfileManager:SetBootstrapPreset("LOW")
        self:Refresh()
    end)
    f.bootLowBtn:SetPoint("LEFT", f.bootToggleBtn, "RIGHT", 8, 0)

    f.bootMedBtn = makeBtn(ciCard, "Med CPU", 68, 22, function()
        ESFN.ProfileManager:SetBootstrapEnabled(true)
        ESFN.ProfileManager:SetBootstrapPreset("MEDIUM")
        self:Refresh()
    end)
    f.bootMedBtn:SetPoint("LEFT", f.bootLowBtn, "RIGHT", 4, 0)

    f.bootHighBtn = makeBtn(ciCard, "Heavy CPU", 76, 22, function()
        ESFN.ProfileManager:SetBootstrapEnabled(true)
        ESFN.ProfileManager:SetBootstrapPreset("HIGH")
        self:Refresh()
    end)
    f.bootHighBtn:SetPoint("LEFT", f.bootMedBtn, "RIGHT", 4, 0)

    local bMinus = makeBtn(ciCard, "B-", 28, 22, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams((b.resamples or 400) - 100, nil)
        self:Refresh()
    end)
    bMinus:SetPoint("LEFT", f.bootHighBtn, "RIGHT", 10, 0)
    f.bootBMinus = bMinus
    f.bootBLabel = ciCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bootBLabel:SetPoint("LEFT", bMinus, "RIGHT", 6, 0)
    f.bootBLabel:SetText("B=400")
    local bPlus = makeBtn(ciCard, "B+", 28, 22, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams((b.resamples or 400) + 100, nil)
        self:Refresh()
    end)
    bPlus:SetPoint("LEFT", f.bootBLabel, "RIGHT", 6, 0)
    f.bootBPlus = bPlus

    local ttlMinus = makeBtn(ciCard, "TTL-", 38, 22, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams(nil, (b.cacheTTL or 1.5) - 0.5)
        self:Refresh()
    end)
    ttlMinus:SetPoint("LEFT", bPlus, "RIGHT", 10, 0)
    f.bootTtlMinus = ttlMinus
    f.bootTTLLabel = ciCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bootTTLLabel:SetPoint("LEFT", ttlMinus, "RIGHT", 6, 0)
    f.bootTTLLabel:SetText("1.5s")
    local ttlPlus = makeBtn(ciCard, "TTL+", 38, 22, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams(nil, (b.cacheTTL or 1.5) + 0.5)
        self:Refresh()
    end)
    ttlPlus:SetPoint("LEFT", f.bootTTLLabel, "RIGHT", 6, 0)
    f.bootTtlPlus = ttlPlus

    -- Profile Import / Export Card
    local ieCard = ESFN.CreateBackdropFrame("Frame", nil, engineView)
    ieCard:SetSize(788, 110)
    ieCard:SetPoint("TOPLEFT", ciCard, "BOTTOMLEFT", 0, -14)
    if ieCard.SetBackdrop then
        ieCard:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        ieCard:SetBackdropColor(0.08, 0.10, 0.14, 0.9)
        ieCard:SetBackdropBorderColor(0.22, 0.30, 0.42, 0.9)
    end

    local ieHdr = ieCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ieHdr:SetPoint("TOPLEFT", 14, -12)
    ieHdr:SetText("Profile Import & Export")

    local ieDesc = ieCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ieDesc:SetPoint("TOPLEFT", 14, -32)
    ieDesc:SetText("Export your active HUD profile as a shareable string, or paste a profile string below to import it.")

    f.ieEdit = CreateFrame("EditBox", nil, ieCard, "InputBoxTemplate")
    f.ieEdit:SetSize(570, 22)
    f.ieEdit:SetPoint("TOPLEFT", 18, -62)
    f.ieEdit:SetAutoFocus(false)
    f.ieEdit:SetScript("OnEscapePressed", f.ieEdit.ClearFocus)

    local expBtn = makeBtn(ieCard, "Export", 80, 22, function()
        local str = ESFN.ProfileManager:ExportActiveProfile()
        f.ieEdit:SetText(str)
        f.ieEdit:HighlightText()
        f.ieEdit:SetFocus()
        ESFN:Print("Profile exported to box (Ctrl+C to copy).")
    end)
    expBtn:SetPoint("LEFT", f.ieEdit, "RIGHT", 10, 0)

    local impBtn = makeBtn(ieCard, "Import", 80, 22, function()
        local str = f.ieEdit:GetText()
        local okValid, err = ESFN.ProfileManager:ValidateImport(str)
        if not okValid then
            ESFN:Print("|cffff4444Import failed:|r " .. tostring(err))
            return
        end
        self:ShowConfirmModal({
            title = "Import Profile",
            body = "Enter a name for the imported profile (leave blank for an automatic name):",
            confirmText = "Import",
            hasInput = true,
            defaultInput = "",
            onConfirm = function(inputName)
                local target = inputName and inputName:match("^%s*(.-)%s*$") or ""
                local ok, res = ESFN.ProfileManager:ImportProfile(str, target ~= "" and target or nil)
                if ok then
                    ESFN:Print("Imported profile: |cff00ff00" .. tostring(res) .. "|r")
                    f.ieEdit:SetText("")
                    self.selectedPanelId = nil
                    self:Refresh()
                else
                    ESFN:Print("|cffff4444Import failed:|r " .. tostring(res))
                end
            end,
        })
    end)
    impBtn:SetPoint("LEFT", expBtn, "RIGHT", 6, 0)

    -- Session Persistence (Pinned Session) Card
    local sessCard = ESFN.CreateBackdropFrame("Frame", nil, engineView)
    sessCard:SetSize(788, 108)
    sessCard:SetPoint("TOPLEFT", ieCard, "BOTTOMLEFT", 0, -14)
    if sessCard.SetBackdrop then
        sessCard:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        sessCard:SetBackdropColor(0.08, 0.10, 0.14, 0.9)
        sessCard:SetBackdropBorderColor(0.22, 0.30, 0.42, 0.9)
    end

    local sessHdr = sessCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    sessHdr:SetPoint("TOPLEFT", 14, -12)
    sessHdr:SetText("Session Persistence (Pinned Session Mode)")

    local sessDesc = sessCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sessDesc:SetPoint("TOPLEFT", 14, -32)
    sessDesc:SetPoint("TOPRIGHT", -14, -32)
    sessDesc:SetJustifyH("LEFT")
    sessDesc:SetWordWrap(true)
    sessDesc:SetText("When pinned, Session counters and CI accumulators persist across logouts using online playtime only (offline time is excluded) until you Archive & Reset. Saved runs are protected in History.")

    f.pinSessToggleBtn = makeBtn(sessCard, "Pin Session: OFF", 148, 22, function()
        if ESFN.DataStore then
            local pinned = ESFN.DataStore:ToggleSessionPinned()
            ESFN:Print(pinned and ESFN.L["SESSION_PINNED_ON_MSG"] or ESFN.L["SESSION_PINNED_OFF_MSG"])
            self:Refresh()
        end
    end)
    f.pinSessToggleBtn:SetPoint("TOPLEFT", 14, -70)

    local openHistBtn = makeBtn(sessCard, "Browse History", 122, 22, function()
        f:Hide()
        if ESFN.Dashboard then
            ESFN.Dashboard:OpenToTab("history")
        end
    end)
    openHistBtn:SetPoint("LEFT", f.pinSessToggleBtn, "RIGHT", 8, 0)

    local archiveResetBtn = makeBtn(sessCard, "Archive & Reset Session", 156, 22, function()
        f:Hide()
        if ESFN.Dashboard then
            ESFN.Dashboard:OpenToTab("overview")
            ESFN.Dashboard:ShowResetConfirmModal()
        end
    end, { style = "danger" })
    archiveResetBtn:SetPoint("LEFT", openHistBtn, "RIGHT", 8, 0)

    f:SetScript("OnHide", function()
        if f.presetModal then f.presetModal:Hide() end
        if f.confirmModal then f.confirmModal:Hide() end
        if f.profileMenu then f.profileMenu:Hide() end
        if f.presetMenu then f.presetMenu:Hide() end
        self:HidePanelContextMenu()
        if ESFN.PanelManager and ESFN.PanelManager.UpdateSelectionHighlights then
            ESFN.PanelManager:UpdateSelectionHighlights()
        end
    end)

    f:Hide()
    self.frame = f
    return f
end

function OptionsFrame:ShowPresetConfirmModal(presetName)
    local f = self:CreateFrame()
    if not f.presetModal then
        local overlay = ESFN.CreateBackdropFrame("Frame", nil, f)
        overlay:SetAllPoints(f)
        overlay:SetFrameLevel(f:GetFrameLevel() + 20)
        overlay:EnableMouse(true)
        if overlay.SetBackdrop then
            overlay:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
            overlay:SetBackdropColor(0, 0, 0, 0.65)
        end

        local box = ESFN.CreateBackdropFrame("Frame", nil, overlay)
        box:SetSize(450, 196)
        box:SetPoint("CENTER")
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            box:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            box:SetBackdropBorderColor(0.95, 0.65, 0.15, 0.95)
        end

        box.title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        box.title:SetPoint("TOPLEFT", 16, -14)

        box.body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        box.body:SetPoint("TOPLEFT", 16, -42)
        box.body:SetPoint("TOPRIGHT", -16, -42)
        box.body:SetJustifyH("LEFT")
        box.body:SetWordWrap(true)

        box.newBtn = makeBtn(box, ESFN.L["PRESET_BTN_NEW"], 145, 24, function()
            local pName = overlay._pendingPreset
            overlay:Hide()
            if pName then
                local createdName = ESFN.ProfileManager:ApplyPresetAsNew(pName)
                self.selectedPanelId = nil
                ESFN:Print(string.format(ESFN.L["PRESET_CREATED_MSG"], tostring(createdName), tostring(pName)))
                self:Refresh()
            end
        end, { style = "primary" })
        box.newBtn:SetPoint("BOTTOMLEFT", 16, 14)

        box.overwriteBtn = makeBtn(box, ESFN.L["PRESET_BTN_OVERWRITE"], 135, 24, function()
            local pName = overlay._pendingPreset
            overlay:Hide()
            if pName then
                local activeName = ESFN.ProfileManager.activeProfileName
                ESFN.ProfileManager:ApplyPreset(pName)
                self.selectedPanelId = nil
                ESFN:Print(string.format(ESFN.L["PRESET_APPLIED_MSG"], tostring(pName), tostring(activeName)))
                self:Refresh()
            end
        end, { style = "danger" })
        box.overwriteBtn:SetPoint("LEFT", box.newBtn, "RIGHT", 10, 0)

        box.cancelBtn = makeBtn(box, ESFN.L["PRESET_BTN_CANCEL"], 80, 24, function()
            overlay:Hide()
        end)
        box.cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

        overlay.box = box
        f.presetModal = overlay
    end

    local modal = f.presetModal
    modal._pendingPreset = presetName
    local activeName = ESFN.ProfileManager.activeProfileName or "Default"
    local meta = ESFN.ProfileManager.GetStarterPresetMeta and ESFN.ProfileManager.GetStarterPresetMeta(presetName)
    local descLine = (meta and meta.desc) and ("|cffb8d4e8" .. meta.desc .. "|r\n\n") or ""
    modal.box.title:SetText(string.format(ESFN.L["PRESET_MODAL_TITLE"], tostring(presetName)))
    modal.box.body:SetText(descLine .. string.format(ESFN.L["PRESET_MODAL_BODY"], tostring(activeName)))
    if f.profileMenu then f.profileMenu:Hide() end
    if f.presetMenu then f.presetMenu:Hide() end
    self:HidePanelContextMenu()
    modal:Show()
end

function OptionsFrame:ShowConfirmModal(opts)
    local f = self:CreateFrame()
    if f.profileMenu then f.profileMenu:Hide() end
    if f.presetMenu then f.presetMenu:Hide() end
    self:HidePanelContextMenu()
    if not f.confirmModal then
        local overlay = ESFN.CreateBackdropFrame("Frame", nil, f)
        overlay:SetAllPoints(f)
        overlay:SetFrameLevel(f:GetFrameLevel() + 25)
        overlay:EnableMouse(true)
        if overlay.SetBackdrop then
            overlay:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
            overlay:SetBackdropColor(0, 0, 0, 0.65)
        end

        local box = ESFN.CreateBackdropFrame("Frame", nil, overlay)
        box:SetSize(420, 155)
        box:SetPoint("CENTER")
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            box:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            box:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end

        box.title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        box.title:SetPoint("TOPLEFT", 16, -14)

        box.body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        box.body:SetPoint("TOPLEFT", 16, -42)
        box.body:SetPoint("TOPRIGHT", -16, -42)
        box.body:SetJustifyH("LEFT")
        box.body:SetWordWrap(true)

        box.input = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
        box.input:SetSize(380, 22)
        box.input:SetPoint("BOTTOMLEFT", 20, 50)
        box.input:SetAutoFocus(false)
        box.input:SetScript("OnEscapePressed", function()
            overlay:Hide()
        end)
        box.input:SetScript("OnEnterPressed", function()
            if box.confirmBtn then
                local fn = box.confirmBtn:GetScript("OnClick")
                if fn then fn(box.confirmBtn) end
            end
        end)

        box.confirmBtn = makeBtn(box, "Confirm", 130, 24, function()
            local o = overlay._opts
            local text = box.input:GetText()
            overlay:Hide()
            if o and o.onConfirm then
                o.onConfirm(text)
            end
        end)
        box.confirmBtn:SetPoint("BOTTOMLEFT", 16, 14)

        box.cancelBtn = makeBtn(box, "Cancel", 80, 24, function()
            overlay:Hide()
        end)
        box.cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

        overlay.box = box
        f.confirmModal = overlay
    end

    local modal = f.confirmModal
    modal._opts = opts or {}
    local box = modal.box
    box.title:SetText(opts.title or "Confirm")
    box.body:SetText(opts.body or "")
    box.confirmBtn.fs:SetText(opts.confirmText or "Confirm")
    box.cancelBtn.fs:SetText(opts.cancelText or "Cancel")

    if box.SetBackdropBorderColor then
        if opts.isDestructive then
            box:SetBackdropBorderColor(0.85, 0.3, 0.25, 0.95)
        else
            box:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end
    end
    ESFN.SetButtonStyle(box.confirmBtn, opts.isDestructive and "danger" or "primary")

    if opts.hasInput then
        box:SetHeight(170)
        box.input:SetText(opts.defaultInput or "")
        box.input:Show()
        box.input:SetFocus()
        box.input:HighlightText()
    else
        box:SetHeight(140)
        box.input:Hide()
        box.input:ClearFocus()
    end

    modal:Show()
end

function OptionsFrame:PromptRenamePanel(panelId)
    local profile = ESFN.ProfileManager and ESFN.ProfileManager:GetProfile()
    local p = panelId and profile and profile.panels and profile.panels[panelId]
    if not p then return end
    self:ShowConfirmModal({
        title = "Rename Panel",
        body = "Enter a new display name for this panel:",
        confirmText = "Rename",
        hasInput = true,
        defaultInput = p.name or "",
        onConfirm = function(newName)
            local ok, res = ESFN.ProfileManager:RenamePanel(panelId, newName)
            if ok then
                ESFN:Print("Renamed panel to: |cff00ff00" .. tostring(res) .. "|r")
                self:Refresh()
            else
                ESFN:Print("|cffff4444Rename failed:|r " .. tostring(res))
            end
        end,
    })
end

function OptionsFrame:PromptDeletePanel(panelId)
    local profile = ESFN.ProfileManager and ESFN.ProfileManager:GetProfile()
    local p = panelId and profile and profile.panels and profile.panels[panelId]
    if not p then return end
    local pName = p.name or panelId
    self:ShowConfirmModal({
        title = "Delete Panel: |cffff6666" .. tostring(pName) .. "|r",
        body = "Remove this panel and all of its placed metrics from profile |cffffd100" .. tostring(ESFN.ProfileManager.activeProfileName) .. "|r?",
        confirmText = "Delete Panel",
        isDestructive = true,
        onConfirm = function()
            ESFN.ProfileManager:DeletePanel(panelId)
            if self.selectedPanelId == panelId then
                self.selectedPanelId = nil
            end
            self:Refresh()
        end,
    })
end

function OptionsFrame:IsPanelsEditOpen()
    return self.frame ~= nil and self.frame:IsShown() and self.activeTab == "panels"
end

function OptionsFrame:GetHighlightedPanelId()
    if self:IsPanelsEditOpen() then
        return self.selectedPanelId
    end
    return nil
end

function OptionsFrame:HidePanelContextMenu()
    local f = self.frame
    if not f then return end
    if f.panelContextOverlay then f.panelContextOverlay:Hide() end
    if f.panelContextMenu then f.panelContextMenu:Hide() end
end

function OptionsFrame:ShowPanelContextMenu(panelId, anchorBtn)
    local f = self:CreateFrame()
    if self.activeTab ~= "panels" or not f:IsShown() then return end
    local profile = ESFN.ProfileManager and ESFN.ProfileManager:GetProfile()
    local p = panelId and profile and profile.panels and profile.panels[panelId]
    if not p then return end

    if f.profileMenu then f.profileMenu:Hide() end

    if not f.panelContextOverlay then
        local overlay = CreateFrame("Button", nil, f)
        overlay:SetAllPoints(f)
        overlay:SetFrameLevel(f:GetFrameLevel() + 17)
        overlay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        overlay:SetScript("OnClick", function()
            self:HidePanelContextMenu()
        end)
        overlay:Hide()
        f.panelContextOverlay = overlay
    end

    if not f.panelContextMenu then
        local m = ESFN.CreateBackdropFrame("Frame", nil, f)
        m:SetSize(164, 146)
        m:SetFrameLevel(f:GetFrameLevel() + 18)
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        if m.SetBackdrop then
            m:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            m:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            m:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end

        m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        m.title:SetPoint("TOPLEFT", 8, -8)
        m.title:SetPoint("TOPRIGHT", -8, -8)
        m.title:SetJustifyH("LEFT")
        if m.title.SetWordWrap then m.title:SetWordWrap(false) end
        m.title:SetTextColor(0, 0.85, 1, 1)

        m.renameBtn = makeBtn(m, "Rename Panel", 148, 20, function()
            local targetId = m._panelId
            self:HidePanelContextMenu()
            self:PromptRenamePanel(targetId)
        end)
        m.renameBtn:SetPoint("TOPLEFT", 8, -26)

        m.toggleBtn = makeBtn(m, "Disable Panel", 148, 20, function()
            local targetId = m._panelId
            self:HidePanelContextMenu()
            local prof = ESFN.ProfileManager:GetProfile()
            local cfg = targetId and prof and prof.panels and prof.panels[targetId]
            if cfg then
                cfg.enabled = not cfg.enabled
                ESFN.ProfileManager:NotifyChange()
                self:Refresh()
            end
        end)
        m.toggleBtn:SetPoint("TOPLEFT", 8, -49)

        m.dupBtn = makeBtn(m, "Duplicate Panel", 148, 20, function()
            local targetId = m._panelId
            self:HidePanelContextMenu()
            local newId = ESFN.ProfileManager:DuplicatePanel(targetId)
            if newId then
                self.selectedPanelId = newId
                local prof = ESFN.ProfileManager:GetProfile()
                local newCfg = prof and prof.panels and prof.panels[newId]
                ESFN:Print("Duplicated panel: |cff00ff00" .. tostring(newCfg and newCfg.name or newId) .. "|r")
                self:Refresh()
            end
        end)
        m.dupBtn:SetPoint("TOPLEFT", 8, -72)

        m.resetPosBtn = makeBtn(m, "Reset Position", 148, 20, function()
            local targetId = m._panelId
            self:HidePanelContextMenu()
            if ESFN.ProfileManager:ResetPanelPosition(targetId) then
                ESFN:Print("Reset position for panel: |cffffd100" .. tostring(m._panelName or targetId) .. "|r")
                self:Refresh()
            end
        end)
        m.resetPosBtn:SetPoint("TOPLEFT", 8, -95)

        m.deleteBtn = makeBtn(m, "Delete Panel", 148, 20, function()
            local targetId = m._panelId
            self:HidePanelContextMenu()
            self:PromptDeletePanel(targetId)
        end, { style = "danger" })
        m.deleteBtn:SetPoint("TOPLEFT", 8, -118)

        m:Hide()
        f.panelContextMenu = m
    end

    local m = f.panelContextMenu
    m._panelId = panelId
    m._panelName = p.name or panelId
    m.title:SetText(m._panelName)
    m.toggleBtn.fs:SetText(p.enabled and "Disable Panel" or "Enable Panel")

    m:ClearAllPoints()
    if not anchorBtn and f.panelRowBtns then
        for _, rowBtn in ipairs(f.panelRowBtns) do
            if rowBtn:IsShown() and rowBtn._panelId == panelId then
                anchorBtn = rowBtn
                break
            end
        end
    end
    if anchorBtn then
        m:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 8, -2)
    else
        m:SetPoint("CENTER", f, "CENTER", 0, 0)
    end

    f.panelContextOverlay:Show()
    m:Show()
end

function OptionsFrame:TogglePresetMenu()
    local f = self:CreateFrame()
    self:HidePanelContextMenu()
    if f.profileMenu then f.profileMenu:Hide() end
    if f.presetMenu and f.presetMenu:IsShown() then
        f.presetMenu:Hide()
        return
    end
    self:RefreshPresetMenu()
    f.presetMenu:Show()
end

function OptionsFrame:RefreshPresetMenu()
    local f = self:CreateFrame()
    if not f.presetMenu then
        local m = ESFN.CreateBackdropFrame("Frame", nil, f)
        m:SetWidth(460)
        m:SetPoint("TOPLEFT", f.allPresetsBtn, "BOTTOMLEFT", -210, -2)
        m:SetFrameLevel(f:GetFrameLevel() + 18)
        m:EnableMouse(true)
        if m.SetBackdrop then
            m:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            m:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            m:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end
        m.itemBtns = {}
        f.presetMenu = m
    end

    local m = f.presetMenu
    for _, btn in ipairs(m.itemBtns) do btn:Hide() end

    local presets = ESFN.ProfileManager.GetStarterPresets and ESFN.ProfileManager.GetStarterPresets() or {}
    local y = -8
    for idx, info in ipairs(presets) do
        local btn = m.itemBtns[idx]
        if not btn then
            btn = ESFN.CreateBackdropFrame("Button", nil, m)
            btn:SetSize(444, 34)
            if btn.SetBackdrop then
                btn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
                btn:SetBackdropColor(0.11, 0.13, 0.19, 0.92)
                btn:SetBackdropBorderColor(0.20, 0.28, 0.40, 0.85)
            end
            btn.titleFs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            btn.titleFs:SetPoint("TOPLEFT", 8, -4)
            btn.titleFs:SetJustifyH("LEFT")
            btn.descFs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            btn.descFs:SetPoint("TOPLEFT", 8, -17)
            btn.descFs:SetPoint("RIGHT", -8, 0)
            btn.descFs:SetJustifyH("LEFT")
            btn.descFs:SetWordWrap(false)
            btn.descFs:SetTextColor(0.72, 0.78, 0.86)
            btn:SetScript("OnEnter", function(b)
                if b.SetBackdropBorderColor then b:SetBackdropBorderColor(0.25, 0.75, 0.98, 1) end
            end)
            btn:SetScript("OnLeave", function(b)
                if b.SetBackdropBorderColor then b:SetBackdropBorderColor(0.20, 0.28, 0.40, 0.85) end
            end)
            m.itemBtns[idx] = btn
        end
        btn:SetPoint("TOPLEFT", 8, y)
        btn.titleFs:SetText("|cff00d4ff" .. tostring(info.name) .. "|r")
        btn.descFs:SetText(tostring(info.desc or ""))
        btn:SetScript("OnClick", function()
            m:Hide()
            self:ShowPresetConfirmModal(info.name)
        end)
        btn:Show()
        y = y - 38
    end

    m:SetHeight(math.abs(y) + 6)
end

function OptionsFrame:ToggleProfileMenu()
    local f = self:CreateFrame()
    self:HidePanelContextMenu()
    if f.presetMenu then f.presetMenu:Hide() end
    if f.profileMenu and f.profileMenu:IsShown() then
        f.profileMenu:Hide()
        return
    end
    self:RefreshProfileMenu()
    f.profileMenu:Show()
end

function OptionsFrame:RefreshProfileMenu()
    local f = self:CreateFrame()
    if not f.profileMenu then
        local m = ESFN.CreateBackdropFrame("Frame", nil, f)
        m:SetWidth(210)
        m:SetPoint("TOPLEFT", f.profBtn, "BOTTOMLEFT", 0, -2)
        m:SetFrameLevel(f:GetFrameLevel() + 18)
        m:EnableMouse(true)
        if m.SetBackdrop then
            m:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            m:SetBackdropColor(0.07, 0.08, 0.12, 0.98)
            m:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
        end
        m.profileBtns = {}

        m.newBtn = makeBtn(m, "+ New (Clone Current)", 194, 20, function()
            local cur = ESFN.ProfileManager.activeProfileName or "Default"
            self:ShowConfirmModal({
                title = "Create New Profile",
                body = "Enter a name for the new profile (cloned from |cffffd100" .. tostring(cur) .. "|r):",
                confirmText = "Create Profile",
                hasInput = true,
                defaultInput = cur .. " Copy",
                onConfirm = function(name)
                    local trimmed = name and name:match("^%s*(.-)%s*$") or ""
                    if trimmed == "" then
                        ESFN:Print("|cffff4444Profile creation failed:|r Name cannot be empty.")
                        return
                    end
                    if ESFN.ProfileManager:CreateProfile(trimmed, cur) then
                        self.selectedPanelId = nil
                        ESFN:Print("Created profile: |cff00ff00" .. trimmed .. "|r")
                        self:Refresh()
                    else
                        ESFN:Print("|cffff4444Profile creation failed:|r Name already exists or invalid.")
                    end
                end,
            })
        end)

        m.renameBtn = makeBtn(m, "Rename Current", 194, 20, function()
            local cur = ESFN.ProfileManager.activeProfileName or "Default"
            if cur == "Default" then return end
            self:ShowConfirmModal({
                title = "Rename Profile",
                body = "Enter a new name for profile |cffffd100" .. tostring(cur) .. "|r:",
                confirmText = "Rename",
                hasInput = true,
                defaultInput = cur,
                onConfirm = function(newName)
                    local ok, res = ESFN.ProfileManager:RenameProfile(cur, newName)
                    if ok then
                        ESFN:Print("Renamed profile to: |cff00ff00" .. tostring(res) .. "|r")
                        self:Refresh()
                    else
                        ESFN:Print("|cffff4444Rename failed:|r " .. tostring(res))
                    end
                end,
            })
        end)

        m.deleteBtn = makeBtn(m, "Delete Current", 194, 20, function()
            local cur = ESFN.ProfileManager.activeProfileName or "Default"
            if cur == "Default" then return end
            self:ShowConfirmModal({
                title = "Delete Profile: |cffff6666" .. tostring(cur) .. "|r",
                body = "Permanently delete profile |cffffd100" .. tostring(cur) .. "|r? Characters using it will fall back to Default.",
                confirmText = "Delete Profile",
                isDestructive = true,
                onConfirm = function()
                    if ESFN.ProfileManager:DeleteProfile(cur) then
                        self.selectedPanelId = nil
                        ESFN:Print("Deleted profile: |cffff6666" .. tostring(cur) .. "|r")
                        self:Refresh()
                    end
                end,
            })
        end)

        f.profileMenu = m
    end

    local m = f.profileMenu
    local pm = ESFN.ProfileManager
    local names = pm:GetProfileNames()
    local cur = pm.activeProfileName or "Default"

    for _, b in ipairs(m.profileBtns) do b:Hide() end
    local y = -8
    for i, name in ipairs(names) do
        local b = m.profileBtns[i]
        if not b then
            b = makeBtn(m, "", 194, 20, nil, { accentBar = true, align = "LEFT" })
            b:SetScript("OnClick", function(btn)
                pm:SwitchProfile(btn._profileName)
                self.selectedPanelId = nil
                m:Hide()
                self:Refresh()
            end)
            m.profileBtns[i] = b
        end
        b._profileName = name
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 8, y)
        local isActive = (name == cur)
        b.fs:SetText(name)
        ESFN.SetButtonStyle(b, isActive and "selected" or "default")
        b:Show()
        y = y - 23
    end

    y = y - 6
    m.newBtn:ClearAllPoints()
    m.newBtn:SetPoint("TOPLEFT", 8, y)
    y = y - 23

    local canModify = (cur ~= "Default")
    m.renameBtn:ClearAllPoints()
    m.renameBtn:SetPoint("TOPLEFT", 8, y)
    ESFN.SetButtonEnabled(m.renameBtn, canModify, 0.35)
    y = y - 23

    m.deleteBtn:ClearAllPoints()
    m.deleteBtn:SetPoint("TOPLEFT", 8, y)
    ESFN.SetButtonStyle(m.deleteBtn, canModify and "danger" or "default")
    ESFN.SetButtonEnabled(m.deleteBtn, canModify, 0.35)
    y = y - 28

    m:SetHeight(-y)
end

function OptionsFrame:GetSelectedPanel()
    local profile = ESFN.ProfileManager:GetProfile()
    if not profile or not profile.panels then return nil end
    if self.selectedPanelId and profile.panels[self.selectedPanelId] then
        return profile.panels[self.selectedPanelId]
    end
    for id, cfg in pairs(profile.panels) do
        self.selectedPanelId = id
        return cfg
    end
    return nil
end

function OptionsFrame:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    local f = self.frame
    local pm = ESFN.ProfileManager
    local profile = pm:GetProfile()

    local isEngine = (self.activeTab == "engine")
    if f.panelsView then f.panelsView:SetShown(not isEngine) end
    if f.engineView then f.engineView:SetShown(isEngine) end
    ESFN.SetButtonStyle(f.tabPanelsBtn, (not isEngine) and "selected" or "default")
    ESFN.SetButtonStyle(f.tabEngineBtn, isEngine and "selected" or "default")
    if isEngine and f.profileMenu then f.profileMenu:Hide() end
    if isEngine then self:HidePanelContextMenu() end

    local isLocked = pm:IsLocked()
    f.lockBtn.fs:SetText(isLocked and "Unlock HUD (Edit Mode)" or "Lock HUD (Edit Mode ON)")
    ESFN.SetButtonStyle(f.lockBtn, isLocked and "default" or "selected_gold")

    local showCI = pm:GetShowCI()
    f.ciToggleBtn.fs:SetText("Global CI: " .. (showCI and "ON" or "OFF"))
    ESFN.SetButtonStyle(f.ciToggleBtn, showCI and "positive" or "negative")
    f.ciLevelBtn.fs:SetText("Level: " .. pm:GetCILevel() .. "%")
    if f.profBtn then
        f.profBtn.fs:SetText("Profile: " .. tostring(pm.activeProfileName or "Default") .. " v")
    end
    if f.undoBtn then
        local canUndo = pm:CanUndoProfileChange()
        f.undoBtn.fs:SetText("Undo")
        ESFN.SetButtonStyle(f.undoBtn, canUndo and "selected_gold" or "default")
        ESFN.SetButtonEnabled(f.undoBtn, canUndo, 0.35)
    end
    if f.pinSessToggleBtn and ESFN.DataStore then
        local pinned = ESFN.DataStore:IsSessionPinned()
        f.pinSessToggleBtn.fs:SetText("Pin Session: " .. (pinned and "ON" or "OFF"))
        ESFN.SetButtonStyle(f.pinSessToggleBtn, pinned and "selected_gold" or "default")
    end

    if f.bootToggleBtn then
        local b = pm:GetBootstrapConfig()
        local on = b.enabled and true or false
        f.bootToggleBtn.fs:SetText("Bootstrap: " .. (on and "ON" or "OFF"))
        ESFN.SetButtonStyle(f.bootToggleBtn, on and "positive" or "negative")
        f.bootBLabel:SetText("B=" .. tostring(b.resamples or 400))
        f.bootTTLLabel:SetText(string.format("%.1fs", b.cacheTTL or 1.5))
        f.bootBLabel:SetAlpha(on and 1.0 or 0.4)
        f.bootTTLLabel:SetAlpha(on and 1.0 or 0.4)

        local subBtns = { f.bootLowBtn, f.bootMedBtn, f.bootHighBtn, f.bootBMinus, f.bootBPlus, f.bootTtlMinus, f.bootTtlPlus }
        for _, btn in ipairs(subBtns) do
            ESFN.SetButtonEnabled(btn, on, 0.4)
        end

        ESFN.SetButtonStyle(f.bootLowBtn, (on and b.preset == "LOW") and "selected" or "default")
        ESFN.SetButtonStyle(f.bootMedBtn, (on and b.preset == "MEDIUM") and "selected" or "default")
        ESFN.SetButtonStyle(f.bootHighBtn, (on and b.preset == "HIGH") and "selected" or "default")
    end

    -- Populate Panel List
    for _, b in ipairs(f.panelRowBtns) do b:Hide() end
    local pIds = {}
    for id in pairs(profile.panels or {}) do pIds[#pIds + 1] = id end
    table.sort(pIds)
    local selPanel = self:GetSelectedPanel()

    for i, id in ipairs(pIds) do
        local cfg = profile.panels[id]
        local b = f.panelRowBtns[i]
        if not b then
            b = makeBtn(f.panelListContainer, "", 158, 22, nil, { accentBar = true, align = "LEFT" })
            b:SetPoint("TOPLEFT", 0, -(i - 1) * 25)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            b:SetScript("OnClick", function(btn, mouseBtn)
                self.selectedPanelId = btn._panelId
                if mouseBtn == "RightButton" then
                    self:Refresh()
                    self:ShowPanelContextMenu(btn._panelId, btn)
                else
                    self:HidePanelContextMenu()
                    self:Refresh()
                end
            end)
            b:HookScript("OnEnter", function(btn)
                if not GameTooltip then return end
                GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
                GameTooltip:ClearLines()
                GameTooltip:AddLine(btn._panelName or btn._panelId or "Panel", 0, 0.85, 1)
                GameTooltip:AddLine("Left-Click: Select panel", 0.85, 0.85, 0.85)
                GameTooltip:AddLine("Right-Click: Panel actions menu", 0.2, 1, 0.4)
                GameTooltip:Show()
            end)
            b:HookScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)
            f.panelRowBtns[i] = b
        end
        b._panelId = id
        b._panelName = cfg.name or id
        local isSelected = (id == self.selectedPanelId)
        local badge = cfg.enabled and "|cff00ff00[ON]|r " or "|cff777777[OFF]|r "
        b.fs:SetText(badge .. (cfg.name or id))
        ESFN.SetButtonStyle(b, isSelected and "selected" or "default")
        b:Show()
    end

    -- Selected Panel Controls & Slots
    for _, row in ipairs(f.slotRows) do row:Hide() end
    local placedIds = {}
    local hasPanel = (selPanel ~= nil)
    if f.mHdr then
        if hasPanel then
            f.mHdr:SetText("Editing: |cff00d4ff" .. tostring(selPanel.name or self.selectedPanelId) .. "|r")
        else
            f.mHdr:SetText("No Panel Selected")
        end
    end
    for _, ctrlBtn in ipairs({
        f.enableBtn, f.layoutBtn, f.renamePanelBtn, f.delPanelBtn,
        f.visBtn, f.bgBtn, f.fontMinusBtn, f.fontPlusBtn,
        f.scaleMinusBtn, f.scalePlusBtn, f.fontFamilyBtn, f.gridColsBtn,
        f.badgeModeBtn,
    }) do
        ESFN.SetButtonEnabled(ctrlBtn, hasPanel, 0.35)
    end
    ESFN.SetButtonStyle(f.delPanelBtn, hasPanel and "danger" or "default")
    if not hasPanel then
        ESFN.SetButtonStyle(f.enableBtn, "default")
    end
    if selPanel then
        f.enableBtn.fs:SetText(selPanel.enabled and "Enabled" or "Disabled")
        ESFN.SetButtonStyle(f.enableBtn, selPanel.enabled and "positive" or "negative")
        f.layoutBtn.fs:SetText(selPanel.layout or "HORIZONTAL")
        f.visBtn.fs:SetText("Vis: " .. (selPanel.visibility and selPanel.visibility.mode or "ALWAYS"))
        local bgA = selPanel.style and selPanel.style.bgColor and selPanel.style.bgColor[4] or 0
        f.bgBtn.fs:SetText(bgA > 0.1 and "BG: Dark" or "BG: Clear")
        if f.fontFamilyBtn then
            f.fontFamilyBtn.fs:SetText("Font: " .. tostring((selPanel.style and selPanel.style.font) or "Friz Quadrata"))
        end
        if f.gridColsBtn then
            local isGrid = (selPanel.layout == "GRID")
            f.gridColsBtn.fs:SetText("Cols: " .. tostring(selPanel.gridCols or 2))
            ESFN.SetButtonEnabled(f.gridColsBtn, isGrid, 0.35)
        end
        if f.badgeModeBtn then
            local bm = selPanel.windowBadgeMode or "auto"
            local bmKey = BADGE_MODE_LABEL_KEYS[bm] or "BADGE_MODE_AUTO"
            f.badgeModeBtn.fs:SetText(string.format(ESFN.L["BADGE_MODE_LABEL"], ESFN.L[bmKey]))
        end
        if f.scaleLbl then
            local sc = (selPanel.style and selPanel.style.scale) or 1.0
            f.scaleLbl:SetText(string.format("%d%%", math.floor(sc * 100 + 0.5)))
        end

        local metrics = selPanel.metrics or {}
        for i, slot in ipairs(metrics) do
            placedIds[slot.id] = true
            local row = f.slotRows[i]
            if not row then
                row = CreateFrame("Frame", nil, f.slotContainer)
                row:SetSize(296, 22)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)

                row.upBtn = makeBtn(row, "^", 18, 18, function()
                    local p = row._selPanel
                    local idx = row._slotIdx
                    if p and p.metrics and idx and idx > 1 then
                        p.metrics[idx], p.metrics[idx - 1] = p.metrics[idx - 1], p.metrics[idx]
                        ESFN.ProfileManager:NotifyChange()
                        self:Refresh()
                    end
                end)
                row.upBtn:SetPoint("LEFT", 0, 0)

                row.dnBtn = makeBtn(row, "v", 18, 18, function()
                    local p = row._selPanel
                    local idx = row._slotIdx
                    if p and p.metrics and idx and idx < #p.metrics then
                        p.metrics[idx], p.metrics[idx + 1] = p.metrics[idx + 1], p.metrics[idx]
                        ESFN.ProfileManager:NotifyChange()
                        self:Refresh()
                    end
                end)
                row.dnBtn:SetPoint("LEFT", row.upBtn, "RIGHT", 2, 0)

                row.lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                row.lbl:SetPoint("LEFT", row.dnBtn, "RIGHT", 4, 0)
                row.lbl:SetWidth(80)
                row.lbl:SetJustifyH("LEFT")
                if row.lbl.SetWordWrap then row.lbl:SetWordWrap(false) end

                row.tfBtn = makeBtn(row, "live", 52, 18, function()
                    local s = row._slot
                    if not s then return end
                    s.timeframe = nextInCycle(TF_CYCLE, s.timeframe or "session")
                    ESFN.ProfileManager:NotifyChange()
                    self:Refresh()
                end)
                row.tfBtn:SetPoint("LEFT", row.lbl, "RIGHT", 3, 0)

                row.ciBtn = makeBtn(row, "CI", 38, 18, function()
                    local s = row._slot
                    if not s then return end
                    s.showCI = nextInCycle(CI_CYCLE, s.showCI or "inherit")
                    ESFN.ProfileManager:NotifyChange()
                    self:Refresh()
                end)
                row.ciBtn:SetPoint("LEFT", row.tfBtn, "RIGHT", 2, 0)

                row.spBtn = makeBtn(row, "Spk", 26, 18, function()
                    local s = row._slot
                    if not s then return end
                    s.showSparkline = not s.showSparkline
                    ESFN.ProfileManager:NotifyChange()
                    self:Refresh()
                end)
                row.spBtn:SetPoint("LEFT", row.ciBtn, "RIGHT", 2, 0)

                row.barBtn = makeBtn(row, "Bar", 26, 18, function()
                    local s = row._slot
                    if not s then return end
                    s.showBar = not s.showBar
                    ESFN.ProfileManager:NotifyChange()
                    self:Refresh()
                end)
                row.barBtn:SetPoint("LEFT", row.spBtn, "RIGHT", 2, 0)

                row.delBtn = makeBtn(row, "X", 20, 18, function()
                    local p = row._selPanel
                    local idx = row._slotIdx
                    if p and p.metrics and idx then
                        table.remove(p.metrics, idx)
                        ESFN.ProfileManager:NotifyChange()
                        self:Refresh()
                    end
                end, { style = "danger" })
                row.delBtn:SetPoint("LEFT", row.barBtn, "RIGHT", 2, 0)
                f.slotRows[i] = row
            end
            row._slot = slot
            row._selPanel = selPanel
            row._slotIdx = i
            local def = ESFN.Metrics:Get(slot.id)
            row.lbl:SetText(def and def.name or slot.id)
            row.tfBtn.fs:SetText(slot.timeframe or "session")
            local ciMode = slot.showCI or "inherit"
            row.ciBtn.fs:SetText("CI:" .. ciMode:sub(1, 3))
            ESFN.SetButtonStyle(row.ciBtn, ciMode == "on" and "positive" or (ciMode == "off" and "negative" or "default"))
            row.spBtn.fs:SetText("Spk")
            ESFN.SetButtonStyle(row.spBtn, slot.showSparkline and "positive" or "default")
            row.barBtn.fs:SetText("Bar")
            ESFN.SetButtonStyle(row.barBtn, slot.showBar and "positive" or "default")
            ESFN.SetButtonEnabled(row.upBtn, i > 1, 0.3)
            ESFN.SetButtonEnabled(row.dnBtn, i < #metrics, 0.3)
            row:Show()
        end
    end

    if f.emptySlotsHint then
        if not hasPanel then
            f.emptySlotsHint:SetText("No panels in this profile.\nClick '+ New Panel' above to create one.")
            f.emptySlotsHint:Show()
        elseif #(selPanel.metrics or {}) == 0 then
            f.emptySlotsHint:SetText("No metrics placed in this panel yet.\nClick any metric on the right to add it.")
            f.emptySlotsHint:Show()
        else
            f.emptySlotsHint:Hide()
        end
    end

    f.panelListContainer:SetHeight(math.max(424, #pIds * 25 + 10))
    f.slotContainer:SetHeight(math.max(344, #(selPanel and selPanel.metrics or {}) * 24 + 10))

    local query = f.pickerSearch and f.pickerSearch:GetText() or ""
    query = query:match("^%s*(.-)%s*$"):lower()
    if f.pickerSearchPh then
        f.pickerSearchPh:SetShown(query == "")
    end

    -- Category button highlight
    for cat, cb in pairs(f.catBtns) do
        ESFN.SetButtonStyle(cb, (query == "" and cat == self.selectedCategory) and "selected" or "default")
    end

    -- Metric Picker by Category or Search
    for _, b in ipairs(f.pickerBtns) do b:Hide() end
    local list
    if query ~= "" then
        list = {}
        for _, def in ipairs(ESFN.Metrics:GetAll()) do
            local hay = ((def.name or "") .. " " .. (def.id or "") .. " " .. (def.category or "")):lower()
            if hay:find(query, 1, true) then
                table.insert(list, def)
            end
        end
    else
        list = ESFN.Metrics:GetByCategory(self.selectedCategory)
    end

    f.pickerChild:SetHeight(math.max(372, #list * 22 + 10))
    for i, def in ipairs(list) do
        local b = f.pickerBtns[i]
        if not b then
            b = makeBtn(f.pickerChild, "", 240, 20, nil, { align = "LEFT" })
            b:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
            b:SetScript("OnClick", function(btn)
                local d = btn._def
                local p = self:GetSelectedPanel()
                if p and d then
                    p.metrics = p.metrics or {}
                    table.insert(p.metrics, {
                        id = d.id,
                        timeframe = d.defaultTimeframe or "session",
                        label = d.shortLabel or d.name,
                        showCI = "inherit",
                        colorMode = "dynamic",
                    })
                    ESFN.ProfileManager:NotifyChange()
                    self:Refresh()
                end
            end)
            b:HookScript("OnEnter", function(btn)
                local d = btn._def
                if not GameTooltip or not d then return end
                GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
                GameTooltip:ClearLines()
                GameTooltip:AddLine(d.name or d.id, 0, 0.85, 1)
                GameTooltip:AddDoubleLine("Category:", d.category or "General", 0.7, 0.7, 0.7, 1, 1, 1)
                GameTooltip:AddDoubleLine("Default Timeframe:", d.defaultTimeframe or "session", 0.7, 0.7, 0.7, 1, 0.82, 0)
                GameTooltip:AddDoubleLine("Supports CI:", d.supportsCI and "Yes" or "No", 0.7, 0.7, 0.7, 0.8, 0.95, 1)
                GameTooltip:AddLine("Click to add to selected panel.", 0.2, 1, 0.4)
                GameTooltip:Show()
            end)
            b:HookScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)
            f.pickerBtns[i] = b
        end
        b._def = def
        local isPlaced = placedIds[def.id] == true
        local suffix = ""
        if def.supportsCI then suffix = suffix .. " |cff00d4ff[CI]|r" end
        if isPlaced then suffix = suffix .. " |cff44dd88[Added]|r" end
        b.fs:SetText((isPlaced and "  " or "+ ") .. def.name .. suffix)
        ESFN.SetButtonStyle(b, isPlaced and "added" or "default")
        b:Show()
    end

    if ESFN.PanelManager and ESFN.PanelManager.UpdateSelectionHighlights then
        ESFN.PanelManager:UpdateSelectionHighlights()
    end
end

function OptionsFrame:OpenToPanel(panelId)
    local f = self:CreateFrame()
    self.activeTab = "panels"
    self.selectedPanelId = panelId
    f:Show()
    self:Refresh()
end

function OptionsFrame:Toggle()
    local f = self:CreateFrame()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
        self:Refresh()
    end
end
