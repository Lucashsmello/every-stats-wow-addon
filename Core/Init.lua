local addonName, ESFN = ...
_G.EverythingStatsForNerds = ESFN
_G.ESFN = ESFN

ESFN.name = addonName or "EverythingStatsForNerds"
ESFN.version = "1.0.0"
ESFN.debug = false

_G.BINDING_HEADER_ESFN = "Everything Stats For Nerds"
_G.BINDING_NAME_ESFN_TOGGLE_CUSTOM_WINDOW = (ESFN.L and ESFN.L["BINDING_TOGGLE_CUSTOM_WINDOW"]) or "Start / Stop Custom Time Window"
_G.BINDING_NAME_ESFN_TOGGLE_SESSION_PIN = (ESFN.L and ESFN.L["BINDING_TOGGLE_SESSION_PIN"]) or "Toggle Pinned Session Mode"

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

ESFN.BUTTON_STYLES = {
    default = {
        bg = { 0.12, 0.14, 0.20, 0.95 },
        border = { 0.28, 0.35, 0.45, 0.90 },
        hoverBg = { 0.17, 0.21, 0.30, 0.98 },
        hoverBorder = { 0.00, 0.85, 1.00, 1.00 },
        pressBg = { 0.08, 0.11, 0.17, 1.00 },
        text = { 0.90, 0.92, 0.96, 1.00 },
    },
    selected = {
        bg = { 0.07, 0.22, 0.32, 0.98 },
        border = { 0.00, 0.85, 1.00, 1.00 },
        hoverBg = { 0.10, 0.28, 0.40, 1.00 },
        hoverBorder = { 0.28, 0.94, 1.00, 1.00 },
        pressBg = { 0.05, 0.18, 0.26, 1.00 },
        text = { 1.00, 1.00, 1.00, 1.00 },
        accent = { 0.00, 0.88, 1.00, 1.00 },
    },
    selected_gold = {
        bg = { 0.26, 0.20, 0.06, 0.98 },
        border = { 1.00, 0.82, 0.20, 1.00 },
        hoverBg = { 0.33, 0.26, 0.09, 1.00 },
        hoverBorder = { 1.00, 0.90, 0.40, 1.00 },
        pressBg = { 0.20, 0.15, 0.04, 1.00 },
        text = { 1.00, 0.92, 0.65, 1.00 },
        accent = { 1.00, 0.82, 0.20, 1.00 },
    },
    positive = {
        bg = { 0.07, 0.22, 0.14, 0.96 },
        border = { 0.18, 0.78, 0.42, 0.95 },
        hoverBg = { 0.10, 0.28, 0.18, 1.00 },
        hoverBorder = { 0.30, 0.95, 0.55, 1.00 },
        pressBg = { 0.05, 0.17, 0.11, 1.00 },
        text = { 0.65, 1.00, 0.75, 1.00 },
    },
    negative = {
        bg = { 0.22, 0.09, 0.10, 0.95 },
        border = { 0.72, 0.28, 0.28, 0.90 },
        hoverBg = { 0.29, 0.12, 0.13, 0.98 },
        hoverBorder = { 0.95, 0.40, 0.40, 1.00 },
        pressBg = { 0.17, 0.07, 0.08, 1.00 },
        text = { 1.00, 0.68, 0.68, 1.00 },
    },
    danger = {
        bg = { 0.22, 0.08, 0.09, 0.95 },
        border = { 0.85, 0.30, 0.25, 0.95 },
        hoverBg = { 0.32, 0.11, 0.12, 1.00 },
        hoverBorder = { 1.00, 0.42, 0.36, 1.00 },
        pressBg = { 0.16, 0.06, 0.07, 1.00 },
        text = { 1.00, 0.78, 0.76, 1.00 },
    },
    added = {
        bg = { 0.09, 0.16, 0.14, 0.92 },
        border = { 0.22, 0.46, 0.36, 0.85 },
        hoverBg = { 0.13, 0.23, 0.20, 0.98 },
        hoverBorder = { 0.25, 0.85, 0.58, 1.00 },
        pressBg = { 0.07, 0.13, 0.11, 1.00 },
        text = { 0.78, 0.92, 0.85, 1.00 },
    },
    primary = {
        bg = { 0.08, 0.20, 0.28, 0.96 },
        border = { 0.00, 0.85, 1.00, 1.00 },
        hoverBg = { 0.12, 0.27, 0.37, 1.00 },
        hoverBorder = { 0.30, 0.95, 1.00, 1.00 },
        pressBg = { 0.06, 0.15, 0.22, 1.00 },
        text = { 1.00, 1.00, 1.00, 1.00 },
    },
}

function ESFN.ApplyButtonVisuals(btn)
    if not btn then return end
    local st = ESFN.BUTTON_STYLES[btn._styleName or "default"] or ESFN.BUTTON_STYLES.default
    local disabled = (btn.IsEnabled and not btn:IsEnabled()) or false
    local bg = st.bg
    local bc = st.border
    if not disabled then
        if btn._isPressed then
            bg = st.pressBg or st.bg
            bc = st.hoverBorder or st.border
        elseif btn._isHovered then
            bg = st.hoverBg or st.bg
            bc = st.hoverBorder or st.border
        end
    end
    if btn.SetBackdropColor and bg then
        btn:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    end
    if btn.SetBackdropBorderColor and bc then
        btn:SetBackdropBorderColor(bc[1], bc[2], bc[3], bc[4])
    end
    if btn.fs and btn.fs.SetTextColor and st.text then
        btn.fs:SetTextColor(st.text[1], st.text[2], st.text[3], st.text[4])
    end
    if btn._accentBar then
        if st.accent and btn._showAccentBar then
            btn._accentBar:SetColorTexture(st.accent[1], st.accent[2], st.accent[3], st.accent[4])
            btn._accentBar:Show()
        else
            btn._accentBar:Hide()
        end
    end
end

function ESFN.SetButtonStyle(btn, styleName)
    if not btn then return end
    btn._styleName = styleName or "default"
    ESFN.ApplyButtonVisuals(btn)
end

function ESFN.SetButtonEnabled(btn, enabled, disabledAlpha)
    if not btn then return end
    if enabled then
        if btn.Enable then btn:Enable() end
        btn:SetAlpha(1.0)
    else
        btn._isHovered = false
        btn._isPressed = false
        if btn.Disable then btn:Disable() end
        btn:SetAlpha(disabledAlpha or 0.35)
    end
    ESFN.ApplyButtonVisuals(btn)
end

function ESFN.CreateStyledButton(parent, label, w, h, onClick, opts)
    opts = opts or {}
    local b = ESFN.CreateBackdropFrame("Button", nil, parent)
    b:SetSize(w, h)
    b._styleName = opts.style or "default"
    b._isHovered = false
    b._isPressed = false
    b._showAccentBar = opts.accentBar == true

    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    end

    if b._showAccentBar then
        local bar = b:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(3)
        bar:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
        bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
        bar:Hide()
        b._accentBar = bar
    end

    b.fs = b:CreateFontString(nil, "OVERLAY", opts.font or "GameFontNormalSmall")
    local align = opts.align or "CENTER"
    local padLeft = opts.padLeft or (b._showAccentBar and 8 or 6)
    b._textAlign = align
    b._textPadLeft = padLeft
    if align == "LEFT" then
        b.fs:SetPoint("LEFT", b, "LEFT", padLeft, 0)
        b.fs:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        b.fs:SetJustifyH("LEFT")
        if b.fs.SetWordWrap then b.fs:SetWordWrap(false) end
    else
        b.fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    end
    b.fs:SetText(label or "")

    if onClick then
        b:SetScript("OnClick", onClick)
    end
    b:SetScript("OnEnter", function(self)
        if self.IsEnabled and not self:IsEnabled() then return end
        self._isHovered = true
        ESFN.ApplyButtonVisuals(self)
    end)
    b:SetScript("OnLeave", function(self)
        self._isHovered = false
        self._isPressed = false
        if self.fs then
            self.fs:ClearAllPoints()
            if self._textAlign == "LEFT" then
                self.fs:SetPoint("LEFT", self, "LEFT", self._textPadLeft, 0)
                self.fs:SetPoint("RIGHT", self, "RIGHT", -6, 0)
            else
                self.fs:SetPoint("CENTER", self, "CENTER", 0, 0)
            end
        end
        ESFN.ApplyButtonVisuals(self)
    end)
    b:SetScript("OnMouseDown", function(self)
        if self.IsEnabled and not self:IsEnabled() then return end
        self._isPressed = true
        if self.fs then
            self.fs:ClearAllPoints()
            if self._textAlign == "LEFT" then
                self.fs:SetPoint("LEFT", self, "LEFT", self._textPadLeft, -1)
                self.fs:SetPoint("RIGHT", self, "RIGHT", -6, -1)
            else
                self.fs:SetPoint("CENTER", self, "CENTER", 0, -1)
            end
        end
        ESFN.ApplyButtonVisuals(self)
    end)
    b:SetScript("OnMouseUp", function(self)
        self._isPressed = false
        if self.fs then
            self.fs:ClearAllPoints()
            if self._textAlign == "LEFT" then
                self.fs:SetPoint("LEFT", self, "LEFT", self._textPadLeft, 0)
                self.fs:SetPoint("RIGHT", self, "RIGHT", -6, 0)
            else
                self.fs:SetPoint("CENTER", self, "CENTER", 0, 0)
            end
        end
        ESFN.ApplyButtonVisuals(self)
    end)

    ESFN.ApplyButtonVisuals(b)
    return b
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
        self:Print("  |cffffd100/esfn inspect [metricId]|r — Open the Raw Data & CI Metric Inspector")
        self:Print("  |cffffd100/esfn config|r — Open Panel & Metric Customization")
        self:Print("  |cffffd100/esfn unlock|r / |cffffd100lock|r — Toggle HUD Edit Mode")
        self:Print("  |cffffd100/esfn ci [toggle|90|95|99]|r — Toggle or set Confidence Interval level")
        self:Print("  |cffffd100/esfn bootstrap [on|off|low|medium|heavy]|r — Toggle & tune Bootstrap CI")
        self:Print("  |cffffd100/esfn track <Item Name> <Drop%>|r — Pin a drop odds target")
        self:Print("  |cffffd100/esfn window [start|stop|reset|save|toggle|bar]|r — Control custom time window")
        self:Print("  |cffffd100/esfn pin [on|off]|r — Toggle Pinned Session (persist across logouts, playtime only)")
        self:Print("  |cffffd100/esfn reset [name]|r — Archive (optional name) & reset current session")
        self:Print("  |cffffd100/esfn selftest|r — Run built-in statistical & serializer unit tests")
    elseif cmd == "stats" or cmd == "dashboard" then
        if self.Dashboard then self.Dashboard:Toggle() end
    elseif cmd == "inspect" then
        if self.MetricInspector then
            local metricId = rest ~= "" and rest:match("^(%S+)") or nil
            self.MetricInspector:Open(metricId)
        end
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
    elseif cmd == "window" or cmd == "win" then
        local sub, subRest = rest:match("^(%S+)%s*(.-)$")
        local arg = sub and sub:lower() or ""
        if arg == "start" then
            if self.DataStore then
                self.DataStore:StartCustomWindow()
                self:Print(self.L["WINDOW_STARTED_MSG"])
            end
        elseif arg == "stop" then
            if self.DataStore then
                self.DataStore:StopCustomWindow()
                local st = self.DataStore:GetCustomWindowState()
                self:Print(string.format(self.L["WINDOW_STOPPED_MSG"], self.Formatter and self.Formatter.Duration(st.elapsed) or tostring(math.floor(st.elapsed or 0)) .. "s"))
            end
        elseif arg == "reset" or arg == "clear" then
            if self.DataStore then
                self.DataStore:ResetCustomWindow()
                self:Print(self.L["WINDOW_RESET_MSG"])
            end
        elseif arg == "save" or arg == "archive" then
            if self.DataStore then
                local saveName = (subRest and subRest ~= "") and subRest or nil
                local entry = self.DataStore:ArchiveCustomWindow(saveName)
                if entry then
                    local label = entry.name or (entry.date .. " " .. entry.time)
                    self:Print(string.format(self.L["CUSTOM_ARCHIVED_MSG"], label))
                    if self.Dashboard then self.Dashboard:Refresh() end
                else
                    self:Print(self.L["CUSTOM_ARCHIVE_EMPTY_MSG"])
                end
            end
        elseif arg == "bar" then
            if self.ProfileManager then
                local nextShow = not self.ProfileManager:GetShowCustomWindowBar()
                self.ProfileManager:SetShowCustomWindowBar(nextShow)
                self:Print(string.format(self.L["WINDOW_BAR_TOGGLED_MSG"], nextShow and "|cff00ff00SHOWN|r" or "|cffff4444HIDDEN|r"))
            end
        else
            if self.DataStore then
                local active = self.DataStore:ToggleCustomWindow()
                if active then
                    self:Print(self.L["WINDOW_STARTED_MSG"])
                else
                    local st = self.DataStore:GetCustomWindowState()
                    self:Print(string.format(self.L["WINDOW_STOPPED_MSG"], self.Formatter and self.Formatter.Duration(st.elapsed) or tostring(math.floor(st.elapsed or 0)) .. "s"))
                end
            end
        end
    elseif cmd == "pin" or cmd == "persist" then
        if self.DataStore then
            local arg = rest:lower()
            local pinned
            if arg == "on" or arg == "1" or arg == "true" then
                pinned = self.DataStore:SetSessionPinned(true)
            elseif arg == "off" or arg == "0" or arg == "false" then
                pinned = self.DataStore:SetSessionPinned(false)
            else
                pinned = self.DataStore:ToggleSessionPinned()
            end
            self:Print(pinned and self.L["SESSION_PINNED_ON_MSG"] or self.L["SESSION_PINNED_OFF_MSG"])
        end
    elseif cmd == "reset" then
        if self.DataStore then
            local saveName = (rest and rest ~= "") and rest or nil
            local entry = self.DataStore:ResetSession({ name = saveName })
            if entry then
                local label = entry.name or (entry.date .. " " .. entry.time)
                self:Print(string.format(self.L["SESSION_ARCHIVED_MSG"], label))
            else
                self:Print(self.L["SESSION_RESET_MSG"])
            end
            if self.Dashboard then self.Dashboard:Refresh() end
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
