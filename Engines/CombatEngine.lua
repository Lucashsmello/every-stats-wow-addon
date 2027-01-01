local _, ESFN = ...

local CombatEngine = {}
CombatEngine.LIVE_HALF_LIFE = 6 -- seconds (exponential decay for live DPS/HPS/DTPS)
ESFN.CombatEngine = CombatEngine

local function newFightRenewal()
    return { n = 0, meanX = 0, meanT = 0, m2X = 0, m2T = 0, coM2XT = 0, sumX = 0, sumX2 = 0, totalT = 0 }
end

local function pushFightRenewal(w, dt, val)
    if not w or not dt or dt <= 0 then return end
    val = val or 0
    local n = w.n + 1
    local dx = val - w.meanX
    local dtDiff = dt - w.meanT
    w.meanX = w.meanX + dx / n
    w.meanT = w.meanT + dtDiff / n
    local dx2 = val - w.meanX
    local dt2 = dt - w.meanT
    w.m2X = w.m2X + dx * dx2
    w.m2T = w.m2T + dtDiff * dt2
    w.coM2XT = w.coM2XT + dx * dt2
    w.sumX = w.sumX + val
    w.sumX2 = w.sumX2 + val * val
    w.totalT = w.totalT + dt
    w.n = n
end

function CombatEngine:Init()
    self.inCombat = false
    self.combatStartedAt = 0
    self.lastManaCastTime = 0
    self.lastMana = ESFN.SafeNumber(UnitPower and UnitPower("player", 0), 0)
    self.cachedMaxMana = ESFN.SafeNumber(UnitPowerMax and UnitPowerMax("player", 0), 0)
    self.cachedMaxHP = ESFN.SafeNumber(UnitHealthMax and UnitHealthMax("player"), 100)
    self.lastAttacker = "Unknown"
    self.gcdEndTime = 0

    -- Fine-tick 1s combat windows (30s = 30 ticks for HAC / Circular Block BCa) + uncoalesced APM EventStream
    self.dpsWin = ESFN.RollingWindow.New(30, 1)
    self.hpsWin = ESFN.RollingWindow.New(30, 1)
    self.dtpsWin = ESFN.RollingWindow.New(30, 1)
    self.apmStream = ESFN.EventStream.New(120, 0)
    self.fightDmg = 0
    self.fightHeal = 0
    self.fightTaken = 0
    self.sessionFightRenewal = {
        dps = newFightRenewal(),
        hps = newFightRenewal(),
        dtps = newFightRenewal(),
    }
    self.recentIncomingHits = {}
    self._incomingHead = 0
    self._incomingCount = 0 -- last 20 hits taken for lethal burst risk
    self.meterTotals = {}
    self.pendingMeterSessions = {}
    self.lastFightDPS = 0
    self.lastFightHPS = 0
    self.lastFightDTPS = 0
    self.lastFightDPSBuckets = nil
    self.lastFightHPSBuckets = nil
    self.lastFightDTPSBuckets = nil
    self.enemyClassByGUID = {} -- [guid] = classFile ("ROGUE", "MAGE", etc.)
    self._enemyClassCount = 0

    local function cachePlayerUnitClass(unit)
        if not UnitExists or not UnitExists(unit) then return end
        if not UnitIsPlayer or not UnitIsPlayer(unit) then return end
        local guid = UnitGUID and UnitGUID(unit)
        if not guid or ESFN.IsSecret(guid) then return end
        local _, classFile = UnitClass and UnitClass(unit)
        if classFile and not ESFN.IsSecret(classFile) then
            if self.enemyClassByGUID[guid] == nil then
                self._enemyClassCount = (self._enemyClassCount or 0) + 1
                if self._enemyClassCount > 500 then
                    self.enemyClassByGUID = {}
                    self._enemyClassCount = 1
                end
            end
            self.enemyClassByGUID[guid] = classFile
        end
    end
    ESFN.EventBus:RegisterEvent("PLAYER_TARGET_CHANGED", function() cachePlayerUnitClass("target") end)
    ESFN.EventBus:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function() cachePlayerUnitClass("mouseover") end)
    ESFN.EventBus:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(unit) cachePlayerUnitClass(unit) end)

    ESFN.EventBus:RegisterEvent("PLAYER_REGEN_DISABLED", function()
        self.inCombat = true
        self.combatStartedAt = GetTime and GetTime() or 0
        self.fightDmg = 0
        self.fightHeal = 0
        self.fightTaken = 0
        self:_WakeTicker()
    end)

    ESFN.EventBus:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        self.inCombat = false
        self._lastCombatActiveAt = GetTime and GetTime() or 0
        self.lastFightDuration = math.max(1, (GetTime and GetTime() or 0) - (self.combatStartedAt or 0))
        local function copyRates(src)
            local dst = {}
            for i = 1, #src do dst[i] = src[i] end
            return dst
        end
        self.lastFightDPSBuckets = copyRates(self.dpsWin:GetBucketRates(1))
        self.lastFightHPSBuckets = copyRates(self.hpsWin:GetBucketRates(1))
        self.lastFightDTPSBuckets = copyRates(self.dtpsWin:GetBucketRates(1))

        local meterActive = self.meterActiveForType or {}
        local dmgType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone
        local healType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone
        local takenType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageTaken
        if not (dmgType and meterActive[dmgType]) and (self.fightDmg or 0) > 0 then
            self:RecordFightSample("dps", self.lastFightDuration, self.fightDmg)
        end
        if not (healType and meterActive[healType]) and (self.fightHeal or 0) > 0 then
            self:RecordFightSample("hps", self.lastFightDuration, self.fightHeal)
        end
        if not (takenType and meterActive[takenType]) and (self.fightTaken or 0) > 0 then
            self:RecordFightSample("dtps", self.lastFightDuration, self.fightTaken)
        end
        self.fightDmg = 0
        self.fightHeal = 0
        self.fightTaken = 0

        if C_Timer and C_Timer.After then
            C_Timer.After(0.4, function() self:FlushPendingMeterSessions() end)
            C_Timer.After(1.2, function() self:FlushPendingMeterSessions() end)
        else
            self:FlushPendingMeterSessions()
        end
    end)

    -- Official WoW Forever 1.60.1 (12.0 engine) Blizzard Damage Meter API
    ESFN.EventBus:RegisterEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED", function(meterType, sessionID)
        self:HandleMeterSessionUpdate(meterType, sessionID)
    end)

    ESFN.EventBus:RegisterEvent("DAMAGE_METER_RESET", function()
        self.meterTotals = {}
        self.pendingMeterSessions = {}
    end)

    -- Track every spell used by player + GCD uptime + APM
    ESFN.EventBus:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
        if unit ~= "player" then return end
        local spellName = ESFN.GetSpellName(spellID)
        if not spellName or spellName == "" then return end

        local ds = ESFN.DataStore
        self._lastSpellName = spellName
        ds:AddMapCount("spellsUsed", spellName, 1)
        if not self:IsAutoActionSpell(spellID) then
            self:RecordAction()
        end

        -- Mark GCD active window (~1.5s standard classic GCD)
        local now = GetTime and GetTime() or 0
        self.gcdEndTime = math.max(self.gcdEndTime, now + 1.5)
        self:_WakeTicker(now)
    end)

    -- Safe WoW Forever 16001 combat telemetry via UNIT_COMBAT (no blocked CLEU!)
    ESFN.EventBus:RegisterUnitEvent("UNIT_COMBAT", "player", "target", function(unitTarget, eventType, flagText, amount, schoolMask)
        self:OnUnitCombat(unitTarget, eventType, flagText, amount, schoolMask)
    end)

    -- Track PvP kills & class kills (including Rogues!) safely via PARTY_KILL
    ESFN.EventBus:RegisterEvent("PARTY_KILL", function(attackerGUID, targetGUID)
        if ESFN.IsSecret(attackerGUID) or ESFN.IsSecret(targetGUID) then return end
        if UnitGUID and attackerGUID == UnitGUID("player") then
            local classFile = self.enemyClassByGUID[targetGUID]
            local isPlayer = classFile ~= nil
            if not isPlayer and UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
                local tGuid = UnitGUID("target")
                if not ESFN.IsSecret(tGuid) and tGuid == targetGUID then
                    isPlayer = true
                    classFile = select(2, UnitClass("target"))
                end
            end
            if isPlayer then
                ESFN.DataStore:AddScalar("pvpKills", 1)
                if classFile and not ESFN.IsSecret(classFile) and classFile ~= "" then
                    ESFN.DataStore:AddMapCount("pvpKillsByClass", classFile, 1)
                    if classFile == "ROGUE" then
                        ESFN.DataStore:RecordRogueKill()
                    end
                end
            end
        end
    end)

    -- Death & Nemesis tracking
    ESFN.EventBus:RegisterEvent("PLAYER_DEAD", function()
        local ds = ESFN.DataStore
        ds:AddScalar("deaths", 1)
        ds.session.killsSinceDeath = 0
        ds.session.timeSinceDeath = 0
        if self.lastAttacker and self.lastAttacker ~= "" then
            ds:AddMapCount("killedBy", self.lastAttacker, 1)
        end
    end)

    -- Mana delta tracking (spend vs regen + 5-Second Rule, secret-value safe)
    ESFN.EventBus:RegisterEvent("UNIT_POWER_UPDATE", function(unit, powerType)
        if unit ~= "player" or powerType ~= "MANA" then return end
        local rawCur = UnitPower and UnitPower("player", 0)
        if rawCur == nil or ESFN.IsSecret(rawCur) or type(rawCur) ~= "number" then
            -- In combat on Forever 16001, mana may be secret; mark cast timestamp on spellcast instead
            return
        end
        local prev = self.lastMana
        self.lastMana = rawCur
        if prev == nil or ESFN.IsSecret(prev) then return end
        local delta = rawCur - prev
        if delta < 0 then
            ESFN.DataStore:AddScalar("manaSpent", -delta)
            local now = GetTime and GetTime() or 0
            self.lastManaCastTime = now
            self:_WakeTicker(now)
        elseif delta > 0 then
            ESFN.DataStore:AddScalar("manaRegenObserved", delta)
        end
    end)

    -- Event-driven max mana / max HP cache (instead of polling UnitPowerMax/UnitHealthMax every 0.25s)
    local function refreshVitalsCache()
        local rawMaxMana = UnitPowerMax and UnitPowerMax("player", 0)
        if rawMaxMana ~= nil and not ESFN.IsSecret(rawMaxMana) and type(rawMaxMana) == "number" then
            self.cachedMaxMana = rawMaxMana
        end
        local rawMaxHP = UnitHealthMax and UnitHealthMax("player")
        if rawMaxHP ~= nil and not ESFN.IsSecret(rawMaxHP) and type(rawMaxHP) == "number" and rawMaxHP > 0 then
            self.cachedMaxHP = rawMaxHP
        end
    end
    ESFN.EventBus:RegisterUnitEvent("UNIT_MAXPOWER", "player", refreshVitalsCache)
    ESFN.EventBus:RegisterUnitEvent("UNIT_MAXHEALTH", "player", refreshVitalsCache)
    ESFN.EventBus:RegisterEvent("PLAYER_LEVEL_UP", refreshVitalsCache)
    ESFN.EventBus:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", refreshVitalsCache)

    -- 0.25s combat/5SR/GCD/survival ticker (conservatively throttles to 1.0s after >60s out of combat & 5SR/GCD)
    self._lastCombatActiveAt = GetTime and GetTime() or 0
    self._tickerInterval = 0.25
    self._incomingHead = 0
    self._incomingCount = 0
    self._autoSpellCache = {}
    ESFN.EventBus:RegisterTicker(0.25, function(dt)
        self:Tick(dt)
    end, "CombatEngine")
end

function CombatEngine:_WakeTicker(now)
    self._lastCombatActiveAt = now or (GetTime and GetTime() or 0)
    if self._tickerInterval ~= 0.25 then
        self._tickerInterval = 0.25
        if ESFN.EventBus and ESFN.EventBus.SetTickerInterval then
            ESFN.EventBus:SetTickerInterval("CombatEngine", 0.25)
        end
    end
end

function CombatEngine:ResetRolling()
    self.dpsWin:Reset()
    self.hpsWin:Reset()
    self.dtpsWin:Reset()
    self.apmStream:Reset()
    self.fightDmg = 0
    self.fightHeal = 0
    self.fightTaken = 0
    self.sessionFightRenewal = {
        dps = newFightRenewal(),
        hps = newFightRenewal(),
        dtps = newFightRenewal(),
    }
    self.recentIncomingHits = {}
    self._incomingHead = 0
    self._incomingCount = 0
    self.meterTotals = {}
    self.pendingMeterSessions = {}
    self.meterActiveForType = {}
    self._lastAttackerIsPlayer = false
    self.lastFightDPS = 0
    self.lastFightHPS = 0
    self.lastFightDTPS = 0
    self.lastFightDuration = nil
    self.lastFightDPSBuckets = nil
    self.lastFightHPSBuckets = nil
    self.lastFightDTPSBuckets = nil
end

local function copyRenewal(src)
    if type(src) ~= "table" then return newFightRenewal() end
    return {
        n = src.n or 0,
        meanX = src.meanX or 0,
        meanT = src.meanT or 0,
        m2X = src.m2X or 0,
        m2T = src.m2T or 0,
        coM2XT = src.coM2XT or 0,
        sumX = src.sumX or 0,
        sumX2 = src.sumX2 or 0,
        totalT = src.totalT or 0,
    }
end

local function copyNumberArray(src)
    if type(src) ~= "table" or #src == 0 then return nil end
    local out = {}
    for i = 1, #src do
        out[i] = src[i]
    end
    return out
end

function CombatEngine:SerializeState(now)
    local sfr = self.sessionFightRenewal or {}
    return {
        dpsWin = self.dpsWin and self.dpsWin:Serialize(now) or nil,
        hpsWin = self.hpsWin and self.hpsWin:Serialize(now) or nil,
        dtpsWin = self.dtpsWin and self.dtpsWin:Serialize(now) or nil,
        apmStream = self.apmStream and self.apmStream:Serialize(now) or nil,
        sessionFightRenewal = {
            dps = copyRenewal(sfr.dps),
            hps = copyRenewal(sfr.hps),
            dtps = copyRenewal(sfr.dtps),
        },
        lastFightDPS = self.lastFightDPS or 0,
        lastFightHPS = self.lastFightHPS or 0,
        lastFightDTPS = self.lastFightDTPS or 0,
        lastFightDuration = self.lastFightDuration,
        lastFightDPSBuckets = copyNumberArray(self.lastFightDPSBuckets),
        lastFightHPSBuckets = copyNumberArray(self.lastFightHPSBuckets),
        lastFightDTPSBuckets = copyNumberArray(self.lastFightDTPSBuckets),
    }
end

function CombatEngine:RestoreState(state, now, wallDelta, opts)
    if type(state) ~= "table" then return end
    local sessionOnly = opts and opts.sessionOnly == true
    if self.apmStream and state.apmStream then
        self.apmStream:Restore(state.apmStream, now, wallDelta, opts)
    end
    if type(state.sessionFightRenewal) == "table" then
        self.sessionFightRenewal = {
            dps = copyRenewal(state.sessionFightRenewal.dps),
            hps = copyRenewal(state.sessionFightRenewal.hps),
            dtps = copyRenewal(state.sessionFightRenewal.dtps),
        }
    end
    if sessionOnly then
        if self.dpsWin then self.dpsWin:Reset() end
        if self.hpsWin then self.hpsWin:Reset() end
        if self.dtpsWin then self.dtpsWin:Reset() end
        self.lastFightDPS = 0
        self.lastFightHPS = 0
        self.lastFightDTPS = 0
        self.lastFightDuration = nil
        self.lastFightDPSBuckets = nil
        self.lastFightHPSBuckets = nil
        self.lastFightDTPSBuckets = nil
    else
        if self.dpsWin and state.dpsWin then self.dpsWin:Restore(state.dpsWin, now, wallDelta) end
        if self.hpsWin and state.hpsWin then self.hpsWin:Restore(state.hpsWin, now, wallDelta) end
        if self.dtpsWin and state.dtpsWin then self.dtpsWin:Restore(state.dtpsWin, now, wallDelta) end
        self.lastFightDPS = state.lastFightDPS or 0
        self.lastFightHPS = state.lastFightHPS or 0
        self.lastFightDTPS = state.lastFightDTPS or 0
        self.lastFightDuration = state.lastFightDuration
        self.lastFightDPSBuckets = copyNumberArray(state.lastFightDPSBuckets)
        self.lastFightHPSBuckets = copyNumberArray(state.lastFightHPSBuckets)
        self.lastFightDTPSBuckets = copyNumberArray(state.lastFightDTPSBuckets)
    end
end

function CombatEngine:RecordFightSample(channel, duration, total)
    local w = self.sessionFightRenewal and self.sessionFightRenewal[channel]
    if w and duration and duration > 0 then
        pushFightRenewal(w, duration, total or 0)
    end
end

function CombatEngine:GetSessionCombatCI(channel, ciLevel)
    local w = self.sessionFightRenewal and self.sessionFightRenewal[channel]
    if not w then
        return { value = 0, low = 0, high = 0, margin = 0, std = 0, n = 0, level = ciLevel or 95, ready = false, method = "session_renewal_delta" }
    end
    return ESFN.StatsMath.BivariateWelfordRenewalCI(w, 1, ciLevel, true)
end

function CombatEngine:GetLastFightDPSCI(ciLevel)
    if not self.lastFightDPSBuckets or #self.lastFightDPSBuckets < 3 then
        return { value = self.lastFightDPS or 0, low = self.lastFightDPS or 0, high = self.lastFightDPS or 0, margin = 0, std = 0, n = self.lastFightDPSBuckets and #self.lastFightDPSBuckets or 0, level = ciLevel or 95, ready = false, method = "hac_t" }
    end
    return ESFN.StatsMath.HACRateCI(self.lastFightDPSBuckets, 1, ciLevel, true, self.lastFightDPSBuckets, "lastfight")
end

local AUTO_ACTION_SPELL_IDS = {
    [75] = true,   -- Auto Shot (Hunter ranged auto-attack)
    [5019] = true, -- Shoot (Wand auto-repeat)
    [6603] = true, -- Attack (Melee auto-attack)
}

function CombatEngine:IsAutoActionSpell(spellID)
    if spellID == nil or ESFN.IsSecret(spellID) then return false end
    if AUTO_ACTION_SPELL_IDS[spellID] then
        return true
    end
    local cache = self._autoSpellCache
    if cache then
        local cached = cache[spellID]
        if cached ~= nil then return cached end
    end
    local res = false
    if C_Spell then
        if C_Spell.IsAutoAttackSpell and ESFN.SafeBool(C_Spell.IsAutoAttackSpell(spellID), false) then
            res = true
        elseif C_Spell.IsRangedAutoAttackSpell and ESFN.SafeBool(C_Spell.IsRangedAutoAttackSpell(spellID), false) then
            res = true
        elseif C_Spell.IsAutoRepeatSpell and ESFN.SafeBool(C_Spell.IsAutoRepeatSpell(spellID), false) then
            res = true
        end
    end
    if not res and IsAutoAttackSpell and ESFN.SafeBool(IsAutoAttackSpell(spellID), false) then
        res = true
    end
    if not res and IsAutoRepeatSpell and ESFN.SafeBool(IsAutoRepeatSpell(spellID), false) then
        res = true
    end
    if cache then cache[spellID] = res end
    return res
end

function CombatEngine:RecordAction()
    ESFN.DataStore:AddScalar("actionsCount", 1)
    self.apmStream:Add(1)
end

function CombatEngine:Tick(dt)
    local ds = ESFN.DataStore
    if not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
        ds:AddScalar("timeSinceDeath", dt)
    end

    local now = GetTime and GetTime() or 0
    local in5SR = false
    if self.inCombat then
        self._lastCombatActiveAt = now
        ds:AddScalar("combatTime", dt)
        if now <= (self.gcdEndTime or 0) then
            ds:AddScalar("gcdActiveTime", dt)
        end
    end

    -- 5-Second Rule tracking (for mana classes, using event-cached maxMana)
    if (self.cachedMaxMana or 0) > 0 then
        if (now - (self.lastManaCastTime or 0)) < 5.0 then
            ds:AddScalar("timeIn5SR", dt)
            in5SR = true
        else
            ds:AddScalar("timeOut5SR", dt)
        end
    end

    -- Conservative dynamic ticker throttling: step down to 1.0s only after >60s out of combat & 5SR & GCD
    if not self.inCombat and not in5SR and now > (self.gcdEndTime or 0) then
        if (now - (self._lastCombatActiveAt or 0)) > 60 and self._tickerInterval ~= 1.0 then
            self._tickerInterval = 1.0
            if ESFN.EventBus and ESFN.EventBus.SetTickerInterval then
                ESFN.EventBus:SetTickerInterval("CombatEngine", 1.0)
            end
        end
    end
end

function CombatEngine:UpdateRecord(recKey, amount, spell, unitName)
    if not amount or amount <= 0 then return end
    for _, b in ipairs(ESFN.DataStore:GetActiveWriteBuckets()) do
        local rec = b.records and b.records[recKey]
        if rec and amount > (rec.amount or 0) then
            rec.amount = amount
            rec.spell = spell or ""
            rec.target = unitName or ""
            rec.source = unitName or ""
        end
    end
end

function CombatEngine:OnUnitCombat(unitTarget, eventType, flagText, amount, schoolMask)
    if ESFN.IsSecret(eventType) or ESFN.IsSecret(flagText) or ESFN.IsSecret(amount) then return end
    amount = ESFN.SafeNumber(amount, 0)
    local ds = ESFN.DataStore
    local inGroup = IsInGroup and IsInGroup()
    local meterActive = self.meterActiveForType or {}
    local dmgType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone
    local healType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone
    local takenType = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageTaken

    if unitTarget == "target" and amount > 0 then
        if inGroup then return end
        local targetName = ESFN.SafeString(UnitName and UnitName("target"), "Target")
        local spellLabel = self._lastSpellName or "Attack"
        if eventType == "WOUND" and (not UnitCanAttack or UnitCanAttack("player", "target")) then
            if not (dmgType and meterActive[dmgType]) then
                ds:AddScalar("damageDealt", amount)
                self.dpsWin:Add(amount)
                self.fightDmg = (self.fightDmg or 0) + amount
            end
            self:UpdateRecord("biggestHit", amount, spellLabel, targetName)
            if flagText == "CRITICAL" then
                self:UpdateRecord("biggestCrit", amount, spellLabel, targetName)
            end
        elseif eventType == "HEAL" and UnitIsFriend and UnitIsFriend("player", "target") then
            if not (healType and meterActive[healType]) then
                ds:AddScalar("healingDone", amount)
                self.hpsWin:Add(amount)
                self.fightHeal = (self.fightHeal or 0) + amount
            end
            self:UpdateRecord("biggestHeal", amount, spellLabel, targetName)
        end
    elseif unitTarget == "player" and amount > 0 then
        if eventType == "WOUND" then
            local hasHostileTarget = UnitCanAttack and UnitCanAttack("player", "target")
            local attacker = hasHostileTarget and ESFN.SafeString(UnitName and UnitName("target"), nil) or (self.lastAttacker or "Enemy")
            if hasHostileTarget then
                self._lastAttackerIsPlayer = (UnitIsPlayer and UnitIsPlayer("target")) and true or false
            end
            if not (takenType and meterActive[takenType]) then
                ds:AddScalar("damageTaken", amount)
                self.dtpsWin:Add(amount)
                self.fightTaken = (self.fightTaken or 0) + amount
            end
            self.lastAttacker = attacker
            self:UpdateRecord("biggestTaken", amount, "Enemy Attack", attacker)
            local hits = self.recentIncomingHits
            if (self._incomingCount or 0) < 20 then
                local c = (self._incomingCount or 0) + 1
                self._incomingCount = c
                hits[c] = amount
            else
                local idx = ((self._incomingHead or 0) % 20) + 1
                self._incomingHead = idx
                hits[idx] = amount
            end
        elseif eventType == "HEAL" then
            if not inGroup then
                local spellLabel = self._lastSpellName or "Heal"
                if not (healType and meterActive[healType]) then
                    ds:AddScalar("healingDone", amount)
                    self.hpsWin:Add(amount)
                    self.fightHeal = (self.fightHeal or 0) + amount
                end
                self:UpdateRecord("biggestHeal", amount, spellLabel, "Self")
            end
        end
    end
end

function CombatEngine:ReadMeterSession(sessionID, meterType)
    if not C_DamageMeter or not C_DamageMeter.GetCombatSessionFromID or not Enum or not Enum.DamageMeterType then
        return true
    end
    local isDmg = (meterType == Enum.DamageMeterType.DamageDone)
    local isHeal = (meterType == Enum.DamageMeterType.HealingDone)
    local isTaken = (meterType == Enum.DamageMeterType.DamageTaken)
    if not (isDmg or isHeal or isTaken) then return true end

    local ok, session = pcall(C_DamageMeter.GetCombatSessionFromID, sessionID, meterType)
    if not ok or type(session) ~= "table" or type(session.combatSources) ~= "table" then
        return true
    end

    for _, source in ipairs(session.combatSources) do
        if type(source) == "table" and source.isLocalPlayer == true then
            local total = source.totalAmount
            if ESFN.IsSecret(total) then return false end
            total = tonumber(total) or 0
            self.meterActiveForType = self.meterActiveForType or {}
            self.meterActiveForType[meterType] = true
            local totals = self.meterTotals[sessionID] or {}
            self.meterTotals[sessionID] = totals
            local delta = total - (totals[meterType] or 0)
            if delta > 0 then
                totals[meterType] = total
                local ds = ESFN.DataStore
                local dur = ESFN.SafeNumber(session.durationSeconds, self.lastFightDuration or 1)
                if dur < 1 then dur = 1 end
                local perSec = ESFN.SafeNumber(source.amountPerSecond, delta / dur)
                if isDmg then
                    ds:AddScalar("damageDealt", delta)
                    self.dpsWin:Add(delta)
                    self.lastFightDPS = perSec
                    self:RecordFightSample("dps", dur, delta)
                elseif isHeal then
                    ds:AddScalar("healingDone", delta)
                    self.hpsWin:Add(delta)
                    self.lastFightHPS = perSec
                    self:RecordFightSample("hps", dur, delta)
                elseif isTaken then
                    ds:AddScalar("damageTaken", delta)
                    self.dtpsWin:Add(delta)
                    self.lastFightDTPS = perSec
                    self:RecordFightSample("dtps", dur, delta)
                end
            end
            return true
        end
    end
    return true
end

function CombatEngine:HandleMeterSessionUpdate(meterType, sessionID)
    if ESFN.IsSecret(meterType) or ESFN.IsSecret(sessionID) or not sessionID or sessionID == 0 then
        return
    end
    local inCombat = UnitAffectingCombat and UnitAffectingCombat("player")
    if inCombat or not self:ReadMeterSession(sessionID, meterType) then
        self.pendingMeterSessions[sessionID] = self.pendingMeterSessions[sessionID] or {}
        self.pendingMeterSessions[sessionID][meterType] = true
    end
end

function CombatEngine:FlushPendingMeterSessions()
    if UnitAffectingCombat and UnitAffectingCombat("player") then return end
    for sessionID, meterTypes in pairs(self.pendingMeterSessions) do
        for meterType in pairs(meterTypes) do
            if self:ReadMeterSession(sessionID, meterType) then
                meterTypes[meterType] = nil
            end
        end
        if next(meterTypes) == nil then
            self.pendingMeterSessions[sessionID] = nil
        end
    end
end

function CombatEngine:GetLethalBurstRisk()
    local rawMaxHP = UnitHealthMax and UnitHealthMax("player")
    local maxHP = (rawMaxHP ~= nil and not ESFN.IsSecret(rawMaxHP) and type(rawMaxHP) == "number") and rawMaxHP or (self.cachedMaxHP or 1)
    if maxHP <= 0 or #self.recentIncomingHits < 3 then return 0 end
    local mean, std = ESFN.StatsMath.SampleMeanStd(self.recentIncomingHits)
    -- Estimate 3-hit burst mean & std
    local burstMean = mean * 3
    local burstStd = math.max(1, std * math.sqrt(3))
    local z = (maxHP - burstMean) / burstStd
    return math.max(0, math.min(1, 1 - ESFN.StatsMath.NormalCDF(z)))
end
