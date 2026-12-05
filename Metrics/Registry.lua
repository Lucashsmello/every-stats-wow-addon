local _, ESFN = ...

local Registry = {}
ESFN.Metrics = Registry

Registry.byId = {}
Registry.ordered = {}
Registry.byCategory = {}

function Registry:Register(def)
    if not def or not def.id then return end
    self.byId[def.id] = def
    table.insert(self.ordered, def)
    local cat = def.category or "Other"
    self.byCategory[cat] = self.byCategory[cat] or {}
    table.insert(self.byCategory[cat], def)
end

function Registry:Get(id)
    return self.byId[id]
end

function Registry:GetAll()
    return self.ordered
end

function Registry:GetCategories()
    return {
        ESFN.L["CAT_MOVEMENT"],
        ESFN.L["CAT_LEVELING"],
        ESFN.L["CAT_LUCK"],
        ESFN.L["CAT_COMBAT"],
    }
end

function Registry:GetByCategory(cat)
    return self.byCategory[cat] or {}
end

-- Evaluates a metric slot and returns: displayText, r, g, b, sparkValues, barRatio
function Registry:Evaluate(slot)
    local def = self.byId[slot.id]
    if not def then
        return "?", 1, 0.3, 0.3, nil, nil
    end
    local tf = slot.timeframe or def.defaultTimeframe or "session"
    local showCI = ESFN.ProfileManager and ESFN.ProfileManager:ResolveMetricShowCI(slot) or false
    local ciLevel = ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel() or 95

    local ok, text, r, g, b, numVal = pcall(def.format, tf, showCI, ciLevel)
    if not ok then
        return "ERR", 1, 0.2, 0.2, nil, nil
    end

    -- Per-slot Color Thresholds override (if enabled and metric exposes numeric value or parsed number)
    if slot.colorMode == "custom" and slot.color then
        r, g, b = slot.color[1] or 1, slot.color[2] or 1, slot.color[3] or 1
    elseif slot.thresholds and slot.thresholds.enabled then
        local v = numVal or tonumber(tostring(text):match("([%d%.%-]+)"))
        if v then
            local th = slot.thresholds
            if v >= (th.high or 0) then
                r, g, b = 0.2, 1.0, 0.45
            elseif v >= (th.low or 0) then
                r, g, b = 1.0, 0.85, 0.2
            else
                r, g, b = 1.0, 0.3, 0.3
            end
        end
    end

    local labelMode = slot.labelMode or "short"
    local label = slot.label
    if labelMode == "none" then
        label = ""
    elseif labelMode == "full" then
        label = def.name
    elseif label == nil then
        label = def.shortLabel or def.name
    end

    if label and label ~= "" then
        text = "|cffaaaaaa" .. label .. ":|r " .. ESFN.Formatter.Colorize(text, r or 1, g or 1, b or 1)
    else
        text = ESFN.Formatter.Colorize(text, r or 1, g or 1, b or 1)
    end

    local sparkValues = (slot.showSparkline and def.sparkline) and def.sparkline(tf) or nil
    local barRatio = (slot.showBar and def.progress) and def.progress(tf) or nil
    return text, r or 1, g or 1, b or 1, sparkValues, barRatio
end
