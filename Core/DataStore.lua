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

local MAX_AUTO_HISTORY = 20
local MAX_PROTECTED_HISTORY = 50

local function deepCopyBucket(src)
    if type(src) ~= "table" then return src end
    local copy = {}
    for k, v in pairs(src) do
        if k ~= "_sessionId" and k ~= "_archivedThisRun" then
            if type(v) == "table" then
                copy[k] = deepCopyBucket(v)
            else
                copy[k] = v
            end
        end
    end
    return copy
end

local function computeBucketLuckZ(bucket)
    if not bucket or not ESFN.LuckMath then return 0 end
    local critZ, _, critReady = ESFN.LuckMath.PoissonBinomialZ(
        bucket.critHits or 0,
        bucket.critExpectedSum or 0,
        bucket.critVarianceSum or 0,
        bucket.critAttempts or 0
    )
    local rc = bucket.rollCount or 0
    local avgMax = (rc > 0 and (bucket.rollMaxSum or 0) > 0) and (bucket.rollMaxSum / rc) or 100
    local rollZ, _, rollReady = ESFN.LuckMath.UniformRollZ(bucket.rollSum or 0, rc, avgMax)
    local totalZ, _, ready = ESFN.LuckMath.StoufferCombine({
        { z = critZ, weight = 1.0, ready = critReady },
        { z = rollZ, weight = 1.0, ready = rollReady },
    })
    return ready and totalZ or 0
end

local function trimHistory(history)
    if type(history) ~= "table" then return end
    local protectedCount = 0
    local autoCount = 0
    local i = 1
    while i <= #history do
        local entry = history[i]
        if entry and entry.protected then
            protectedCount = protectedCount + 1
            if protectedCount > MAX_PROTECTED_HISTORY then
                table.remove(history, i)
            else
                i = i + 1
            end
        else
            autoCount = autoCount + 1
            if autoCount > MAX_AUTO_HISTORY then
                table.remove(history, i)
            else
                i = i + 1
            end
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
    self.charDB.sessionPinned = self.charDB.sessionPinned == true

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
    self.activeArchiveId = nil
    self._archiveSeq = self._archiveSeq or 0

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

-- Per-character Pinned Session mode (playtime-only persistence across logouts)
function DataStore:IsSessionPinned()
    return self.charDB ~= nil and self.charDB.sessionPinned == true
end

function DataStore:NotifySessionPinChanged()
    if self.sessionPinListeners then
        local pinned = self:IsSessionPinned()
        for _, fn in ipairs(self.sessionPinListeners) do
            pcall(fn, pinned)
        end
    end
end

function DataStore:OnSessionPinChanged(fn)
    if type(fn) ~= "function" then return end
    self.sessionPinListeners = self.sessionPinListeners or {}
    table.insert(self.sessionPinListeners, fn)
end

function DataStore:SetSessionPinned(pinned)
    if not self.charDB then self:Init() end
    local nextVal = pinned and true or false
    if self.charDB.sessionPinned ~= nextVal then
        self.charDB.sessionPinned = nextVal
        self:NotifySessionPinChanged()
    end
    return nextVal
end

function DataStore:ToggleSessionPinned()
    return self:SetSessionPinned(not self:IsSessionPinned())
end

function DataStore:OnEnteringWorld(isInitialLogin, isReloadingUi)
    if not self.charDB then self:Init() end
    -- Preserve session across /reload, and permanently across logouts while Pinned Session mode is ON
    if isInitialLogin and not isReloadingUi then
        if self:IsSessionPinned() then
            return
        end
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
        -- Active Pinned Sessions wait to be archived when explicitly cleared/saved
        if not self:IsSessionPinned() then
            self:ArchiveCurrentSession(false)
        end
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

-- Restores running rolling windows and EventStreams after /reload (within the 5-minute relog grace window),
-- or restores ONLY paused session CI accumulators when Pinned Session mode survives a >5-minute logout.
function DataStore:RestoreRunningState()
    if not self.charDB or type(self.charDB.runningState) ~= "table" then return end
    local rs = self.charDB.runningState
    local wallNow = time and time() or 0
    local wallDelta = (type(rs.savedAt) == "number") and math.max(0, wallNow - rs.savedAt) or 0
    local restoreOpts = nil
    if wallDelta > 300 then
        if self:IsSessionPinned() then
            restoreOpts = { sessionOnly = true }
        else
            self.charDB.runningState = nil
            return
        end
    end
    local now = GetTime and GetTime() or 0
    for _, entry in ipairs(RUNNING_ENGINES) do
        local eng = ESFN[entry.mod]
        local state = rs[entry.key]
        if eng and eng.RestoreState and type(state) == "table" then
            pcall(eng.RestoreState, eng, state, now, wallDelta, restoreOpts)
        end
    end
end

function DataStore:ArchiveBucket(bucket, opts)
    if not bucket then return nil end
    opts = opts or {}
    local force = opts.force == true
    local elapsed = bucket.elapsed or 0
    local trimmedName = type(opts.name) == "string" and opts.name:match("^%s*(.-)%s*$") or nil
    if trimmedName == "" then trimmedName = nil end

    if not force and elapsed < 60 then return nil end

    local nowSec = time and time() or 0
    self._archiveSeq = (self._archiveSeq or 0) + 1

    local sessionId = opts.sessionId
    if not sessionId or force then
        sessionId = tostring(nowSec) .. "_" .. tostring(self._archiveSeq) .. "_" .. tostring(math.random(100000, 999999))
    end

    local kind = opts.kind or "auto"
    local isProtected = opts.protected == true or kind == "pinned" or kind == "custom" or trimmedName ~= nil

    local entry = {
        sessionId = sessionId,
        name = trimmedName,
        kind = kind,
        protected = isProtected,
        startedAt = bucket.startedAt or nowSec,
        archivedAt = nowSec,
        date = date and date("%Y-%m-%d") or "today",
        time = date and date("%H:%M") or "00:00",
        duration = math.floor(elapsed),
        xpGained = bucket.xpGained or 0,
        xpPerHour = (elapsed > 0) and ((bucket.xpGained or 0) / elapsed * 3600) or 0,
        goldNet = bucket.goldNet or 0,
        kills = bucket.kills or 0,
        deaths = bucket.deaths or 0,
        critPct = ((bucket.critAttempts or 0) > 0) and (((bucket.critHits or 0) / bucket.critAttempts) * 100) or 0,
        luckZ = computeBucketLuckZ(bucket),
        roguesKilled = bucket.roguesKilled or 0,
        bucket = deepCopyBucket(bucket),
    }

    self.history = self.history or {}
    if opts.updateInPlace and not force then
        for i = 1, #self.history do
            if self.history[i] and self.history[i].sessionId == sessionId then
                self.history[i] = entry
                if self.charDB then self.charDB.sessionHistory = self.history end
                return entry
            end
        end
    end

    table.insert(self.history, 1, entry)
    trimHistory(self.history)
    if self.charDB then
        self.charDB.sessionHistory = self.history
    end
    return entry
end

function DataStore:ArchiveCurrentSession(force, opts)
    local s = self.session
    if not s then return nil end
    opts = opts or {}
    local isForced = force == true or opts.force == true
    local trimmedName = type(opts.name) == "string" and opts.name:match("^%s*(.-)%s*$") or nil
    if trimmedName == "" then trimmedName = nil end

    if not isForced and (s.elapsed or 0) < 60 then return nil end
    if not s._sessionId then
        self._archiveSeq = (self._archiveSeq or 0) + 1
        s._sessionId = tostring(s.startedAt or 0) .. "_" .. tostring(self._archiveSeq) .. "_" .. tostring(math.random(100000, 999999))
    end

    local kind = opts.kind or ((self:IsSessionPinned() and isForced) and "pinned" or "auto")
    local isProtected = opts.protected
    if isProtected == nil then
        isProtected = (kind == "pinned") or (trimmedName ~= nil)
    end

    local updateInPlace = (s._archivedThisRun == true) and not isForced
    local entry = self:ArchiveBucket(s, {
        force = isForced,
        name = trimmedName,
        kind = kind,
        protected = isProtected,
        sessionId = s._sessionId,
        updateInPlace = updateInPlace,
    })
    if entry then
        s._archivedThisRun = true
    end
    return entry
end

function DataStore:ArchiveCustomWindow(name)
    local b = self:GetCustomBucket()
    if not b then return nil end
    local hasData = (b.elapsed or 0) > 0 or (b.kills or 0) > 0 or (b.xpGained or 0) > 0 or (b.goldNet or 0) ~= 0 or (b.distanceYards or 0) > 0
    if not hasData then return nil end
    return self:ArchiveBucket(b, {
        force = true,
        name = name,
        kind = "custom",
        protected = true,
    })
end

function DataStore:GetHistory(filter)
    local all = self.history or {}
    if not filter or filter == "all" then
        return all
    end
    local out = {}
    for i = 1, #all do
        local h = all[i]
        if h then
            if filter == "saved" and h.protected then
                out[#out + 1] = h
            elseif filter == "auto" and not h.protected then
                out[#out + 1] = h
            end
        end
    end
    return out
end

function DataStore:FindHistoryEntry(sessionId)
    if not sessionId then return nil, nil end
    local hist = self.history or {}
    for i = 1, #hist do
        if hist[i] and hist[i].sessionId == sessionId then
            return hist[i], i
        end
    end
    return nil, nil
end

function DataStore:RenameHistoryEntry(sessionId, newName)
    local entry = self:FindHistoryEntry(sessionId)
    if not entry then return false end
    local trimmed = type(newName) == "string" and newName:match("^%s*(.-)%s*$") or ""
    if trimmed == "" then
        entry.name = nil
    else
        entry.name = trimmed
        entry.protected = true
    end
    return true
end

function DataStore:DeleteHistoryEntry(sessionId)
    local _, idx = self:FindHistoryEntry(sessionId)
    if not idx then return false end
    table.remove(self.history, idx)
    if self.activeArchiveId == sessionId then
        self.activeArchiveId = nil
    end
    if self.charDB then
        self.charDB.sessionHistory = self.history
    end
    return true
end

function DataStore:SetActiveArchive(sessionId)
    if not sessionId then
        self.activeArchiveId = nil
        return nil
    end
    local entry = self:FindHistoryEntry(sessionId)
    if not entry then
        self.activeArchiveId = nil
        return nil
    end
    self.activeArchiveId = sessionId
    return entry
end

function DataStore:GetActiveArchive()
    if not self.activeArchiveId then return nil end
    return self:FindHistoryEntry(self.activeArchiveId)
end

function DataStore:ClearActiveArchive()
    self.activeArchiveId = nil
end

function DataStore:GetArchiveBucket(entry)
    entry = entry or self:GetActiveArchive()
    if not entry then return self.session end
    if type(entry.bucket) == "table" then
        if not entry._bucketNormalized then
            ensureFields(entry.bucket, newStatBucket())
            entry._bucketNormalized = true
        end
        return entry.bucket
    end
    -- Legacy summary-only history entry fallback
    if not entry._legacyBucket then
        local b = newStatBucket()
        b.startedAt = entry.startedAt or 0
        b.elapsed = entry.duration or 0
        b.xpGained = entry.xpGained or 0
        b.goldNet = entry.goldNet or 0
        b.kills = entry.kills or 0
        b.deaths = entry.deaths or 0
        b.roguesKilled = entry.roguesKilled or 0
        entry._legacyBucket = b
    end
    return entry._legacyBucket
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

function DataStore:ResetSession(opts)
    opts = opts or {}
    local archived = nil
    if not opts.skipArchive then
        local isPinned = self:IsSessionPinned()
        local hasName = type(opts.name) == "string" and opts.name:match("%S") ~= nil
        local s = self.session
        local hasAnyData = s and ((s.elapsed or 0) > 0 or (s.kills or 0) > 0 or (s.xpGained or 0) > 0 or (s.goldNet or 0) ~= 0 or (s.distanceYards or 0) > 0)
        if isPinned or hasName then
            if hasAnyData then
                archived = self:ArchiveCurrentSession(true, {
                    name = opts.name,
                    kind = isPinned and "pinned" or "auto",
                    protected = true,
                })
            end
        else
            archived = self:ArchiveCurrentSession(false)
        end
    end
    -- Preserve pinned drop targets and sessionPinned flag across session resets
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
    return archived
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

-- Helper to fetch the right bucket for a timeframe ("session" | "custom" | "archive" | "alltime" | "account")
function DataStore:GetBucket(timeframe)
    if timeframe == "alltime" then
        return self.lifetime
    elseif timeframe == "account" then
        return self.account
    elseif timeframe == "custom" then
        return self:GetCustomBucket()
    elseif timeframe == "archive" then
        return self:GetArchiveBucket()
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
