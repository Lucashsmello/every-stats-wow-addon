local _, ESFN = ...
ESFN = ESFN or {}

-- Named HUD Layout Profiles, Starter Presets, Global CI settings, and Import/Export.
local ProfileManager = {}
ESFN.ProfileManager = ProfileManager

local function deepCopy(t)
    if type(t) ~= "table" then return t end
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = deepCopy(v)
    end
    return copy
end

function ProfileManager.CreateDefaultProfile()
    return {
        locked = true,
        snapToGrid = true,
        gridSize = 8,
        showCI = true,
        ciLevel = 95, -- 90 | 95 | 99
        showCustomWindowBar = true,
        customWindowBarAnchor = nil,
        bootstrap = {
            enabled = false,
            preset = "MEDIUM", -- LOW | MEDIUM | HIGH | CUSTOM
            resamples = 400,
            cacheTTL = 1.5,
        },
        panels = {
            ["panel_top_bar"] = {
                name = "Top Telemetry Bar",
                enabled = true,
                layout = "HORIZONTAL", -- HORIZONTAL | VERTICAL | GRID | FLOATING
                gridCols = 2,
                anchor = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", x = 0, y = -8 },
                style = {
                    font = "Friz Quadrata",
                    fontSize = 12,
                    fontFlags = "OUTLINE",
                    bgColor = { 0.05, 0.06, 0.09, 0.78 },
                    borderColor = { 0.18, 0.55, 0.75, 0.85 },
                    borderSize = 1,
                    padding = 6,
                    spacing = 14,
                    scale = 1.0,
                    strata = "MEDIUM",
                },
                visibility = {
                    mode = "ALWAYS", -- ALWAYS | IN_COMBAT | OUT_OF_COMBAT | NON_RESTED | INSTANCE_ONLY
                    fadeAlpha = 0.25,
                },
                metrics = {
                    { id = "move.speed_pct", timeframe = "live", label = "SPD", showCI = "inherit", colorMode = "dynamic" },
                    { id = "xp.per_hour", timeframe = "rolling15m", label = "XP/h", showCI = "inherit", colorMode = "dynamic" },
                    { id = "xp.eta", timeframe = "rolling15m", label = "ETA", showCI = "inherit", colorMode = "dynamic" },
                    { id = "econ.gold_per_hour", timeframe = "session", label = "G/h", showCI = "inherit", colorMode = "dynamic" },
                    { id = "luck.composite", timeframe = "live", label = "Luck", showCI = "inherit", colorMode = "dynamic" },
                    { id = "combat.dps", timeframe = "live", label = "DPS", showCI = "inherit", colorMode = "dynamic" },
                },
            },
            ["panel_grind_box"] = {
                name = "Nerd Grind & Probability Box",
                enabled = true,
                layout = "VERTICAL",
                gridCols = 2,
                anchor = { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", x = -16, y = 140 },
                style = {
                    font = "Friz Quadrata",
                    fontSize = 11,
                    fontFlags = "OUTLINE",
                    bgColor = { 0.05, 0.06, 0.09, 0.72 },
                    borderColor = { 0.25, 0.25, 0.32, 0.80 },
                    borderSize = 1,
                    padding = 7,
                    spacing = 5,
                    scale = 1.0,
                    strata = "MEDIUM",
                },
                visibility = {
                    mode = "ALWAYS",
                    fadeAlpha = 0.25,
                },
                metrics = {
                    { id = "luck.crit", timeframe = "session", label = "Crit", showCI = "inherit", colorMode = "dynamic" },
                    { id = "prob.streak_rarity", timeframe = "live", label = "Streak", showCI = "inherit", colorMode = "dynamic" },
                    { id = "prob.death_before_ding", timeframe = "session", label = "P(Die)", showCI = "inherit", colorMode = "dynamic" },
                    { id = "combat.top_spell", timeframe = "session", label = "Top Spell", showCI = "inherit", colorMode = "dynamic" },
                    { id = "grind.top_mob", timeframe = "session", label = "Top Mob", showCI = "inherit", colorMode = "dynamic" },
                    { id = "move.top_zone", timeframe = "session", label = "Top Zone", showCI = "inherit", colorMode = "dynamic" },
                },
            },
            ["panel_floating_speed"] = {
                name = "Floating Luck Badge",
                enabled = false,
                layout = "FLOATING",
                gridCols = 1,
                anchor = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = 0, y = -180 },
                style = {
                    font = "Friz Quadrata",
                    fontSize = 13,
                    fontFlags = "THICKOUTLINE",
                    bgColor = { 0, 0, 0, 0 },
                    borderColor = { 0, 0, 0, 0 },
                    borderSize = 0,
                    padding = 4,
                    spacing = 8,
                    scale = 1.0,
                    strata = "MEDIUM",
                },
                visibility = {
                    mode = "ALWAYS",
                    fadeAlpha = 0.25,
                },
                metrics = {
                    { id = "luck.composite", timeframe = "session", label = "", showCI = "inherit", colorMode = "dynamic" },
                },
            },
        },
    }
end

local function metricCfg(id, timeframe, label, extra)
    local cfg = {
        id = id,
        timeframe = timeframe,
        label = label,
        showCI = "inherit",
        colorMode = "dynamic",
    }
    if extra then
        for k, v in pairs(extra) do
            cfg[k] = v
        end
    end
    return cfg
end

local STARTER_PRESETS = {
    {
        name = "Leveling Sprint",
        desc = "XP/h, ETA, mobs to level, quest vs mob XP, ding & death odds, plus combat badge.",
        quick = true,
    },
    {
        name = "Full Nerd HUD",
        desc = "Balanced all-in-one telemetry bar with luck, probability & grind side box.",
        quick = true,
    },
    {
        name = "Minimalist Bar",
        desc = "Clean single-row bar with speed, XP/h, gold/h, luck, and DPS.",
        quick = true,
    },
    {
        name = "Dungeon & Raid",
        desc = "DPS, HPS, DTPS, APM, GCD uptime, combat breakdown grid, and instance roll badge.",
        quick = true,
    },
    {
        name = "PvP Hunter",
        desc = "Rogues killed, PvP streak, honor/h, nemesis tracking, and combat survival.",
    },
    {
        name = "Gold & Economy",
        desc = "Gold/h, loot value/h, bag space bar, repair burn, drop odds, and loot quality.",
    },
    {
        name = "Gatherer",
        desc = "Speed, nodes/h sparkline, skill-up rate, bag space bar, trash value, and gold/h.",
    },
    {
        name = "RNG & Probability",
        desc = "Luck Z-scores, crit droughts, roll luck, streak rarity, and probability lab grid.",
    },
    {
        name = "Explorer & Social",
        desc = "Zone & coords, travel state split, jumps, taxi/hearth stats, group split, and chat.",
    },
}

local STARTER_PRESET_MAP = {}
for _, info in ipairs(STARTER_PRESETS) do
    STARTER_PRESET_MAP[info.name] = info
end

function ProfileManager.GetStarterPresets()
    return STARTER_PRESETS
end

function ProfileManager.GetStarterPresetMeta(presetName)
    return STARTER_PRESET_MAP[presetName]
end

function ProfileManager.GetStarterPresetNames()
    local names = {}
    for _, info in ipairs(STARTER_PRESETS) do
        table.insert(names, info.name)
    end
    return names
end

function ProfileManager.CreatePresetProfile(presetName)
    local base = ProfileManager.CreateDefaultProfile()
    local top = base.panels["panel_top_bar"]
    local box = base.panels["panel_grind_box"]
    local badge = base.panels["panel_floating_speed"]

    if presetName == "Leveling Sprint" then
        top.name = "Leveling Bar"
        top.metrics = {
            metricCfg("xp.per_hour", "rolling15m", "XP/h", { showSparkline = true }),
            metricCfg("xp.eta", "rolling15m", "ETA"),
            metricCfg("xp.mobs_to_level", "session", "Mobs->Lvl"),
            metricCfg("grind.kills_per_hour", "rolling15m", "Kills/h"),
            metricCfg("grind.downtime", "session", "Active"),
            metricCfg("move.speed_pct", "live", "SPD"),
        }
        box.name = "Leveling & Ding Odds"
        box.metrics = {
            metricCfg("xp.mobs_per_hour", "rolling15m", "MobXP/h"),
            metricCfg("xp.quests_per_hour", "rolling15m", "QstXP/h"),
            metricCfg("prob.ding_odds", "rolling15m", "P(Ding 1h)"),
            metricCfg("prob.death_before_ding", "session", "P(Die)"),
            metricCfg("xp.peak_15m", "alltime", "Best 15m"),
            metricCfg("econ.bag_space", "live", "Bags", { showBar = true }),
        }
        badge.name = "Combat Survival"
        badge.enabled = true
        badge.visibility.mode = "IN_COMBAT"
        badge.metrics = {
            metricCfg("combat.dps", "live", "DPS"),
            metricCfg("combat.mana_eff", "session", "Mana"),
        }
    elseif presetName == "Minimalist Bar" then
        box.enabled = false
        badge.enabled = false
        top.metrics = {
            metricCfg("move.speed_pct", "live", "SPD"),
            metricCfg("xp.per_hour", "rolling15m", "XP/h", { showSparkline = true }),
            metricCfg("econ.gold_per_hour", "session", "G/h"),
            metricCfg("luck.composite", "live", "Luck"),
            metricCfg("combat.dps", "live", "DPS"),
        }
    elseif presetName == "Dungeon & Raid" then
        top.name = "Combat Telemetry"
        top.metrics = {
            metricCfg("combat.dps", "live", "DPS", { showSparkline = true }),
            metricCfg("combat.hps", "live", "HPS"),
            metricCfg("combat.dtps", "live", "DTPS"),
            metricCfg("combat.apm", "live", "APM"),
            metricCfg("combat.gcd_uptime", "session", "GCD%"),
            metricCfg("combat.uptime", "session", "Cbt%"),
        }
        box.name = "Combat Breakdown"
        box.layout = "GRID"
        box.gridCols = 2
        box.metrics = {
            metricCfg("combat.top_spell", "session", "Top Spell"),
            metricCfg("combat.overkill", "session", "OK%"),
            metricCfg("combat.overheal", "session", "OH%"),
            metricCfg("combat.mana_eff", "session", "Mana"),
            metricCfg("combat.records", "alltime", "MaxCrit"),
            metricCfg("luck.crit", "session", "Crit"),
        }
        badge.name = "Instance Rolls & Survival"
        badge.enabled = true
        badge.visibility.mode = "INSTANCE_ONLY"
        badge.metrics = {
            metricCfg("luck.rolls", "session", "Rolls"),
            metricCfg("quirky.near_death", "session", "Escapes"),
        }
    elseif presetName == "PvP Hunter" then
        top.name = "PvP Hunter Bar"
        top.metrics = {
            metricCfg("combat.rogues_killed", "alltime", "Rogues"),
            metricCfg("combat.rogues_killed_today", "alltime", "Today"),
            metricCfg("pvp.streak", "session", "Streak"),
            metricCfg("pvp.honor_hr", "session", "Honor/h", { showSparkline = true }),
            metricCfg("pvp.nemesis", "alltime", "Nemesis"),
            metricCfg("luck.composite", "live", "Luck"),
        }
        box.name = "Combat & Survival"
        box.metrics = {
            metricCfg("combat.dps", "live", "DPS", { showSparkline = true }),
            metricCfg("quirky.near_death", "session", "Escapes"),
            metricCfg("combat.kd_ratio", "session", "K/D"),
            metricCfg("pvp.class_breakdown", "alltime", "Top Class"),
            metricCfg("combat.survival", "session", "Alive"),
        }
    elseif presetName == "Gold & Economy" then
        top.name = "Gold & Loot Bar"
        top.metrics = {
            metricCfg("econ.gold_per_hour", "session", "G/h", { showSparkline = true }),
            metricCfg("econ.loot_value_hr", "session", "Loot/h"),
            metricCfg("econ.grey_value", "live", "Trash"),
            metricCfg("econ.repair_burn", "session", "Repair/h"),
            metricCfg("econ.bag_space", "live", "Bags", { showBar = true }),
            metricCfg("move.speed_pct", "live", "SPD"),
        }
        box.name = "Farm & Drop Odds"
        box.metrics = {
            metricCfg("econ.trade_mail_flow", "session", "Trade/Mail"),
            metricCfg("econ.loot_quality", "session", "LootQ"),
            metricCfg("prob.drop_odds", "session", "DropOdds"),
            metricCfg("grind.kills_per_hour", "rolling15m", "Kills/h"),
            metricCfg("grind.top_mob", "session", "Top Mob"),
        }
    elseif presetName == "Gatherer" then
        top.name = "Gatherer Bar"
        top.metrics = {
            metricCfg("move.speed_pct", "live", "SPD"),
            metricCfg("prof.nodes_hr", "session", "Nodes/h", { showSparkline = true }),
            metricCfg("prof.skill_luck", "session", "SkillUp"),
            metricCfg("econ.bag_space", "live", "Bags", { showBar = true }),
            metricCfg("econ.grey_value", "live", "Trash"),
            metricCfg("econ.gold_per_hour", "session", "G/h"),
        }
        box.enabled = false
    elseif presetName == "RNG & Probability" then
        top.name = "RNG & Luck Bar"
        top.metrics = {
            metricCfg("luck.composite", "live", "Luck", { showSparkline = true }),
            metricCfg("luck.crit", "session", "Crit"),
            metricCfg("luck.crit_streak", "session", "Streak"),
            metricCfg("luck.avoidance", "session", "Miss%"),
            metricCfg("luck.rolls", "session", "Rolls"),
            metricCfg("prob.next_cast", "live", "P(Crit3)"),
        }
        box.name = "Probability Lab"
        box.layout = "GRID"
        box.gridCols = 2
        box.metrics = {
            metricCfg("prob.streak_rarity", "live", "Rarity"),
            metricCfg("prob.drop_odds", "session", "DropOdds"),
            metricCfg("prob.roll_odds", "live", "RollOdds"),
            metricCfg("prob.ding_odds", "rolling15m", "P(Ding 1h)"),
            metricCfg("prob.death_before_ding", "session", "P(Die)"),
            metricCfg("quirky.fall_survives", "session", "Falls"),
        }
    elseif presetName == "Explorer & Social" then
        top.name = "Explorer Bar"
        top.metrics = {
            metricCfg("move.coords_zone", "live", "Loc"),
            metricCfg("move.speed_pct", "live", "SPD"),
            metricCfg("move.distance", "session", "Dist"),
            metricCfg("move.state_split", "session", "Travel"),
            metricCfg("move.zones_visited", "alltime", "Zones"),
            metricCfg("social.group_split", "session", "Group%"),
        }
        box.name = "Travel & Social"
        box.metrics = {
            metricCfg("move.top_zone", "session", "Top Zone"),
            metricCfg("move.taxi_stats", "session", "Travel+"),
            metricCfg("move.jumps", "session", "Jumps"),
            metricCfg("social.chat_apm", "session", "Chat/m"),
            metricCfg("social.emotes", "session", "Emotes"),
            metricCfg("quirky.fall_survives", "session", "Falls"),
        }
    else -- "Full Nerd HUD"
        top.metrics[2].showSparkline = true
        top.metrics[6].showSparkline = true
    end
    return base
end

function ProfileManager:SaveUndoBackup(reason)
    local db = ESFN.DataStore and ESFN.DataStore.globalDB
    if not db or not self.profile then return end
    db.lastBackup = {
        profileName = self.activeProfileName or "Default",
        data = deepCopy(self.profile),
        reason = reason or "overwrite",
        timestamp = time and time() or 0,
    }
end

function ProfileManager:CanUndoProfileChange()
    local db = ESFN.DataStore and ESFN.DataStore.globalDB
    return db ~= nil and type(db.lastBackup) == "table" and type(db.lastBackup.data) == "table"
end

function ProfileManager:GetUndoBackupInfo()
    local db = ESFN.DataStore and ESFN.DataStore.globalDB
    if not self:CanUndoProfileChange() then return nil end
    return db.lastBackup.profileName, db.lastBackup.reason, db.lastBackup.timestamp
end

function ProfileManager:UndoProfileChange()
    local db = ESFN.DataStore and ESFN.DataStore.globalDB
    if not self:CanUndoProfileChange() then return false end
    local backup = db.lastBackup
    local targetName = backup.profileName or self.activeProfileName or "Default"
    db.profiles[targetName] = deepCopy(backup.data)
    db.lastBackup = nil
    self.activeProfileName = targetName
    if db.charProfileMap then
        db.charProfileMap[ESFN:GetPlayerKey()] = targetName
    end
    self.profile = db.profiles[targetName]
    self:NotifyChange()
    return true, targetName
end

function ProfileManager:ApplyPreset(presetName)
    local db = ESFN.DataStore.globalDB
    self:SaveUndoBackup("preset:" .. tostring(presetName))
    local newProfile = ProfileManager.CreatePresetProfile(presetName)
    db.profiles[self.activeProfileName] = newProfile
    self.profile = newProfile
    self:NotifyChange()
end

function ProfileManager:ApplyPresetAsNew(presetName, customName)
    local db = ESFN.DataStore.globalDB
    local baseName = (customName and customName ~= "") and customName or tostring(presetName)
    local name = baseName
    local idx = 1
    while db.profiles[name] do
        idx = idx + 1
        name = baseName .. " " .. tostring(idx)
    end
    db.profiles[name] = ProfileManager.CreatePresetProfile(presetName)
    self:SwitchProfile(name)
    return name
end

function ProfileManager:Init()
    local db = ESFN.DataStore.globalDB
    db.profiles = db.profiles or {}
    db.charProfileMap = db.charProfileMap or {}

    if not db.profiles["Default"] then
        db.profiles["Default"] = ProfileManager.CreateDefaultProfile()
    end

    local charKey = ESFN:GetPlayerKey()
    local activeName = db.charProfileMap[charKey] or "Default"
    if not db.profiles[activeName] then
        activeName = "Default"
        db.charProfileMap[charKey] = activeName
    end

    self.activeProfileName = activeName
    self.profile = db.profiles[activeName]
    self.callbacks = {}
end

function ProfileManager:OnChange(fn)
    self.callbacks = self.callbacks or {}
    table.insert(self.callbacks, fn)
end

function ProfileManager:NotifyChange()
    if not self.callbacks then return end
    for i = 1, #self.callbacks do
        pcall(self.callbacks[i], self.profile)
    end
end

function ProfileManager:GetProfile()
    return self.profile
end

function ProfileManager:GetProfileNames()
    local names = {}
    for name in pairs(ESFN.DataStore.globalDB.profiles) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

function ProfileManager:SwitchProfile(name)
    local db = ESFN.DataStore.globalDB
    if not db.profiles[name] then return false end
    self.activeProfileName = name
    db.charProfileMap[ESFN:GetPlayerKey()] = name
    self.profile = db.profiles[name]
    self:NotifyChange()
    return true
end

function ProfileManager:CreateProfile(name, cloneFromName)
    local db = ESFN.DataStore.globalDB
    if not name or name == "" or db.profiles[name] then return false end
    if cloneFromName and db.profiles[cloneFromName] then
        db.profiles[name] = deepCopy(db.profiles[cloneFromName])
    else
        db.profiles[name] = ProfileManager.CreateDefaultProfile()
    end
    return self:SwitchProfile(name)
end

function ProfileManager:DeleteProfile(name)
    local db = ESFN.DataStore.globalDB
    if name == "Default" or not db.profiles[name] then return false end
    db.profiles[name] = nil
    if db.charProfileMap then
        for charKey, mapped in pairs(db.charProfileMap) do
            if mapped == name then
                db.charProfileMap[charKey] = "Default"
            end
        end
    end
    if self.activeProfileName == name then
        self:SwitchProfile("Default")
    end
    return true
end

function ProfileManager:RenameProfile(oldName, newName)
    local db = ESFN.DataStore.globalDB
    if not oldName or oldName == "Default" or not db.profiles[oldName] then
        return false, "Cannot rename Default or missing profile"
    end
    newName = type(newName) == "string" and newName:match("^%s*(.-)%s*$") or ""
    if newName == "" then
        return false, "Profile name cannot be empty"
    end
    if newName == oldName then
        return true, newName
    end
    if db.profiles[newName] then
        return false, "A profile with that name already exists"
    end
    db.profiles[newName] = db.profiles[oldName]
    db.profiles[oldName] = nil
    if db.charProfileMap then
        for charKey, mapped in pairs(db.charProfileMap) do
            if mapped == oldName then
                db.charProfileMap[charKey] = newName
            end
        end
    end
    if db.lastBackup and db.lastBackup.profileName == oldName then
        db.lastBackup.profileName = newName
    end
    if self.activeProfileName == oldName then
        self.activeProfileName = newName
    end
    self:NotifyChange()
    return true, newName
end

function ProfileManager:SetLocked(locked)
    self.profile.locked = locked and true or false
    self:NotifyChange()
end

function ProfileManager:IsLocked()
    return self.profile.locked ~= false
end

function ProfileManager:SetShowCI(enabled)
    self.profile.showCI = enabled and true or false
    self:NotifyChange()
end

function ProfileManager:GetShowCI()
    return self.profile.showCI ~= false
end

function ProfileManager:SetShowCustomWindowBar(enabled)
    self.profile.showCustomWindowBar = enabled and true or false
    self:NotifyChange()
end

function ProfileManager:GetShowCustomWindowBar()
    return self.profile.showCustomWindowBar ~= false
end

function ProfileManager:SetCILevel(level)
    if level == 90 or level == 95 or level == 99 then
        self.profile.ciLevel = level
        self:NotifyChange()
    end
end

function ProfileManager:GetCILevel()
    return self.profile.ciLevel or 95
end

ProfileManager.BOOTSTRAP_PRESETS = {
    LOW    = { resamples = 100,  cacheTTL = 4.0, label = "Low CPU" },
    MEDIUM = { resamples = 400,  cacheTTL = 1.5, label = "Medium CPU" },
    HIGH   = { resamples = 1200, cacheTTL = 0.5, label = "Heavy CPU" },
}

function ProfileManager:GetBootstrapConfig()
    if not self.profile.bootstrap then
        self.profile.bootstrap = { enabled = false, preset = "MEDIUM", resamples = 400, cacheTTL = 1.5 }
    end
    return self.profile.bootstrap
end

function ProfileManager:SetBootstrapEnabled(enabled)
    local b = self:GetBootstrapConfig()
    b.enabled = enabled and true or false
    self:NotifyChange()
end

function ProfileManager:SetBootstrapPreset(presetKey)
    local p = ProfileManager.BOOTSTRAP_PRESETS[presetKey]
    if not p then return false end
    local b = self:GetBootstrapConfig()
    b.preset = presetKey
    b.resamples = p.resamples
    b.cacheTTL = p.cacheTTL
    self:NotifyChange()
    return true
end

function ProfileManager:SetBootstrapParams(resamples, cacheTTL)
    local b = self:GetBootstrapConfig()
    if resamples then b.resamples = math.max(50, math.min(3000, math.floor(resamples))) end
    if cacheTTL then b.cacheTTL = math.max(0.5, math.min(10.0, cacheTTL)) end
    b.preset = "CUSTOM"
    self:NotifyChange()
end

function ProfileManager:ResolveMetricShowCI(metricSlot)
    if metricSlot and metricSlot.showCI == "on" then return true end
    if metricSlot and metricSlot.showCI == "off" then return false end
    return self:GetShowCI()
end

function ProfileManager:AddPanel(name, layout)
    local base = "panel_" .. tostring(time and time() or math.random(1000, 9999)) .. "_" .. tostring(math.random(100, 999))
    local id = base
    local suffix = 1
    while self.profile.panels[id] do
        suffix = suffix + 1
        id = base .. "_" .. tostring(suffix)
    end
    local isFloating = (layout == "FLOATING")
    self.profile.panels[id] = {
        name = name or ("Custom Panel " .. tostring(math.random(1, 99))),
        enabled = true,
        layout = layout or "HORIZONTAL",
        gridCols = 2,
        anchor = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = 0, y = 0 },
        style = {
            font = "Friz Quadrata",
            fontSize = 12,
            fontFlags = isFloating and "THICKOUTLINE" or "OUTLINE",
            bgColor = isFloating and { 0, 0, 0, 0 } or { 0.05, 0.06, 0.09, 0.75 },
            borderColor = isFloating and { 0, 0, 0, 0 } or { 0.25, 0.25, 0.35, 0.85 },
            borderSize = isFloating and 0 or 1,
            padding = 6,
            spacing = 10,
            scale = 1.0,
            strata = "MEDIUM",
        },
        visibility = { mode = "ALWAYS", fadeAlpha = 0.25 },
        metrics = {
            { id = "move.speed_pct", timeframe = "live", label = "SPD", showCI = "inherit", colorMode = "dynamic" },
        },
    }
    self:NotifyChange()
    return id
end

function ProfileManager:DeletePanel(panelId)
    if self.profile.panels[panelId] then
        self.profile.panels[panelId] = nil
        self:NotifyChange()
        return true
    end
    return false
end

function ProfileManager:RenamePanel(panelId, newName)
    local panels = self.profile and self.profile.panels
    local panel = panelId and panels and panels[panelId]
    if not panel then
        return false, "Panel not found"
    end
    local trimmed = type(newName) == "string" and newName:match("^%s*(.-)%s*$") or ""
    if trimmed == "" then
        return false, "Panel name cannot be empty"
    end
    if trimmed == panel.name then
        return true, trimmed
    end
    panel.name = trimmed
    self:NotifyChange()
    return true, trimmed
end

function ProfileManager:DuplicatePanel(panelId)
    local panels = self.profile and self.profile.panels
    local src = panelId and panels and panels[panelId]
    if not src then return nil end
    local base = "panel_" .. tostring(time and time() or math.random(1000, 9999)) .. "_" .. tostring(math.random(100, 999))
    local id = base
    local suffix = 1
    while panels[id] do
        suffix = suffix + 1
        id = base .. "_" .. tostring(suffix)
    end
    local copy = deepCopy(src)
    copy.name = (src.name or panelId) .. " (Copy)"
    copy.anchor = copy.anchor or { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = 0, y = 0 }
    copy.anchor.x = (copy.anchor.x or 0) + 20
    copy.anchor.y = (copy.anchor.y or 0) - 20
    panels[id] = copy
    self:NotifyChange()
    return id
end

function ProfileManager:ResetPanelPosition(panelId)
    local panels = self.profile and self.profile.panels
    local panel = panelId and panels and panels[panelId]
    if not panel then return false end
    panel.anchor = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = 0, y = 0 }
    self:NotifyChange()
    return true
end

function ProfileManager:ExportActiveProfile()
    return ESFN.Serializer.Export(self.profile)
end

local function sanitizeProfile(tbl)
    if tbl.locked == nil then tbl.locked = true end
    if tbl.snapToGrid == nil then tbl.snapToGrid = true end
    tbl.gridSize = tbl.gridSize or 8
    if tbl.showCI == nil then tbl.showCI = true end
    if tbl.showCustomWindowBar == nil then tbl.showCustomWindowBar = true end
    tbl.ciLevel = (tbl.ciLevel == 90 or tbl.ciLevel == 95 or tbl.ciLevel == 99) and tbl.ciLevel or 95
    if type(tbl.bootstrap) ~= "table" then
        tbl.bootstrap = { enabled = false, preset = "MEDIUM", resamples = 400, cacheTTL = 1.5 }
    end
    for _, p in pairs(tbl.panels) do
        if type(p) == "table" then
            if p.enabled == nil then p.enabled = true end
            p.layout = p.layout or "HORIZONTAL"
            p.gridCols = p.gridCols or 2
            if type(p.anchor) ~= "table" then
                p.anchor = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", x = 0, y = 0 }
            end
            if type(p.style) ~= "table" then p.style = {} end
            p.style.font = p.style.font or "Friz Quadrata"
            p.style.fontSize = p.style.fontSize or 12
            p.style.fontFlags = p.style.fontFlags or "OUTLINE"
            p.style.padding = p.style.padding or 6
            p.style.spacing = p.style.spacing or 10
            p.style.scale = p.style.scale or 1.0
            p.style.strata = p.style.strata or "MEDIUM"
            if type(p.visibility) ~= "table" then
                p.visibility = { mode = "ALWAYS", fadeAlpha = 0.25 }
            end
            if type(p.metrics) ~= "table" then p.metrics = {} end
        end
    end
end

function ProfileManager:ValidateImport(encoded)
    local tbl, err = ESFN.Serializer.Import(encoded)
    if not tbl then return false, err end
    if type(tbl.panels) ~= "table" then
        return false, "Imported data does not contain valid panels"
    end
    return true
end

function ProfileManager:ImportProfile(encoded, targetName)
    local tbl, err = ESFN.Serializer.Import(encoded)
    if not tbl then return false, err end
    if type(tbl.panels) ~= "table" then
        return false, "Imported data does not contain valid panels"
    end
    sanitizeProfile(tbl)
    local db = ESFN.DataStore.globalDB
    local baseName = (targetName and targetName ~= "") and targetName or ("Imported_" .. tostring(time and time() or 1))
    local name = baseName
    local idx = 1
    while db.profiles[name] do
        idx = idx + 1
        name = baseName .. "_" .. tostring(idx)
    end
    db.profiles[name] = tbl
    self:SwitchProfile(name)
    return true, name
end

return ProfileManager
