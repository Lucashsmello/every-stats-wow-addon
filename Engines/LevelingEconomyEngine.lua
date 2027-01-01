local _, ESFN = ...

local LevelingEconomyEngine = {}
ESFN.LevelingEconomyEngine = LevelingEconomyEngine

function LevelingEconomyEngine:Init()
    self.lastXP = UnitXP and UnitXP("player") or 0
    self.lastMaxXP = UnitXPMax and UnitXPMax("player") or 1
    self.lastMoney = GetMoney and GetMoney() or 0
    self.atMerchant = false
    self.atQuestTurnin = false
    self.lootWindowOpen = false
    self.recentTargetTypes = {} -- [mobName] = creatureType cache

    -- Unified 60m streams (EventStream for discrete events, 5s Fine-Tick RollingWindow for signed Net Gold)
    self.xpStream = ESFN.EventStream.New(3600, 1.5)
    self.mobXpStream = ESFN.EventStream.New(3600, 1.5)
    self.questXpStream = ESFN.EventStream.New(3600, 1.5)
    self.killsStream = ESFN.EventStream.New(3600, 1.5)
    self.lootValStream = ESFN.EventStream.New(3600, 1.5)
    self.repStream = ESFN.EventStream.New(3600, 1.5)
    self.consumableStream = ESFN.EventStream.New(3600, 1.5)
    self.goldWin = ESFN.RollingWindow.New(3600, 5, 30)

    -- Cache creature types when targeting or mouseovering mobs
    local function cacheUnitType(unit)
        if not UnitExists or not UnitExists(unit) then return end
        if UnitIsPlayer and ESFN.SafeBool(UnitIsPlayer(unit), false) then return end
        local name = UnitName and ESFN.SafeString(UnitName(unit), nil)
        local ctype = UnitCreatureType and ESFN.SafeString(UnitCreatureType(unit), nil)
        if name and name ~= "" and ctype and ctype ~= "" then
            if self.recentTargetTypes[name] == nil then
                self._targetTypeCount = (self._targetTypeCount or 0) + 1
                if self._targetTypeCount > 500 then
                    self.recentTargetTypes = {}
                    self._targetTypeCount = 1
                end
            end
            self.recentTargetTypes[name] = ctype
        end
    end
    ESFN.EventBus:RegisterEvent("PLAYER_TARGET_CHANGED", function() cacheUnitType("target") end)
    ESFN.EventBus:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function() cacheUnitType("mouseover") end)

    -- XP tracking (secret-value safe)
    ESFN.EventBus:RegisterEvent("PLAYER_XP_UPDATE", function()
        local cur = ESFN.SafeNumber(UnitXP and UnitXP("player"), nil)
        local maxXP = ESFN.SafeNumber(UnitXPMax and UnitXPMax("player"), nil)
        if not cur or not maxXP then return end
        local delta = cur - self.lastXP
        if delta < 0 then
            delta = (self.lastMaxXP - self.lastXP) + cur
        end
        if delta > 0 then
            ESFN.DataStore:AddScalar("xpGained", delta)
            self.xpStream:Add(delta)
            local now = GetTime and GetTime() or 0
            if self.atQuestTurnin and (now - (self._lastMobXpAt or 0)) > 0.3 then
                ESFN.DataStore:AddScalar("questXP", delta)
                self.questXpStream:Add(delta, now)
            end
        end
        self.lastXP = cur
        self.lastMaxXP = maxXP
    end)

    ESFN.EventBus:RegisterEvent("PLAYER_LEVEL_UP", function()
        ESFN.DataStore:AddScalar("levelsGained", 1)
    end)

    -- Mob XP & kill tracking via combat XP chat message (enUS + ptBR, safe on Forever 16001)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        local mobName, xpStr = msg:match("^(.+) dies, you gain (%d+) experience")
        if not xpStr then
            mobName, xpStr = msg:match("^(.+) morre, voc[^%d]+(%d+) de experi")
        end
        if xpStr then
            local xp = tonumber(xpStr) or 0
            local now = GetTime and GetTime() or 0
            self._lastMobXpAt = now
            ESFN.DataStore:AddScalar("killXP", xp)
            ESFN.DataStore:AddScalar("killXPCount", 1)
            self.mobXpStream:Add(xp, now)
            if mobName and mobName ~= "" then
                local alreadyCounted = self._lastPartyKillAt and (now - self._lastPartyKillAt) < 0.25 and (self._lastKillKey == mobName or self._lastKillKey == "Enemy")
                if not alreadyCounted then
                    self:RecordMobKill(mobName)
                end
            end
        end
    end)

    -- Also track kills of grey/max-level mobs via top-level PARTY_KILL (safe on Forever 16001)
    ESFN.EventBus:RegisterEvent("PARTY_KILL", function(attackerGUID, targetGUID)
        if ESFN.IsSecret(attackerGUID) or ESFN.IsSecret(targetGUID) then return end
        local playerGUID = UnitGUID and UnitGUID("player")
        if attackerGUID ~= playerGUID then return end
        local now = GetTime and GetTime() or 0
        if self._lastKillGUID and self._lastKillGUID == targetGUID and (now - (self._lastPartyKillAt or 0)) < 1.0 then
            return
        end
        local targetName = nil
        if UnitExists and UnitExists("target") and not ESFN.IsSecret(UnitGUID("target")) and UnitGUID("target") == targetGUID then
            targetName = ESFN.SafeString(UnitName("target"), nil)
        end
        targetName = targetName or "Enemy"
        if self._lastMobXpAt and (now - self._lastMobXpAt) < 0.25 and (self._lastKillKey == targetName or targetName == "Enemy") then
            return
        end
        self._lastKillGUID = targetGUID
        self._lastPartyKillAt = now
        self:RecordMobKill(targetName)
    end)

    -- Money & Economy tracking
    ESFN.EventBus:RegisterEvent("MERCHANT_SHOW", function() self.atMerchant = true end)
    ESFN.EventBus:RegisterEvent("MERCHANT_CLOSED", function() self.atMerchant = false end)
    ESFN.EventBus:RegisterEvent("LOOT_OPENED", function() self.lootWindowOpen = true end)
    ESFN.EventBus:RegisterEvent("LOOT_CLOSED", function() self.lootWindowOpen = false end)
    ESFN.EventBus:RegisterEvent("QUEST_TURNED_IN", function()
        self.atQuestTurnin = true
        ESFN.DataStore:AddScalar("questsCompleted", 1)
        if C_Timer and C_Timer.After then
            C_Timer.After(1.5, function() self.atQuestTurnin = false end)
        end
    end)

    ESFN.EventBus:RegisterEvent("PLAYER_MONEY", function()
        local cur = ESFN.SafeNumber(GetMoney and GetMoney(), nil)
        if not cur then return end
        local delta = cur - (self.lastMoney or cur)
        self.lastMoney = cur
        if delta == 0 then return end
        ESFN.DataStore:AddScalar("goldNet", delta)
        self.goldWin:Add(delta)
        if delta > 0 then
            if self.lootWindowOpen then
                ESFN.DataStore:AddScalar("goldLooted", delta)
            elseif self.atQuestTurnin then
                ESFN.DataStore:AddScalar("goldQuest", delta)
            elseif self.atMerchant then
                ESFN.DataStore:AddScalar("goldVendor", delta)
            else
                ESFN.DataStore:AddScalar("goldLooted", delta)
            end
        else
            local spent = -delta
            ESFN.DataStore:AddScalar("goldSpent", spent)
            if self.atMerchant then
                ESFN.DataStore:AddScalar("goldRepair", spent)
            end
        end
    end)

    -- Build locale-safe self-loot prefixes from WoW GlobalStrings
    local selfLootPrefixes = {}
    for _, gName in ipairs({
        "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE",
        "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE",
        "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE",
        "LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE",
    }) do
        local fmt = _G[gName]
        if type(fmt) == "string" and fmt ~= "" then
            local prefix = fmt:match("^(.-)%%s")
            if prefix and prefix ~= "" then
                selfLootPrefixes[#selfLootPrefixes + 1] = prefix
            end
        end
    end

    local function isSelfLootMessage(msg)
        for i = 1, #selfLootPrefixes do
            if msg:sub(1, #selfLootPrefixes[i]) == selfLootPrefixes[i] then
                return true
            end
        end
        return msg:find("^You receive ") or msg:find("^You create:")
            or msg:find("^Voc.*saque") or msg:find("^Voc.*receb") or msg:find("^Voc.*criou")
    end

    local function processLootedItem(itemLink, qty, retries)
        local name, _, quality, _, _, _, _, _, _, _, sellPrice = ESFN.GetItemInfoSafe(itemLink)
        if not name then
            if (retries or 0) < 3 and C_Timer and C_Timer.After then
                C_Timer.After(0.25, function() processLootedItem(itemLink, qty, (retries or 0) + 1) end)
            end
            return
        end

        local q = quality or 1
        if q >= 0 and q <= 5 then
            for _, b in ipairs(ESFN.DataStore:GetActiveWriteBuckets()) do
                b.lootByQuality[q] = (b.lootByQuality[q] or 0) + qty
            end
        end
        if q == 3 then
            ESFN.DataStore.session.killsSinceBlue = 0
            ESFN.DataStore.session.timeSinceBlue = 0
            if ESFN.DataStore:IsCustomWindowActive() then
                local cb = ESFN.DataStore:GetCustomBucket()
                cb.killsSinceBlue = 0
                cb.timeSinceBlue = 0
            end
        elseif q >= 4 then
            ESFN.DataStore.session.killsSinceEpic = 0
            ESFN.DataStore.session.timeSinceEpic = 0
            if ESFN.DataStore:IsCustomWindowActive() then
                local cb = ESFN.DataStore:GetCustomBucket()
                cb.killsSinceEpic = 0
                cb.timeSinceEpic = 0
            end
        end

        if sellPrice and sellPrice > 0 then
            local val = sellPrice * qty
            ESFN.DataStore:AddScalar("lootVendorValue", val)
            self.lootValStream:Add(val)
        end

        if ESFN.LuckEngine and ESFN.LuckEngine.OnItemLooted then
            ESFN.LuckEngine:OnItemLooted(name, qty)
        end
    end

    -- Loot quality, vendor value & drop target tracking (locale-safe + supports |cnIQx: & |cff links)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_LOOT", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" or not isSelfLootMessage(msg) then return end
        local itemLink = msg:match("(|c[^|]+|Hitem:.-|h%[.-%]|h|r)") or msg:match("(|Hitem:[^|]+|h%[.-%]|h)")
        if not itemLink then return end
        local qty = tonumber(msg:match("x(%d+)%.?$")) or 1
        processLootedItem(itemLink, qty, 0)
    end)

    -- Consumables tracking (items used via UNIT_SPELLCAST_SUCCEEDED for Drink/Food/Potion/Bandage)
    ESFN.EventBus:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
        if unit ~= "player" then return end
        local name = ESFN.GetSpellName(spellID)
        if not name then return end
        local lower = name:lower()
        if lower:find("potion") or lower:find("elixir") or lower:find("flask")
            or lower:find("drink") or lower:find("food") or lower:find("bandage")
            or lower:find("scroll") or lower:find("stone") then
            ESFN.DataStore:AddScalar("consumablesUsed", 1)
            ESFN.DataStore:AddMapCount("consumablesByName", name, 1)
            self.consumableStream:Add(1)
        end
    end)

    -- Reputation tracking (enUS + ptBR)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_COMBAT_FACTION_CHANGE", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        local faction, amt = msg:match("Reputation with (.+) increased by (%d+)")
        if not faction then
            faction, amt = msg:match("Reputa[^%s]+ com (.+) aumentou em (%d+)")
        end
        if faction and amt then
            local n = tonumber(amt) or 0
            ESFN.DataStore:AddScalar("repGained", n)
            ESFN.DataStore:AddMapCount("repByFaction", faction, n)
            self.repStream:Add(n)
        end
    end)

    -- Event-driven durability & downtime aura caching (zero 1Hz polling of 18 gear slots + 40 buffs!)
    self._durabilityDirty = true
    self._auraDirty = true
    self._downtimeState = nil
    self.lastDurabilityRatio = self:GetAverageDurability()
    self._durabilityDirty = false
    self:RefreshDowntimeAuras()

    ESFN.EventBus:RegisterEvent("UPDATE_INVENTORY_DURABILITY", function() self._durabilityDirty = true end)
    ESFN.EventBus:RegisterEvent("PLAYER_REGEN_ENABLED", function() self._durabilityDirty = true end)
    ESFN.EventBus:RegisterEvent("MERCHANT_CLOSED", function() self._durabilityDirty = true end)
    ESFN.EventBus:RegisterUnitEvent("UNIT_AURA", "player", function() self._auraDirty = true end)

    ESFN.EventBus:RegisterTicker(1.0, function(dt)
        self:TickDowntimeAndDurability(dt)
    end, "LevelingEconomyEngine")

    -- Peak 15m & 60m window record sampler (every 5.0s)
    ESFN.EventBus:RegisterTicker(5.0, function()
        self:UpdatePeakWindows()
    end, "PeakWindowSampler")
end

function LevelingEconomyEngine:UpdatePeakWindows()
    local ds = ESFN.DataStore
    if not ds then return end
    -- Scale total in window by full window duration (15m = 0.25h, 60m = 1.0h) so short warmups never inflate peaks
    ds:UpdatePeakRate("peak15m", "xpPerHour", self.xpStream:GetTotal(900) * 4)
    ds:UpdatePeakRate("peak15m", "mobXpPerHour", self.mobXpStream:GetTotal(900) * 4)
    ds:UpdatePeakRate("peak15m", "questXpPerHour", self.questXpStream:GetTotal(900) * 4)
    ds:UpdatePeakRate("peak15m", "killsPerHour", self.killsStream:GetTotal(900) * 4)
    ds:UpdatePeakRate("peak15m", "goldPerHour", self.goldWin:GetTotal(nil, 900) * 4)
    if ESFN.PvPEngine and ESFN.PvPEngine.honorStream then
        ds:UpdatePeakRate("peak15m", "honorPerHour", ESFN.PvPEngine.honorStream:GetTotal(900) * 4)
    end
    if ESFN.ProfessionsEngine and ESFN.ProfessionsEngine.nodesStream then
        ds:UpdatePeakRate("peak15m", "nodesPerHour", ESFN.ProfessionsEngine.nodesStream:GetTotal(900) * 4)
    end

    ds:UpdatePeakRate("peak60m", "xpPerHour", self.xpStream:GetTotal(3600))
    ds:UpdatePeakRate("peak60m", "mobXpPerHour", self.mobXpStream:GetTotal(3600))
    ds:UpdatePeakRate("peak60m", "questXpPerHour", self.questXpStream:GetTotal(3600))
    ds:UpdatePeakRate("peak60m", "killsPerHour", self.killsStream:GetTotal(3600))
    ds:UpdatePeakRate("peak60m", "goldPerHour", self.goldWin:GetTotal(nil, 3600))
    if ESFN.PvPEngine and ESFN.PvPEngine.honorStream then
        ds:UpdatePeakRate("peak60m", "honorPerHour", ESFN.PvPEngine.honorStream:GetTotal(3600))
    end
    if ESFN.ProfessionsEngine and ESFN.ProfessionsEngine.nodesStream then
        ds:UpdatePeakRate("peak60m", "nodesPerHour", ESFN.ProfessionsEngine.nodesStream:GetTotal(3600))
    end
end

function LevelingEconomyEngine:ResetRolling()
    self.xpStream:Reset()
    self.mobXpStream:Reset()
    self.questXpStream:Reset()
    self.killsStream:Reset()
    self.lootValStream:Reset()
    self.repStream:Reset()
    self.consumableStream:Reset()
    self.goldWin:Reset()
end

function LevelingEconomyEngine:SerializeState(now)
    return {
        xpStream = self.xpStream and self.xpStream:Serialize(now) or nil,
        mobXpStream = self.mobXpStream and self.mobXpStream:Serialize(now) or nil,
        questXpStream = self.questXpStream and self.questXpStream:Serialize(now) or nil,
        killsStream = self.killsStream and self.killsStream:Serialize(now) or nil,
        lootValStream = self.lootValStream and self.lootValStream:Serialize(now) or nil,
        repStream = self.repStream and self.repStream:Serialize(now) or nil,
        consumableStream = self.consumableStream and self.consumableStream:Serialize(now) or nil,
        goldWin = self.goldWin and self.goldWin:Serialize(now) or nil,
    }
end

function LevelingEconomyEngine:RestoreState(state, now, wallDelta, opts)
    if type(state) ~= "table" then return end
    for _, key in ipairs({ "xpStream", "mobXpStream", "questXpStream", "killsStream", "lootValStream", "repStream", "consumableStream", "goldWin" }) do
        if self[key] and state[key] then
            self[key]:Restore(state[key], now, wallDelta, opts)
        end
    end
end

function LevelingEconomyEngine:RecordMobKill(mobName)
    if not mobName or mobName == "" then return end
    self._lastKillKey = mobName
    self._lastKillTime = GetTime and GetTime() or 0

    local ds = ESFN.DataStore
    ds:AddScalar("kills", 1)
    ds:AddScalar("killsSinceDeath", 1)
    ds:AddScalar("killsSinceBlue", 1)
    ds:AddScalar("killsSinceEpic", 1)
    ds:AddMapCount("mobsKilled", mobName, 1)

    local ctype = self.recentTargetTypes[mobName]
    local targetName = UnitName and ESFN.SafeString(UnitName("target"), nil)
    if not ctype and targetName == mobName and UnitCreatureType then
        ctype = ESFN.SafeString(UnitCreatureType("target"), nil)
    end
    if ctype and ctype ~= "" then
        ds:AddMapCount("mobTypesKilled", ctype, 1)
    end

    self.killsStream:Add(1)

    if ESFN.LuckEngine and ESFN.LuckEngine.OnMobKilled then
        ESFN.LuckEngine:OnMobKilled(mobName)
    end
end

function LevelingEconomyEngine:GetAverageDurability()
    if not GetInventoryItemDurability then return 1 end
    local curSum, maxSum = 0, 0
    for slot = 1, 18 do
        local cur, mx = GetInventoryItemDurability(slot)
        if cur and mx and mx > 0 then
            curSum = curSum + cur
            maxSum = maxSum + mx
        end
    end
    if maxSum == 0 then return 1 end
    return curSum / maxSum
end

function LevelingEconomyEngine:RefreshDowntimeAuras()
    self._auraDirty = false
    self._downtimeState = nil
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return
    end
    local shouldSkipIndex = C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
    local getBuff = C_UnitAuras and C_UnitAuras.GetBuffDataByIndex
    for i = 1, 40 do
        if not (shouldSkipIndex and shouldSkipIndex("player", i, "HELPFUL")) then
            local name
            if getBuff then
                local aura = getBuff("player", i)
                if not aura then break end
                if (not _G.canaccesstable or _G.canaccesstable(aura)) and not ESFN.IsSecret(aura) then
                    name = ESFN.SafeString(aura.name, nil)
                end
            elseif UnitBuff then
                local rawName = UnitBuff("player", i)
                if not rawName then break end
                name = ESFN.SafeString(rawName, nil)
            else
                break
            end
            if name and name ~= "" then
                local l = name:lower()
                if l:find("drink") or l:find("food") or l:find("refreshment") or l:find("eating") then
                    self._downtimeState = "drink"
                    break
                elseif l:find("first aid") or l:find("bandage") then
                    self._downtimeState = "bandage"
                    break
                end
            end
        end
    end
end

function LevelingEconomyEngine:TickDowntimeAndDurability(dt)
    local ds = ESFN.DataStore
    ds:AddScalar("timeSinceBlue", dt)
    ds:AddScalar("timeSinceEpic", dt)

    if UnitIsGhost and ESFN.SafeBool(UnitIsGhost("player"), false) then
        ds:AddScalar("timeGhost", dt)
    else
        if self._auraDirty then
            self:RefreshDowntimeAuras()
        end
        if self._downtimeState == "drink" then
            ds:AddScalar("timeDrinking", dt)
        elseif self._downtimeState == "bandage" then
            ds:AddScalar("timeBandaging", dt)
        end
    end

    -- Only scan all 18 durability slots when UPDATE_INVENTORY_DURABILITY / regen / merchant dirties it
    if self._durabilityDirty then
        self._durabilityDirty = false
        local curRatio = self:GetAverageDurability()
        if self.lastDurabilityRatio and curRatio < self.lastDurabilityRatio then
            local drop = self.lastDurabilityRatio - curRatio
            local lvl = UnitLevel and UnitLevel("player") or 1
            local estFullRepairCopper = math.max(500, lvl * lvl * 6)
            ds:AddScalar("durabilityLossCost", drop * estFullRepairCopper)
        end
        self.lastDurabilityRatio = curRatio
    end
end

LevelingEconomyEngine.LIVE_HALF_LIFE = 45 -- seconds (tau ~= 65s exponential decay for "live")

function LevelingEconomyEngine.TimeframeToSeconds(tf)
    if tf == "live" then return 60 end
    if tf == "rolling5m" then return 300 end
    if tf == "rolling60m" then return 3600 end
    return 900
end

local function evalEventRateAndCI(stream, scalarKey, timeframe, ciLevel)
    local level = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    if timeframe == "live" then
        local rate = stream:GetExponentialRate(3600, LevelingEconomyEngine.LIVE_HALF_LIFE)
        local ci = stream:GetRateCI(3600, level, true, 120)
        return rate, ci
    elseif timeframe == "rolling5m" or timeframe == "rolling15m" or timeframe == "rolling60m" then
        local winSec = LevelingEconomyEngine.TimeframeToSeconds(timeframe)
        local rate = stream:GetRate(3600, nil, winSec)
        local ci = stream:GetRateCI(3600, level, true, winSec)
        return rate, ci
    elseif timeframe == "session" then
        local b = ESFN.DataStore:GetBucket("session")
        local rate = (b.elapsed > 0) and (((b[scalarKey] or 0) / b.elapsed) * 3600) or 0
        local ci = stream:GetSessionRateCI(3600, level, true)
        return rate, ci
    else
        local b = ESFN.DataStore:GetBucket(timeframe)
        local rate = (b.elapsed > 0) and (((b[scalarKey] or 0) / b.elapsed) * 3600) or 0
        return rate, { value = rate, low = rate, high = rate, margin = 0, std = 0, n = 0, level = level, ready = false, method = "unavailable" }
    end
end

function LevelingEconomyEngine:GetXPRateAndCI(timeframe, ciLevel)
    return evalEventRateAndCI(self.xpStream, "xpGained", timeframe, ciLevel)
end

function LevelingEconomyEngine:GetMobXPRateAndCI(timeframe, ciLevel)
    return evalEventRateAndCI(self.mobXpStream, "killXP", timeframe, ciLevel)
end

function LevelingEconomyEngine:GetQuestXPRateAndCI(timeframe, ciLevel)
    return evalEventRateAndCI(self.questXpStream, "questXP", timeframe, ciLevel)
end

function LevelingEconomyEngine:GetKillsRateAndCI(timeframe, ciLevel)
    return evalEventRateAndCI(self.killsStream, "kills", timeframe, ciLevel)
end

function LevelingEconomyEngine:GetRepRateAndCI(timeframe, ciLevel)
    return evalEventRateAndCI(self.repStream, "repGained", timeframe, ciLevel)
end

function LevelingEconomyEngine:GetLootValRateAndCI(timeframe, ciLevel)
    return evalEventRateAndCI(self.lootValStream, "lootVendorValue", timeframe, ciLevel)
end

function LevelingEconomyEngine:GetGoldRateAndCI(timeframe, ciLevel)
    local level = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    if timeframe == "live" then
        local rate = self.goldWin:GetExponentialRate(3600, LevelingEconomyEngine.LIVE_HALF_LIFE)
        local ci = self.goldWin:GetHACRateCI(3600, level, false, 120)
        return rate, ci
    elseif timeframe == "rolling5m" or timeframe == "rolling15m" or timeframe == "rolling60m" then
        local winSec = LevelingEconomyEngine.TimeframeToSeconds(timeframe)
        local rate = self.goldWin:GetRate(3600, nil, winSec)
        local ci = self.goldWin:GetHACRateCI(3600, level, false, winSec)
        return rate, ci
    elseif timeframe == "session" then
        local b = ESFN.DataStore:GetBucket("session")
        local rate = (b.elapsed > 0) and (((b.goldNet or 0) / b.elapsed) * 3600) or 0
        local ci = self.goldWin:GetSessionHACRateCI(3600, level, false)
        return rate, ci
    else
        local b = ESFN.DataStore:GetBucket(timeframe)
        local rate = (b.elapsed > 0) and (((b.goldNet or 0) / b.elapsed) * 3600) or 0
        return rate, { value = rate, low = rate, high = rate, margin = 0, std = 0, n = 0, level = level, ready = false, method = "unavailable" }
    end
end
