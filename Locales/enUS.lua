local _, ESFN = ...
ESFN.L = ESFN.L or {}

local L = setmetatable(ESFN.L, {
    __index = function(t, k)
        return k
    end,
})

L["ADDON_NAME"] = "Everything Stats For Nerds"
L["ADDON_SHORT"] = "ESFN"
L["LOADED_MSG"] = "|cff00d4ffEverything Stats For Nerds|r v%s loaded. Type |cffffd100/esfn|r for commands."

-- Categories
L["CAT_MOVEMENT"] = "Movement & World"
L["CAT_LEVELING"] = "Leveling, Grinding & Economy"
L["CAT_LUCK"] = "Luck & Probabilities"
L["CAT_COMBAT"] = "Combat, Spells & Records"

-- Timeframes
L["TF_LIVE"] = "Live"
L["TF_ROLLING5M"] = "5m Rolling"
L["TF_ROLLING15M"] = "15m Rolling"
L["TF_ROLLING60M"] = "60m Rolling"
L["TF_SESSION"] = "Session"
L["TF_CUSTOM"] = "Custom Window"
L["TF_ALLTIME"] = "All-Time"

-- Luck Tiers
L["TIER_BLESSED"] = "Blessed"
L["TIER_LUCKY"] = "Lucky"
L["TIER_AVERAGE"] = "Average"
L["TIER_UNLUCKY"] = "Unlucky"
L["TIER_CURSED"] = "Cursed"
L["TIER_WARMING"] = "Warming Up"

-- UI & Commands
L["UNLOCKED_MSG"] = "Edit Mode |cff00ff00UNLOCKED|r — drag panels to move, right-click a panel to configure it, |cffffd100/esfn lock|r when done."
L["LOCKED_MSG"] = "Edit Mode |cffff4444LOCKED|r."
L["SESSION_RESET_MSG"] = "Session statistics have been reset."
L["CI_TOGGLED_MSG"] = "Confidence Intervals (%d%% CI) are now %s."
L["TRACK_ADDED_MSG"] = "Now tracking drop odds for |cffffd100%s|r at |cff00ff00%.2f%%|r expected drop rate."
L["TRACK_USAGE_MSG"] = "Usage: /esfn track <Item Name> <DropRatePercent>  (e.g. /esfn track Linen Cloth 35)"
L["PRESET_MODAL_TITLE"] = "Apply Preset: |cff00d4ff%s|r"
L["PRESET_MODAL_BODY"] = "Overwriting will replace all panels and metrics in profile |cffffd100%s|r.\n\nCreate a new profile to keep your current layout untouched, or overwrite with an automatic Undo backup."
L["PRESET_BTN_NEW"] = "Create New Profile"
L["PRESET_BTN_OVERWRITE"] = "Overwrite Current"
L["PRESET_BTN_CANCEL"] = "Cancel"
L["PRESET_APPLIED_MSG"] = "Applied preset |cff00ff00%s|r to |cffffd100%s|r (click Undo to restore previous layout)."
L["PRESET_CREATED_MSG"] = "Created new profile |cff00ff00%s|r from preset |cffffd100%s|r."
L["PROFILE_UNDO_MSG"] = "Restored previous profile: |cff00ff00%s|r."
L["WINDOW_STARTED_MSG"] = "Custom time window |cff00ff00STARTED|r."
L["WINDOW_STOPPED_MSG"] = "Custom time window |cffffd100STOPPED|r (recorded %s)."
L["WINDOW_RESET_MSG"] = "Custom time window has been |cffff4444RESET|r."
L["WINDOW_BAR_TOGGLED_MSG"] = "Custom Window HUD Bar: %s."
L["BINDING_TOGGLE_CUSTOM_WINDOW"] = "Start / Stop Custom Time Window"
L["BADGE_MODE_LABEL"] = "Badge: %s"
L["BADGE_MODE_AUTO"] = "Auto"
L["BADGE_MODE_ALWAYS"] = "Always"
L["BADGE_MODE_OFF"] = "Off"
L["BADGE_MODE_TIP_TITLE"] = "Window Badge Tags"
L["BADGE_MODE_TIP_BODY"] = "Auto: Show [L]/[5m]/[S]/etc. only when the same metric appears multiple times with different windows.\nAlways: Show on every metric.\nOff: Hide slot badges.\nDuring Shift/Alt/Window-Bar overrides, slot badges hide and a single panel badge shows instead."
