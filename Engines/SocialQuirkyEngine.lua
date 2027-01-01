local _, ESFN = ...

local SocialQuirkyEngine = {}
ESFN.SocialQuirkyEngine = SocialQuirkyEngine

function SocialQuirkyEngine:Init()
    self.chatStream = ESFN.EventStream.New(900, 0)
    self.wasNearDeath = false
    self.atTrade = false
    self.atMail = false
    self.lastMoney = ESFN.SafeNumber(GetMoney and GetMoney(), 0)
    self.fallStartHealth = nil
    self.wasFalling = false

    -- Trade & Mail Gold Flow
    ESFN.EventBus:RegisterEvent("TRADE_SHOW", function() self.atTrade = true end)
    ESFN.EventBus:RegisterEvent("TRADE_CLOSED", function() self.atTrade = false end)
    ESFN.EventBus:RegisterEvent("MAIL_SHOW", function() self.atMail = true end)
    ESFN.EventBus:RegisterEvent("MAIL_CLOSED", function() self.atMail = false end)
    ESFN.EventBus:RegisterEvent("PLAYER_MONEY", function()
        local cur = ESFN.SafeNumber(GetMoney and GetMoney(), nil)
        if not cur then return end
        local delta = cur - (self.lastMoney or cur)
        self.lastMoney = cur
        if delta ~= 0 then
            if self.atTrade then
                ESFN.DataStore:AddScalar("tradeGoldNet", delta)
            elseif self.atMail then
                ESFN.DataStore:AddScalar("mailGoldNet", delta)
            end
        end
    end)

    -- Chat & Whisper APM
    local playerName = ESFN.SafeString(UnitName and UnitName("player"), "")
    local function onChatMsg(author, isWhisper)
        author = ESFN.SafeString(author, "")
        local short = author:match("^([^%-]+)") or author
        if isWhisper or (playerName ~= "" and short == playerName) then
            ESFN.DataStore:AddScalar("chatMessagesSent", 1)
            if isWhisper then ESFN.DataStore:AddScalar("whispersSent", 1) end
            self.chatStream:Add(1)
        end
    end
    for _, ev in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_RAID", "CHAT_MSG_GUILD" }) do
        ESFN.EventBus:RegisterEvent(ev, function(_, author) onChatMsg(author, false) end)
    end
    ESFN.EventBus:RegisterEvent("CHAT_MSG_WHISPER_INFORM", function(_, author) onChatMsg(author, true) end)

    -- Emotes Used (taint-free via CHAT_MSG_TEXT_EMOTE)
    ESFN.EventBus:RegisterEvent("CHAT_MSG_TEXT_EMOTE", function(msg, author)
        author = ESFN.SafeString(author, "")
        local short = author:match("^([^%-]+)") or author
        if playerName ~= "" and short == playerName then
            ESFN.DataStore:AddScalar("emotesUsed", 1)
        end
    end)

    -- Near-Death <5% HP Escapes (secret-value safe)
    ESFN.EventBus:RegisterUnitEvent("UNIT_HEALTH", "player", function()
        local hp = UnitHealth and UnitHealth("player")
        local maxHP = UnitHealthMax and UnitHealthMax("player")
        if ESFN.IsSecret(hp) or ESFN.IsSecret(maxHP) or type(hp) ~= "number" or type(maxHP) ~= "number" or maxHP <= 0 then
            return
        end
        if hp > 0 and (hp / maxHP) < 0.05 then
            self.wasNearDeath = true
        elseif hp == 0 then
            self.wasNearDeath = false
        end
    end)

    ESFN.EventBus:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if self.wasNearDeath then
            local isDead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
            if not isDead then
                ESFN.DataStore:AddScalar("nearDeathEscapes", 1)
            end
            self.wasNearDeath = false
        end
    end)

    -- Solo / Party / Raid time + Heatmap + Fall Damage Survived ticker (1.0s)
    ESFN.EventBus:RegisterTicker(1.0, function(dt)
        self:Tick(dt)
    end, "SocialQuirkyEngine")
end

function SocialQuirkyEngine:ResetRolling()
    if self.chatStream then self.chatStream:Reset() end
    self.wasNearDeath = false
    self._lastHeatmapXP = 0
    self._lastHeatmapKills = 0
    self._lastHeatmapDeaths = 0
end

function SocialQuirkyEngine:SerializeState(now)
    if not self.chatStream then return nil end
    return { chatStream = self.chatStream:Serialize(now) }
end

function SocialQuirkyEngine:RestoreState(state, now, wallDelta, opts)
    if type(state) ~= "table" then return end
    if self.chatStream and state.chatStream then
        self.chatStream:Restore(state.chatStream, now, wallDelta, opts)
    end
end

function SocialQuirkyEngine:Tick(dt)
    local ds = ESFN.DataStore
    if IsInRaid and IsInRaid() then
        ds:AddScalar("timeRaid", dt)
    elseif IsInGroup and IsInGroup() then
        ds:AddScalar("timeParty", dt)
    else
        ds:AddScalar("timeSolo", dt)
    end
    local s = ds.session
    local curXP = s and (s.xpGained or 0) or 0
    local curKills = s and (s.kills or 0) or 0
    local curDeaths = s and (s.deaths or 0) or 0
    local xpDelta = (self._lastHeatmapXP ~= nil) and math.max(0, curXP - self._lastHeatmapXP) or 0
    local killDelta = (self._lastHeatmapKills ~= nil) and math.max(0, curKills - self._lastHeatmapKills) or 0
    local deathDelta = (self._lastHeatmapDeaths ~= nil) and math.max(0, curDeaths - self._lastHeatmapDeaths) or 0
    self._lastHeatmapXP = curXP
    self._lastHeatmapKills = curKills
    self._lastHeatmapDeaths = curDeaths
    ds:RecordHeatmapTick(dt, xpDelta, killDelta, deathDelta)

    -- Detect survived falls (falling -> landed alive with HP drop while out of combat)
    local falling = IsFalling and IsFalling() or false
    local hp = UnitHealth and UnitHealth("player")
    local plainHP = (not ESFN.IsSecret(hp) and type(hp) == "number") and hp or nil
    if falling and not self.wasFalling then
        self.fallStartHealth = plainHP
    elseif not falling and self.wasFalling and self.fallStartHealth and plainHP then
        if plainHP > 0 and plainHP < self.fallStartHealth and not (InCombatLockdown and InCombatLockdown()) then
            ds:AddScalar("fallSurvives", 1)
        end
        self.fallStartHealth = nil
    end
    self.wasFalling = falling
end
