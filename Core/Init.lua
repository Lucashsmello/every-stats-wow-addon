local addonName, ESFN = ...
_G.EverythingStatsForNerds = ESFN
_G.ESFN = ESFN

ESFN.name = addonName or "EverythingStatsForNerds"
ESFN.version = "1.0.0"
ESFN.debug = false

-- Safe WoW 12.0 / Forever 16001 secret-value guards
function ESFN.IsSecret(value)
    return _G.issecretvalue ~= nil and _G.issecretvalue(value) == true
end

function ESFN.SafeNumber(value, fallback)
    if value == nil or ESFN.IsSecret(value) or type(value) ~= "number" then
        return fallback or 0
    end
    return value
end

function ESFN.SafeString(value, fallback)
    if value == nil or ESFN.IsSecret(value) or type(value) ~= "string" then
        return fallback or ""
    end
    return value
end

function ESFN.SafeBool(value, fallback)
    if value == nil or ESFN.IsSecret(value) or type(value) ~= "boolean" then
        return fallback or false
    end
    return value
end

-- Safe WoW API compatibility wrappers (WoW Forever 1.60.1 / Interface 16001)
function ESFN.GetSpellName(spellID)
    if not spellID then return nil end
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(spellID)
    elseif GetSpellInfo then
        local name = GetSpellInfo(spellID)
        return name
    end
    return tostring(spellID)
end

function ESFN.GetItemInfoSafe(item)
    if not item then return nil end
    if C_Item and C_Item.GetItemInfo then
        return C_Item.GetItemInfo(item)
    elseif GetItemInfo then
        return GetItemInfo(item)
    end
    return nil
end

function ESFN.CreateBackdropFrame(frameType, name, parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    return CreateFrame(frameType or "Frame", name, parent or UIParent, template)
end

-- Soft LibSharedMedia-3.0 detection (zero required dependencies)
ESFN.LSM = nil
function ESFN:DetectLSM()
    if LibStub then
        local ok, lsm = pcall(LibStub, "LibSharedMedia-3.0", true)
        if ok and lsm then
            self.LSM = lsm
        end
    end
    return self.LSM
end

ESFN.BUILTIN_FONTS = {
    ["Friz Quadrata"] = "Fonts\\FRIZQT__.TTF",
    ["Arial Narrow"] = "Fonts\\ARIALN.TTF",
    ["Morpheus"] = "Fonts\\MORPHEUS.TTF",
    ["Skurri"] = "Fonts\\skurri.ttf",
}

function ESFN:ResolveFont(fontKey)
    if not fontKey or fontKey == "" then
        return "Fonts\\FRIZQT__.TTF"
    end
    if self.BUILTIN_FONTS[fontKey] then
        return self.BUILTIN_FONTS[fontKey]
    end
    if self.LSM then
        local path = self.LSM:Fetch("font", fontKey, true)
        if path then return path end
    end
    if string.find(fontKey, "\\") or string.find(fontKey, "/") then
        return fontKey
    end
    return "Fonts\\FRIZQT__.TTF"
end

function ESFN:GetAvailableFonts()
    local list = {}
    local seen = {}
    for name in pairs(self.BUILTIN_FONTS) do
        table.insert(list, name)
        seen[name] = true
    end
    if self.LSM then
        local lsmFonts = self.LSM:List("font")
        if lsmFonts then
            for _, name in ipairs(lsmFonts) do
                if not seen[name] then
                    table.insert(list, name)
                    seen[name] = true
                end
            end
        end
    end
    table.sort(list)
    return list
end

function ESFN:Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff00d4ff[ESFN]|r " .. tostring(msg))
    else
        print("[ESFN] " .. tostring(msg))
    end
end

function ESFN:GetPlayerKey()
    local name = UnitName and UnitName("player") or "Unknown"
    local realm = GetRealmName and GetRealmName() or "Forever"
    return name .. "-" .. realm
end

-- Slash command registration
function ESFN:RegisterSlashCommands()
    SLASH_EVERYTHINGSTATSFORNERDS1 = "/esfn"
    SLASH_EVERYTHINGSTATSFORNERDS2 = "/nerds"
    SlashCmdList["EVERYTHINGSTATSFORNERDS"] = function(msg)
        ESFN:HandleSlashCommand(msg or "")
    end
end

function ESFN:HandleSlashCommand(raw)
    local msg = raw:match("^%s*(.-)%s*$") or ""
    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""

    if cmd == "" or cmd == "help" then
        self:Print("Commands:")
        self:Print("  |cffffd100/esfn stats|r — Open the Nerd Dashboard")
        self:Print("  |cffffd100/esfn config|r — Open Panel & Metric Customization")
        self:Print("  |cffffd100/esfn unlock|r / |cffffd100lock|r — Toggle HUD Edit Mode")
        self:Print("  |cffffd100/esfn ci [toggle|90|95|99]|r — Toggle or set Confidence Interval level")
        self:Print("  |cffffd100/esfn bootstrap [on|off|low|medium|heavy]|r — Toggle & tune Bootstrap CI")
        self:Print("  |cffffd100/esfn track <Item Name> <Drop%>|r — Pin a drop odds target")
        self:Print("  |cffffd100/esfn reset|r — Reset current session stats")
        self:Print("  |cffffd100/esfn selftest|r — Run built-in statistical & serializer unit tests")
    elseif cmd == "stats" or cmd == "dashboard" then
        if self.Dashboard then self.Dashboard:Toggle() end
    elseif cmd == "config" or cmd == "options" then
        if self.OptionsFrame then self.OptionsFrame:Toggle() end
    elseif cmd == "unlock" or cmd == "edit" then
        if self.ProfileManager then
            self.ProfileManager:SetLocked(false)
            self:Print(self.L["UNLOCKED_MSG"])
        end
    elseif cmd == "lock" then
        if self.ProfileManager then
            self.ProfileManager:SetLocked(true)
            self:Print(self.L["LOCKED_MSG"])
        end
    elseif cmd == "ci" then
        local arg = rest:lower()
        if arg == "90" or arg == "95" or arg == "99" then
            self.ProfileManager:SetCILevel(tonumber(arg))
            self.ProfileManager:SetShowCI(true)
        elseif arg == "on" then
            self.ProfileManager:SetShowCI(true)
        elseif arg == "off" then
            self.ProfileManager:SetShowCI(false)
        else
            self.ProfileManager:SetShowCI(not self.ProfileManager:GetShowCI())
        end
        local state = self.ProfileManager:GetShowCI() and "|cff00ff00ON|r" or "|cffff4444OFF|r"
        self:Print(string.format(self.L["CI_TOGGLED_MSG"], self.ProfileManager:GetCILevel(), state))
    elseif cmd == "bootstrap" then
        local pm = self.ProfileManager
        local arg = rest:lower()
        if arg == "on" then
            pm:SetBootstrapEnabled(true)
        elseif arg == "off" then
            pm:SetBootstrapEnabled(false)
        elseif arg == "low" or arg == "medium" or arg == "heavy" or arg == "high" then
            local key = (arg == "heavy" and "HIGH") or arg:upper()
            pm:SetBootstrapEnabled(true)
            pm:SetBootstrapPreset(key)
        else
            pm:SetBootstrapEnabled(not pm:GetBootstrapConfig().enabled)
        end
        local b = pm:GetBootstrapConfig()
        self:Print(string.format("Bootstrap CI: %s (Preset: %s, B=%d, TTL=%.1fs)",
            b.enabled and "|cff00ff00ON|r" or "|cffff4444OFF|r", b.preset, b.resamples, b.cacheTTL))
    elseif cmd == "track" then
        local itemName, pctStr = rest:match("^(.-)%s+([%d%.]+)%%?$")
        if itemName and itemName ~= "" and pctStr then
            itemName = itemName:gsub('^"', ''):gsub('"$', '')
            local pct = tonumber(pctStr)
            if pct and pct > 0 and pct <= 100 then
                if self.LuckEngine then
                    self.LuckEngine:TrackDropTarget(itemName, pct / 100)
                    self:Print(string.format(self.L["TRACK_ADDED_MSG"], itemName, pct))
                    return
                end
            end
        end
        self:Print(self.L["TRACK_USAGE_MSG"])
    elseif cmd == "reset" then
        if self.DataStore then
            self.DataStore:ResetSession()
            self:Print(self.L["SESSION_RESET_MSG"])
        end
    elseif cmd == "selftest" or cmd == "test" then
        if self.SelfTest then
            self.SelfTest:RunAll()
        end
    elseif cmd == "minimap" then
        local db = self.DataStore and self.DataStore.globalDB
        if db then
            db.minimap = db.minimap or { hide = false, angle = 220 }
            db.minimap.hide = not db.minimap.hide
            if self.OptionsFrame then self.OptionsFrame:UpdateMinimapButton() end
            self:Print("Minimap button: " .. (db.minimap.hide and "|cffff4444HIDDEN|r" or "|cff00ff00SHOWN|r"))
        end
    elseif cmd == "debugcrit" then
        self.debugCrit = not self.debugCrit
        self:Print("Crit debug logging: " .. (self.debugCrit and "|cff00ff00ON|r" or "|cffff4444OFF|r"))
    else
        self:Print("Unknown command: " .. cmd .. ". Type |cffffd100/esfn help|r.")
    end
end
