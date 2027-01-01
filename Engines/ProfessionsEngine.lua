local _, ESFN = ...

local ProfessionsEngine = {}
ESFN.ProfessionsEngine = ProfessionsEngine

local GATHER_SPELLS = {
    ["Mining"] = "Mining",
    ["Herb Gathering"] = "Herbalism",
    ["Skinning"] = "Skinning",
    ["Fishing"] = "Fishing",
    ["Mineração"] = "Mining",
    ["Herborismo"] = "Herbalism",
    ["Esfolamento"] = "Skinning",
    ["Pesca"] = "Fishing",
}

function ProfessionsEngine:Init()
    self.nodesStream = ESFN.EventStream.New(3600, 1.5)
    self._bagScanQueued = false

    ESFN.EventBus:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
        if unit ~= "player" then return end
        local name = ESFN.GetSpellName(spellID)
        if not name then return end
        local gType = GATHER_SPELLS[name]
        if gType then
            ESFN.DataStore:AddScalar("nodesGatheredTotal", 1)
            ESFN.DataStore:AddMapCount("nodesGathered", gType, 1)
            ESFN.DataStore:AddScalar("skillAttempts", 1)
            self.nodesStream:Add(1)
        end
    end)

    -- Skill-up tracking (enUS + ptBR)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_SKILL", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        if msg:find("has increased to") or msg:find("aumentou para") then
            ESFN.DataStore:AddScalar("skillUps", 1)
        end
    end)

    ESFN.EventBus:RegisterEvent("BAG_UPDATE", function()
        self:QueueBagScan()
    end)
    self:ScanBags()
end

function ProfessionsEngine:ResetRolling()
    if self.nodesStream then self.nodesStream:Reset() end
end

function ProfessionsEngine:SerializeState(now)
    if not self.nodesStream then return nil end
    return { nodesStream = self.nodesStream:Serialize(now) }
end

function ProfessionsEngine:RestoreState(state, now, wallDelta, opts)
    if type(state) ~= "table" then return end
    if self.nodesStream and state.nodesStream then
        self.nodesStream:Restore(state.nodesStream, now, wallDelta, opts)
    end
end

function ProfessionsEngine:QueueBagScan()
    if self._bagScanQueued then return end
    self._bagScanQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            self._bagScanQueued = false
            self:ScanBags()
        end)
    else
        self._bagScanQueued = false
        self:ScanBags()
    end
end

function ProfessionsEngine:ScanBags()
    local getNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local getFreeSlots = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    local getItemInfo = (C_Container and C_Container.GetContainerItemInfo) or nil
    if not getNumSlots then return end

    local totalSlots, freeSlots, greyValue = 0, 0, 0
    for bag = 0, 4 do
        local slots = getNumSlots(bag) or 0
        totalSlots = totalSlots + slots
        if getFreeSlots then
            local free = getFreeSlots(bag) or 0
            freeSlots = freeSlots + free
        end
        if getItemInfo and slots > 0 then
            for slot = 1, slots do
                local info = getItemInfo(bag, slot)
                if type(info) == "table" and info.hyperlink and info.quality == 0 then
                    local _, _, _, _, _, _, _, _, _, _, sellPrice = ESFN.GetItemInfoSafe(info.hyperlink)
                    if sellPrice and sellPrice > 0 then
                        greyValue = greyValue + sellPrice * (info.stackCount or 1)
                    end
                end
            end
        end
    end

    local s = ESFN.DataStore.session
    if s then
        s.bagFreeSlots = freeSlots
        s.bagTotalSlots = totalSlots
        s.greyTrashValue = greyValue
    end
end
