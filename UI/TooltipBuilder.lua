local _, ESFN = ...

local TooltipBuilder = {}
ESFN.TooltipBuilder = TooltipBuilder

function TooltipBuilder:ShowForSlot(ownerFrame, slot, panelName)
    if not GameTooltip or not ownerFrame or not slot then return end
    local def = ESFN.Metrics:Get(slot.id)
    if not def then return end

    GameTooltip:SetOwner(ownerFrame, "ANCHOR_CURSOR")
    GameTooltip:ClearLines()

    GameTooltip:AddDoubleLine(
        "|cff00d4ff" .. (def.name or slot.id) .. "|r",
        "|cffaaaaaa" .. (def.category or "") .. "|r"
    )

    local tf = slot.timeframe or def.defaultTimeframe or "session"
    local showCI = ESFN.ProfileManager:ResolveMetricShowCI(slot)
    local ciLevel = ESFN.ProfileManager:GetCILevel()

    GameTooltip:AddDoubleLine(
        "Timeframe:",
        "|cffffd100" .. tf .. "|r",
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
    GameTooltip:AddLine("|cff00ff00Left-Click:|r Open Nerd Dashboard   |cff00ff00Right-Click:|r Configure Panel", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end

function TooltipBuilder:Hide()
    if GameTooltip then GameTooltip:Hide() end
end
