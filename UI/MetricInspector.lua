local _, ESFN = ...

local MetricInspector = {}
ESFN.MetricInspector = MetricInspector

local TIMEFRAMES = {
    { id = "live",       label = "Live" },
    { id = "rolling5m",  label = "5m" },
    { id = "rolling15m", label = "15m" },
    { id = "rolling60m", label = "60m" },
    { id = "session",    label = "Session" },
    { id = "custom",     label = "Custom" },
    { id = "alltime",    label = "All-Time" },
    { id = "account",    label = "Account" },
}

local function styleDarkPanel(f)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.96)
        f:SetBackdropBorderColor(0.18, 0.55, 0.78, 0.95)
    end
end

local function makeButton(parent, label, w, h, onClick, opts)
    return ESFN.CreateStyledButton(parent, label, w, h, onClick, opts)
end

local function stripColors(str)
    return tostring(str or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

function MetricInspector:Init()
    self.metricId = "combat.dps"
    self.timeframe = "live"
    self.autoRefresh = true
    self.frame = nil

    if ESFN.EventBus then
        ESFN.EventBus:RegisterTicker(0.5, function()
            if self.autoRefresh and self.frame and self.frame:IsShown() then
                self:Refresh()
            end
        end, "MetricInspector")
    end
end

function MetricInspector:Open(metricId, tf)
    local all = ESFN.Metrics and ESFN.Metrics:GetAll() or {}
    if metricId and ESFN.Metrics:Get(metricId) then
        self.metricId = metricId
    elseif not ESFN.Metrics:Get(self.metricId) and all[1] then
        self.metricId = all[1].id
    end

    local def = ESFN.Metrics:Get(self.metricId)
    if tf then
        self.timeframe = tf
    elseif def and def.defaultTimeframe then
        self.timeframe = def.defaultTimeframe
    else
        self.timeframe = "session"
    end

    local f = self:CreateFrame()
    f:Show()
    self:Refresh()
end

function MetricInspector:Toggle(metricId, tf)
    if self.frame and self.frame:IsShown() and (not metricId or metricId == self.metricId) then
        self.frame:Hide()
    else
        self:Open(metricId, tf)
    end
end

function MetricInspector:StepMetric(delta)
    local all = ESFN.Metrics and ESFN.Metrics:GetAll() or {}
    if #all == 0 then return end
    local idx = 1
    for i = 1, #all do
        if all[i].id == self.metricId then
            idx = i
            break
        end
    end
    local nextIdx = ((idx - 1 + delta) % #all) + 1
    local nextDef = all[nextIdx]
    self.metricId = nextDef.id
    self.timeframe = nextDef.defaultTimeframe or self.timeframe or "session"
    self:Refresh()
end

function MetricInspector:ToggleMetricPicker(anchorBtn)
    if not self.pickerFrame then
        local p = ESFN.CreateBackdropFrame("Frame", "ESFN_InspectorPicker", self.frame)
        p:SetSize(340, 340)
        p:SetFrameStrata("FULLSCREEN_DIALOG")
        p:SetClampedToScreen(true)
        p:EnableMouse(true)
        styleDarkPanel(p)

        local scroll = CreateFrame("ScrollFrame", "ESFN_InspectorPickerScroll", p, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 8, -8)
        scroll:SetPoint("BOTTOMRIGHT", -28, 8)

        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(296, 400)
        scroll:SetScrollChild(content)
        p.content = content
        p.rows = {}
        self.pickerFrame = p
    end

    local p = self.pickerFrame
    if p:IsShown() then
        p:Hide()
        return
    end

    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -4)

    local all = ESFN.Metrics and ESFN.Metrics:GetAll() or {}
    local y = -2
    for i = 1, #all do
        local def = all[i]
        local row = p.rows[i]
        if not row then
            row = makeButton(p.content, "", 292, 20, nil)
            row.fs:SetJustifyH("LEFT")
            row.fs:ClearAllPoints()
            row.fs:SetPoint("LEFT", 6, 0)
            row.fs:SetPoint("RIGHT", -6, 0)
            p.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 2, y)
        local tag = def.supportsCI and " |cff00d4ff[CI]|r" or ""
        row.fs:SetText(string.format("%s%s  |cff888888(%s)|r", def.name or def.id, tag, def.id))
        ESFN.SetButtonStyle(row, def.id == self.metricId and "selected" or "default")
        row:SetScript("OnClick", function()
            self.metricId = def.id
            self.timeframe = def.defaultTimeframe or self.timeframe or "session"
            p:Hide()
            self:Refresh()
        end)
        row:Show()
        y = y - 22
    end
    for i = #all + 1, #p.rows do
        p.rows[i]:Hide()
    end
    p.content:SetHeight(math.max(320, #all * 22 + 8))
    p:Show()
end

function MetricInspector:FormatPlainText(data)
    if not data then return "" end
    local lines = {}
    lines[#lines + 1] = string.format("=== %s (%s) ===", data.name or data.metricId, data.metricId or "")
    lines[#lines + 1] = string.format("Category: %s | Timeframe: %s | CI Level: %d%%", data.category or "", data.timeframe or "", data.ciLevel or 95)
    lines[#lines + 1] = string.format("Current Value: %s", stripColors(data.currentValue))
    if data.formula then
        lines[#lines + 1] = "Formula: " .. stripColors(data.formula)
    end
    if data.inputs and #data.inputs > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "--- Raw Inputs ---"
        for i = 1, #data.inputs do
            lines[#lines + 1] = string.format("%s: %s", stripColors(data.inputs[i].label), stripColors(data.inputs[i].value))
        end
    end
    if data.samples and data.samples.values and #data.samples.values > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = string.format("--- %s (n=%d) ---", stripColors(data.samples.label or "Samples"), #data.samples.values)
        local fmt = data.samples.fmtVal or function(v) return ESFN.Formatter.ShortNumber(v, 2) end
        local parts = {}
        for i = 1, #data.samples.values do
            parts[#parts + 1] = string.format("[%d]=%s", i, stripColors(fmt(data.samples.values[i])))
        end
        lines[#lines + 1] = table.concat(parts, ", ")
    end
    if data.ciSteps and #data.ciSteps > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "--- Confidence Interval Math ---"
        for i = 1, #data.ciSteps do
            lines[#lines + 1] = string.format("%s: %s", stripColors(data.ciSteps[i].label), stripColors(data.ciSteps[i].value))
        end
    end
    return table.concat(lines, "\n")
end

function MetricInspector:ShowCopyModal(data)
    if not self.copyModal then
        local m = ESFN.CreateBackdropFrame("Frame", "ESFN_InspectorCopyModal", UIParent)
        m:SetSize(520, 300)
        m:SetPoint("CENTER")
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        m:SetClampedToScreen(true)
        if UISpecialFrames then table.insert(UISpecialFrames, "ESFN_InspectorCopyModal") end
        styleDarkPanel(m)

        local t = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t:SetPoint("TOPLEFT", 12, -10)
        t:SetText("Copy Raw Metric Data (Ctrl+C to Copy)")

        local x = makeButton(m, "X", 22, 20, function() m:Hide() end)
        x:SetPoint("TOPRIGHT", -8, -8)

        local scroll = CreateFrame("ScrollFrame", "ESFN_InspectorCopyScroll", m, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -36)
        scroll:SetPoint("BOTTOMRIGHT", -32, 14)

        local eb = CreateFrame("EditBox", nil, scroll)
        eb:SetMultiLine(true)
        eb:SetFontObject(GameFontHighlightSmall)
        eb:SetWidth(468)
        eb:SetAutoFocus(false)
        eb:SetScript("OnEscapePressed", eb.ClearFocus)
        scroll:SetScrollChild(eb)
        m.eb = eb
        self.copyModal = m
    end

    local txt = self:FormatPlainText(data)
    self.copyModal.eb:SetText(txt)
    self.copyModal:Show()
    self.copyModal.eb:SetFocus()
    self.copyModal.eb:HighlightText()
end

function MetricInspector:CreateFrame()
    if self.frame then return self.frame end

    local f = ESFN.CreateBackdropFrame("Frame", "ESFN_MetricInspectorFrame", UIParent)
    f:SetSize(720, 520)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if UISpecialFrames then table.insert(UISpecialFrames, "ESFN_MetricInspectorFrame") end
    styleDarkPanel(f)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("|cff00d4ffEverything Stats For Nerds|r — Metric Inspector")

    local closeBtn = makeButton(f, "X", 24, 22, function()
        if self.pickerFrame then self.pickerFrame:Hide() end
        f:Hide()
    end)
    closeBtn:SetPoint("TOPRIGHT", -10, -10)

    local copyBtn = makeButton(f, "Copy Raw Data", 108, 22, function()
        local ciLevel = ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel() or 95
        local data = ESFN.Metrics and ESFN.Metrics:Inspect(self.metricId, self.timeframe, ciLevel)
        if data then self:ShowCopyModal(data) end
    end, { style = "primary" })
    copyBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)

    local autoBtn = makeButton(f, "Auto: ON", 78, 22, function()
        self.autoRefresh = not self.autoRefresh
        self:Refresh()
    end)
    autoBtn:SetPoint("RIGHT", copyBtn, "LEFT", -6, 0)
    f.autoBtn = autoBtn

    local refreshBtn = makeButton(f, "Refresh", 66, 22, function()
        self:Refresh()
    end)
    refreshBtn:SetPoint("RIGHT", autoBtn, "LEFT", -6, 0)

    -- Metric selector bar
    local prevBtn = makeButton(f, "<", 24, 22, function() self:StepMetric(-1) end)
    prevBtn:SetPoint("TOPLEFT", 14, -42)

    local pickerBtn = makeButton(f, "Select Metric...", 300, 22, function(btn)
        self:ToggleMetricPicker(btn)
    end)
    pickerBtn:SetPoint("LEFT", prevBtn, "RIGHT", 4, 0)
    f.pickerBtn = pickerBtn

    local nextBtn = makeButton(f, ">", 24, 22, function() self:StepMetric(1) end)
    nextBtn:SetPoint("LEFT", pickerBtn, "RIGHT", 4, 0)

    -- Timeframe bar
    f.tfButtons = {}
    for i, tf in ipairs(TIMEFRAMES) do
        local tb = makeButton(f, tf.label, 84, 20, function()
            self.timeframe = tf.id
            self:Refresh()
        end)
        tb:SetPoint("TOPLEFT", 14 + (i - 1) * 89, -70)
        f.tfButtons[tf.id] = tb
    end

    -- Scrollable breakdown body
    local scroll = CreateFrame("ScrollFrame", "ESFN_InspectorScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -98)
    scroll:SetPoint("BOTTOMRIGHT", -34, 14)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(616, 800)
    scroll:SetScrollChild(content)
    f.content = content

    f.bodyText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bodyText:SetPoint("TOPLEFT", 4, -4)
    f.bodyText:SetWidth(606)
    f.bodyText:SetJustifyH("LEFT")
    f.bodyText:SetJustifyV("TOP")
    f.bodyText:SetSpacing(4)

    self.frame = f
    return f
end

function MetricInspector:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    local f = self.frame

    f.autoBtn.fs:SetText(self.autoRefresh and "Auto: ON" or "Auto: OFF")
    ESFN.SetButtonStyle(f.autoBtn, self.autoRefresh and "selected" or "default")

    for id, btn in pairs(f.tfButtons) do
        ESFN.SetButtonStyle(btn, id == self.timeframe and "selected" or "default")
    end

    local ciLevel = ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel() or 95
    local data = ESFN.Metrics and ESFN.Metrics:Inspect(self.metricId, self.timeframe, ciLevel)
    if not data then
        f.pickerBtn.fs:SetText("Unknown Metric")
        f.bodyText:SetText("Metric not found.")
        return
    end

    f.pickerBtn.fs:SetText(string.format("%s  |cff888888(%s)|r", data.name, data.metricId))

    local lines = {}
    lines[#lines + 1] = string.format("|cff00d4ff%s|r  |cff888888[%s]  •  %s|r", data.name, data.metricId, data.category)
    lines[#lines + 1] = string.format("Timeframe: |cffffd100%s|r    Current Value: %s    CI Level: |cff88ddff%d%%|r",
        data.timeframe, tostring(data.currentValue or "—"), data.ciLevel or 95)

    if data.formula then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ffCalculation Formula|r"
        lines[#lines + 1] = "  " .. tostring(data.formula)
    end

    if data.inputs and #data.inputs > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ffRaw Inputs & Counters|r"
        for i = 1, #data.inputs do
            local row = data.inputs[i]
            lines[#lines + 1] = string.format("  |cffaaaaaa%s:|r  %s", tostring(row.label), tostring(row.value))
        end
    end

    if data.samples and data.samples.values and #data.samples.values > 0 then
        local vals = data.samples.values
        local fmt = data.samples.fmtVal or function(v) return ESFN.Formatter.ShortNumber(v, 1) end
        local minV, maxV = vals[1], vals[1]
        for i = 2, #vals do
            if vals[i] < minV then minV = vals[i] end
            if vals[i] > maxV then maxV = vals[i] end
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = string.format("|cff00d4ff%s|r  |cff888888(n = %d, min = %s, max = %s)|r",
            tostring(data.samples.label or "Raw Samples"), #vals, fmt(minV), fmt(maxV))
        local rowParts = {}
        for i = 1, #vals do
            rowParts[#rowParts + 1] = string.format("|cff888888[%d]|r %s", i, fmt(vals[i]))
            if (#rowParts == 6) or (i == #vals) then
                lines[#lines + 1] = "  " .. table.concat(rowParts, "   ")
                rowParts = {}
            end
        end
    elseif data.supportsCI then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ffRaw Samples|r"
        lines[#lines + 1] = "  |cff888888No rolling bucket array for this timeframe (uses DataStore totals or Welford accumulator).|r"
    end

    if data.ciSteps and #data.ciSteps > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff00d4ffConfidence Interval Breakdown|r"
        for i = 1, #data.ciSteps do
            local step = data.ciSteps[i]
            lines[#lines + 1] = string.format("  |cff88ddff%s:|r  %s", tostring(step.label), tostring(step.value))
        end
    end

    if data.isGenericFallback then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cff888888Note: Showing generic DataStore bucket inspection for this metric.|r"
    end

    f.bodyText:SetText(table.concat(lines, "\n"))
    local h = f.bodyText:GetStringHeight() or 300
    f.content:SetHeight(math.max(400, h + 24))
end
