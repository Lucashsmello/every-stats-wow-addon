local _, ESFN = ...
ESFN = ESFN or {}

-- Reload-safe Session + Per-Character Lifetime + Account-Wide Totals persistence layer.
local DataStore = {}
ESFN.DataStore = DataStore

local function newStatBucket()
    return {
        startedAt = time and time() or 0,
        elapsed = 0,
        -- Movement & Travel
        distanceYards = 0,
        distanceCurrentLevel = 0,
        peakSpeed = 0,
        jumps = 0,
        timeOnFoot = 0,
        timeMounted = 0,
        timeFlying = 0,
        timeSwimming = 0,
        timeIdle = 0,
        timeDead = 0,
        timeMoving = 0,
        taxisTaken = 0,
        taxiGoldSpent = 0,
        hearthstonesUsed = 0,
        zones = {},        -- [zoneName] = seconds
        -- Leveling, Grinding, Downtime & Economy
        xpGained = 0,
        levelsGained = 0,
        kills = 0,
        killXP = 0,
        killXPCount = 0,
        questXP = 0,
        questsCompleted = 0,
        repGained = 0,
        repByFaction = {}, -- [faction] = amount
        goldNet = 0,
        goldLooted = 0,
        goldQuest = 0,
        goldVendor = 0,
        goldRepair = 0,
        goldSpent = 0,
        lootVendorValue = 0,
        durabilityLossCost = 0,
        timeDrinking = 0,
        timeBandaging = 0,
        timeGhost = 0,
        consumablesUsed = 0,
        consumableGold = 0,
        consumablesByName = {}, -- [itemName] = count
        lootByQuality = { [0] = 0, [1] = 0, [2] = 0, [3] = 0, [4] = 0, [5] = 0 },
        killsSinceBlue = 0,
        killsSinceEpic = 0,
        timeSinceBlue = 0,
        timeSinceEpic = 0,
        mobsKilled = {},     -- [mobName] = count
        mobTypesKilled = {}, -- [creatureType] = count
        -- Luck & RNG
        critAttempts = 0,
        critHits = 0,
        critExpectedSum = 0,
        critVarianceSum = 0,
        critCurrentStreak = 0,    -- >0 crit streak, <0 non-crit drought
        critBestStreak = 0,
        critWorstDrought = 0,
        rollCount = 0,
        rollSum = 0,
        rollMaxSum = 0,
        lastRoll = nil,
        groupRolls = 0,
        groupRollWins = 0,
        groupRollExpectedWins = 0,
        rollWinStreak = 0,
        avoidAttempts = 0,
        avoidMisses = 0,
        avoidDodges = 0,
        avoidParries = 0,
        avoidResists = 0,
        procAttempts = 0,
        procTriggers = 0,
        dropTargets = {}, -- [itemName] = { rate = 0.05, kills = 0, drops = 0, dryKills = 0 }
        -- Combat, Spells, Tempo & Records
        damageDealt = 0,
        overkill = 0,
        healingDone = 0,
        overhealing = 0,
        damageTaken = 0,
        combatTime = 0,
        actionsCount = 0,
        gcdActiveTime = 0,
        manaSpent = 0,
        manaRegenObserved = 0,
        timeIn5SR = 0,
        timeOut5SR = 0,
        deaths = 0,
        pvpKills = 0,
        pvpDeaths = 0,
        roguesKilled = 0,
        roguesKilledToday = 0,
        roguesDayKey = "",
        pvpKillsByClass = {}, -- [classFile] = count (e.g. "ROGUE", "MAGE")
        pvpDeathsByClass = {},
        pvpKilledBy = {},     -- [playerName] = count
        pvpCurrentStreak = 0,
        pvpBestStreak = 0,
        honorGained = 0,
        -- Professions, Gathering & Bags
        nodesGatheredTotal = 0,
        nodesGathered = {},   -- [profType] = count
        skillUps = 0,
        skillAttempts = 0,
        bagFreeSlots = 0,
        bagTotalSlots = 0,
        greyTrashValue = 0,
        tradeGoldNet = 0,
        mailGoldNet = 0,
        -- Social & Quirky
        timeSolo = 0,
        timeParty = 0,
        timeRaid = 0,
        chatMessagesSent = 0,
        whispersSent = 0,
        emotesUsed = 0,
        nearDeathEscapes = 0,
        fallSurvives = 0,
        killsSinceDeath = 0,
        timeSinceDeath = 0,
        spellsUsed = {}, -- [spellName] = count
        killedBy = {},   -- [mobName] = count
        records = {
            biggestHit = { amount = 0, spell = "", target = "" },
            biggestCrit = { amount = 0, spell = "", target = "" },
            biggestHeal = { amount = 0, spell = "", target = "" },
            biggestTaken = { amount = 0, spell = "", source = "" },
        },
        peak15m = {
            xpPerHour = 0, mobXpPerHour = 0, questXpPerHour = 0,
            killsPerHour = 0, goldPerHour = 0, honorPerHour = 0, nodesPerHour = 0,
        },
        peak60m = {
            xpPerHour = 0, mobXpPerHour = 0, questXpPerHour = 0,
            killsPerHour = 0, goldPerHour = 0, honorPerHour = 0, nodesPerHour = 0,
        },
    }
end

local function ensureFields(dst, template)
    for k, v in pairs(template) do
        if dst[k] == nil then
            if type(v) == "table" then
                dst[k] = {}
                ensureFields(dst[k], v)
            else
                dst[k] = v
            end
        elseif type(v) == "table" and type(dst[k]) == "table" then
            ensureFields(dst[k], v)
        end
    end
end

function DataStore:Init()
    _G.EverythingStatsForNerdsDB = _G.EverythingStatsForNerdsDB or {}
    _G.EverythingStatsForNerdsCharDB = _G.EverythingStatsForNerdsCharDB or {}

    self.globalDB = _G.EverythingStatsForNerdsDB
    self.charDB = _G.EverythingStatsForNerdsCharDB

    self.globalDB.accountTotals = self.globalDB.accountTotals or newStatBucket()
    ensureFields(self.globalDB.accountTotals, newStatBucket())

    self.charDB.lifetime = self.charDB.lifetime or newStatBucket()
    ensureFields(self.charDB.lifetime, newStatBucket())

    self.charDB.sessionHistory = self.charDB.sessionHistory or {}
    self.charDB.heatmap = self.charDB.heatmap or {}

    if not self.charDB.session then
        self.charDB.session = newStatBucket()
    else
        ensureFields(self.charDB.session, newStatBucket())
    end

    self.session = self.charDB.session
    self.lifetime = self.charDB.lifetime
    self.account = self.globalDB.accountTotals
    self.history = self.charDB.sessionHistory
    self.heatmap = self.charDB.heatmap

    if not self.charDB.customWindow then
        self.charDB.customWindow = {
            active = false,
            startedAt = 0,
            stoppedAt = nil,
            bucket = newStatBucket(),
        }
    else
        self.charDB.customWindow.bucket = self.charDB.customWindow.bucket or newStatBucket()
        ensureFields(self.charDB.customWindow.bucket, newStatBucket())
    end
    self.customWindow = self.charDB.customWindow
    self.custom = self.customWindow.bucket
    self.customWindowActive = self.customWindow.active == true
    self:_SyncWriteBuckets()
end

function DataStore:_SyncWriteBuckets()
    self._buckets3 = { self.session, self.lifetime, self.account }
    self._buckets4 = { self.session, self.lifetime, self.account, self.customWindow and self.customWindow.bucket }
    self.customWindowActive = self.customWindow ~= nil and self.customWindow.active == true
end

function DataStore:OnEnteringWorld(isInitialLogin, isReloadingUi)
    if not self.charDB then self:Init() end
    -- Preserve session across /reload; start fresh on true initial login
    if isInitialLogin and not isReloadingUi then
        local now = time and time() or 0
        local lastSaved = self.charDB.lastSavedAt
        -- Continue session if user relogged within 5 minutes; skip reset on brand-new character
        if lastSaved and (now - lastSaved) > 300 then
            self:ResetSession()
        end
    end
end

function DataStore:SaveSessionTimestamp()
    if self.charDB then
        self.charDB.lastSavedAt = time and time() or 0
        self:SaveRunningState()
        self:ArchiveCurrentSession(false)
    end
end

local RUNNING_ENGINES = {
    { key = "movement",    mod = "MovementEngine" },
    { key = "leveling",    mod = "LevelingEconomyEngine" },
    { key = "luck",        mod = "LuckEngine" },
    { key = "combat",      mod = "CombatEngine" },
    { key = "pvp",         mod = "PvPEngine" },
    { key = "professions", mod = "ProfessionsEngine" },
    { key = "social",      mod = "SocialQuirkyEngine" },
}

-- Serializes all in-memory rolling windows, EventStreams, and live trackers to charDB so they survive /reload.
function DataStore:SaveRunningState()
    if not self.charDB then return end
    local now = GetTime and GetTime() or 0
    local savedAt = time and time() or 0
    local rs = { savedAt = savedAt }
    for _, entry in ipairs(RUNNING_ENGINES) do
        local eng = ESFN[entry.mod]
        if eng and eng.SerializeState then
            local ok, state = pcall(eng.SerializeState, eng, now)
            if ok and state ~= nil then
                rs[entry.key] = state
            end
        end
    end
    self.charDB.runningState = rs
end

-- Restores running rolling windows and EventStreams after /reload (within the 5-minute relog grace window).
function DataStore:RestoreRunningState()
    if not self.charDB or type(self.charDB.runningState) ~= "table" then return end
    local rs = self.charDB.runningState
    local wallNow = time and time() or 0
    local wallDelta = (type(rs.savedAt) == "number") and math.max(0, wallNow - rs.savedAt) or 0
    if wallDelta > 300 then
        self.charDB.runningState = nil
        return
    end
    local now = GetTime and GetTime() or 0
    for _, entry in ipairs(RUNNING_ENGINES) do
        local eng = ESFN[entry.mod]
        local state = rs[entry.key]
        if eng and eng.RestoreState and type(state) == "table" then
            pcall(eng.RestoreState, eng, state, now, wallDelta)
        end
    end
end

function DataStore:ArchiveCurrentSession(force)
    local s = self.session
    if not s then return end
    if not force and (s.elapsed or 0) < 60 then return end
    if not s._sessionId then
        s._sessionId = tostring(s.startedAt or 0) .. "_" .. tostring(math.random(100000, 999999))
    end

    local luckZ = 0
    if ESFN.LuckEngine and ESFN.LuckEngine.GetCompositeLuck then
        local res = ESFN.LuckEngine:GetCompositeLuck("session")
        if res and res.ready then luckZ = res.z end
    end

    local entry = {
        sessionId = s._sessionId,
        date = date and date("%Y-%m-%d") or "today",
        time = date and date("%H:%M") or "00:00",
        duration = math.floor(s.elapsed or 0),
        xpGained = s.xpGained or 0,
        xpPerHour = (s.elapsed and s.elapsed > 0) and ((s.xpGained or 0) / s.elapsed * 3600) or 0,
        goldNet = s.goldNet or 0,
        kills = s.kills or 0,
        deaths = s.deaths or 0,
        critPct = (s.critAttempts and s.critAttempts > 0) and ((s.critHits or 0) / s.critAttempts * 100) or 0,
        luckZ = luckZ,
        roguesKilled = s.roguesKilled or 0,
    }

    self.history = self.history or {}
    if s._archivedThisRun and not force then
        if self.history[1] and self.history[1].sessionId == s._sessionId then
            self.history[1] = entry
        end
        return
    end
    s._archivedThisRun = true

    table.insert(self.history, 1, entry)
    while #self.history > 20 do
        table.remove(self.history)
    end
    if self.charDB then
        self.charDB.sessionHistory = self.history
    end
end

function DataStore:RecordHeatmapTick(dt, xpDelta, killDelta, deathDelta)
    if not self.heatmap then return end
    local nowSec = time and time() or 0
    local minKey = math.floor(nowSec / 60)
    local cell = self._heatmapCell
    if not cell or self._heatmapMinKey ~= minKey then
        self._heatmapMinKey = minKey
        local t = date and date("*t") or { wday = 1, hour = 12 }
        local wday = t.wday or 1 -- 1=Sun .. 7=Sat
        local hour = t.hour or 0 -- 0..23
        local row = self.heatmap[wday]
        if not row then
            row = {}
            self.heatmap[wday] = row
        end
        cell = row[hour]
        if not cell then
            cell = { seconds = 0, xp = 0, kills = 0, deaths = 0 }
            row[hour] = cell
        end
        self._heatmapCell = cell
    end
    cell.seconds = cell.seconds + (dt or 0)
    cell.xp = cell.xp + (xpDelta or 0)
    cell.kills = cell.kills + (killDelta or 0)
    cell.deaths = cell.deaths + (deathDelta or 0)
end

function DataStore:GetPersonalBests()
    local best = { xpPerHour = 0, goldNet = 0, kills = 0, duration = 0 }
    for _, h in ipairs(self.history or {}) do
        if (h.xpPerHour or 0) > best.xpPerHour then best.xpPerHour = h.xpPerHour end
        if (h.goldNet or 0) > best.goldNet then best.goldNet = h.goldNet end
        if (h.kills or 0) > best.kills then best.kills = h.kills end
        if (h.duration or 0) > best.duration then best.duration = h.duration end
    end
    return best
end

function DataStore:ResetSession()
    self:ArchiveCurrentSession(false)
    -- Preserve pinned drop targets across session resets
    local savedTargets = {}
    if self.session and self.session.dropTargets then
        for name, info in pairs(self.session.dropTargets) do
            savedTargets[name] = { rate = info.rate, kills = 0, drops = 0, dryKills = 0 }
        end
    end
    self.charDB.session = newStatBucket()
    self.charDB.session.dropTargets = savedTargets
    self.charDB.runningState = nil
    self.session = self.charDB.session
    self:_SyncWriteBuckets()

    if ESFN.MovementEngine and ESFN.MovementEngine.ResetRolling then ESFN.MovementEngine:ResetRolling() end
    if ESFN.LevelingEconomyEngine and ESFN.LevelingEconomyEngine.ResetRolling then ESFN.LevelingEconomyEngine:ResetRolling() end
    if ESFN.LuckEngine and ESFN.LuckEngine.ResetRolling then ESFN.LuckEngine:ResetRolling() end
    if ESFN.CombatEngine and ESFN.CombatEngine.ResetRolling then ESFN.CombatEngine:ResetRolling() end
    if ESFN.PvPEngine and ESFN.PvPEngine.ResetRolling then ESFN.PvPEngine:ResetRolling() end
    if ESFN.ProfessionsEngine and ESFN.ProfessionsEngine.ResetRolling then ESFN.ProfessionsEngine:ResetRolling() end
    if ESFN.SocialQuirkyEngine and ESFN.SocialQuirkyEngine.ResetRolling then ESFN.SocialQuirkyEngine:ResetRolling() end
end

-- Custom Time Window lifecycle (stopwatch-style, persisted in charDB across /reload)
function DataStore:IsCustomWindowActive()
    return self.customWindow ~= nil and self.customWindow.active == true
end

function DataStore:GetCustomWindowState()
    local cw = self.customWindow
    if not cw then
        return { active = false, startedAt = 0, stoppedAt = nil, elapsed = 0 }
    end
    local b = cw.bucket
    return {
        active = cw.active == true,
        startedAt = cw.startedAt or 0,
        stoppedAt = cw.stoppedAt,
        elapsed = (b and b.elapsed) or 0,
    }
end

function DataStore:GetCustomBucket()
    if self.customWindow and self.customWindow.bucket then
        return self.customWindow.bucket
    end
    if not self._emptyCustomBucket then
        self._emptyCustomBucket = newStatBucket()
        self._emptyCustomBucket.startedAt = 0
    end
    return self._emptyCustomBucket
end

function DataStore:NotifyCustomWindowChanged()
    if self.customWindowListeners then
        for _, fn in ipairs(self.customWindowListeners) do
            pcall(fn, self:GetCustomWindowState())
        end
    end
end

function DataStore:OnCustomWindowChanged(fn)
    if type(fn) ~= "function" then return end
    self.customWindowListeners = self.customWindowListeners or {}
    table.insert(self.customWindowListeners, fn)
end

function DataStore:StartCustomWindow()
    if not self.charDB then self:Init() end
    local cw = self.customWindow
    cw.bucket = newStatBucket()
    cw.active = true
    cw.startedAt = time and time() or 0
    cw.stoppedAt = nil
    self.custom = cw.bucket
    self:_SyncWriteBuckets()
    self:NotifyCustomWindowChanged()
end

function DataStore:StopCustomWindow()
    if not self.customWindow then return end
    self.customWindow.active = false
    self.customWindow.stoppedAt = time and time() or 0
    self:_SyncWriteBuckets()
    self:NotifyCustomWindowChanged()
end

function DataStore:ToggleCustomWindow()
    if self:IsCustomWindowActive() then
        self:StopCustomWindow()
        return false
    else
        self:StartCustomWindow()
        return true
    end
end

function DataStore:ResetCustomWindow()
    if not self.charDB then self:Init() end
    local cw = self.customWindow
    cw.active = false
    cw.startedAt = 0
    cw.stoppedAt = nil
    cw.bucket = newStatBucket()
    cw.bucket.startedAt = 0
    self.custom = cw.bucket
    self:_SyncWriteBuckets()
    self:NotifyCustomWindowChanged()
end

function DataStore:GetActiveWriteBuckets()
    if self.customWindowActive and self._buckets4 then
        return self._buckets4
    end
    if self._buckets3 then
        return self._buckets3
    end
    return { self.session, self.lifetime, self.account }
end

-- Increment a numeric scalar field across session, lifetime, account, and active custom window
function DataStore:AddScalar(field, amount)
    if not amount or amount == 0 then return end
    local s = self.session
    local l = self.lifetime
    local a = self.account
    s[field] = (s[field] or 0) + amount
    l[field] = (l[field] or 0) + amount
    a[field] = (a[field] or 0) + amount
    if self.customWindowActive then
        local cb = self.customWindow.bucket
        cb[field] = (cb[field] or 0) + amount
    end
end

-- Increment a keyed table counter (e.g. spellsUsed["Frostbolt"], mobsKilled["Kobold"])
function DataStore:AddMapCount(mapField, key, amount)
    if not key or key == "" then return end
    amount = amount or 1
    if amount == 0 then return end
    local buckets = self:GetActiveWriteBuckets()
    for i = 1, #buckets do
        local b = buckets[i]
        if b then
            local m = b[mapField]
            if not m then
                m = {}
                b[mapField] = m
            end
            m[key] = (m[key] or 0) + amount
        end
    end
end

-- Ensure daily counters reset automatically at midnight (local date)
function DataStore:EnsureToday(bucket)
    if not bucket then return end
    local nowSec = time and time() or 0
    if not self._cachedToday or not self._nextDayCheck or not self._lastDayCheck or nowSec >= self._nextDayCheck or nowSec < self._lastDayCheck then
        self._lastDayCheck = nowSec
        if date then
            local t = date("*t", nowSec)
            if t then
                self._cachedToday = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
                local secsIntoDay = (t.hour or 0) * 3600 + (t.min or 0) * 60 + (t.sec or 0)
                local rem = 86400 - secsIntoDay
                if rem < 1 then rem = 1 end
                -- Cap TTL at 1 hour so DST shifts never cause stale rollover timing
                self._nextDayCheck = nowSec + math.min(rem, 3600)
            else
                self._cachedToday = date("%Y-%m-%d")
                self._nextDayCheck = nowSec + 60
            end
        else
            self._cachedToday = "today"
            self._nextDayCheck = nowSec + 3600
        end
    end
    local today = self._cachedToday
    if bucket.roguesDayKey ~= today then
        bucket.roguesDayKey = today
        bucket.roguesKilledToday = 0
    end
end

function DataStore:UpdatePeakRate(peakTableKey, metricKey, value)
    if not value or value <= 0 then return end
    local buckets = self:GetActiveWriteBuckets()
    for i = 1, #buckets do
        local b = buckets[i]
        local pt = b and b[peakTableKey]
        if pt and value > (pt[metricKey] or 0) then
            pt[metricKey] = value
        end
    end
end

function DataStore:RecordRogueKill()
    local buckets = self:GetActiveWriteBuckets()
    for i = 1, #buckets do
        local b = buckets[i]
        self:EnsureToday(b)
        b.roguesKilled = (b.roguesKilled or 0) + 1
        b.roguesKilledToday = (b.roguesKilledToday or 0) + 1
    end
end

-- Helper to fetch the right bucket for a timeframe ("session" | "custom" | "alltime" | "account")
function DataStore:GetBucket(timeframe)
    if timeframe == "alltime" then
        return self.lifetime
    elseif timeframe == "account" then
        return self.account
    elseif timeframe == "custom" then
        return self:GetCustomBucket()
    end
    return self.session
end

-- Helper to return sorted Top-N entries from a keyed count map
function DataStore.GetTopN(mapTable, limit)
    limit = limit or 10
    local list = {}
    local total = 0
    if not mapTable then return list, 0 end
    for k, v in pairs(mapTable) do
        if type(v) == "number" and v > 0 then
            total = total + v
            list[#list + 1] = { key = k, value = v }
        end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return tostring(a.key) < tostring(b.key)
    end)
    if #list > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = list[i] end
        return trimmed, total
    end
    return list, total
end

return DataStore
