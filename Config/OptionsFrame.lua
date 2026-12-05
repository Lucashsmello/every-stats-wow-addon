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
        local pb = makeBtn(f, pName, 96, 18, function()
            ESFN.ProfileManager:ApplyPreset(pName)
            self.selectedPanelId = nil
            ESFN:Print("Applied preset: |cff00ff00" .. pName .. "|r")
            self:Refresh()
        end)
        pb:SetPoint("LEFT", prevP, "RIGHT", 6, 0)
        prevP = pb
    end

    f.profBtn = makeBtn(f, "Profile: Default", 140, 18, function()
        local pm = ESFN.ProfileManager
        local names = pm:GetProfileNames()
        local cur = pm.activeProfileName
        local nextName = names[1]
        for i = 1, #names do
            if names[i] == cur then nextName = names[(i % #names) + 1]; break end
        end
        if nextName then pm:SwitchProfile(nextName); self.selectedPanelId = nil; self:Refresh() end
    end)
    f.profBtn:SetPoint("LEFT", prevP, "RIGHT", 12, 0)

    local newProfBtn = makeBtn(f, "+ Char Profile", 92, 18, function()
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
        if self.selectedPanelId then
            ESFN.ProfileManager:DeletePanel(self.selectedPanelId)
            self.selectedPanelId = nil
            self:Refresh()
        end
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
        local ok, res = ESFN.ProfileManager:ImportProfile(str)
        if ok then
            ESFN:Print("Imported profile: |cff00ff00" .. tostring(res) .. "|r")
            self.selectedPanelId = nil
            self:Refresh()
        else
            ESFN:Print("|cffff4444Import failed:|r " .. tostring(res))
        end
    end)
    impBtn:SetPoint("LEFT", expBtn, "RIGHT", 6, 0)

    f:Hide()
    self.frame = f
    return f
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
        f.profBtn.fs:SetText("Profile: " .. tostring(pm.activeProfileName or "Default"))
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
