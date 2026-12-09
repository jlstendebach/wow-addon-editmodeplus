-- Edit Mode Plus core: what every part of the addon shares. The in-game text
-- (L), the version, chat messages, and a few helpers. The rest of Core is
-- Events.lua (the events bus), Paths.lua (naming frames), Settings.lua (the
-- saved settings), Frames.lua (applying them) and EditModeWatcher.lua
-- (following Edit Mode).

local ADDON_NAME, ns = ...

-- The addon's table, private to its files (each gets it from ns): no global,
-- so no other addon or macro can reach into it (docs/architecture.md, rule
-- 5). The only globals are what the game needs by name: the saved variables,
-- the slash command, the addon compartment function and named frames.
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
    DRAW_LAYER = "Draw layer",
    SUBLEVEL = "Sublevel",
    WRAP_GROUPS = "Wrap groups",
    OFF = "Off",
    WRAP_AFTER_ONE = "After 1 group",
    EDIT_PARENT = "Edit its parent frame",
    PARENT_UNNAMED = "Its parent frame has no stable name, so it can't be saved.",
    AND = " and ",
    HINT_OWN_SETTING = "|cffffd100Edit Mode already has %s for this. Reset it here and use Edit Mode's instead.|r",
    HINT_STRATA = "Strata decides what draws on top. Frame level only orders frames within the same strata.",
    HINT_WRAP_NEEDS_GROUPS = "|cffffd100Wrap groups only applies when Groups is set to a Separate Groups option.|r",
    HINT_WRAP_PENDING = "|cffffd100The raid changed during combat. Groups wrap again when combat ends.|r",
    RAID_DRIVER_STOPPED = "Raid groups couldn't be re-wrapped during combat, so until your next /reload they'll re-wrap when combat ends.",
    HINT_WRAP_ROW = "Groups %d and up start a new row.",
    HINT_LAYER = "Draw layer only orders this texture within its own frame. To move it behind other frames, edit its parent frame's strata.",
    HINT_GHOST_HIDDEN = "|cffffd100Hidden. Shown at %d%% while Edit Mode is open so you can find it.|r",
    HINT_GHOST_FAINT = "|cffffd100Shown at %d%% while Edit Mode is open so you can find it.|r",
    HINT_NOT_LOADED = "|cffff8040Not loaded right now. Settings apply as soon as it appears.|r",
    HINT_LOCKED = "|cffffd100Locked during combat. Changes apply when combat ends.|r",
    WRAP_AFTER = "After %d groups",
    HINT_WRAP_COLUMN = "Groups %d and up start a new column.",

    -- The Edit Mode panel and bar
    RESET_TO_DEFAULT = "Reset to Blizzard default",
    NO_STABLE_NAME = "This element has no stable name, so Edit Mode Plus can't save settings for it.",
    ALL_CHANGES = "All changes",
    PICK_ANY_FRAME = "Pick any frame",
    UNSAVED_ON_EXIT = "You have unsaved Edit Mode Plus changes.",
    SAVE = "Save",
    DISCARD = "Discard",

    -- The picker
    PICK_FRAME_DEPTH = "%s · strata %s · level %s",
    PICK_REGION_DEPTH = "%s · layer %s %s",
    PICK_UNNAMED = "|cffff6666%s (no stable name, can't be saved)|r",
    PICK_HELP = "|cffaaaaaa%d of %d here · wheel to cycle · click to choose|r",
    PICK_NOTHING = "|cffaaaaaaNothing to pick here|r",
    PICK_CANCEL = "|cffaaaaaaRight-click or Esc to cancel|r",
    PICKED_UNNAMED = "That object has no stable name, so its settings couldn't be found again after a reload. Try the wheel to pick its parent instead.",
    PICK_IN_COMBAT = "Picking is disabled during combat.",
    NOT_ON_SCREEN = "That isn't visible on screen right now.",
    PICK_STOPPED_COMBAT = "Picking stopped because you entered combat.",
    UNNAMED = "unnamed",

    -- The overview window
    VERSION_SHORT = "v%s",
    PICK_A_FRAME = "Pick a frame",
    EDIT = "Edit",
    TYPE_A_NAME = "or type a frame name, e.g. Minimap",
    NOT_FOUND = "Couldn't find a frame or texture named '%s'. Names are case-sensitive.",
    NO_CHANGES = "No changes in this layout yet.\nPick a frame, or select one in Edit Mode.",
    SUMMARY_HIDDEN = "hidden",
    SUMMARY_SHOWN = "always shown",
    SUMMARY_LEVEL = "level %d",
    SUMMARY_SUBLEVEL = "sub %d",
    SUMMARY_WRAP = "wrap after %d",
    SUMMARY_NOT_LOADED = "|cffff8040not loaded|r",
    SUMMARY_AFTER_COMBAT = "|cffffd000after combat|r",
    SELECT_A_CHANGE = "Select a change to edit it.",
    SHOW_ME = "Show me",
    RESET = "Reset",
    RESET_ALL = "Reset all",
    RESET_ALL_CONFIRM = "Remove every Edit Mode Plus change in this layout?",
    COUNT_SCROLL = "%d-%d of %d (scroll for more)",
    COUNT = "%d changed",
    LAYOUT = "Layout: %s",
    UNSAVED = "|cffffd100unsaved, use Save in Edit Mode|r",
    FOOTER_EDIT_MODE = "Changes here are saved with Edit Mode's Save button.",
    FOOTER_COMBAT = "Action bars and other protected frames only change out of combat.",
    DEBUG_ON = "Debug messages on.",
    VERSION_LONG = "Version %s",
    OPTIONS_BLURB = "Open Edit Mode and select anything to change its visibility, opacity and draw order.\n/emp lists every change in the current layout.",
    OPEN = "Open Edit Mode Plus",
    DEBUG_OFF = "Debug messages off.",
}

EditModePlus.STRATA = {
    "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG",
    "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP",
}
EditModePlus.LAYERS = { "BACKGROUND", "BORDER", "ARTWORK", "OVERLAY", "HIGHLIGHT" }
EditModePlus.MIN_LEVEL = 0
EditModePlus.MAX_LEVEL = 10000
EditModePlus.MIN_SUBLEVEL = -8
EditModePlus.MAX_SUBLEVEL = 7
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

-- Shown only with /emp debug on.
function EditModePlus.Debug(msg)
    if EditModePlus.Settings.IsDebug() then EditModePlus.Print("|cff999999" .. tostring(msg) .. "|r") end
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
