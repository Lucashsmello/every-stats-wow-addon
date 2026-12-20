local _, ESFN = ...

local TooltipBuilder = {}
ESFN.TooltipBuilder = TooltipBuilder

local modFrame = CreateFrame and CreateFrame("Frame")
if modFrame then
    modFrame:RegisterEvent("MODIFIER_STATE_CHANGED")
    modFrame:SetScript("OnEvent", function(_, _, key)
        if key == "LCTRL" or key == "RCTRL" then
            TooltipBuilder:RefreshActive()
        end
    end)
end

local function showRawDataTooltip(def, tf, ciLevel, panelName)
    local data = ESFN.Metrics:Inspect(def.id, tf, ciLevel)
    if not data then return end

    GameTooltip:AddDoubleLine(
        "|cff00d4ff" .. (data.name or def.id) .. "|r",
        "|cffffd100[RAW DATA & CI]|r"
    )
    GameTooltip:AddDoubleLine("Timeframe:", "|cffffd100" .. tf .. "|r", 0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:AddDoubleLine("Current Value:", tostring(data.currentValue or "—"), 0.7, 0.7, 0.7, 1, 1, 1)

    if data.formula then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff88ddffFormula:|r " .. tostring(data.formula), 0.85, 0.92, 1.0, true)
    end

    if data.inputs and #data.inputs > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("--- Raw Inputs ---", 0.0, 0.83, 1.0)
        for i = 1, math.min(#data.inputs, 8) do
            local row = data.inputs[i]
            GameTooltip:AddDoubleLine(tostring(row.label), tostring(row.value), 0.85, 0.85, 0.85, 1, 1, 1)
        end
    end

    if data.samples and data.samples.values and #data.samples.values > 0 then
        local vals = data.samples.values
        local fmt = data.samples.fmtVal or function(v) return ESFN.Formatter.ShortNumber(v, 1) end
        local total = #vals
        local startIdx = math.max(1, total - 7)
        local parts = {}
        for i = startIdx, total do
            parts[#parts + 1] = fmt(vals[i])
        end
        local prefix = (startIdx > 1) and string.format("... (%d total): ", total) or string.format("(n=%d): ", total)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff00d4ff" .. tostring(data.samples.label or "Samples") .. "|r", 0.0, 0.83, 1.0)
        GameTooltip:AddLine(prefix .. table.concat(parts, ", "), 0.9, 0.9, 0.9, true)
    end

    if data.ciSteps and #data.ciSteps > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("--- Confidence Interval Math ---", 0.0, 0.83, 1.0)
        for i = 1, #data.ciSteps do
            local step = data.ciSteps[i]
            GameTooltip:AddDoubleLine(tostring(step.label), tostring(step.value), 0.78, 0.88, 1.0, 1, 1, 1)
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cff888888Panel: " .. tostring(panelName or "") .. "|r")
    GameTooltip:AddLine("|cff00ff00Release Ctrl:|r Normal Tooltip   |cff00ff00Ctrl+Click:|r Full Inspector", 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("|cffffd100Hold Shift:|r Temp Session Timeframe   |cffffd100Hold Alt:|r Temp Custom Timeframe", 0.75, 0.85, 0.95, true)
end

function TooltipBuilder:ShowForSlot(ownerFrame, slot, panelName)
    if not GameTooltip or not ownerFrame or not slot then return end
    local def = ESFN.Metrics:Get(slot.id)
    if not def then return end

    self.activeOwner = ownerFrame
    self.activeSlot = slot
    self.activePanelName = panelName

    GameTooltip:SetOwner(ownerFrame, "ANCHOR_CURSOR")
    GameTooltip:ClearLines()

    local overrideTf = ESFN.PanelManager and ESFN.PanelManager.GetTempOverride and ESFN.PanelManager:GetTempOverride() or nil
    local tf = overrideTf or slot.timeframe or def.defaultTimeframe or "session"
    local showCI = ESFN.ProfileManager:ResolveMetricShowCI(slot)
    local ciLevel = ESFN.ProfileManager:GetCILevel()

    if IsControlKeyDown and IsControlKeyDown() then
        showRawDataTooltip(def, tf, ciLevel, panelName)
        GameTooltip:Show()
        return
    end

    GameTooltip:AddDoubleLine(
        "|cff00d4ff" .. (def.name or slot.id) .. "|r",
        "|cffaaaaaa" .. (def.category or "") .. "|r"
    )

    local tfLabel = "|cffffd100" .. tf .. "|r"
    if overrideTf then
        tfLabel = tfLabel .. " |cff00ff88[Temp Override]|r"
    end
    GameTooltip:AddDoubleLine(
        "Timeframe:",
        tfLabel,
        0.7, 0.7, 0.7, 1, 1, 1
    )
    if def.supportsCI then
        GameTooltip:AddDoubleLine(
            "Confidence Interval:",
            string.format("%d%% CI (%s)", ciLevel, showCI and "Inline ON" or "Tooltip Only"),
            0.7, 0.7, 0.7, 0.75, 0.95, 1
        )
    end

    if def.tooltip then
        GameTooltip:AddLine(" ")
        local ok, lines = pcall(def.tooltip, tf, showCI, ciLevel)
        if ok and type(lines) == "table" then
            for i = 1, #lines do
                local row = lines[i]
                if row[2] and row[2] ~= "" then
                    GameTooltip:AddDoubleLine(tostring(row[1]), tostring(row[2]), 0.85, 0.85, 0.85, 1, 1, 1)
                else
                    GameTooltip:AddLine(tostring(row[1]), 0.0, 0.83, 1.0)
                end
            end
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cff888888Panel: " .. tostring(panelName or "") .. "|r")
    GameTooltip:AddLine("|cff00ff00Left-Click:|r Dashboard   |cff00ff00Right-Click:|r Configure   |cff00ff00Ctrl+Click:|r Inspector", 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("|cffffd100Hold Ctrl:|r View Raw Data & CI Math", 0.75, 0.85, 0.95, true)
    GameTooltip:AddLine("|cffffd100Hold Shift:|r Temp Session Timeframe   |cffffd100Hold Alt:|r Temp Custom Timeframe", 0.75, 0.85, 0.95, true)
    GameTooltip:Show()
end

function TooltipBuilder:RefreshActive()
    if self.activeOwner and GameTooltip and GameTooltip:IsShown() and GameTooltip:IsOwned(self.activeOwner) then
        self:ShowForSlot(self.activeOwner, self.activeSlot, self.activePanelName)
    end
end

function TooltipBuilder:Hide()
    self.activeOwner = nil
    self.activeSlot = nil
    self.activePanelName = nil
    if GameTooltip then GameTooltip:Hide() end
end
