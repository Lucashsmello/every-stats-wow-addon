local _, ESFN = ...

local PanelManager = {}
ESFN.PanelManager = PanelManager

PanelManager.frames = {} -- [panelId] = Frame

function PanelManager:Init()
    ESFN.ProfileManager:OnChange(function()
        self:RebuildAll()
    end)

    self:RebuildAll()

    -- 0.5s throttled HUD text & visibility refresh
    ESFN.EventBus:RegisterTicker(0.5, function()
        self:RefreshAll()
    end, "PanelManager")
end

function PanelManager:ApplyPanelChrome(f)
    if not f or not f.cfg then return end
    local cfg = f.cfg
    local style = cfg.style or {}
    local unlocked = not ESFN.ProfileManager:IsLocked()
    local highlightedId = ESFN.OptionsFrame and ESFN.OptionsFrame.GetHighlightedPanelId and ESFN.OptionsFrame:GetHighlightedPanelId() or nil
    local isSelected = (highlightedId ~= nil and highlightedId == f.panelId)
    local borderSize = style.borderSize or 1

    if f.SetBackdrop then
        if isSelected or unlocked or borderSize > 0 or (style.bgColor and (style.bgColor[4] or 0) > 0) then
            local edge = borderSize
            if isSelected then
                edge = math.max(2, borderSize)
            elseif unlocked then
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
        if topY and uiTop and (uiTop - topY) < 18 then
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
                    ESFN.TooltipBuilder:ShowForSlot(selfBtn, selfBtn.slot, selfBtn.panelName)
                end)
                btn:SetScript("OnLeave", function()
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
            btn:Show()
        elseif btn then
            btn:Hide()
        end
    end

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
    for i = 1, #metrics do
        local btn = f.metricButtons[i]
        if btn then
            local text, r, g, b, sparkVals, barRatio = ESFN.Metrics:Evaluate(metrics[i])
            btn.fs:SetText(text)
            if ESFN.SparklineRenderer then
                btn.extraWidth = ESFN.SparklineRenderer.UpdateSparkline(btn, sparkVals, r, g, b)
            else
                btn.extraWidth = 0
            end
            local w = math.max(20, math.ceil(btn.fs:GetStringWidth() or 40)) + (btn.extraWidth or 0)
            local h = math.max(14, math.ceil(btn.fs:GetStringHeight() or 14))
            if btn._layoutW ~= w or btn._layoutH ~= h then
                btn._layoutW = w
                btn._layoutH = h
                needsLayout = true
            end
            btn._pendingBar = { ratio = barRatio, r = r, g = g, b = b }
        end
    end
    if needsLayout then
        self:LayoutPanel(f)
        f._layoutDirty = false
    end
    if ESFN.SparklineRenderer then
        for i = 1, #metrics do
            local btn = f.metricButtons[i]
            if btn and btn._pendingBar then
                local pb = btn._pendingBar
                ESFN.SparklineRenderer.UpdateBar(btn, pb.ratio, pb.r, pb.g, pb.b)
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
