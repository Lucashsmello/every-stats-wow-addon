local _, ESFN = ...

local MovementEngine = {}
ESFN.MovementEngine = MovementEngine

local BASE_RUN_SPEED = 7.0 -- Classic / Forever base run speed in yds/s

function MovementEngine:Init()
    self.currentSpeed = 0
    self.currentSpeedPct = 0
    self.currentZone = GetRealZoneText and GetRealZoneText() or "Unknown"
    self.zoneEnteredAt = GetTime and GetTime() or 0
    self.wasOnTaxi = false
    self.wasFalling = false
    self.moneyBeforeTaxi = GetMoney and GetMoney() or 0

    self.jumpStream = ESFN.EventStream.New(300, 0)
    self.speedSamples = ESFN.RollingWindow.New(300, 5) -- stores distance per 5s tick
    self.speedTimeSamples = ESFN.RollingWindow.New(300, 5) -- stores moving seconds per 5s tick
    self.movingSpeedHAC = { n = 0, sum = 0, sumSq = 0, sumLag1 = 0, sumLag2 = 0, prev1 = nil, prev2 = nil, bucketIdx = nil, bucketDist = 0, bucketTime = 0 }
    self._speedCacheToken = {}

    -- Track Hearthstone casts (100% taint-free, no movement hooks)
    ESFN.EventBus:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
        if unit ~= "player" then return end
        local name = ESFN.GetSpellName(spellID)
        if name and (name == "Hearthstone" or name == "Astral Recall" or string.find(name, "Hearthstone")) then
            ESFN.DataStore:AddScalar("hearthstonesUsed", 1)
        end
    end)

    -- Track Zone changes
    local function onZoneChange()
        local z = GetRealZoneText and GetRealZoneText() or ""
        if z ~= "" and z ~= self.currentZone then
            self.currentZone = z
            self.zoneEnteredAt = GetTime and GetTime() or 0
        end
        self:_WakeTicker()
    end
    ESFN.EventBus:RegisterEvent("ZONE_CHANGED_NEW_AREA", onZoneChange)
    ESFN.EventBus:RegisterEvent("ZONE_CHANGED", onZoneChange)
    ESFN.EventBus:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED", function() self:_WakeTicker() end)
    onZoneChange()

    -- Reset distanceCurrentLevel on level up
    ESFN.EventBus:RegisterEvent("PLAYER_LEVEL_UP", function()
        ESFN.DataStore.session.distanceCurrentLevel = 0
        ESFN.DataStore.lifetime.distanceCurrentLevel = 0
    end)

    -- Track taxi spend when taxi map opens
    ESFN.EventBus:RegisterEvent("TAXIMAP_OPENED", function()
        self.moneyBeforeTaxi = GetMoney and GetMoney() or 0
        self:_WakeTicker()
    end)

    -- 0.1s movement & activity state ticker (conservatively throttles to 0.25s after >60s stationary)
    self._idleSince = nil
    self._tickerInterval = 0.1
    ESFN.EventBus:RegisterTicker(0.1, function(dt)
        self:Tick(dt)
    end, "MovementEngine")
end

function MovementEngine:_WakeTicker()
    self._idleSince = nil
    if self._tickerInterval ~= 0.1 then
        self._tickerInterval = 0.1
        if ESFN.EventBus and ESFN.EventBus.SetTickerInterval then
            ESFN.EventBus:SetTickerInterval("MovementEngine", 0.1)
        end
    end
end

function MovementEngine:ResetRolling()
    if self.jumpStream then self.jumpStream:Reset() end
    if self.speedSamples then self.speedSamples:Reset() end
    if self.speedTimeSamples then self.speedTimeSamples:Reset() end
    self.movingSpeedHAC = { n = 0, sum = 0, sumSq = 0, sumLag1 = 0, sumLag2 = 0, prev1 = nil, prev2 = nil, bucketIdx = nil, bucketDist = 0, bucketTime = 0 }
end

function MovementEngine:SerializeState(now)
    local h = self.movingSpeedHAC
    return {
        jumpStream = self.jumpStream and self.jumpStream:Serialize(now) or nil,
        speedSamples = self.speedSamples and self.speedSamples:Serialize(now) or nil,
        speedTimeSamples = self.speedTimeSamples and self.speedTimeSamples:Serialize(now) or nil,
        movingSpeedHAC = h and {
            n = h.n or 0,
            sum = h.sum or 0,
            sumSq = h.sumSq or 0,
            sumLag1 = h.sumLag1 or 0,
            sumLag2 = h.sumLag2 or 0,
            prev1 = h.prev1,
            prev2 = h.prev2,
        } or nil,
    }
end

function MovementEngine:RestoreState(state, now, wallDelta, opts)
    if type(state) ~= "table" then return end
    local sessionOnly = opts and opts.sessionOnly == true
    if self.jumpStream and state.jumpStream then
        self.jumpStream:Restore(state.jumpStream, now, wallDelta, opts)
    end
    if not sessionOnly then
        if self.speedSamples and state.speedSamples then
            self.speedSamples:Restore(state.speedSamples, now, wallDelta)
        end
        if self.speedTimeSamples and state.speedTimeSamples then
            self.speedTimeSamples:Restore(state.speedTimeSamples, now, wallDelta)
        end
    else
        if self.speedSamples then self.speedSamples:Reset() end
        if self.speedTimeSamples then self.speedTimeSamples:Reset() end
    end
    if type(state.movingSpeedHAC) == "table" then
        local dh = state.movingSpeedHAC
        local prev1 = dh.prev1
        local prev2 = dh.prev2
        if sessionOnly then
            prev1 = nil
            prev2 = nil
        end
        self.movingSpeedHAC = {
            n = dh.n or 0,
            sum = dh.sum or 0,
            sumSq = dh.sumSq or 0,
            sumLag1 = dh.sumLag1 or 0,
            sumLag2 = dh.sumLag2 or 0,
            prev1 = prev1,
            prev2 = prev2,
            bucketIdx = nil,
            bucketDist = 0,
            bucketTime = 0,
        }
    end
end

function MovementEngine:_FlushMovingSpeedBucket(currentIdx)
    local h = self.movingSpeedHAC
    if not h or not h.bucketIdx or h.bucketIdx == currentIdx then return end
    if h.bucketTime >= 1.0 then
        local avgSpd = h.bucketDist / h.bucketTime
        h.n = h.n + 1
        h.sum = h.sum + avgSpd
        h.sumSq = h.sumSq + avgSpd * avgSpd
        if h.prev1 ~= nil then h.sumLag1 = h.sumLag1 + avgSpd * h.prev1 end
        if h.prev2 ~= nil then h.sumLag2 = h.sumLag2 + avgSpd * h.prev2 end
        h.prev2 = h.prev1
        h.prev1 = avgSpd
    end
    h.bucketIdx = currentIdx
    h.bucketDist = 0
    h.bucketTime = 0
end

-- Returns chronologically ordered 5s active moving speed samples (yds/s) for HAC & Inspector.
function MovementEngine:GetMovingSpeedInspectSamples(now)
    now = now or (GetTime and GetTime() or 0)
    local curIdx = math.floor(now / 5)
    self:_FlushMovingSpeedBucket(curIdx)
    self.speedSamples:Prune(now)
    self.speedTimeSamples:Prune(now)

    local tv = self.speedTimeSamples._version or 0
    local sv = self.speedSamples._version or 0
    if self._speedSamplesCache and self._speedSamplesCacheIdx == curIdx and self._speedSamplesCacheTimeVer == tv and self._speedSamplesCacheSpeedVer == sv then
        return self._speedSamplesCache
    end

    local keys = self._speedKeysScratch
    if not keys then
        keys = {}
        self._speedKeysScratch = keys
    end
    local kCount = 0
    for idx, mvTime in pairs(self.speedTimeSamples.buckets) do
        if idx < curIdx and mvTime >= 1.0 then
            kCount = kCount + 1
            keys[kCount] = idx
        end
    end
    for i = #keys, kCount + 1, -1 do
        keys[i] = nil
    end
    if kCount > 1 then
        table.sort(keys)
    end
    local speeds = self._speedSamplesCache
    if not speeds then
        speeds = {}
        self._speedSamplesCache = speeds
    end
    local sCount = 0
    for i = 1, kCount do
        local idx = keys[i]
        local mvTime = self.speedTimeSamples.buckets[idx] or 0
        if mvTime >= 1.0 then
            sCount = sCount + 1
            speeds[sCount] = (self.speedSamples.buckets[idx] or 0) / mvTime
        end
    end
    for i = #speeds, sCount + 1, -1 do
        speeds[i] = nil
    end
    self._speedSamplesCacheIdx = curIdx
    self._speedSamplesCacheTimeVer = tv
    self._speedSamplesCacheSpeedVer = sv
    return speeds
end

-- Returns a CI (in yds/s) for average speed while moving, aligned to the requested timeframe.
function MovementEngine:GetAvgMovingSpeedCI(tf, ciLevel)
    ciLevel = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    local now = GetTime and GetTime() or 0
    local curIdx = math.floor(now / 5)
    self:_FlushMovingSpeedBucket(curIdx)

    if tf == "live" or tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
        local speeds = self:GetMovingSpeedInspectSamples(now)
        return ESFN.StatsMath.HACRateCI(speeds, 5, ciLevel, true, self._speedCacheToken, "speed5m")
    elseif tf == "session" then
        local h = self.movingSpeedHAC
        return ESFN.StatsMath.SessionHACRateCI(h.n, h.sum, h.sumSq, h.sumLag1, h.sumLag2, 5, ciLevel, true)
    else
        return { value = 0, low = 0, high = 0, margin = 0, std = 0, n = 0, level = ciLevel, ready = false, method = "unavailable" }
    end
end

function MovementEngine:Tick(dt)
    if not dt or dt <= 0 or dt > 5 then return end
    local ds = ESFN.DataStore
    ds:AddScalar("elapsed", dt)

    local rawSpeed = GetUnitSpeed and GetUnitSpeed("player")
    local speed = nil
    if rawSpeed ~= nil and not ESFN.IsSecret(rawSpeed) and type(rawSpeed) == "number" then
        speed = rawSpeed
        self.currentSpeed = speed
        self.currentSpeedPct = (speed / BASE_RUN_SPEED) * 100
        self.speedSecret = false

        for _, b in ipairs(ds:GetActiveWriteBuckets()) do
            if speed > (b.peakSpeed or 0) then b.peakSpeed = speed end
        end

        -- Distance integration (works inside instances too!)
        if speed > 0.05 then
            local dist = speed * dt
            ds:AddScalar("distanceYards", dist)
            ds:AddScalar("distanceCurrentLevel", dist)
            ds:AddScalar("timeMoving", dt)
            local now = GetTime and GetTime() or 0
            self.speedSamples:Add(dist, now)
            self.speedTimeSamples:Add(dt, now)
            local curIdx = math.floor(now / 5)
            local h = self.movingSpeedHAC
            if not h.bucketIdx then
                h.bucketIdx = curIdx
            elseif curIdx ~= h.bucketIdx then
                self:_FlushMovingSpeedBucket(curIdx)
            end
            h.bucketDist = h.bucketDist + dist
            h.bucketTime = h.bucketTime + dt
        end
    else
        self.speedSecret = true
    end

    -- Granular movement/travel state classification (secret-value safe)
    local isDead = UnitIsDeadOrGhost and ESFN.SafeBool(UnitIsDeadOrGhost("player"), false) or false
    local onTaxi = UnitOnTaxi and ESFN.SafeBool(UnitOnTaxi("player"), false) or false
    local isFlying = (IsFlying and ESFN.SafeBool(IsFlying(), false)) or onTaxi
    local isMounted = IsMounted and ESFN.SafeBool(IsMounted(), false) or false
    local isSwimming = IsSwimming and ESFN.SafeBool(IsSwimming(), false) or false
    local isFalling = IsFalling and ESFN.SafeBool(IsFalling(), false) or false

    -- Taint-free jump detection via IsFalling() rising edge
    if isFalling and not self.wasFalling and not isFlying and not isSwimming and not isDead then
        ds:AddScalar("jumps", 1)
        self.jumpStream:Add(1)
        if ESFN.CombatEngine and ESFN.CombatEngine.RecordAction then
            ESFN.CombatEngine:RecordAction()
        end
    end
    self.wasFalling = isFalling

    -- Detect new flight path takeoff
    if onTaxi and not self.wasOnTaxi then
        ds:AddScalar("taxisTaken", 1)
        local nowMoney = ESFN.SafeNumber(GetMoney and GetMoney(), nil)
        if nowMoney and (self.moneyBeforeTaxi or 0) > nowMoney then
            ds:AddScalar("taxiGoldSpent", self.moneyBeforeTaxi - nowMoney)
        end
    end
    self.wasOnTaxi = onTaxi

    if isDead then
        ds:AddScalar("timeDead", dt)
    elseif isFlying then
        ds:AddScalar("timeFlying", dt)
    elseif isSwimming then
        ds:AddScalar("timeSwimming", dt)
    elseif speed ~= nil then
        if isMounted then
            if speed > 0.05 then
                ds:AddScalar("timeMounted", dt)
            else
                ds:AddScalar("timeIdle", dt)
            end
        elseif speed > 0.05 then
            ds:AddScalar("timeOnFoot", dt)
        else
            ds:AddScalar("timeIdle", dt)
        end
    end

    -- Zone playtime tracking (updated via ZONE_CHANGED events)
    local z = self.currentZone
    if z and z ~= "" then
        ds:AddMapCount("zones", z, dt)
    end

    -- Conservative dynamic ticker throttling: step down to 0.25s only after >60s completely stationary
    local activeMovement = (speed ~= nil and speed > 0.05) or isFalling or isSwimming or isFlying or onTaxi
    if activeMovement then
        self:_WakeTicker()
    else
        local now = GetTime and GetTime() or 0
        local idleSince = self._idleSince
        if not idleSince then
            self._idleSince = now
        elseif (now - idleSince) > 60 and self._tickerInterval ~= 0.25 then
            self._tickerInterval = 0.25
            if ESFN.EventBus and ESFN.EventBus.SetTickerInterval then
                ESFN.EventBus:SetTickerInterval("MovementEngine", 0.25)
            end
        end
    end
end

function MovementEngine:GetCoords()
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetPlayerMapPosition then
        return nil, nil
    end
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return nil, nil end
    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return nil, nil end
    local x, y = pos:GetXY()
    if not x or not y or (x == 0 and y == 0) then return nil, nil end
    return x * 100, y * 100
end

function MovementEngine:GetTimeInCurrentZone()
    local now = GetTime and GetTime() or 0
    return math.max(0, now - (self.zoneEnteredAt or now))
end

function MovementEngine:GetUniqueZonesCount(timeframe)
    local b = ESFN.DataStore:GetBucket(timeframe)
    local count = 0
    if b and b.zones then
        for _ in pairs(b.zones) do count = count + 1 end
    end
    return count
end
