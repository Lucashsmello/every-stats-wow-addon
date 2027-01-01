local _, ESFN = ...

local PanelManager = {}
ESFN.PanelManager = PanelManager

PanelManager.frames = {} -- [panelId] = Frame
PanelManager.hoveredTokens = {}
PanelManager.buttonOverrideTf = nil
PanelManager.tempOverrideTf = nil

local function formatMMSS(sec)
    sec = math.max(0, math.floor(sec or 0))
    local m = math.floor(sec / 60)
    local s = sec % 60
    if m >= 60 then
        local h = math.floor(m / 60)
        m = m % 60
        return string.format("%d:%02d:%02d", h, m, s)
    end
    return string.format("%02d:%02d", m, s)
end

function PanelManager:ComputeTempOverride()
    if self.buttonOverrideTf then
        return self.buttonOverrideTf
    end
    if next(self.hoveredTokens) ~= nil then
        if IsShiftKeyDown and IsShiftKeyDown() then
            return "session"
        elseif IsAltKeyDown and IsAltKeyDown() then
            return "custom"
        end
    end
    return nil
end

function PanelManager:UpdateTempOverride()
    local nextTf = self:ComputeTempOverride()
    if nextTf ~= self.tempOverrideTf then
        self.tempOverrideTf = nextTf
        for _, f in pairs(self.frames) do
            if f.cfg and f.cfg.enabled then
                self:ApplyPanelChrome(f)
            end
        end
        self:RefreshAll()
        if ESFN.TooltipBuilder and ESFN.TooltipBuilder.RefreshActive then
            ESFN.TooltipBuilder:RefreshActive()
        end
    end
    self:UpdateWindowBar()
end

function PanelManager:SetHovered(token, isHovered)
    if not token then return end
    if isHovered then
        self.hoveredTokens[token] = true
    else
        self.hoveredTokens[token] = nil
    end
    self:UpdateTempOverride()
end

function PanelManager:CycleButtonOverride()
    if self.buttonOverrideTf == nil then
        self.buttonOverrideTf = "session"
    elseif self.buttonOverrideTf == "session" then
        self.buttonOverrideTf = "custom"
    else
        self.buttonOverrideTf = nil
    end
    self:UpdateTempOverride()
end

function PanelManager:GetTempOverride()
    return self.tempOverrideTf
end

function PanelManager:Init()
    ESFN.ProfileManager:OnChange(function()
        self:RebuildAll()
        self:UpdateWindowBar()
    end)

    if ESFN.DataStore and ESFN.DataStore.OnCustomWindowChanged then
        ESFN.DataStore:OnCustomWindowChanged(function()
            self:UpdateWindowBar()
            self:RefreshAll()
        end)
    end

    if ESFN.DataStore and ESFN.DataStore.OnSessionPinChanged then
        ESFN.DataStore:OnSessionPinChanged(function()
            self:UpdateWindowBar()
            self:RefreshAll()
        end)
    end

    if ESFN.EventBus then
        ESFN.EventBus:RegisterEvent("MODIFIER_STATE_CHANGED", function()
            self:UpdateTempOverride()
        end)
    end

    self:RebuildAll()
    self:CreateWindowBar()
    self:UpdateWindowBar()

    -- 0.5s throttled HUD text & visibility refresh
    ESFN.EventBus:RegisterTicker(0.5, function()
        self:RefreshAll()
        self:UpdateWindowBar()
    end, "PanelManager")
end

function PanelManager:ApplyPanelChrome(f)
    if not f or not f.cfg then return end
    local cfg = f.cfg
    local style = cfg.style or {}
    local unlocked = not ESFN.ProfileManager:IsLocked()
    local highlightedId = ESFN.OptionsFrame and ESFN.OptionsFrame.GetHighlightedPanelId and ESFN.OptionsFrame:GetHighlightedPanelId() or nil
    local isSelected = (highlightedId ~= nil and highlightedId == f.panelId)
    local overrideTf = self.tempOverrideTf
    local borderSize = style.borderSize or 1

    if f.SetBackdrop then
        if isSelected or unlocked or overrideTf or borderSize > 0 or (style.bgColor and (style.bgColor[4] or 0) > 0) then
            local edge = borderSize
            if isSelected then
                edge = math.max(2, borderSize)
            elseif unlocked or overrideTf then
                edge = math.max(1, borderSize)
            end
            f:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = edge,
                insets = { left = 0, right = 0, top = 0, bottom = 0 },
            })
            local bg = style.bgColor or { 0.05, 0.06, 0.09, 0.75 }
            local bc = style.borderColor or { 0.25, 0.25, 0.35, 0.85 }
            if isSelected then
                f:SetBackdropColor(bg[1], bg[2], bg[3], math.max(0.55, bg[4] or 0))
                f:SetBackdropBorderColor(1.0, 0.82, 0.15, 1.0)
            elseif overrideTf == "session" then
                f:SetBackdropColor(bg[1], bg[2], bg[3], math.max(0.50, bg[4] or 0))
                f:SetBackdropBorderColor(0.0, 0.85, 1.0, 0.95)
            elseif overrideTf == "custom" then
                f:SetBackdropColor(bg[1], bg[2], bg[3], math.max(0.50, bg[4] or 0))
                f:SetBackdropBorderColor(0.20, 0.95, 0.55, 0.95)
            elseif unlocked then
                f:SetBackdropColor(bg[1], bg[2], bg[3], math.max(0.45, bg[4] or 0))
                f:SetBackdropBorderColor(0.0, 0.85, 1.0, 1.0)
            else
                f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 0)
                f:SetBackdropBorderColor(bc[1], bc[2], bc[3], bc[4] or 0)
            end
        else
            f:SetBackdrop(nil)
        end
    end

    if f.editLabel then
        f.editLabel:ClearAllPoints()
        local topY = f.GetTop and f:GetTop()
        local uiTop = UIParent and UIParent.GetTop and UIParent:GetTop()
        local belowEdge = (topY and uiTop and (uiTop - topY) < 18)
        if belowEdge then
            f.editLabel:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 2, -2)
        else
            f.editLabel:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 2, 2)
        end
        if isSelected then
            f.editLabel:SetText("[Editing] " .. (cfg.name or f.panelId or ""))
            f.editLabel:SetTextColor(1.0, 0.85, 0.20, 1.0)
            f.editLabel:Show()
        elseif unlocked then
            f.editLabel:SetText(cfg.name or f.panelId or "")
            f.editLabel:SetTextColor(0.0, 0.85, 1.0, 1.0)
            f.editLabel:Show()
        else
            f.editLabel:Hide()
        end
    end

    if f.overrideBadge then
        if overrideTf and ESFN.Metrics and ESFN.Metrics.FormatWindowBadge then
            f.overrideBadge:ClearAllPoints()
            local topY = f.GetTop and f:GetTop()
            local uiTop = UIParent and UIParent.GetTop and UIParent:GetTop()
            if topY and uiTop and (uiTop - topY) < 18 then
                f.overrideBadge:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -2, -2)
            else
                f.overrideBadge:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, 2)
            end
            f.overrideBadge:SetText(ESFN.Metrics:FormatWindowBadge(overrideTf))
            f.overrideBadge:Show()
        else
            f.overrideBadge:Hide()
        end
    end
end

function PanelManager:UpdateSelectionHighlights()
    for _, f in pairs(self.frames) do
        if f.cfg and f.cfg.enabled then
            self:ApplyPanelChrome(f)
            local show, alpha = self:ShouldShowPanel(f.cfg, f.panelId)
            if show then
                f:Show()
                f:SetAlpha(alpha)
            end
        end
    end
end

function PanelManager:ShouldShowPanel(panelCfg, panelId)
    if not panelCfg or not panelCfg.enabled then return false, 0 end
    if not ESFN.ProfileManager:IsLocked() then return true, 1.0 end
    local highlightedId = ESFN.OptionsFrame and ESFN.OptionsFrame.GetHighlightedPanelId and ESFN.OptionsFrame:GetHighlightedPanelId() or nil
    if panelId and highlightedId and panelId == highlightedId then
        return true, 1.0
    end

    local mode = panelCfg.visibility and panelCfg.visibility.mode or "ALWAYS"
    local fadeAlpha = panelCfg.visibility and panelCfg.visibility.fadeAlpha or 0.25
    local inCombat = InCombatLockdown and InCombatLockdown() or (ESFN.CombatEngine and ESFN.CombatEngine.inCombat)
    local isResting = IsResting and IsResting()
    local inInstance = IsInInstance and select(1, IsInInstance())

    if mode == "ALWAYS" then return true, 1.0 end
    if mode == "IN_COMBAT" then return true, inCombat and 1.0 or fadeAlpha end
    if mode == "OUT_OF_COMBAT" then return true, (not inCombat) and 1.0 or fadeAlpha end
    if mode == "NON_RESTED" then return true, (not isResting) and 1.0 or fadeAlpha end
    if mode == "INSTANCE_ONLY" then return true, inInstance and 1.0 or fadeAlpha end
    return true, 1.0
end

function PanelManager:CreateOrUpdatePanel(panelId, cfg)
    local f = self.frames[panelId]
    if not f then
        f = ESFN.CreateBackdropFrame("Frame", "ESFN_Panel_" .. panelId, UIParent)
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f.metricButtons = {}

        f:SetScript("OnDragStart", function(selfFrame)
            if not ESFN.ProfileManager:IsLocked() then
                selfFrame:StartMoving()
            end
        end)

        f:SetScript("OnDragStop", function(selfFrame)
            selfFrame:StopMovingOrSizing()
            local point, relativeTo, relativePoint, x, y = selfFrame:GetPoint(1)
            local profile = ESFN.ProfileManager:GetProfile()
            if profile.snapToGrid then
                local g = profile.gridSize or 8
                x = math.floor((x / g) + 0.5) * g
                y = math.floor((y / g) + 0.5) * g
                selfFrame:ClearAllPoints()
                selfFrame:SetPoint(point, relativeTo or UIParent, relativePoint, x, y)
            end
            local pCfg = profile.panels[panelId]
            if pCfg then
                pCfg.anchor = {
                    point = point or "CENTER",
                    relativeTo = (relativeTo and relativeTo.GetName and relativeTo:GetName()) or "UIParent",
                    relativePoint = relativePoint or "CENTER",
                    x = math.floor(x + 0.5),
                    y = math.floor(y + 0.5),
                }
            end
        end)

        f:SetScript("OnEnter", function(selfFrame)
            PanelManager:SetHovered(selfFrame, true)
        end)

        f:SetScript("OnLeave", function(selfFrame)
            PanelManager:SetHovered(selfFrame, false)
        end)

        f:SetScript("OnMouseUp", function(selfFrame, mouseBtn)
            if mouseBtn == "RightButton" and ESFN.OptionsFrame then
                local wasPanelsOpen = ESFN.OptionsFrame:IsPanelsEditOpen()
                ESFN.OptionsFrame:OpenToPanel(selfFrame.panelId)
                if wasPanelsOpen then
                    ESFN.OptionsFrame:ShowPanelContextMenu(selfFrame.panelId)
                end
            end
        end)

        -- Edit mode header badge
        f.editLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.editLabel:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 2, 2)
        f.editLabel:SetTextColor(0.0, 0.85, 1.0, 1.0)

        -- Single panel-level badge shown during Shift/Alt/Window-Bar timeframe overrides
        f.overrideBadge = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.overrideBadge:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, 2)
        if f.overrideBadge.SetFont then
            local fp = ESFN:ResolveFont(cfg and cfg.style and cfg.style.font)
            f.overrideBadge:SetFont(fp, 11, "OUTLINE")
        end
        f.overrideBadge:Hide()

        self.frames[panelId] = f
    end

    f.panelId = panelId
    f.cfg = cfg

    if not cfg.enabled then
        f:Hide()
        return
    end

    local style = cfg.style or {}
    local anchor = cfg.anchor or { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = 0, y = 0 }
    local relFrame = (anchor.relativeTo and _G[anchor.relativeTo]) or UIParent

    f:ClearAllPoints()
    f:SetPoint(anchor.point or "CENTER", relFrame, anchor.relativePoint or "CENTER", anchor.x or 0, anchor.y or 0)
    f:SetScale(style.scale or 1.0)
    f:SetFrameStrata(style.strata or "MEDIUM")

    -- Backdrop styling & edit/selection chrome
    self:ApplyPanelChrome(f)

    -- Build/reuse metric buttons
    local metrics = cfg.metrics or {}
    local fontPath = ESFN:ResolveFont(style.font)
    local fontSize = style.fontSize or 12
    local fontFlags = style.fontFlags or "OUTLINE"

    for i = 1, math.max(#metrics, #f.metricButtons) do
        local slot = metrics[i]
        local btn = f.metricButtons[i]
        if slot then
            if not btn then
                btn = CreateFrame("Button", nil, f)
                btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                btn:RegisterForDrag("LeftButton")
                btn.fs = btn:CreateFontString(nil, "OVERLAY")
                btn.fs:SetPoint("LEFT", btn, "LEFT", 0, 0)
                btn.fs:SetJustifyH("LEFT")
                btn:SetScript("OnEnter", function(selfBtn)
                    PanelManager:SetHovered(selfBtn, true)
                    ESFN.TooltipBuilder:ShowForSlot(selfBtn, selfBtn.slot, selfBtn.panelName)
                end)
                btn:SetScript("OnLeave", function(selfBtn)
                    PanelManager:SetHovered(selfBtn, false)
                    ESFN.TooltipBuilder:Hide()
                end)
                btn:SetScript("OnClick", function(selfBtn, mouseBtn)
                    if mouseBtn == "RightButton" then
                        if ESFN.OptionsFrame then
                            local wasPanelsOpen = ESFN.OptionsFrame:IsPanelsEditOpen()
                            ESFN.OptionsFrame:OpenToPanel(selfBtn.panelId)
                            if wasPanelsOpen then
                                ESFN.OptionsFrame:ShowPanelContextMenu(selfBtn.panelId)
                            end
                        end
                    elseif IsControlKeyDown and IsControlKeyDown() and selfBtn.slot and ESFN.MetricInspector then
                        local def = ESFN.Metrics and ESFN.Metrics:Get(selfBtn.slot.id)
                        local tf = selfBtn.slot.timeframe or (def and def.defaultTimeframe) or "session"
                        ESFN.MetricInspector:Open(selfBtn.slot.id, tf)
                    else
                        if ESFN.Dashboard then
                            ESFN.Dashboard:Toggle()
                        end
                    end
                end)
                btn:SetScript("OnDragStart", function(selfBtn)
                    local pf = selfBtn.panelFrame
                    if pf and not ESFN.ProfileManager:IsLocked() then pf:StartMoving() end
                end)
                btn:SetScript("OnDragStop", function(selfBtn)
                    local pf = selfBtn.panelFrame
                    local stopFn = pf and pf:GetScript("OnDragStop")
                    if stopFn then stopFn(pf) end
                end)
                f.metricButtons[i] = btn
            end
            btn.slot = slot
            btn.panelId = panelId
            btn.panelName = cfg.name
            btn.panelFrame = f
            btn.fs:SetFont(fontPath, fontSize, fontFlags)
            btn._lastText = nil
            btn._lastExtraWidth = nil
            btn:Show()
        elseif btn then
            btn:Hide()
        end
    end

    f._dupIds = (ESFN.Metrics and ESFN.Metrics.ComputeDuplicateWindowIds)
        and ESFN.Metrics:ComputeDuplicateWindowIds(metrics) or nil
    f._layoutDirty = true
    f:Show()
    self:RefreshPanel(f)
end

function PanelManager:LayoutPanel(f)
    local cfg = f.cfg
    if not cfg then return end
    local metrics = cfg.metrics or {}
    local style = cfg.style or {}
    local pad = style.padding or 6
    local spacing = style.spacing or 10
    local layout = cfg.layout or "HORIZONTAL"
    local cols = math.max(1, cfg.gridCols or 2)

    local count = #metrics
    if count == 0 then
        f:SetSize(120, 24)
        return
    end

    if layout == "HORIZONTAL" or layout == "FLOATING" then
        local x = pad
        local maxH = 14
        for i = 1, count do
            local btn = f.metricButtons[i]
            local w = math.max(20, math.ceil(btn.fs:GetStringWidth() or 40)) + (btn.extraWidth or 0)
            local h = math.max(14, math.ceil(btn.fs:GetStringHeight() or 14))
            btn:ClearAllPoints()
            btn:SetSize(w, h)
            btn:SetPoint("LEFT", f, "LEFT", x, 0)
            x = x + w + (i < count and spacing or 0)
            if h > maxH then maxH = h end
        end
        f:SetSize(x + pad, maxH + pad * 2)
    elseif layout == "VERTICAL" then
        local y = -pad
        local maxW = 60
        for i = 1, count do
            local btn = f.metricButtons[i]
            local w = math.max(20, math.ceil(btn.fs:GetStringWidth() or 40)) + (btn.extraWidth or 0)
            local h = math.max(14, math.ceil(btn.fs:GetStringHeight() or 14))
            btn:ClearAllPoints()
            btn:SetSize(w, h)
            btn:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y)
            y = y - h - (i < count and spacing or 0)
            if w > maxW then maxW = w end
        end
        f:SetSize(maxW + pad * 2, (-y) + pad)
    elseif layout == "GRID" then
        local colW = {}
        local rowH = {}
        for i = 1, count do
            local btn = f.metricButtons[i]
            local w = math.max(20, math.ceil(btn.fs:GetStringWidth() or 40)) + (btn.extraWidth or 0)
            local h = math.max(14, math.ceil(btn.fs:GetStringHeight() or 14))
            local c = ((i - 1) % cols) + 1
            local r = math.floor((i - 1) / cols) + 1
            colW[c] = math.max(colW[c] or 0, w)
            rowH[r] = math.max(rowH[r] or 0, h)
        end
        local colX = {}
        local curX = pad
        for c = 1, cols do
            colX[c] = curX
            curX = curX + (colW[c] or 40) + (c < cols and spacing or 0)
        end
        local rows = math.ceil(count / cols)
        local rowY = {}
        local curY = -pad
        for r = 1, rows do
            rowY[r] = curY
            curY = curY - (rowH[r] or 14) - (r < rows and spacing or 0)
        end
        for i = 1, count do
            local btn = f.metricButtons[i]
            local c = ((i - 1) % cols) + 1
            local r = math.floor((i - 1) / cols) + 1
            btn:ClearAllPoints()
            btn:SetSize(colW[c] or 40, rowH[r] or 14)
            btn:SetPoint("TOPLEFT", f, "TOPLEFT", colX[c], rowY[r])
        end
        f:SetSize(curX + pad, (-curY) + pad)
    end
end

local SHOW_BADGE_OPTS = { showWindowBadge = true }

function PanelManager:RefreshPanel(f)
    if not f or not f.cfg then return end
    local show, alpha = self:ShouldShowPanel(f.cfg, f.panelId)
    if not show then
        f:Hide()
        return
    end
    f:Show()
    f:SetAlpha(alpha)

    local metrics = f.cfg.metrics or {}
    local needsLayout = f._layoutDirty == true
    local badgeMode = f.cfg.windowBadgeMode or "auto"
    local hasOverride = (self.tempOverrideTf ~= nil)
    local dupIds = (not hasOverride and badgeMode == "auto") and f._dupIds or nil
    local sparkRen = ESFN.SparklineRenderer
    local metricsReg = ESFN.Metrics
    local overrideTf = self.tempOverrideTf
    for i = 1, #metrics do
        local btn = f.metricButtons[i]
        if btn then
            local slot = metrics[i]
            local showBadge = false
            if not hasOverride then
                if badgeMode == "always" then
                    showBadge = true
                elseif badgeMode == "auto" and dupIds and slot and slot.id and dupIds[slot.id] then
                    showBadge = true
                end
            end
            local text, r, g, b, sparkVals, barRatio = metricsReg:Evaluate(
                slot,
                overrideTf,
                showBadge and SHOW_BADGE_OPTS or nil
            )
            local textChanged = (text ~= btn._lastText)
            if textChanged then
                btn._lastText = text
                btn.fs:SetText(text)
            end
            local extraW = 0
            if sparkRen then
                extraW = sparkRen.UpdateSparkline(btn, sparkVals, r, g, b)
            end
            btn.extraWidth = extraW
            if textChanged or extraW ~= btn._lastExtraWidth or needsLayout then
                btn._lastExtraWidth = extraW
                local w = math.max(20, math.ceil(btn.fs:GetStringWidth() or 40)) + extraW
                local h = math.max(14, math.ceil(btn.fs:GetStringHeight() or 14))
                if btn._layoutW ~= w or btn._layoutH ~= h then
                    btn._layoutW = w
                    btn._layoutH = h
                    needsLayout = true
                end
            end
            btn._pbRatio = barRatio
            btn._pbR = r
            btn._pbG = g
            btn._pbB = b
        end
    end
    if needsLayout then
        self:LayoutPanel(f)
        f._layoutDirty = false
    end
    if sparkRen then
        for i = 1, #metrics do
            local btn = f.metricButtons[i]
            if btn then
                sparkRen.UpdateBar(btn, btn._pbRatio, btn._pbR, btn._pbG, btn._pbB)
            end
        end
    end
end

function PanelManager:RefreshAll()
    for _, f in pairs(self.frames) do
        if f.cfg and f.cfg.enabled then
            self:RefreshPanel(f)
        end
    end
end

function PanelManager:RebuildAll()
    local profile = ESFN.ProfileManager:GetProfile()
    if not profile or not profile.panels then return end

    -- Hide frames for deleted panels and clear cfg so RefreshAll won't re-show them
    for panelId, f in pairs(self.frames) do
        if not profile.panels[panelId] then
            f:Hide()
            f.cfg = nil
        end
    end

    for panelId, cfg in pairs(profile.panels) do
        self:CreateOrUpdatePanel(panelId, cfg)
    end
end

function PanelManager:CreateWindowBar()
    if self.windowBar then return self.windowBar end
    if not CreateFrame then return nil end

    local bar = ESFN.CreateBackdropFrame("Frame", "ESFN_CustomWindowBar", UIParent)
    bar:SetSize(304, 26)
    bar:SetFrameStrata("DIALOG")
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    bar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 0, right = 0, top = 0, bottom = 0 },
    })
    bar:SetBackdropColor(0.05, 0.06, 0.09, 0.94)
    bar:SetBackdropBorderColor(0.22, 0.35, 0.48, 0.95)
    bar:Hide()

    local function onLeaveCheck()
        PanelManager:ScheduleHideWindowBar()
    end
    bar:SetScript("OnEnter", function()
        PanelManager._windowBarHideGen = (PanelManager._windowBarHideGen or 0) + 1
    end)
    bar:SetScript("OnLeave", onLeaveCheck)

    local pinBtn = ESFN.CreateStyledButton(bar, "Pin", 66, 20, function()
        if ESFN.DataStore then
            local pinned = ESFN.DataStore:ToggleSessionPinned()
            ESFN:Print(pinned and ESFN.L["SESSION_PINNED_ON_MSG"] or ESFN.L["SESSION_PINNED_OFF_MSG"])
        end
    end)
    pinBtn:SetPoint("LEFT", bar, "LEFT", 4, 0)
    pinBtn:HookScript("OnEnter", function(selfBtn)
        PanelManager._windowBarHideGen = (PanelManager._windowBarHideGen or 0) + 1
        if GameTooltip then
            local pinned = ESFN.DataStore and ESFN.DataStore:IsSessionPinned()
            GameTooltip:SetOwner(selfBtn, "ANCHOR_BOTTOM")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(ESFN.L["PIN_SESSION_TIP_TITLE"], 0, 0.85, 1)
            GameTooltip:AddLine(pinned and ESFN.L["PIN_SESSION_TIP_ON"] or ESFN.L["PIN_SESSION_TIP_OFF"], 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    pinBtn:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        onLeaveCheck()
    end)
    bar.pinBtn = pinBtn

    local recBtn = ESFN.CreateStyledButton(bar, "Start Win", 86, 20, function()
        if ESFN.DataStore then
            ESFN.DataStore:ToggleCustomWindow()
        end
    end)
    recBtn:SetPoint("LEFT", pinBtn, "RIGHT", 4, 0)
    recBtn:HookScript("OnEnter", function()
        PanelManager._windowBarHideGen = (PanelManager._windowBarHideGen or 0) + 1
    end)
    recBtn:HookScript("OnLeave", onLeaveCheck)
    bar.recBtn = recBtn

    local resetBtn = ESFN.CreateStyledButton(bar, "Reset", 46, 20, function()
        if ESFN.DataStore then
            ESFN.DataStore:ResetCustomWindow()
        end
    end)
    resetBtn:SetPoint("LEFT", recBtn, "RIGHT", 4, 0)
    resetBtn:HookScript("OnEnter", function()
        PanelManager._windowBarHideGen = (PanelManager._windowBarHideGen or 0) + 1
    end)
    resetBtn:HookScript("OnLeave", onLeaveCheck)
    bar.resetBtn = resetBtn

    local modeBtn = ESFN.CreateStyledButton(bar, "Mode: Auto", 86, 20, function()
        PanelManager:CycleButtonOverride()
    end)
    modeBtn:SetPoint("LEFT", resetBtn, "RIGHT", 4, 0)
    modeBtn:SetScript("OnEnter", function(selfBtn)
        PanelManager._windowBarHideGen = (PanelManager._windowBarHideGen or 0) + 1
        if selfBtn._applyStyle then selfBtn._applyStyle("hover") end
        if GameTooltip then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_BOTTOM")
            GameTooltip:ClearLines()
            GameTooltip:AddLine("Window Mode Override", 0, 0.85, 1)
            GameTooltip:AddLine("Click: Cycle Auto / Session / Custom for all HUD panels", 0.9, 0.9, 0.9, true)
            GameTooltip:AddLine("Hover any HUD panel + Hold Shift: Temp Session", 0.7, 0.85, 1.0, true)
            GameTooltip:AddLine("Hover any HUD panel + Hold Alt: Temp Custom", 0.5, 1.0, 0.7, true)
            GameTooltip:Show()
        end
    end)
    modeBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        PanelManager:UpdateWindowBar()
        onLeaveCheck()
    end)
    bar.modeBtn = modeBtn

    self.windowBar = bar
    return bar
end

function PanelManager:ShowWindowBar(owner)
    local bar = self.windowBar or self:CreateWindowBar()
    if not bar then return end
    self._windowBarHideGen = (self._windowBarHideGen or 0) + 1
    local anchorTarget = owner or (ESFN.OptionsFrame and ESFN.OptionsFrame.minimapBtn) or Minimap
    if anchorTarget then
        bar:ClearAllPoints()
        bar:SetPoint("TOPRIGHT", anchorTarget, "TOPLEFT", -6, 0)
    end
    self:UpdateWindowBar(true)
    bar:Show()
end

function PanelManager:ScheduleHideWindowBar()
    local gen = (self._windowBarHideGen or 0) + 1
    self._windowBarHideGen = gen
    if C_Timer and C_Timer.After then
        C_Timer.After(0.18, function()
            if self._windowBarHideGen ~= gen then return end
            local bar = self.windowBar
            if not bar or not bar:IsShown() then return end
            local mm = ESFN.OptionsFrame and ESFN.OptionsFrame.minimapBtn
            if (mm and mm.IsMouseOver and mm:IsMouseOver()) or (bar.IsMouseOver and bar:IsMouseOver()) then
                return
            end
            bar:Hide()
        end)
    end
end

function PanelManager:UpdateWindowBar(force)
    local bar = self.windowBar
    if not bar or (not force and bar.IsShown and not bar:IsShown()) then return end
    local pm = ESFN.ProfileManager

    if bar.pinBtn then
        local pinned = ESFN.DataStore and ESFN.DataStore:IsSessionPinned()
        bar.pinBtn.fs:SetText(pinned and ESFN.L["PINNED_SESSION_BTN"] or "Pin")
        ESFN.SetButtonStyle(bar.pinBtn, pinned and "selected_gold" or "default")
    end

    local st = ESFN.DataStore and ESFN.DataStore:GetCustomWindowState() or { active = false, elapsed = 0 }
    if bar.recBtn then
        if st.active then
            bar.recBtn.fs:SetText("[REC " .. formatMMSS(st.elapsed) .. "]")
            ESFN.SetButtonStyle(bar.recBtn, "positive")
        elseif (st.elapsed or 0) > 0 then
            bar.recBtn.fs:SetText("Rec " .. formatMMSS(st.elapsed))
            ESFN.SetButtonStyle(bar.recBtn, "default")
        else
            bar.recBtn.fs:SetText("Start Win")
            ESFN.SetButtonStyle(bar.recBtn, "default")
        end
    end

    if bar.modeBtn then
        local ov = self.tempOverrideTf
        if ov == "session" then
            bar.modeBtn.fs:SetText("[VIEW: SESS]")
            ESFN.SetButtonStyle(bar.modeBtn, "selected")
        elseif ov == "custom" then
            bar.modeBtn.fs:SetText("[VIEW: CUST]")
            ESFN.SetButtonStyle(bar.modeBtn, "selected_gold")
        else
            bar.modeBtn.fs:SetText("Mode: Auto")
            ESFN.SetButtonStyle(bar.modeBtn, "default")
        end
    end

    local unlocked = pm and not pm:IsLocked()
    if bar.SetBackdropBorderColor then
        if unlocked then
            bar:SetBackdropBorderColor(0.0, 0.85, 1.0, 1.0)
        elseif self.tempOverrideTf == "session" then
            bar:SetBackdropBorderColor(0.0, 0.85, 1.0, 0.95)
        elseif self.tempOverrideTf == "custom" then
            bar:SetBackdropBorderColor(0.20, 0.95, 0.55, 0.95)
        else
            bar:SetBackdropBorderColor(0.22, 0.35, 0.48, 0.90)
        end
    end
end
