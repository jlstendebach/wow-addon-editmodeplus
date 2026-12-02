-- EditModePlus core: saved settings, applying them to frames/regions, and keeping
-- them applied when Blizzard's own code changes things back.
--
-- Every tracked object is identified by a "path": a global name followed by
-- parentKey steps, e.g. "MainActionBar.EndCaps.LeftEndCap". Paths survive
-- reloads because they never depend on table addresses.
--
-- Settings are kept per Edit Mode layout ("profile"). While Edit Mode is open,
-- edits are staged: they preview live, and Edit Mode's Save or Revert decides
-- whether they stick (see EditMode.lua).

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
    HINT_STRATA = "Strata decides what draws on top. Frame level only orders frames within the same strata.",
    HINT_WRAP_NEEDS_GROUPS = "|cffffd100Wrap groups only applies when Groups is set to a Separate Groups option.|r",
    HINT_WRAP_PENDING = "|cffffd100The raid changed during combat. Groups wrap again when combat ends.|r",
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
EditModePlus.MIN_LEVEL, EditModePlus.MAX_LEVEL = 0, 10000
EditModePlus.MIN_SUBLEVEL, EditModePlus.MAX_SUBLEVEL = -8, 7
-- How visible a "Hidden" object is while Edit Mode is open, so it can still
-- be found and selected.
EditModePlus.GHOST_ALPHA = 0.3
-- groupsPerLine is used by RaidGroups.lua for the raid frame container.
EditModePlus.FIELDS = { "visibility", "alpha", "strata", "level", "layer", "sublevel", "groupsPerLine" }

local db                 -- EditModePlusDB once loaded
local loggedIn = false
local profileKey         -- key of the active layout's profile
local staged             -- edited copy of the active profile's entries, or nil
local editMode = false   -- Edit Mode is open
local pending = {}       -- path -> true while waiting for combat to end
local state = {}         -- object -> { orig = {}, touched = {} }
local pathOf = {}        -- object -> path
local hooked = {}        -- object -> true once hooks are installed
local busy = {}          -- object -> true while EditModePlus itself is changing it
local EMPTY = {}

-- The version comes from the .toc so it only lives in one place.
do
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, version = pcall(getMetadata, ADDON_NAME, "Version")
    EditModePlus.VERSION = ok and type(version) == "string" and version or nil
end

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------

function EditModePlus.Print(msg)
    print("|cff66ccff" .. EditModePlus.L.ADDON_NAME .. "|r: " .. tostring(msg))
end

function EditModePlus.Debug(msg)
    if db and db.debug then EditModePlus.Print("|cff999999" .. tostring(msg) .. "|r") end
end

-- Midnight-era clients can return "secret" values that addons may display but
-- not compare. Treat those as unknown.
local function Readable(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
EditModePlus.Readable = Readable

-- Calls obj:method(...) without ever raising; returns up to two readable values.
local function SafeCall(obj, method, ...)
    if type(obj) ~= "table" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, obj, ...)
    if not ok then return nil end
    return Readable(a), Readable(b)
end
EditModePlus.SafeCall = SafeCall

-- Calls a setter while marking the object busy so our own hooks ignore it.
local function Do(obj, method, ...)
    local fn = obj[method]
    if type(fn) ~= "function" then return false end
    busy[obj] = true
    local ok, err = pcall(fn, obj, ...)
    busy[obj] = nil
    if not ok then EditModePlus.Debug(method .. " failed: " .. tostring(err)) end
    return ok
end

-- The widget's own built-in method, skipping Lua replacements on the object.
-- Edit Mode systems replace Hide/SetShown with Lua versions that also break
-- snapped frames apart; running those from an addon would do that (and taint
-- Edit Mode), so hiding and showing always goes through the built-in method.
local function RawMethod(obj, method)
    local mt = getmetatable(obj)
    local index = mt and mt.__index
    if type(index) == "table" and type(index[method]) == "function" then
        return index[method]
    end
    return obj[method]
end

local function DoRaw(obj, method, ...)
    local fn = RawMethod(obj, method)
    if type(fn) ~= "function" then return false end
    busy[obj] = true
    local ok, err = pcall(fn, obj, ...)
    busy[obj] = nil
    if not ok then EditModePlus.Debug(method .. " failed: " .. tostring(err)) end
    return ok
end

local function CopyEntries(entries)
    local copy = {}
    for path, e in pairs(entries or EMPTY) do
        local c = {}
        for k, v in pairs(e) do c[k] = v end
        copy[path] = c
    end
    return copy
end
EditModePlus.CopyEntries = CopyEntries

local function SameEntry(a, b)
    a, b = a or EMPTY, b or EMPTY
    for _, k in ipairs(EditModePlus.FIELDS) do
        if a[k] ~= b[k] then return false end
    end
    return true
end

local function SameEntries(a, b)
    a, b = a or EMPTY, b or EMPTY
    for path, e in pairs(a) do
        if not SameEntry(e, b[path]) then return false end
    end
    for path, e in pairs(b) do
        if not SameEntry(e, a[path]) then return false end
    end
    return true
end

local function IsEmptyEntry(e)
    for _, k in ipairs(EditModePlus.FIELDS) do
        if e[k] ~= nil then return false end
    end
    return true
end

-- News for the rest of the addon (Events.lua; docs/architecture.md, "Events").
-- The settings in effect changed: one object's (path), or all of them (nil).
local function Changed(path)
    EditModePlus.Events.Send("SettingsChanged", path)
end

---------------------------------------------------------------------------
-- Identifying objects
---------------------------------------------------------------------------

-- "frame" for anything with a strata, "region" for textures and font strings.
function EditModePlus.GetKind(obj)
    if type(obj) ~= "table" then return nil end
    if type(obj.SetFrameStrata) == "function" then return "frame" end
    if type(obj.SetDrawLayer) == "function" then return "region" end
    return nil
end

function EditModePlus.Resolve(path)
    if type(path) ~= "string" or path == "" then return nil end
    local obj
    for part in path:gmatch("[^%.]+") do
        if obj == nil then
            obj = _G[part]
        else
            if type(obj) ~= "table" then return nil end
            local nextObj = rawget(obj, part)
            if nextObj == nil and tonumber(part) then
                nextObj = rawget(obj, tonumber(part))
            end
            obj = nextObj
        end
        if obj == nil then return nil end
    end
    if EditModePlus.GetKind(obj) then return obj end
    return nil
end

function EditModePlus.GetParentOf(obj)
    return SafeCall(obj, "GetParent")
end

local function FindKey(parent, child)
    if type(parent) ~= "table" then return nil end
    local key = SafeCall(child, "GetParentKey")
    if type(key) == "string" and rawget(parent, key) == child then return key end
    for k, v in pairs(parent) do
        if v == child then
            if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
            if type(k) == "number" then return tostring(k) end
        end
    end
    return nil
end

-- Returns a stable path for obj, or nil if it has no name we can find again.
function EditModePlus.GetPath(obj)
    if type(obj) ~= "table" or SafeCall(obj, "IsForbidden") then return nil end
    if pathOf[obj] then return pathOf[obj] end

    local debugName = SafeCall(obj, "GetDebugName")
    if type(debugName) == "string" and EditModePlus.Resolve(debugName) == obj then
        return debugName
    end

    local parts, cur = {}, obj
    for _ = 1, 25 do
        local name = SafeCall(cur, "GetName")
        if type(name) == "string" and not name:find("%.") and _G[name] == cur then
            table.insert(parts, 1, name)
            local path = table.concat(parts, ".")
            if EditModePlus.Resolve(path) == obj then return path end
            return nil
        end
        local parent = EditModePlus.GetParentOf(cur)
        local key = parent and FindKey(parent, cur)
        if not key then return nil end
        table.insert(parts, 1, key)
        cur = parent
    end
    return nil
end

-- Live values for display. Uses the value Blizzard last set, not EditModePlus's
-- override, where EditModePlus has changed something.
function EditModePlus.Describe(obj)
    local s = state[obj]
    local orig = s and s.orig or EMPTY
    local touched = s and s.touched or EMPTY
    local d = {
        kind = EditModePlus.GetKind(obj),
        objectType = SafeCall(obj, "GetObjectType"),
        visible = SafeCall(obj, "IsVisible"),
    }
    if d.kind == "frame" then
        d.strata = touched.strata and orig.strata or SafeCall(obj, "GetFrameStrata")
        d.level = touched.level and orig.level or SafeCall(obj, "GetFrameLevel")
    elseif d.kind == "region" then
        if touched.layer then
            d.layer, d.sublevel = orig.layer, orig.sublevel
        else
            d.layer, d.sublevel = SafeCall(obj, "GetDrawLayer")
        end
    end
    d.alpha = touched.alpha and orig.alpha or SafeCall(obj, "GetAlpha")
    return d
end

---------------------------------------------------------------------------
-- Profiles (one per Edit Mode layout) and staging
---------------------------------------------------------------------------

local function Committed()
    local profile = profileKey and db and db.profiles[profileKey]
    return profile and profile.entries or EMPTY
end

-- The entries currently in effect: staged edits if any, else saved ones.
function EditModePlus.GetEntries()
    return staged or Committed()
end

function EditModePlus.GetEntry(path)
    return EditModePlus.GetEntries()[path]
end

function EditModePlus.GetProfileKey()
    return profileKey
end

function EditModePlus.HasUnsavedChanges()
    return staged ~= nil and not SameEntries(staged, Committed())
end

function EditModePlus.IsEditMode()
    return editMode
end

local function EnsureProfile(key, seed)
    local profile = db.profiles[key]
    if not profile then
        profile = { entries = CopyEntries(seed) }
        db.profiles[key] = profile
    end
    return profile
end
EditModePlus.EnsureProfile = EnsureProfile

-- Writes go to the staged copy while Edit Mode is open (or while unsaved
-- edits are waiting on a decision), otherwise straight to the profile.
local function WritableEntries()
    if editMode or staged then
        if not staged then staged = CopyEntries(Committed()) end
        return staged
    end
    if not profileKey then return nil end
    return EnsureProfile(profileKey).entries
end

local ApplyAll, ApplyEverything -- defined below

function EditModePlus.CommitStaged()
    if not staged then return end
    if profileKey then
        EnsureProfile(profileKey).entries = staged
    end
    staged = nil
    ApplyEverything()
    Changed()
end

function EditModePlus.DiscardStaged()
    if not staged then return end
    staged = nil
    ApplyEverything()
    Changed()
end

-- Switches to another layout's settings, creating them if needed.
function EditModePlus.SetProfile(key)
    if not db or key == nil or key == profileKey then return end
    if EditModePlus.HasUnsavedChanges() then
        EditModePlus.Print(EditModePlus.L.LAYOUT_CHANGED_UNSAVED)
    end
    staged = nil
    EnsureProfile(key)
    profileKey = key
    ApplyEverything()
    Changed()
end

function EditModePlus.CopyProfile(fromEntries, toKey)
    if not db or not toKey then return end
    db.profiles[toKey] = { entries = CopyEntries(fromEntries) }
    if toKey == profileKey then
        staged = nil
        ApplyEverything()
        Changed()
    end
end

function EditModePlus.RenameProfile(fromKey, toKey)
    if not db or not fromKey or not toKey or fromKey == toKey then return end
    if db.profiles[fromKey] then
        db.profiles[toKey] = db.profiles[fromKey]
        db.profiles[fromKey] = nil
    end
    if profileKey == fromKey then profileKey = toKey end
    Changed()
end

function EditModePlus.DeleteProfile(key)
    if not db or not key then return end
    db.profiles[key] = nil
end

---------------------------------------------------------------------------
-- Applying settings
---------------------------------------------------------------------------

local function GetState(obj)
    local s = state[obj]
    if not s then
        s = { orig = {}, touched = {} }
        state[obj] = s
    end
    return s
end

-- Showing, hiding or moving protected frames (action bars and friends) is
-- blocked in combat. Textures aren't protected.
local function IsLocked(obj)
    if not InCombatLockdown() then return false end
    if EditModePlus.GetKind(obj) ~= "frame" then return false end
    return SafeCall(obj, "IsProtected") and true or false
end

-- While Edit Mode is open, "Hidden" objects stay findable as a ghost.
local function WantsHidden(e)
    return e ~= nil and e.visibility == "hide" and not editMode
end

-- Hides an object Blizzard just showed (or tried to). Hidden objects keep
-- their parent: Blizzard code often calls methods on self:GetParent().
-- Protected frames can't be hidden in combat, so they go invisible instead
-- until combat ends.
local function EnforceHidden(obj)
    if not SafeCall(obj, "IsShown") then return end
    if IsLocked(obj) then
        local s = GetState(obj)
        if not s.touched.alpha then
            s.orig.alpha = SafeCall(obj, "GetAlpha") or 1
            s.touched.alpha = true
        end
        if SafeCall(obj, "GetAlpha") ~= 0 then Do(obj, "SetAlpha", 0) end
        if pathOf[obj] then pending[pathOf[obj]] = true end
    else
        DoRaw(obj, "Hide")
    end
end

local function ApplyVisibility(obj, s, e)
    if WantsHidden(e) then
        if not s.touched.hidden then
            -- Remember whether Blizzard had it shown, for when it's unhidden.
            s.orig.shown = SafeCall(obj, "IsShown") and true or false
            s.touched.hidden = true
        end
        EnforceHidden(obj)
    elseif s.touched.hidden then
        s.touched.hidden = nil
        if s.orig.shown and not SafeCall(obj, "IsShown") then DoRaw(obj, "Show") end
    end

    if e.visibility == "show" and not SafeCall(obj, "IsShown") then
        DoRaw(obj, "Show")
    end
end

-- EditModePlus's opacity multiplies whatever Blizzard sets, so Blizzard's own
-- opacity settings (unit frames, cast bar, etc.) keep working alongside it.
local function ApplyAlpha(obj, s, e)
    local factor = e.alpha or 1
    if editMode then
        -- Keep everything findable while Edit Mode is open.
        if e.visibility == "hide" then
            factor = EditModePlus.GHOST_ALPHA
        else
            factor = math.max(factor, EditModePlus.GHOST_ALPHA)
        end
    end
    if factor ~= 1 then
        if not s.touched.alpha then
            s.orig.alpha = SafeCall(obj, "GetAlpha") or 1
            s.touched.alpha = true
        end
        local want = (s.orig.alpha or 1) * factor
        local cur = SafeCall(obj, "GetAlpha")
        if not cur or math.abs(cur - want) > 0.004 then
            Do(obj, "SetAlpha", want)
        end
    elseif s.touched.alpha then
        Do(obj, "SetAlpha", s.orig.alpha or 1)
        s.touched.alpha = nil
    end
end

local function ApplyStrata(obj, s, e)
    if e.strata then
        if not s.touched.strata then
            s.orig.strata = SafeCall(obj, "GetFrameStrata")
            s.orig.fixedStrata = SafeCall(obj, "HasFixedFrameStrata")
            s.touched.strata = true
        end
        if SafeCall(obj, "GetFrameStrata") ~= e.strata then
            Do(obj, "SetFixedFrameStrata", false)
            Do(obj, "SetFrameStrata", e.strata)
        end
        -- Fixed strata stops a parent's strata change from overwriting ours.
        Do(obj, "SetFixedFrameStrata", true)
    elseif s.touched.strata then
        Do(obj, "SetFixedFrameStrata", false)
        if s.orig.strata then Do(obj, "SetFrameStrata", s.orig.strata) end
        Do(obj, "SetFixedFrameStrata", s.orig.fixedStrata and true or false)
        s.touched.strata = nil
    end
end

local function ApplyLevel(obj, s, e)
    if e.level then
        if not s.touched.level then
            s.orig.level = SafeCall(obj, "GetFrameLevel")
            s.orig.fixedLevel = SafeCall(obj, "HasFixedFrameLevel")
            s.touched.level = true
        end
        if SafeCall(obj, "GetFrameLevel") ~= e.level then
            Do(obj, "SetFixedFrameLevel", false)
            Do(obj, "SetFrameLevel", e.level)
        end
        Do(obj, "SetFixedFrameLevel", true)
    elseif s.touched.level then
        Do(obj, "SetFixedFrameLevel", false)
        if s.orig.level then Do(obj, "SetFrameLevel", s.orig.level) end
        Do(obj, "SetFixedFrameLevel", s.orig.fixedLevel and true or false)
        s.touched.level = nil
    end
end

local function ApplyLayer(obj, s, e)
    if e.layer or e.sublevel then
        if not s.touched.layer then
            s.orig.layer, s.orig.sublevel = SafeCall(obj, "GetDrawLayer")
            s.touched.layer = true
        end
        local layer = e.layer or s.orig.layer or "ARTWORK"
        local sublevel = e.sublevel or s.orig.sublevel or 0
        local curLayer, curSublevel = SafeCall(obj, "GetDrawLayer")
        if curLayer ~= layer or curSublevel ~= sublevel then
            Do(obj, "SetDrawLayer", layer, sublevel)
        end
    elseif s.touched.layer then
        if s.orig.layer then Do(obj, "SetDrawLayer", s.orig.layer, s.orig.sublevel or 0) end
        s.touched.layer = nil
    end
end

local Hook -- defined below

-- Applies (or, for an untracked path, undoes) settings. Returns a status:
-- "ok", "missing" (not created yet), "pending" (waiting on combat), "forbidden".
function EditModePlus.Apply(path)
    if not db then return "missing" end
    local obj = EditModePlus.Resolve(path)
    if not obj then return "missing" end
    if SafeCall(obj, "IsForbidden") then return "forbidden" end

    local e = EditModePlus.GetEntries()[path]
    if not e and not state[obj] then return "ok" end

    pathOf[obj] = path
    if e then Hook(obj) end

    if IsLocked(obj) then
        pending[path] = true
        -- Opacity isn't protected, so "Hidden" can still take effect now.
        if WantsHidden(e) then EnforceHidden(obj) end
        return "pending"
    end
    pending[path] = nil

    local kind = EditModePlus.GetKind(obj)
    local s = GetState(obj)
    e = e or EMPTY
    ApplyVisibility(obj, s, e)
    ApplyAlpha(obj, s, e)
    if kind == "frame" then
        ApplyStrata(obj, s, e)
        ApplyLevel(obj, s, e)
    else
        ApplyLayer(obj, s, e)
    end
    return "ok"
end

-- Re-applies everything in effect and undoes anything no longer in effect.
function ApplyEverything()
    if not db then return end
    local paths = {}
    for path in pairs(EditModePlus.GetEntries()) do paths[path] = true end
    for _, path in pairs(pathOf) do paths[path] = true end
    for path in pairs(paths) do EditModePlus.Apply(path) end
end

-- The same settings, applied again (another addon loaded, a loading screen,
-- Edit Mode opened): what's applied, waiting or missing may have changed.
function ApplyAll()
    if not db then return end
    ApplyEverything()
    EditModePlus.Events.Send("SettingsApplied")
end
EditModePlus.ApplyAll = ApplyAll

local function ApplyPending()
    local paths = {}
    for path in pairs(pending) do paths[#paths + 1] = path end
    for _, path in ipairs(paths) do EditModePlus.Apply(path) end
    if #paths > 0 then EditModePlus.Events.Send("SettingsApplied") end
end

function EditModePlus.SetEditMode(active)
    active = active and true or false
    if editMode == active then return end
    editMode = active
    ApplyAll()
end

---------------------------------------------------------------------------
-- Re-applying after outside changes
---------------------------------------------------------------------------

local function Reapply(obj)
    local path = pathOf[obj]
    if path and EditModePlus.GetEntries()[path] then EditModePlus.Apply(path) end
end

function Hook(obj)
    if hooked[obj] then return end
    hooked[obj] = true

    local function hook(method, fn)
        if type(obj[method]) == "function" then hooksecurefunc(obj, method, fn) end
    end

    -- Blizzard showing or hiding it. While it's hidden by us, this is what
    -- Blizzard wants, used when it's unhidden.
    local function onShownChanged(self, shown)
        if busy[self] then return end
        local s = state[self]
        if s and s.touched.hidden then s.orig.shown = shown and true or false end
        local e = EditModePlus.GetEntries()[pathOf[self] or ""]
        if not e then return end
        if shown and WantsHidden(e) then
            EnforceHidden(self)
        elseif not shown and e.visibility == "show" then
            Reapply(self)
        end
    end
    local function onShow(self) onShownChanged(self, true) end
    local function onHide(self) onShownChanged(self, false) end
    local function onSetShown(self, shown) onShownChanged(self, shown) end
    hook("Show", onShow)
    hook("Hide", onHide)
    hook("SetShown", onSetShown)
    -- Edit Mode systems keep the built-in methods under these names.
    hook("ShowBase", onShow)
    hook("HideBase", onHide)
    hook("SetShownBase", onSetShown)
    -- Catches every other way a frame becomes visible.
    if type(obj.HookScript) == "function" then
        obj:HookScript("OnShow", function(self)
            if busy[self] then return end
            local e = EditModePlus.GetEntries()[pathOf[self] or ""]
            if WantsHidden(e) then
                local s = state[self]
                if s and s.touched.hidden then s.orig.shown = true end
                EnforceHidden(self)
            end
        end)
    end

    hook("SetAlpha", function(self, alpha)
        if busy[self] then return end
        local s = state[self]
        if s and s.touched.alpha and Readable(alpha) then s.orig.alpha = alpha end
        Reapply(self)
    end)

    if EditModePlus.GetKind(obj) == "frame" then
        hook("SetFrameStrata", function(self, strata)
            if busy[self] then return end
            local s = state[self]
            if s and s.touched.strata and Readable(strata) then s.orig.strata = strata end
            Reapply(self)
        end)
        hook("SetFrameLevel", function(self, level)
            if busy[self] then return end
            local s = state[self]
            if s and s.touched.level and Readable(level) then s.orig.level = level end
            Reapply(self)
        end)
    else
        hook("SetDrawLayer", function(self, layer, sublevel)
            if busy[self] then return end
            local s = state[self]
            if s and s.touched.layer and Readable(layer) then
                s.orig.layer, s.orig.sublevel = layer, Readable(sublevel) or 0
            end
            Reapply(self)
        end)
    end
end

---------------------------------------------------------------------------
-- Public editing API (used by the UI)
---------------------------------------------------------------------------

function EditModePlus.GetStatus(path)
    if pending[path] then return "pending" end
    if not EditModePlus.Resolve(path) then return "missing" end
    return "ok"
end

function EditModePlus.GetSortedPaths()
    local paths = {}
    for path in pairs(EditModePlus.GetEntries()) do paths[#paths + 1] = path end
    table.sort(paths, function(a, b) return a:lower() < b:lower() end)
    return paths
end

-- Sets one field (nil clears it). An entry with nothing set is removed.
function EditModePlus.Set(path, key, value)
    local entries = WritableEntries()
    if not entries then
        EditModePlus.Print(EditModePlus.L.NOT_READY)
        return
    end
    local e = entries[path]
    if not e then
        if value == nil then return end
        e = {}
        entries[path] = e
    end
    e[key] = value
    if IsEmptyEntry(e) then entries[path] = nil end
    if EditModePlus.Apply(path) == "pending" then
        EditModePlus.Print(EditModePlus.L.LOCKED_IN_COMBAT)
    end
    Changed(path)
end

function EditModePlus.Clear(path)
    local entries = WritableEntries()
    if not entries or not entries[path] then return end
    entries[path] = nil
    EditModePlus.Apply(path)
    Changed(path)
end

-- Puts one object's staged settings back to what's saved.
function EditModePlus.RevertPath(path)
    if not staged then return end
    local saved = Committed()[path]
    if saved then
        local copy = {}
        for k, v in pairs(saved) do copy[k] = v end
        staged[path] = copy
    else
        staged[path] = nil
    end
    EditModePlus.Apply(path)
    Changed(path)
end

function EditModePlus.ClearAll()
    local entries = WritableEntries()
    if not entries then return end
    for path in pairs(entries) do entries[path] = nil end
    ApplyEverything()
    Changed()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")

local function Register(event)
    pcall(events.RegisterEvent, events, event)
end

Register("ADDON_LOADED")
Register("PLAYER_LOGIN")
Register("PLAYER_ENTERING_WORLD")
Register("PLAYER_REGEN_ENABLED")

local function LoadDB()
    EditModePlusDB = EditModePlusDB or {}
    db = EditModePlusDB
    db.profiles = db.profiles or {}
    db.version = 1
    EditModePlus.db = db
end

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            LoadDB()
        elseif loggedIn then
            -- Load-on-demand addons create frames late; catch them as they appear.
            ApplyAll()
        end
    elseif event == "PLAYER_LOGIN" then
        loggedIn = true
        ApplyAll()
        -- Some Blizzard frames finish setting themselves up a moment after login.
        C_Timer.After(1, ApplyAll)
        C_Timer.After(5, function()
            -- No Edit Mode layout after 5 seconds: fall back to one set of settings.
            if not profileKey then EditModePlus.SetProfile("default") end
            ApplyAll()
        end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(0, ApplyAll)
    elseif event == "PLAYER_REGEN_ENABLED" then
        ApplyPending()
    end
end)
