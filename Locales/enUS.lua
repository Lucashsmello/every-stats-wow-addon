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

-- Pinned Session & Saved Session Archive
L["BINDING_TOGGLE_SESSION_PIN"] = "Toggle Pinned Session Mode"
L["SESSION_PINNED_ON_MSG"] = "Pinned Session |cff00ff00ON|r — session persists across logouts using online playtime only until you Archive & Reset it."
L["SESSION_PINNED_OFF_MSG"] = "Pinned Session |cffffd100OFF|r — current session stays active for this login and will auto-reset after >5m offline."
L["SESSION_ARCHIVED_MSG"] = "Session archived to History (|cffffd100%s|r) and reset."
L["SESSION_DISCARDED_MSG"] = "Session statistics cleared without archiving."
L["CUSTOM_ARCHIVED_MSG"] = "Custom Window archived to History (|cffffd100%s|r)."
L["CUSTOM_ARCHIVE_EMPTY_MSG"] = "Custom Window has no recorded data to archive."
L["PIN_SESSION_BTN"] = "Pin Session"
L["PINNED_SESSION_BTN"] = "Pinned"
L["PIN_SESSION_TIP_TITLE"] = "Pinned Session Mode"
L["PIN_SESSION_TIP_ON"] = "Status: |cff00ff00PINNED|r\nSession persists across logouts using online playtime only (offline time is excluded).\nClick to unpin (keeps current session until next >5m logout)."
L["PIN_SESSION_TIP_OFF"] = "Status: |cffaaaaaaAUTO-RESET|r\nClick to pin this session across logouts using online playtime only until you Archive & Reset it."
L["ARCHIVE_MODAL_TITLE"] = "Archive & Reset Session"
L["ARCHIVE_MODAL_TITLE_PINNED"] = "Archive & Reset Pinned Session"
L["ARCHIVE_MODAL_NAME_LABEL"] = "Session Name (optional):"
L["ARCHIVE_MODAL_BTN_ARCHIVE"] = "Archive & Reset"
L["ARCHIVE_MODAL_BTN_DISCARD"] = "Discard"
L["SAVE_CUSTOM_MODAL_TITLE"] = "Save Custom Window to History"
L["SAVE_CUSTOM_MODAL_BODY"] = "Save a full snapshot of your Custom Window recording so you can browse all Dashboard tabs for it later in History."
L["SAVE_CUSTOM_BTN_SAVE"] = "Save Snapshot"
L["SAVE_CUSTOM_BTN_SAVE_RESET"] = "Save & Reset"
L["HISTORY_FILTER_ALL"] = "All"
L["HISTORY_FILTER_SAVED"] = "Saved"
L["HISTORY_FILTER_AUTO"] = "Auto"
L["HISTORY_BACK_TO_LIVE"] = "Back to Live"
L["HISTORY_VIEWING_PREFIX"] = "Viewing Archive:"
L["HISTORY_RENAME_TITLE"] = "Rename Archived Session"
L["HISTORY_RENAME_BODY"] = "Enter a name for this saved session (named sessions are protected from auto-eviction):"
