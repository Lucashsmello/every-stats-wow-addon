local _, ESFN = ...

local LuckEngine = {}
ESFN.LuckEngine = LuckEngine

local LIVE_CRIT_WINDOW = 60  -- last 60 eligible hits for "How lucky I am" (Live)
local LIVE_ROLL_WINDOW = 25  -- last 25 rolls for Live roll luck

function LuckEngine:Init()
    self._critHits = {}
    self._critPs = {}
    self._critHead = 0
    self._critCount = 0
    self._rollVals = {}
    self._rollMaxs = {}
    self._rollHead = 0
    self._rollCount = 0
    self._playerName = ESFN.SafeString(UnitName and UnitName("player"), "")
    self.cachedMeleeCrit = 5.0
    self.cachedRangedCrit = 5.0
    self.cachedSpellCrit = {}
    self:RefreshCritCache()

    ESFN.EventBus:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        self._playerName = ESFN.SafeString(UnitName and UnitName("player"), "")
        self._critDirty = true
    end)
    ESFN.EventBus:RegisterEvent("PLAYER_REGEN_ENABLED", function() self._critDirty = true end)
    ESFN.EventBus:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function() self._critDirty = true end)
    ESFN.EventBus:RegisterEvent("PLAYER_LEVEL_UP", function() self._critDirty = true end)
    ESFN.EventBus:RegisterEvent("PLAYER_TALENT_UPDATE", function() self._critDirty = true end)
    ESFN.EventBus:RegisterEvent("UNIT_STATS", function(unit)
        if unit == "player" then self._critDirty = true end
    end)
    ESFN.EventBus:RegisterUnitEvent("UNIT_AURA", "player", function()
        self._critDirty = true
    end)

    self._lastPlayerCastTime = 0
    ESFN.EventBus:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", function()
        self._lastPlayerCastTime = GetTime and GetTime() or 0
    end)

    -- Safe WoW Forever 16001 combat feedback via UNIT_COMBAT (no blocked CLEU!)
    -- Listen on target, player (for heal crits), and nameplates (for AoE/cleave/DoTs, deduped against target)
    ESFN.EventBus:RegisterUnitEvent("UNIT_COMBAT", "target", "player", function(unitTarget, eventType, flagText, amount, schoolMask)
        self:OnUnitCombat(unitTarget, eventType, flagText, amount, schoolMask)
    end)

    ESFN.EventBus:RegisterEvent("UNIT_COMBAT", function(unitTarget, eventType, flagText, amount, schoolMask)
        if unitTarget and type(unitTarget) == "string" and unitTarget:match("^nameplate") then
            if IsInGroup and IsInGroup() then return end
            local okSame, isTarget = pcall(UnitIsUnit, unitTarget, "target")
            if okSame and not ESFN.IsSecret(isTarget) and isTarget then
                return -- already handled by "target" listener
            end
            self:OnUnitCombat(unitTarget, eventType, flagText, amount, schoolMask)
        end
    end)

    -- /roll parser (enUS: "Player rolls 78 (1-100)", ptBR: "Player tira 78 (1-100)")
    ESFN.EventBus:RegisterEvent("CHAT_MSG_SYSTEM", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        local playerName = self._playerName or ESFN.SafeString(UnitName and UnitName("player"), "")
        local roller, valStr, minStr, maxStr = msg:match("^(.+) rolls (%d+) %((%d+)%-(%d+)%)")
        if not roller then
            roller, valStr, minStr, maxStr = msg:match("^(.+) tira (%d+) %((%d+)%-(%d+)%)")
        end
        if roller and roller == playerName then
            local val = tonumber(valStr)
            local maxV = tonumber(maxStr) or 100
            if val and maxV > 1 then
                self:RecordRoll(val, maxV, false)
            end
        end
    end)

    -- Group Need/Greed loot rolls
    ESFN.EventBus:RegisterEvent("CHAT_MSG_LOOT", function(msg)
        msg = ESFN.SafeString(msg, "")
        if msg == "" then return end
        local playerName = self._playerName or ESFN.SafeString(UnitName and UnitName("player"), "")
        -- "Need Roll - 87 for [Item] by PlayerName"
        local rollVal, roller = msg:match("Roll %- (%d+) for .+ by ([^%s%.]+)")
        if rollVal and roller == playerName then
            self:RecordRoll(tonumber(rollVal), 100, true)
        end
        -- "You won: [Item]"
        if msg:find("^You won:") then
            local ds = ESFN.DataStore
            ds:AddScalar("groupRollWins", 1)
            ds.session.rollWinStreak = math.max(0, ds.session.rollWinStreak or 0) + 1
        end
    end)
end

function LuckEngine:ResetRolling()
    self._critHits = {}
    self._critPs = {}
    self._critHead = 0
    self._critCount = 0
    self._rollVals = {}
    self._rollMaxs = {}
    self._rollHead = 0
    self._rollCount = 0
end

function LuckEngine:SerializeState()
    local crits = {}
    local cCount = self._critCount or 0
    if cCount > 0 and self._critHits then
        for i = 1, cCount do
            crits[i] = { hit = self._critHits[i], p = self._critPs[i] }
        end
    end
    local rolls = {}
    local rCount = self._rollCount or 0
    if rCount > 0 and self._rollVals then
        for i = 1, rCount do
            rolls[i] = { val = self._rollVals[i], max = self._rollMaxs[i] }
        end
    end
    if #crits == 0 and #rolls == 0 then return nil end
    return { liveCrits = crits, liveRolls = rolls }
end

function LuckEngine:RestoreState(state, _, _, opts)
    if type(state) ~= "table" then return end
    if opts and opts.sessionOnly then
        -- Live crit/roll ring buffers start fresh after >5m offline; session luck persists in charDB.session
        self:ResetRolling()
        return
    end
    if type(state.liveCrits) == "table" then
        self._critHits = {}
        self._critPs = {}
        self._critHead = 0
        self._critCount = 0
        for i = 1, #state.liveCrits do
            local c = state.liveCrits[i]
            if type(c) == "table" and type(c.hit) == "number" and type(c.p) == "number" then
                if self._critCount < LIVE_CRIT_WINDOW then
                    local n = self._critCount + 1
                    self._critCount = n
                    self._critHits[n] = c.hit
                    self._critPs[n] = c.p
                else
                    local idx = (self._critHead % LIVE_CRIT_WINDOW) + 1
                    self._critHead = idx
                    self._critHits[idx] = c.hit
                    self._critPs[idx] = c.p
                end
            end
        end
    end
    if type(state.liveRolls) == "table" then
        self._rollVals = {}
        self._rollMaxs = {}
        self._rollHead = 0
        self._rollCount = 0
        for i = 1, #state.liveRolls do
            local r = state.liveRolls[i]
            if type(r) == "table" and type(r.val) == "number" then
                if self._rollCount < LIVE_ROLL_WINDOW then
                    local n = self._rollCount + 1
                    self._rollCount = n
                    self._rollVals[n] = r.val
                    self._rollMaxs[n] = r.max or 100
                else
                    local idx = (self._rollHead % LIVE_ROLL_WINDOW) + 1
                    self._rollHead = idx
                    self._rollVals[idx] = r.val
                    self._rollMaxs[idx] = r.max or 100
                end
            end
        end
    end
end

function LuckEngine:RefreshCritCache()
    self._critDirty = false
    if GetCritChance then
        local c = GetCritChance()
        if c ~= nil and not ESFN.IsSecret(c) and type(c) == "number" then
            self.cachedMeleeCrit = c
        end
    end
    if GetRangedCritChance then
        local c = GetRangedCritChance()
        if c ~= nil and not ESFN.IsSecret(c) and type(c) == "number" then
            self.cachedRangedCrit = c
        end
    end
    if GetSpellCritChance then
        for idx = 2, 7 do
            local c = GetSpellCritChance(idx)
            if c ~= nil and not ESFN.IsSecret(c) and type(c) == "number" then
                self.cachedSpellCrit[idx] = c
            end
        end
    end
end

function LuckEngine:GetExpectedCritProb(isSpell, isRanged, spellSchool)
    if self._critDirty then
        self:RefreshCritCache()
    end
    local pct
    if isSpell then
        local schoolIdx = 2
        if spellSchool == 4 then schoolIdx = 3
        elseif spellSchool == 8 then schoolIdx = 4
        elseif spellSchool == 16 then schoolIdx = 5
        elseif spellSchool == 32 then schoolIdx = 6
        elseif spellSchool == 64 then schoolIdx = 7
        end
        pct = self.cachedSpellCrit[schoolIdx] or self.cachedSpellCrit[2] or 5.0
    elseif isRanged then
        pct = self.cachedRangedCrit or 5.0
    else
        pct = self.cachedMeleeCrit or 5.0
    end
    local p = (pct or 5.0) / 100
    if p < 0.01 then p = 0.01 end
    if p > 0.99 then p = 0.99 end
    return p
end

function LuckEngine:OnUnitCombat(unitTarget, eventType, flagText, amount, schoolMask)
    if ESFN.IsSecret(eventType) then return end

    local plainFlag = (not ESFN.IsSecret(flagText) and type(flagText) == "string") and flagText or nil
    local plainSchool = (not ESFN.IsSecret(schoolMask) and type(schoolMask) == "number") and schoolMask or 1

    if ESFN.debugCrit then
        ESFN:Print(string.format("UNIT_COMBAT unit=%s event=%s flag=%s school=%s",
            tostring(unitTarget), tostring(eventType), tostring(plainFlag), tostring(plainSchool)))
    end

    local ds = ESFN.DataStore
    local inGroup = IsInGroup and IsInGroup()

    -- Player healing crits (in groups, only attribute if player cast recently to avoid counting incoming heals from others)
    if unitTarget == "player" then
        if eventType == "HEAL" then
            local now = GetTime and GetTime() or 0
            if not inGroup or (now - (self._lastPlayerCastTime or 0)) <= 2.5 then
                local p = self:GetExpectedCritProb(true, false, plainSchool)
                local isCrit = (plainFlag == "CRITICAL") and 1 or 0
                self:RecordCritTrial(isCrit, p)
            end
        end
        return
    end

    -- UNIT_COMBAT on target/nameplates fires for all attackers; skip in groups to avoid attributing party/raid hits to the player
    if inGroup then return end

    -- Enemy target / nameplate hits
    local okFriend, isFriend = pcall(UnitIsFriend, "player", unitTarget)
    if okFriend and not ESFN.IsSecret(isFriend) and isFriend then
        return
    end

    if eventType == "WOUND" then
        local isSpell = (plainSchool > 1)
        local p = self:GetExpectedCritProb(isSpell, false, plainSchool)
        local isCrit = (plainFlag == "CRITICAL") and 1 or 0
        self:RecordCritTrial(isCrit, p)
        ds:AddScalar("avoidAttempts", 1)
    elseif eventType == "MISS" then
        ds:AddScalar("avoidAttempts", 1)
        ds:AddScalar("avoidMisses", 1)
    elseif eventType == "DODGE" then
        ds:AddScalar("avoidAttempts", 1)
        ds:AddScalar("avoidDodges", 1)
    elseif eventType == "PARRY" then
        ds:AddScalar("avoidAttempts", 1)
        ds:AddScalar("avoidParries", 1)
    elseif eventType == "RESIST" then
        ds:AddScalar("avoidAttempts", 1)
        ds:AddScalar("avoidResists", 1)
    end
end

function LuckEngine:RecordCritTrial(isCrit, p)
    local ds = ESFN.DataStore
    local var = p * (1 - p)
    ds:AddScalar("critAttempts", 1)
    if isCrit == 1 then ds:AddScalar("critHits", 1) end
    ds:AddScalar("critExpectedSum", p)
    ds:AddScalar("critVarianceSum", var)

    -- Update streaks across session and lifetime
    for _, b in ipairs({ ds.session, ds.lifetime }) do
        local s = b.critCurrentStreak or 0
        if isCrit == 1 then
            s = (s > 0) and (s + 1) or 1
            if s > (b.critBestStreak or 0) then b.critBestStreak = s end
        else
            s = (s < 0) and (s - 1) or -1
            if (-s) > (b.critWorstDrought or 0) then b.critWorstDrought = -s end
        end
        b.critCurrentStreak = s
    end

    -- Push to live O(1) ring buffer (zero table allocation & zero shift)
    if (self._critCount or 0) < LIVE_CRIT_WINDOW then
        local n = (self._critCount or 0) + 1
        self._critCount = n
        self._critHits[n] = isCrit
        self._critPs[n] = p
    else
        local idx = ((self._critHead or 0) % LIVE_CRIT_WINDOW) + 1
        self._critHead = idx
        self._critHits[idx] = isCrit
        self._critPs[idx] = p
    end
end

function LuckEngine:RecordRoll(val, maxV, isGroupRoll)
    local ds = ESFN.DataStore
    ds:AddScalar("rollCount", 1)
    ds:AddScalar("rollSum", val)
    ds:AddScalar("rollMaxSum", maxV)
    ds.session.lastRoll = val
    ds.lifetime.lastRoll = val

    if isGroupRoll then
        local groupSize = GetNumGroupMembers and math.max(1, GetNumGroupMembers()) or 1
        ds:AddScalar("groupRolls", 1)
        ds:AddScalar("groupRollExpectedWins", 1 / groupSize)
    end

    if (self._rollCount or 0) < LIVE_ROLL_WINDOW then
        local n = (self._rollCount or 0) + 1
        self._rollCount = n
        self._rollVals[n] = val
        self._rollMaxs[n] = maxV
    else
        local idx = ((self._rollHead or 0) % LIVE_ROLL_WINDOW) + 1
        self._rollHead = idx
        self._rollVals[idx] = val
        self._rollMaxs[idx] = maxV
    end
end

function LuckEngine:TrackDropTarget(itemName, dropRate)
    if not itemName or itemName == "" then return end
    local ds = ESFN.DataStore
    ds.session.dropTargets[itemName] = { rate = dropRate, kills = 0, drops = 0, dryKills = 0 }
    if not ds.lifetime.dropTargets[itemName] then
        ds.lifetime.dropTargets[itemName] = { rate = dropRate, kills = 0, drops = 0, dryKills = 0 }
    else
        ds.lifetime.dropTargets[itemName].rate = dropRate
    end
end

function LuckEngine:OnMobKilled()
    local ds = ESFN.DataStore
    for _, bucket in ipairs({ ds.session, ds.lifetime }) do
        if bucket.dropTargets then
            for _, info in pairs(bucket.dropTargets) do
                info.kills = (info.kills or 0) + 1
                info.dryKills = (info.dryKills or 0) + 1
            end
        end
    end
end

function LuckEngine:OnItemLooted(itemName, qty)
    local ds = ESFN.DataStore
    for _, bucket in ipairs({ ds.session, ds.lifetime }) do
        local info = bucket.dropTargets and bucket.dropTargets[itemName]
        if info then
            info.drops = (info.drops or 0) + (qty or 1)
            info.dryKills = 0
        end
    end
end

function LuckEngine:GetPrimaryDropTarget(timeframe)
    local b = ESFN.DataStore:GetBucket(timeframe)
    if not b or not b.dropTargets then return nil, nil end
    local bestName, bestInfo = nil, nil
    for name, info in pairs(b.dropTargets) do
        if not bestInfo or (info.dryKills or 0) > (bestInfo.dryKills or 0) then
            bestName, bestInfo = name, info
        end
    end
    return bestName, bestInfo
end

-- Computes Composite Luck Index for timeframe ("live" | "session" | "alltime")
function LuckEngine:GetCompositeLuck(timeframe)
    local critZ, critPct, critReady = 0, 50, false
    local rollZ, rollPct, rollReady = 0, 50, false

    if timeframe == "live" or timeframe == "rolling5m" or timeframe == "rolling15m" then
        local n = self._critCount or 0
        local hits, expSum, varSum = 0, 0, 0
        local cHits, cPs = self._critHits, self._critPs
        for i = 1, n do
            local p = cPs[i]
            hits = hits + cHits[i]
            expSum = expSum + p
            varSum = varSum + p * (1 - p)
        end
        critZ, critPct, critReady = ESFN.LuckMath.PoissonBinomialZ(hits, expSum, varSum, n)

        local rN = self._rollCount or 0
        local rSum, rMaxSum = 0, 0
        local rVals, rMaxs = self._rollVals, self._rollMaxs
        for i = 1, rN do
            rSum = rSum + rVals[i]
            rMaxSum = rMaxSum + (rMaxs[i] or 100)
        end
        local avgMax = (rN > 0) and (rMaxSum / rN) or 100
        rollZ, rollPct, rollReady = ESFN.LuckMath.UniformRollZ(rSum, rN, avgMax)
    else
        local b = ESFN.DataStore:GetBucket(timeframe)
        critZ, critPct, critReady = ESFN.LuckMath.PoissonBinomialZ(
            b.critHits, b.critExpectedSum, b.critVarianceSum, b.critAttempts
        )
        local avgMax = (b.rollCount > 0) and (b.rollMaxSum / b.rollCount) or 100
        rollZ, rollPct, rollReady = ESFN.LuckMath.UniformRollZ(b.rollSum, b.rollCount, avgMax)
    end

    local totalZ, totalPct, ready = ESFN.LuckMath.StoufferCombine({
        { z = critZ, weight = 1.0, ready = critReady },
        { z = rollZ, weight = 1.0, ready = rollReady },
    })
    local tier, r, g, bCol = ESFN.LuckMath.GetTier(totalZ, ready)

    return {
        z = totalZ,
        pct = totalPct,
        ready = ready,
        tier = tier,
        r = r, g = g, b = bCol,
        critZ = critZ, critPct = critPct, critReady = critReady,
        rollZ = rollZ, rollPct = rollPct, rollReady = rollReady,
    }
end
