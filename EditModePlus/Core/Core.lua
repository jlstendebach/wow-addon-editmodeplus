-- Edit Mode Plus core: what every part of the addon shares. The in-game text
-- (L), the version, chat messages, and a few helpers. The rest of Core is
-- Events.lua (the events bus), Paths.lua (naming frames), Settings.lua (the
-- saved settings), Frames.lua (applying them) and EditModeWatcher.lua
-- (following Edit Mode).

local ADDON_NAME, ns = ...

-- The addon's table, private to its files (each gets it from ns): no global,
-- so no other addon or macro can reach into it (docs/architecture.md, rule
-- 5). The only globals are what the game needs by name: the saved variables
-- and named frames.
local EditModePlus = {}
ns.EditModePlus = EditModePlus

-- The text shown in game, in one place (CLAUDE.md, "Text"). Every string here
-- is used somewhere; a test checks.
EditModePlus.L = {
    -- Everywhere
    ADDON_NAME = "Edit Mode Plus",

    -- Saving and applying
    LAYOUT_CHANGED_UNSAVED = "Unsaved Edit Mode Plus changes were discarded because the layout changed.",
    NOT_READY = "Settings aren't ready yet. Try again in a moment.",
    LOCKED_IN_COMBAT = "That frame is locked during combat. The change will finish applying when combat ends.",

    -- The settings block
    DEFAULT = "Default",
    HIDDEN = "Hidden",
    ALWAYS_SHOWN = "Always shown",
    DEFAULT_IS = "Default (%s)",
    VISIBILITY = "Visibility",
    OPACITY = "Opacity",
    STRATA = "Strata",
    FRAME_LEVEL = "Frame level",
    WRAP_GROUPS = "Wrap groups",
    OFF = "Off",
    WRAP_AFTER_ONE = "After 1 group",
    NOT_A_SYSTEM_DROPPED = "Edit Mode Plus now only changes what Edit Mode can select, so its settings for %s were removed.",
    OWN_SETTING_DROPPED = "Edit Mode has its own %s for %s, so Edit Mode Plus's (%s) was removed. Set it in Edit Mode instead.",
    HINT_STRATA = "Strata decides what draws on top. Frame level only orders frames within the same strata.",
    HINT_WRAP_NEEDS_GROUPS = "|cffffd100Wrap groups only applies when Groups is set to a Separate Groups option.|r",
    HINT_WRAP_PENDING = "|cffffd100The raid changed during combat. Groups wrap again when combat ends.|r",
    RAID_DRIVER_STOPPED = "Raid groups couldn't be re-wrapped during combat, so until your next /reload they'll re-wrap when combat ends.",
    HINT_WRAP_ROW = "Groups %d and up start a new row.",
    HINT_GHOST_HIDDEN = "|cffffd100Hidden. Shown at %d%% while Edit Mode is open so you can find it.|r",
    HINT_GHOST_FAINT = "|cffffd100Shown at %d%% while Edit Mode is open so you can find it.|r",
    HINT_NOT_LOADED = "|cffff8040Not loaded right now. Settings apply as soon as it appears.|r",
    HINT_LOCKED = "|cffffd100Locked during combat. Changes apply when combat ends.|r",
    WRAP_AFTER = "After %d groups",
    HINT_WRAP_COLUMN = "Groups %d and up start a new column.",

    -- The Edit Mode panel
    RESET_TO_DEFAULT = "Reset to Blizzard default",
    NO_STABLE_NAME = "This element has no stable name, so Edit Mode Plus can't save settings for it.",
    UNSAVED_ON_EXIT = "You have unsaved Edit Mode Plus changes.",
    SAVE = "Save",
    DISCARD = "Discard",
}

EditModePlus.STRATA = {
    "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG",
    "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP",
}
EditModePlus.MIN_LEVEL = 0
EditModePlus.MAX_LEVEL = 10000
-- How visible a "Hidden" object is while Edit Mode is open, so it can still
-- be found and selected.
EditModePlus.GHOST_ALPHA = 0.3

-- The version comes from the .toc so it only lives in one place.
local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local okVersion, version = pcall(getMetadata, ADDON_NAME, "Version")
EditModePlus.VERSION = okVersion and type(version) == "string" and version or nil

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------

function EditModePlus.Print(msg)
    print("|cff66ccff" .. EditModePlus.L.ADDON_NAME .. "|r: " .. tostring(msg))
end

-- Midnight-era clients can return "secret" values that addons may display but
-- not compare. Treat those as unknown.
function EditModePlus.Readable(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local Readable = EditModePlus.Readable

-- Calls obj:method(...) without ever raising; returns up to two readable values.
function EditModePlus.SafeCall(obj, method, ...)
    if type(obj) ~= "table" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, obj, ...)
    if not ok then return nil end
    return Readable(a), Readable(b)
end
