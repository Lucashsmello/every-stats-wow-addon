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
    self.speedSamples = ESFN.RollingWindow.New(300, 15) -- stores distance per 15s bucket for avg speed CI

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
            self.speedSamples:Add(dist)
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

    -- Zone playtime tracking
    local z = GetRealZoneText and GetRealZoneText() or ""
    if z ~= "" then
        if z ~= self.currentZone then
            self.currentZone = z
            self.zoneEnteredAt = GetTime and GetTime() or 0
        end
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
