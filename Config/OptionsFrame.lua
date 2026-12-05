local _, ESFN = ...

local OptionsFrame = {}
ESFN.OptionsFrame = OptionsFrame

local LAYOUT_CYCLE = { "HORIZONTAL", "VERTICAL", "GRID", "FLOATING" }
local VIS_CYCLE = { "ALWAYS", "IN_COMBAT", "OUT_OF_COMBAT", "NON_RESTED", "INSTANCE_ONLY" }
local TF_CYCLE = { "live", "rolling5m", "rolling15m", "rolling60m", "session", "alltime" }
local CI_CYCLE = { "inherit", "on", "off" }

local function nextInCycle(list, cur)
    for i = 1, #list do
        if list[i] == cur then return list[(i % #list) + 1] end
    end
    return list[1]
end

local function makeBtn(parent, label, w, h, onClick)
    local b = ESFN.CreateBackdropFrame("Button", nil, parent)
    b:SetSize(w, h)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        b:SetBackdropColor(0.12, 0.14, 0.20, 0.95)
        b:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9)
    end
    b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.fs:SetPoint("CENTER")
    b.fs:SetText(label)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0.85, 1, 1) end end)
    b:SetScript("OnLeave", function(self) if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9) end end)
    return b
end

function OptionsFrame:Init()
    self.selectedPanelId = nil
    self.selectedCategory = ESFN.L["CAT_MOVEMENT"]
    self.frame = nil
    self:RegisterBlizzardSettings()
    self:CreateMinimapButton()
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
        btn.fs:SetText("Minimap Button: " .. (db.minimap.hide and "|cffff4444OFF|r" or "|cff00ff00ON|r"))
    end)
    mmBtn:SetPoint("LEFT", lockBtn, "RIGHT", 12, 0)
    panel:SetScript("OnShow", function()
        local db = ESFN.DataStore and ESFN.DataStore.globalDB
        local hidden = db and db.minimap and db.minimap.hide
        mmBtn.fs:SetText("Minimap Button: " .. (hidden and "|cffff4444OFF|r" or "|cff00ff00ON|r"))
    end)

    local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", lockBtn, "BOTTOMLEFT", 0, -20)
    hint:SetTextColor(0.7, 0.7, 0.7)
    hint:SetText("Slash commands: /esfn stats  |  /esfn config  |  /esfn unlock  |  /esfn minimap  |  /esfn help")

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
    local x = math.cos(rad) * 80
    local y = math.sin(rad) * 80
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
    btn:SetFrameLevel(8)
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
        if not GameTooltip then return end
        GameTooltip:SetOwner(b, "ANCHOR_LEFT")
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
    end)

    self.minimapBtn = btn
    self:UpdateMinimapButton()
end

function OptionsFrame:CreateFrame()
    if self.frame then return self.frame end

    local f = ESFN.CreateBackdropFrame("Frame", "ESFN_OptionsFrame", UIParent)
    f:SetSize(780, 560)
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

    -- Top global controls
    f.lockBtn = makeBtn(f, "Unlock HUD (Edit Mode)", 145, 22, function()
        local pm = ESFN.ProfileManager
        pm:SetLocked(not pm:IsLocked())
        self:Refresh()
    end)
    f.lockBtn:SetPoint("TOPLEFT", 14, -40)

    f.ciToggleBtn = makeBtn(f, "Global CI: ON", 105, 22, function()
        local pm = ESFN.ProfileManager
        pm:SetShowCI(not pm:GetShowCI())
        self:Refresh()
    end)
    f.ciToggleBtn:SetPoint("LEFT", f.lockBtn, "RIGHT", 8, 0)

    f.ciLevelBtn = makeBtn(f, "Level: 95%", 85, 22, function()
        local pm = ESFN.ProfileManager
        local cur = pm:GetCILevel()
        local nxt = (cur == 90 and 95) or (cur == 95 and 99) or 90
        pm:SetCILevel(nxt)
        self:Refresh()
    end)
    f.ciLevelBtn:SetPoint("LEFT", f.ciToggleBtn, "RIGHT", 6, 0)

    local addBarBtn = makeBtn(f, "+ New Panel", 90, 22, function()
        local id = ESFN.ProfileManager:AddPanel("New Panel", "HORIZONTAL")
        self.selectedPanelId = id
        self:Refresh()
    end)
    addBarBtn:SetPoint("LEFT", f.ciLevelBtn, "RIGHT", 12, 0)

    local addFloatBtn = makeBtn(f, "+ Floating Widget", 115, 22, function()
        local id = ESFN.ProfileManager:AddPanel("Floating Widget", "FLOATING")
        self.selectedPanelId = id
        self:Refresh()
    end)
    addFloatBtn:SetPoint("LEFT", addBarBtn, "RIGHT", 6, 0)

    -- Bootstrap CI & CPU Preset Sub-Options Row
    f.bootToggleBtn = makeBtn(f, "Bootstrap: OFF", 105, 18, function()
        local pm = ESFN.ProfileManager
        pm:SetBootstrapEnabled(not pm:GetBootstrapConfig().enabled)
        self:Refresh()
    end)
    f.bootToggleBtn:SetPoint("TOPLEFT", 14, -66)

    f.bootLowBtn = makeBtn(f, "Low CPU", 62, 18, function()
        ESFN.ProfileManager:SetBootstrapEnabled(true)
        ESFN.ProfileManager:SetBootstrapPreset("LOW")
        self:Refresh()
    end)
    f.bootLowBtn:SetPoint("LEFT", f.bootToggleBtn, "RIGHT", 6, 0)

    f.bootMedBtn = makeBtn(f, "Med CPU", 62, 18, function()
        ESFN.ProfileManager:SetBootstrapEnabled(true)
        ESFN.ProfileManager:SetBootstrapPreset("MEDIUM")
        self:Refresh()
    end)
    f.bootMedBtn:SetPoint("LEFT", f.bootLowBtn, "RIGHT", 4, 0)

    f.bootHighBtn = makeBtn(f, "Heavy CPU", 72, 18, function()
        ESFN.ProfileManager:SetBootstrapEnabled(true)
        ESFN.ProfileManager:SetBootstrapPreset("HIGH")
        self:Refresh()
    end)
    f.bootHighBtn:SetPoint("LEFT", f.bootMedBtn, "RIGHT", 4, 0)

    local bMinus = makeBtn(f, "B-", 24, 18, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams((b.resamples or 400) - 100, nil)
        self:Refresh()
    end)
    bMinus:SetPoint("LEFT", f.bootHighBtn, "RIGHT", 8, 0)
    f.bootBMinus = bMinus
    f.bootBLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bootBLabel:SetPoint("LEFT", bMinus, "RIGHT", 4, 0)
    f.bootBLabel:SetText("B=400")
    local bPlus = makeBtn(f, "B+", 24, 18, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams((b.resamples or 400) + 100, nil)
        self:Refresh()
    end)
    bPlus:SetPoint("LEFT", f.bootBLabel, "RIGHT", 4, 0)
    f.bootBPlus = bPlus

    local ttlMinus = makeBtn(f, "TTL-", 34, 18, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams(nil, (b.cacheTTL or 1.5) - 0.5)
        self:Refresh()
    end)
    ttlMinus:SetPoint("LEFT", bPlus, "RIGHT", 8, 0)
    f.bootTtlMinus = ttlMinus
    f.bootTTLLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bootTTLLabel:SetPoint("LEFT", ttlMinus, "RIGHT", 4, 0)
    f.bootTTLLabel:SetText("1.5s")
    local ttlPlus = makeBtn(f, "TTL+", 34, 18, function()
        local b = ESFN.ProfileManager:GetBootstrapConfig()
        ESFN.ProfileManager:SetBootstrapParams(nil, (b.cacheTTL or 1.5) + 0.5)
        self:Refresh()
    end)
    ttlPlus:SetPoint("LEFT", f.bootTTLLabel, "RIGHT", 4, 0)
    f.bootTtlPlus = ttlPlus

    -- Starter Presets & Profile Switcher row
    local presetLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    presetLbl:SetPoint("TOPLEFT", 14, -90)
    presetLbl:SetText("Presets:")

    local presets = ESFN.ProfileManager.GetStarterPresetNames()
    local prevP = presetLbl
    for _, pName in ipairs(presets) do
        local pb = makeBtn(f, pName, 88, 18, function()
            self:ShowPresetConfirmModal(pName)
        end)
        pb:HookScript("OnEnter", function(btn)
            if GameTooltip then
                GameTooltip:SetOwner(btn, "ANCHOR_TOP")
                GameTooltip:ClearLines()
                GameTooltip:AddLine(pName, 0, 0.85, 1)
                GameTooltip:AddLine("Click to apply as a new profile or overwrite current (with confirmation).", 0.8, 0.8, 0.8, true)
                GameTooltip:Show()
            end
        end)
        pb:HookScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        pb:SetPoint("LEFT", prevP, "RIGHT", 6, 0)
        prevP = pb
    end

    f.profBtn = makeBtn(f, "Profile: Default v", 128, 18, function()
        self:ToggleProfileMenu()
    end)
    f.profBtn:SetPoint("LEFT", prevP, "RIGHT", 10, 0)

    local newProfBtn = makeBtn(f, "+ Char Profile", 86, 18, function()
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

    f.undoBtn = makeBtn(f, "Undo", 52, 18, function()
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
    local pHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pHdr:SetPoint("TOPLEFT", 14, -114)
    pHdr:SetText("HUD Panels")

    local panelScroll = CreateFrame("ScrollFrame", "ESFN_PanelListScroll", f, "UIPanelScrollFrameTemplate")
    panelScroll:SetPoint("TOPLEFT", 14, -134)
    panelScroll:SetSize(164, 320)
    f.panelListContainer = CreateFrame("Frame", nil, panelScroll)
    f.panelListContainer:SetSize(160, 320)
    panelScroll:SetScrollChild(f.panelListContainer)
    f.panelRowBtns = {}

    -- Middle column: Selected Panel Settings & Active Metrics
    local mHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    mHdr:SetPoint("TOPLEFT", 206, -114)
    mHdr:SetText("Selected Panel & Placed Metrics")

    f.panelControls = CreateFrame("Frame", nil, f)
    f.panelControls:SetPoint("TOPLEFT", 206, -134)
    f.panelControls:SetSize(270, 86)

    f.enableBtn = makeBtn(f.panelControls, "Enabled", 70, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.enabled = not p.enabled; ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.enableBtn:SetPoint("TOPLEFT", 0, 0)

    f.layoutBtn = makeBtn(f.panelControls, "HORIZONTAL", 96, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.layout = nextInCycle(LAYOUT_CYCLE, p.layout); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.layoutBtn:SetPoint("LEFT", f.enableBtn, "RIGHT", 4, 0)

    f.delPanelBtn = makeBtn(f.panelControls, "Delete", 58, 20, function()
        local p = self:GetSelectedPanel()
        local pId = self.selectedPanelId
        if not p or not pId then return end
        local pName = p.name or pId
        self:ShowConfirmModal({
            title = "Delete Panel: |cffff6666" .. tostring(pName) .. "|r",
            body = "Remove this panel and all of its placed metrics from profile |cffffd100" .. tostring(ESFN.ProfileManager.activeProfileName) .. "|r?",
            confirmText = "Delete Panel",
            isDestructive = true,
            onConfirm = function()
                ESFN.ProfileManager:DeletePanel(pId)
                self.selectedPanelId = nil
                self:Refresh()
            end,
        })
    end)
    f.delPanelBtn:SetPoint("LEFT", f.layoutBtn, "RIGHT", 4, 0)

    f.visBtn = makeBtn(f.panelControls, "Vis: ALWAYS", 120, 20, function()
        local p = self:GetSelectedPanel()
        if p then
            p.visibility = p.visibility or { mode = "ALWAYS", fadeAlpha = 0.25 }
            p.visibility.mode = nextInCycle(VIS_CYCLE, p.visibility.mode)
            ESFN.ProfileManager:NotifyChange()
            self:Refresh()
        end
    end)
    f.visBtn:SetPoint("TOPLEFT", 0, -26)

    f.bgBtn = makeBtn(f.panelControls, "BG: Dark", 76, 20, function()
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

    f.fontMinusBtn = makeBtn(f.panelControls, "A-", 28, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.style = p.style or {}; p.style.fontSize = math.max(8, (p.style.fontSize or 12) - 1); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.fontMinusBtn:SetPoint("LEFT", f.bgBtn, "RIGHT", 4, 0)

    f.fontPlusBtn = makeBtn(f.panelControls, "A+", 28, 20, function()
        local p = self:GetSelectedPanel()
        if p then p.style = p.style or {}; p.style.fontSize = math.min(24, (p.style.fontSize or 12) + 1); ESFN.ProfileManager:NotifyChange(); self:Refresh() end
    end)
    f.fontPlusBtn:SetPoint("LEFT", f.fontMinusBtn, "RIGHT", 2, 0)

    local slotScroll = CreateFrame("ScrollFrame", "ESFN_SlotListScroll", f, "UIPanelScrollFrameTemplate")
    slotScroll:SetPoint("TOPLEFT", 206, -192)
    slotScroll:SetSize(262, 270)
    f.slotContainer = CreateFrame("Frame", nil, slotScroll)
    f.slotContainer:SetSize(260, 270)
    slotScroll:SetScrollChild(f.slotContainer)
    f.slotRows = {}

    -- Right column: Metric Picker (click to add to selected panel)
    local aHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    aHdr:SetPoint("TOPLEFT", 498, -114)
    aHdr:SetText("Add Metrics (Click to Add)")

    f.catBtns = {}
    local cats = ESFN.Metrics:GetCategories()
    for i, cat in ipairs(cats) do
        local short = (cat:match("^(%S+)") or cat):gsub(",$", "")
        local cb = makeBtn(f, short, 64, 20, function()
            self.selectedCategory = cat
            self:Refresh()
        end)
        cb:SetPoint("TOPLEFT", 498 + (i - 1) * 67, -134)
        f.catBtns[cat] = cb
    end

    local pickerScroll = CreateFrame("ScrollFrame", "ESFN_PickerScroll", f, "UIPanelScrollFrameTemplate")
    pickerScroll:SetPoint("TOPLEFT", 498, -160)
    pickerScroll:SetSize(244, 300)
    local pickerChild = CreateFrame("Frame", nil, pickerScroll)
    pickerChild:SetSize(240, 700)
    pickerScroll:SetScrollChild(pickerChild)
    f.pickerChild = pickerChild
    f.pickerBtns = {}

    -- Bottom Profile Import / Export bar
    local ieLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ieLabel:SetPoint("BOTTOMLEFT", 14, 16)
    ieLabel:SetText("Profile Import/Export:")

    f.ieEdit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.ieEdit:SetSize(420, 20)
    f.ieEdit:SetPoint("LEFT", ieLabel, "RIGHT", 10, 0)
    f.ieEdit:SetAutoFocus(false)
    f.ieEdit:SetScript("OnEscapePressed", f.ieEdit.ClearFocus)

    local expBtn = makeBtn(f, "Export", 70, 22, function()
        local str = ESFN.ProfileManager:ExportActiveProfile()
        f.ieEdit:SetText(str)
        f.ieEdit:HighlightText()
        f.ieEdit:SetFocus()
        ESFN:Print("Profile exported to box (Ctrl+C to copy).")
    end)
    expBtn:SetPoint("LEFT", f.ieEdit, "RIGHT", 8, 0)

    local impBtn = makeBtn(f, "Import", 70, 22, function()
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

    f:SetScript("OnHide", function()
        if f.presetModal then f.presetModal:Hide() end
        if f.confirmModal then f.confirmModal:Hide() end
        if f.profileMenu then f.profileMenu:Hide() end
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
        box:SetSize(450, 172)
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
        end)
        if box.newBtn.SetBackdropBorderColor then
            box.newBtn:SetBackdropBorderColor(0, 0.85, 1, 1)
        end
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
        end)
        if box.overwriteBtn.SetBackdropBorderColor then
            box.overwriteBtn:SetBackdropBorderColor(0.85, 0.3, 0.25, 0.95)
        end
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
    modal.box.title:SetText(string.format(ESFN.L["PRESET_MODAL_TITLE"], tostring(presetName)))
    modal.box.body:SetText(string.format(ESFN.L["PRESET_MODAL_BODY"], tostring(activeName)))
    if f.profileMenu then f.profileMenu:Hide() end
    modal:Show()
end

function OptionsFrame:ShowConfirmModal(opts)
    local f = self:CreateFrame()
    if f.profileMenu then f.profileMenu:Hide() end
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
    if box.confirmBtn.SetBackdropBorderColor then
        if opts.isDestructive then
            box.confirmBtn:SetBackdropBorderColor(0.85, 0.3, 0.25, 0.95)
        else
            box.confirmBtn:SetBackdropBorderColor(0, 0.85, 1, 1)
        end
    end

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

function OptionsFrame:ToggleProfileMenu()
    local f = self:CreateFrame()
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
            b = makeBtn(m, "", 194, 20, nil)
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
        b.fs:SetText((isActive and "|cff00d4ff> |r" or "  ") .. name)
        if b.SetBackdropBorderColor then
            if isActive then
                b:SetBackdropBorderColor(0, 0.85, 1, 1)
            else
                b:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9)
            end
        end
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
    if canModify then
        if m.renameBtn.Enable then m.renameBtn:Enable() end
        m.renameBtn:SetAlpha(1.0)
    else
        if m.renameBtn.Disable then m.renameBtn:Disable() end
        m.renameBtn:SetAlpha(0.35)
    end
    y = y - 23

    m.deleteBtn:ClearAllPoints()
    m.deleteBtn:SetPoint("TOPLEFT", 8, y)
    if canModify then
        if m.deleteBtn.Enable then m.deleteBtn:Enable() end
        m.deleteBtn:SetAlpha(1.0)
        if m.deleteBtn.SetBackdropBorderColor then m.deleteBtn:SetBackdropBorderColor(0.85, 0.3, 0.25, 0.95) end
    else
        if m.deleteBtn.Disable then m.deleteBtn:Disable() end
        m.deleteBtn:SetAlpha(0.35)
        if m.deleteBtn.SetBackdropBorderColor then m.deleteBtn:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9) end
    end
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

    f.lockBtn.fs:SetText(pm:IsLocked() and "Unlock HUD (Edit Mode)" or "Lock HUD")
    f.ciToggleBtn.fs:SetText("Global CI: " .. (pm:GetShowCI() and "ON" or "OFF"))
    f.ciLevelBtn.fs:SetText("Level: " .. pm:GetCILevel() .. "%")
    if f.profBtn then
        f.profBtn.fs:SetText("Profile: " .. tostring(pm.activeProfileName or "Default") .. " v")
    end
    if f.undoBtn then
        local canUndo = pm:CanUndoProfileChange()
        if canUndo then
            if f.undoBtn.Enable then f.undoBtn:Enable() end
            f.undoBtn:SetAlpha(1.0)
            f.undoBtn.fs:SetText("|cffffd100Undo|r")
            if f.undoBtn.SetBackdropBorderColor then
                f.undoBtn:SetBackdropBorderColor(1.0, 0.82, 0.0, 0.95)
            end
        else
            if f.undoBtn.Disable then f.undoBtn:Disable() end
            f.undoBtn:SetAlpha(0.35)
            f.undoBtn.fs:SetText("Undo")
            if f.undoBtn.SetBackdropBorderColor then
                f.undoBtn:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9)
            end
        end
    end
    if f.bootToggleBtn then
        local b = pm:GetBootstrapConfig()
        local on = b.enabled and true or false
        f.bootToggleBtn.fs:SetText("Bootstrap: " .. (on and "|cff00ff00ON|r" or "|cffff4444OFF|r"))
        f.bootBLabel:SetText("B=" .. tostring(b.resamples or 400))
        f.bootTTLLabel:SetText(string.format("%.1fs", b.cacheTTL or 1.5))
        f.bootBLabel:SetAlpha(on and 1.0 or 0.4)
        f.bootTTLLabel:SetAlpha(on and 1.0 or 0.4)

        local subBtns = { f.bootLowBtn, f.bootMedBtn, f.bootHighBtn, f.bootBMinus, f.bootBPlus, f.bootTtlMinus, f.bootTtlPlus }
        for _, btn in ipairs(subBtns) do
            if btn then
                if on then
                    if btn.Enable then btn:Enable() end
                    btn:SetAlpha(1.0)
                else
                    if btn.Disable then btn:Disable() end
                    btn:SetAlpha(0.4)
                end
            end
        end

        local function markPreset(btn, key)
            if btn and btn.SetBackdropBorderColor then
                if on and b.preset == key then
                    btn:SetBackdropBorderColor(0, 0.85, 1, 1)
                else
                    btn:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9)
                end
            end
        end
        markPreset(f.bootLowBtn, "LOW")
        markPreset(f.bootMedBtn, "MEDIUM")
        markPreset(f.bootHighBtn, "HIGH")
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
            b = makeBtn(f.panelListContainer, "", 158, 22, nil)
            b:SetPoint("TOPLEFT", 0, -(i - 1) * 25)
            b:SetScript("OnClick", function(btn)
                self.selectedPanelId = btn._panelId
                self:Refresh()
            end)
            f.panelRowBtns[i] = b
        end
        b._panelId = id
        b.fs:SetText((cfg.enabled and "|cff00ff00[ON]|r " or "|cff666666[OFF]|r ") .. (cfg.name or id))
        if b.SetBackdropBorderColor then
            b:SetBackdropBorderColor(id == self.selectedPanelId and 0 or 0.28, id == self.selectedPanelId and 0.85 or 0.35, id == self.selectedPanelId and 1 or 0.45, 1)
        end
        b:Show()
    end

    -- Selected Panel Controls & Slots
    for _, row in ipairs(f.slotRows) do row:Hide() end
    if selPanel then
        f.enableBtn.fs:SetText(selPanel.enabled and "Enabled" or "Disabled")
        f.layoutBtn.fs:SetText(selPanel.layout or "HORIZONTAL")
        f.visBtn.fs:SetText("Vis: " .. (selPanel.visibility and selPanel.visibility.mode or "ALWAYS"))
        local bgA = selPanel.style and selPanel.style.bgColor and selPanel.style.bgColor[4] or 0
        f.bgBtn.fs:SetText(bgA > 0.1 and "BG: Dark" or "BG: Clear")

        local metrics = selPanel.metrics or {}
        for i, slot in ipairs(metrics) do
            local row = f.slotRows[i]
            if not row then
                row = CreateFrame("Frame", nil, f.slotContainer)
                row:SetSize(280, 22)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
                row.lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                row.lbl:SetPoint("LEFT", 2, 0)
                row.lbl:SetWidth(90)
                row.lbl:SetJustifyH("LEFT")
                if row.lbl.SetWordWrap then row.lbl:SetWordWrap(false) end
                row.tfBtn = makeBtn(row, "live", 54, 18, function()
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
                row.spBtn = makeBtn(row, "Spk", 28, 18, function()
                    local s = row._slot
                    if not s then return end
                    s.showSparkline = not s.showSparkline
                    ESFN.ProfileManager:NotifyChange()
                    self:Refresh()
                end)
                row.spBtn:SetPoint("LEFT", row.ciBtn, "RIGHT", 2, 0)
                row.barBtn = makeBtn(row, "Bar", 28, 18, function()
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
                end)
                row.delBtn:SetPoint("LEFT", row.barBtn, "RIGHT", 2, 0)
                f.slotRows[i] = row
            end
            row._slot = slot
            row._selPanel = selPanel
            row._slotIdx = i
            local def = ESFN.Metrics:Get(slot.id)
            row.lbl:SetText(def and def.name or slot.id)
            row.tfBtn.fs:SetText(slot.timeframe or "session")
            row.ciBtn.fs:SetText("CI:" .. (slot.showCI or "inh"):sub(1, 3))
            row.spBtn.fs:SetText(slot.showSparkline and "|cff00ff00Spk|r" or "|cff666666Spk|r")
            row.barBtn.fs:SetText(slot.showBar and "|cff00ff00Bar|r" or "|cff666666Bar|r")
            row:Show()
        end
    end

    f.panelListContainer:SetHeight(math.max(320, #pIds * 25 + 10))
    f.slotContainer:SetHeight(math.max(270, #(selPanel and selPanel.metrics or {}) * 24 + 10))

    -- Category button highlight
    for cat, cb in pairs(f.catBtns) do
        if cb.SetBackdropBorderColor then
            if cat == self.selectedCategory then
                cb:SetBackdropBorderColor(0, 0.85, 1, 1)
            else
                cb:SetBackdropBorderColor(0.28, 0.35, 0.45, 0.9)
            end
        end
    end

    -- Metric Picker by Category
    for _, b in ipairs(f.pickerBtns) do b:Hide() end
    local list = ESFN.Metrics:GetByCategory(self.selectedCategory)
    f.pickerChild:SetHeight(math.max(300, #list * 22 + 10))
    for i, def in ipairs(list) do
        local b = f.pickerBtns[i]
        if not b then
            b = makeBtn(f.pickerChild, "", 232, 20, nil)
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
            f.pickerBtns[i] = b
        end
        b._def = def
        b.fs:SetText("+ " .. def.name .. (def.supportsCI and " |cff00d4ff[CI]|r" or ""))
        b:Show()
    end
end

function OptionsFrame:OpenToPanel(panelId)
    local f = self:CreateFrame()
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
