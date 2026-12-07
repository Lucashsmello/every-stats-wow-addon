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

    -- Rolling windows (bucketed for CI calculation: 5m, 15m max, 60m max)
    self.xpWin5m = ESFN.RollingWindow.New(300, 30)
    self.xpWin15m = ESFN.RollingWindow.New(900, 60)
    self.xpWin60m = ESFN.RollingWindow.New(3600, 120)
    self.mobXpWin15m = ESFN.RollingWindow.New(900, 60)
    self.mobXpWin60m = ESFN.RollingWindow.New(3600, 120)
    self.questXpWin15m = ESFN.RollingWindow.New(900, 60)
    self.questXpWin60m = ESFN.RollingWindow.New(3600, 120)
    self.killsWin15m = ESFN.RollingWindow.New(900, 60)
    self.killsWin60m = ESFN.RollingWindow.New(3600, 120)
    self.goldWin15m = ESFN.RollingWindow.New(900, 60)
    self.goldWin60m = ESFN.RollingWindow.New(3600, 120)
    self.lootValWin15m = ESFN.RollingWindow.New(900, 60)
    self.lootValWin60m = ESFN.RollingWindow.New(3600, 120)
    self.repWin15m = ESFN.RollingWindow.New(900, 60)
    self.repWin60m = ESFN.RollingWindow.New(3600, 120)
    self.consumableWin15m = ESFN.RollingWindow.New(900, 60)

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
            self.xpWin5m:Add(delta)
            self.xpWin15m:Add(delta)
            self.xpWin60m:Add(delta)
            local now = GetTime and GetTime() or 0
            if self.atQuestTurnin and (now - (self._lastMobXpAt or 0)) > 0.3 then
                ESFN.DataStore:AddScalar("questXP", delta)
                self.questXpWin15m:Add(delta)
                self.questXpWin60m:Add(delta)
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
            self.mobXpWin15m:Add(xp)
            self.mobXpWin60m:Add(xp)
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
        self.goldWin15m:Add(delta)
        self.goldWin60m:Add(delta)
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
            ESFN.DataStore.session.lootByQuality[q] = (ESFN.DataStore.session.lootByQuality[q] or 0) + qty
            ESFN.DataStore.lifetime.lootByQuality[q] = (ESFN.DataStore.lifetime.lootByQuality[q] or 0) + qty
            ESFN.DataStore.account.lootByQuality[q] = (ESFN.DataStore.account.lootByQuality[q] or 0) + qty
        end
        if q == 3 then
            ESFN.DataStore.session.killsSinceBlue = 0
            ESFN.DataStore.session.timeSinceBlue = 0
        elseif q >= 4 then
            ESFN.DataStore.session.killsSinceEpic = 0
            ESFN.DataStore.session.timeSinceEpic = 0
        end

        if sellPrice and sellPrice > 0 then
            local val = sellPrice * qty
            ESFN.DataStore:AddScalar("lootVendorValue", val)
            self.lootValWin15m:Add(val)
            self.lootValWin60m:Add(val)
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
            self.consumableWin15m:Add(1)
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
            self.repWin15m:Add(n)
            self.repWin60m:Add(n)
        end
    end)

    -- Durability / Downtime ticker (1.0s)
    self.lastDurabilityRatio = self:GetAverageDurability()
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
    ds:UpdatePeakRate("peak15m", "xpPerHour", self.xpWin15m:GetTotal() * 4)
    ds:UpdatePeakRate("peak15m", "mobXpPerHour", self.mobXpWin15m:GetTotal() * 4)
    ds:UpdatePeakRate("peak15m", "questXpPerHour", self.questXpWin15m:GetTotal() * 4)
    ds:UpdatePeakRate("peak15m", "killsPerHour", self.killsWin15m:GetTotal() * 4)
    ds:UpdatePeakRate("peak15m", "goldPerHour", self.goldWin15m:GetTotal() * 4)
    if ESFN.PvPEngine and ESFN.PvPEngine.honorWin15m then
        ds:UpdatePeakRate("peak15m", "honorPerHour", ESFN.PvPEngine.honorWin15m:GetTotal() * 4)
    end
    if ESFN.ProfessionsEngine and ESFN.ProfessionsEngine.nodesWin15m then
        ds:UpdatePeakRate("peak15m", "nodesPerHour", ESFN.ProfessionsEngine.nodesWin15m:GetTotal() * 4)
    end

    ds:UpdatePeakRate("peak60m", "xpPerHour", self.xpWin60m:GetTotal())
    ds:UpdatePeakRate("peak60m", "mobXpPerHour", self.mobXpWin60m:GetTotal())
    ds:UpdatePeakRate("peak60m", "questXpPerHour", self.questXpWin60m:GetTotal())
    ds:UpdatePeakRate("peak60m", "killsPerHour", self.killsWin60m:GetTotal())
    ds:UpdatePeakRate("peak60m", "goldPerHour", self.goldWin60m:GetTotal())
    if ESFN.PvPEngine and ESFN.PvPEngine.honorWin60m then
        ds:UpdatePeakRate("peak60m", "honorPerHour", ESFN.PvPEngine.honorWin60m:GetTotal())
    end
    if ESFN.ProfessionsEngine and ESFN.ProfessionsEngine.nodesWin60m then
        ds:UpdatePeakRate("peak60m", "nodesPerHour", ESFN.ProfessionsEngine.nodesWin60m:GetTotal())
    end
end

function LevelingEconomyEngine:ResetRolling()
    self.xpWin5m:Reset()
    self.xpWin15m:Reset()
    self.xpWin60m:Reset()
    self.mobXpWin15m:Reset()
    self.mobXpWin60m:Reset()
    self.questXpWin15m:Reset()
    self.questXpWin60m:Reset()
    self.killsWin15m:Reset()
    self.killsWin60m:Reset()
    self.goldWin15m:Reset()
    self.goldWin60m:Reset()
    self.lootValWin15m:Reset()
    self.lootValWin60m:Reset()
    self.repWin15m:Reset()
    self.repWin60m:Reset()
    self.consumableWin15m:Reset()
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

    self.killsWin15m:Add(1)
    self.killsWin60m:Add(1)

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

function LevelingEconomyEngine:TickDowntimeAndDurability(dt)
    local ds = ESFN.DataStore
    ds:AddScalar("timeSinceBlue", dt)
    ds:AddScalar("timeSinceEpic", dt)

    if UnitIsGhost and ESFN.SafeBool(UnitIsGhost("player"), false) then
        ds:AddScalar("timeGhost", dt)
    elseif not (C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret()) then
        -- Check Drinking / Eating / First Aid buffs (C_UnitAuras for 11.0+/12.0+/Forever, UnitBuff fallback)
        local shouldSkipIndex = C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
        for i = 1, 40 do
            if not (shouldSkipIndex and shouldSkipIndex("player", i, "HELPFUL")) then
                local name
                if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
                    local aura = C_UnitAuras.GetBuffDataByIndex("player", i)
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
                        ds:AddScalar("timeDrinking", dt)
                        break
                    elseif l:find("first aid") or l:find("bandage") then
                        ds:AddScalar("timeBandaging", dt)
                        break
                    end
                end
            end
        end
    end

    -- Approximate repair burn when durability drops (rough classic estimate: ~2g per full 100% loss at 60, scaled by level)
    local curRatio = self:GetAverageDurability()
    if self.lastDurabilityRatio and curRatio < self.lastDurabilityRatio then
        local drop = self.lastDurabilityRatio - curRatio
        local lvl = UnitLevel and UnitLevel("player") or 1
        local estFullRepairCopper = math.max(500, lvl * lvl * 6)
        ds:AddScalar("durabilityLossCost", drop * estFullRepairCopper)
    end
    self.lastDurabilityRatio = curRatio
end

function LevelingEconomyEngine:GetXPRateAndCI(timeframe, ciLevel)
    local level = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    if timeframe == "rolling5m" or timeframe == "live" then
        local rate = self.xpWin5m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.xpWin5m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.xpWin5m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "rolling15m" then
        local rate = self.xpWin15m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.xpWin15m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.xpWin15m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "rolling60m" then
        local rate = self.xpWin60m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.xpWin60m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.xpWin60m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "session" then
        local b = ESFN.DataStore:GetBucket("session")
        local rate = (b.elapsed > 0) and ((b.xpGained / b.elapsed) * 3600) or 0
        local ci = self.xpWin15m:GetSessionRateCI(3600, level, true)
        return rate, ci
    else
        local b = ESFN.DataStore:GetBucket(timeframe)
        local rate = (b.elapsed > 0) and ((b.xpGained / b.elapsed) * 3600) or 0
        return rate, { value = rate, low = rate, high = rate, margin = 0, std = 0, n = 0, level = level, ready = false, method = "unavailable" }
    end
end

function LevelingEconomyEngine:GetMobXPRateAndCI(timeframe, ciLevel)
    local level = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    if timeframe == "rolling60m" then
        local rate = self.mobXpWin60m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.mobXpWin60m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.mobXpWin60m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "rolling5m" or timeframe == "rolling15m" or timeframe == "live" then
        local rate = self.mobXpWin15m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.mobXpWin15m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.mobXpWin15m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "session" then
        local b = ESFN.DataStore:GetBucket("session")
        local rate = (b.elapsed > 0) and (((b.killXP or 0) / b.elapsed) * 3600) or 0
        local ci = self.mobXpWin15m:GetSessionRateCI(3600, level, true)
        return rate, ci
    else
        local b = ESFN.DataStore:GetBucket(timeframe)
        local rate = (b.elapsed > 0) and (((b.killXP or 0) / b.elapsed) * 3600) or 0
        return rate, { value = rate, low = rate, high = rate, margin = 0, std = 0, n = 0, level = level, ready = false, method = "unavailable" }
    end
end

function LevelingEconomyEngine:GetQuestXPRateAndCI(timeframe, ciLevel)
    local level = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    if timeframe == "rolling60m" then
        local rate = self.questXpWin60m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.questXpWin60m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.questXpWin60m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "rolling5m" or timeframe == "rolling15m" or timeframe == "live" then
        local rate = self.questXpWin15m:GetRate(3600)
        local ci = ESFN.StatsMath.RateCI(self.questXpWin15m:GetBucketRates(3600), level, true)
        ci.bucketSeconds = self.questXpWin15m:GetBucketSeconds()
        return rate, ci
    elseif timeframe == "session" then
        local b = ESFN.DataStore:GetBucket("session")
        local rate = (b.elapsed > 0) and (((b.questXP or 0) / b.elapsed) * 3600) or 0
        local ci = self.questXpWin15m:GetSessionRateCI(3600, level, true)
        return rate, ci
    else
        local b = ESFN.DataStore:GetBucket(timeframe)
        local rate = (b.elapsed > 0) and (((b.questXP or 0) / b.elapsed) * 3600) or 0
        return rate, { value = rate, low = rate, high = rate, margin = 0, std = 0, n = 0, level = level, ready = false, method = "unavailable" }
    end
end
