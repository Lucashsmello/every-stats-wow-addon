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

    self.jumpWindow5m = ESFN.RollingWindow.New(300, 30)
    self.speedSamples = ESFN.RollingWindow.New(300, 15) -- stores distance per 15s bucket
    self.speedTimeSamples = ESFN.RollingWindow.New(300, 15) -- stores moving seconds per 15s bucket
    self.movingSpeedWelford = { n = 0, mean = 0, m2 = 0, bucketIdx = nil, bucketDist = 0, bucketTime = 0 }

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
    end
    ESFN.EventBus:RegisterEvent("ZONE_CHANGED_NEW_AREA", onZoneChange)
    ESFN.EventBus:RegisterEvent("ZONE_CHANGED", onZoneChange)
    onZoneChange()

    -- Reset distanceCurrentLevel on level up
    ESFN.EventBus:RegisterEvent("PLAYER_LEVEL_UP", function()
        ESFN.DataStore.session.distanceCurrentLevel = 0
        ESFN.DataStore.lifetime.distanceCurrentLevel = 0
    end)

    -- Track taxi spend when taxi map opens
    ESFN.EventBus:RegisterEvent("TAXIMAP_OPENED", function()
        self.moneyBeforeTaxi = GetMoney and GetMoney() or 0
    end)

    -- 0.1s movement & activity state ticker
    ESFN.EventBus:RegisterTicker(0.1, function(dt)
        self:Tick(dt)
    end, "MovementEngine")
end

function MovementEngine:ResetRolling()
    if self.jumpWindow5m then self.jumpWindow5m:Reset() end
    if self.speedSamples then self.speedSamples:Reset() end
    if self.speedTimeSamples then self.speedTimeSamples:Reset() end
    self.movingSpeedWelford = { n = 0, mean = 0, m2 = 0, bucketIdx = nil, bucketDist = 0, bucketTime = 0 }
end

function MovementEngine:_FlushMovingSpeedBucket(currentIdx)
    local w = self.movingSpeedWelford
    if not w or not w.bucketIdx or w.bucketIdx == currentIdx then return end
    if w.bucketTime >= 1.0 then
        local avgSpd = w.bucketDist / w.bucketTime
        w.n = w.n + 1
        local delta = avgSpd - w.mean
        w.mean = w.mean + delta / w.n
        w.m2 = w.m2 + delta * (avgSpd - w.mean)
    end
    w.bucketIdx = currentIdx
    w.bucketDist = 0
    w.bucketTime = 0
end

-- Returns a CI (in yds/s) for average speed while moving, aligned to the requested timeframe.
function MovementEngine:GetAvgMovingSpeedCI(tf, ciLevel)
    ciLevel = ciLevel or (ESFN.ProfileManager and ESFN.ProfileManager:GetCILevel()) or 95
    local now = GetTime and GetTime() or 0
    local curIdx = math.floor(now / 15)
    self:_FlushMovingSpeedBucket(curIdx)

    if tf == "live" or tf == "rolling5m" or tf == "rolling15m" or tf == "rolling60m" then
        self.speedSamples:Prune(now)
        self.speedTimeSamples:Prune(now)
        local speeds = {}
        for idx, mvTime in pairs(self.speedTimeSamples.buckets) do
            if idx < curIdx and mvTime >= 1.0 then
                speeds[#speeds + 1] = (self.speedSamples.buckets[idx] or 0) / mvTime
            end
        end
        return ESFN.StatsMath.RateCI(speeds, ciLevel, true)
    elseif tf == "session" then
        local w = self.movingSpeedWelford
        return ESFN.StatsMath.WelfordRateCI(w.n, w.mean, w.m2, ciLevel, true)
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

        if speed > (ds.session.peakSpeed or 0) then ds.session.peakSpeed = speed end
        if speed > (ds.lifetime.peakSpeed or 0) then ds.lifetime.peakSpeed = speed end
        if speed > (ds.account.peakSpeed or 0) then ds.account.peakSpeed = speed end

        -- Distance integration (works inside instances too!)
        if speed > 0.05 then
            local dist = speed * dt
            ds:AddScalar("distanceYards", dist)
            ds:AddScalar("distanceCurrentLevel", dist)
            ds:AddScalar("timeMoving", dt)
            local now = GetTime and GetTime() or 0
            self.speedSamples:Add(dist, now)
            self.speedTimeSamples:Add(dt, now)
            local curIdx = math.floor(now / 15)
            local w = self.movingSpeedWelford
            if not w.bucketIdx then
                w.bucketIdx = curIdx
            elseif curIdx ~= w.bucketIdx then
                self:_FlushMovingSpeedBucket(curIdx)
            end
            w.bucketDist = w.bucketDist + dist
            w.bucketTime = w.bucketTime + dt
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
        self.jumpWindow5m:Add(1)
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
