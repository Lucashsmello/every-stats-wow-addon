local _, ESFN = ...

local EventBus = {}
ESFN.EventBus = EventBus

local frame = CreateFrame and CreateFrame("Frame", "ESFN_EventBusFrame") or nil
local listeners = {}
local tickers = {}
local initialized = false
local pcall = pcall

function EventBus:RegisterEvent(event, handler)
    -- WoW Forever 1.60.1 (12.0 engine) blocks COMBAT_LOG_EVENT_UNFILTERED for addons.
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then return end
    if not listeners[event] then
        listeners[event] = {}
        if frame then
            pcall(frame.RegisterEvent, frame, event)
        end
    end
    table.insert(listeners[event], handler)
end

function EventBus:RegisterUnitEvent(event, unit1, unit2, handler)
    if type(unit2) == "function" then
        handler = unit2
        unit2 = nil
    end
    if not CreateFrame then return end
    local uf = CreateFrame("Frame")
    if unit2 then
        pcall(uf.RegisterUnitEvent, uf, event, unit1, unit2)
    else
        pcall(uf.RegisterUnitEvent, uf, event, unit1)
    end
    uf:SetScript("OnEvent", function(_, ev, ...)
        local ok, err = pcall(handler, ...)
        if not ok and ESFN.Print then
            ESFN:Print("|cffff4444UnitEvent error (" .. tostring(ev) .. "):|r " .. tostring(err))
        end
    end)
end

function EventBus:Fire(event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and ESFN.Print then
            ESFN:Print("|cffff4444Event error (" .. tostring(event) .. "):|r " .. tostring(err))
        end
    end
end

function EventBus:RegisterTicker(interval, handler, name)
    local t = {
        interval = interval or 0.5,
        elapsed = 0,
        handler = handler,
        name = name or "ticker",
    }
    tickers[#tickers + 1] = t
    return t
end

function EventBus:SetTickerInterval(name, interval)
    if not name or not interval or interval <= 0 then return end
    for i = 1, #tickers do
        local t = tickers[i]
        if t.name == name and t.interval ~= interval then
            t.interval = interval
        end
    end
end

if frame then
    frame:SetScript("OnEvent", function(_, event, ...)
        EventBus:Fire(event, ...)
    end)

    frame:SetScript("OnUpdate", function(_, dt)
        if not initialized then return end
        for i = 1, #tickers do
            local t = tickers[i]
            t.elapsed = t.elapsed + dt
            if t.elapsed >= t.interval then
                local step = t.elapsed
                t.elapsed = 0
                local ok, err = pcall(t.handler, step)
                if not ok and ESFN.Print then
                    ESFN:Print("|cffff4444Ticker error (" .. t.name .. "):|r " .. tostring(err))
                end
            end
        end
    end)

    EventBus:RegisterEvent("PLAYER_LOGIN", function()
        ESFN:DetectLSM()
        ESFN:RegisterSlashCommands()
        if ESFN.DataStore then ESFN.DataStore:Init() end
        if ESFN.ProfileManager then ESFN.ProfileManager:Init() end
        if ESFN.MovementEngine then ESFN.MovementEngine:Init() end
        if ESFN.LevelingEconomyEngine then ESFN.LevelingEconomyEngine:Init() end
        if ESFN.LuckEngine then ESFN.LuckEngine:Init() end
        if ESFN.CombatEngine then ESFN.CombatEngine:Init() end
        if ESFN.PvPEngine then ESFN.PvPEngine:Init() end
        if ESFN.ProfessionsEngine then ESFN.ProfessionsEngine:Init() end
        if ESFN.SocialQuirkyEngine then ESFN.SocialQuirkyEngine:Init() end
        if ESFN.DataStore and ESFN.DataStore.RestoreRunningState then ESFN.DataStore:RestoreRunningState() end
        if ESFN.PanelManager then ESFN.PanelManager:Init() end
        if ESFN.Dashboard then ESFN.Dashboard:Init() end
        if ESFN.MetricInspector then ESFN.MetricInspector:Init() end
        if ESFN.OptionsFrame then ESFN.OptionsFrame:Init() end
        initialized = true
        ESFN:Print(string.format(ESFN.L["LOADED_MSG"], ESFN.version))
    end)

    EventBus:RegisterEvent("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
        if ESFN.DataStore then
            ESFN.DataStore:OnEnteringWorld(isInitialLogin, isReloadingUi)
        end
    end)

    EventBus:RegisterEvent("PLAYER_LOGOUT", function()
        if ESFN.DataStore then
            ESFN.DataStore:SaveSessionTimestamp()
        end
    end)
end
