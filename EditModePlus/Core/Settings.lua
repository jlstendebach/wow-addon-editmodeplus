-- Settings (Core): the saved settings, the only code that reads or writes
-- EditModePlusDB (docs/architecture.md, rule 4).
--
-- Settings are kept per Edit Mode layout ("profile"): profiles[key].entries
-- [path] = entry, an entry holding only the fields that were changed. While
-- Edit Mode is open, edits are staged: they preview live, and Edit Mode's
-- Save or Revert decides whether they stick (EditModeWatcher.lua). Every
-- change is sent as SettingsChanged; Frames.lua applies it.

local ADDON_NAME, ns = ...
local EditModePlus = ns.EditModePlus
local L = EditModePlus.L
local Events = EditModePlus.Events

local Settings = {}
EditModePlus.Settings = Settings

-- The fields an entry can hold. Features add their own (AddField).
local FIELDS = { "visibility", "alpha", "strata", "level", "layer", "sublevel" }

local db                 -- EditModePlusDB once loaded
local profileKey         -- key of the active layout's profile
local staged             -- edited copy of the active profile's entries, or nil
local editMode = false   -- Edit Mode is open
local EMPTY = {}

-- A feature's own setting (Raid groups' groupsPerLine), saved, staged and
-- compared like the rest.
function Settings.AddField(name)
    for _, field in ipairs(FIELDS) do
        if field == name then return end
    end
    FIELDS[#FIELDS + 1] = name
end

function Settings.CopyEntries(entries)
    local copy = {}
    for path, e in pairs(entries or EMPTY) do
        local c = {}
        for k, v in pairs(e) do c[k] = v end
        copy[path] = c
    end
    return copy
end
local CopyEntries = Settings.CopyEntries

local function SameEntry(a, b)
    a, b = a or EMPTY, b or EMPTY
    for _, k in ipairs(FIELDS) do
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
    for _, k in ipairs(FIELDS) do
        if e[k] ~= nil then return false end
    end
    return true
end

-- News for the rest of the addon (Events.lua; docs/architecture.md, "Events").
-- The settings in effect changed: one object's (path), or all of them (nil).
local function Changed(path)
    Events.Send("SettingsChanged", path)
end

---------------------------------------------------------------------------
-- Profiles (one per Edit Mode layout) and staging
---------------------------------------------------------------------------

local function Committed()
    local profile = profileKey and db and db.profiles[profileKey]
    return profile and profile.entries or EMPTY
end

-- Whether the saved settings have loaded (ADDON_LOADED).
function Settings.IsLoaded()
    return db ~= nil
end

-- The entries currently in effect: staged edits if any, else saved ones.
function Settings.GetEntries()
    return staged or Committed()
end

function Settings.GetEntry(path)
    return Settings.GetEntries()[path]
end

-- A layout's saved entries (not the staged ones), or nil.
function Settings.EntriesOf(key)
    local profile = key and db and db.profiles[key]
    return profile and profile.entries
end

function Settings.GetProfileKey()
    return profileKey
end

function Settings.HasUnsavedChanges()
    return staged ~= nil and not SameEntries(staged, Committed())
end

function Settings.IsEditMode()
    return editMode
end

-- Edit Mode opened or closed: edits are staged while it's open. Returns
-- whether that changed.
function Settings.SetEditMode(active)
    active = active and true or false
    if editMode == active then return false end
    editMode = active
    return true
end

local function EnsureProfile(key, seed)
    local profile = db.profiles[key]
    if not profile then
        profile = { entries = CopyEntries(seed) }
        db.profiles[key] = profile
    end
    return profile
end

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

function Settings.CommitStaged()
    if not staged then return end
    if profileKey then
        EnsureProfile(profileKey).entries = staged
    end
    staged = nil
    Changed()
end

function Settings.DiscardStaged()
    if not staged then return end
    staged = nil
    Changed()
end

-- Switches to another layout's settings, creating them if needed.
function Settings.SetProfile(key)
    if not db or key == nil or key == profileKey then return end
    if Settings.HasUnsavedChanges() then
        EditModePlus.Print(L.LAYOUT_CHANGED_UNSAVED)
    end
    staged = nil
    EnsureProfile(key)
    profileKey = key
    Changed()
end

function Settings.CopyProfile(fromEntries, toKey)
    if not db or not toKey then return end
    db.profiles[toKey] = { entries = CopyEntries(fromEntries) }
    if toKey == profileKey then
        staged = nil
        Changed()
    end
end

function Settings.RenameProfile(fromKey, toKey)
    if not db or not fromKey or not toKey or fromKey == toKey then return end
    if db.profiles[fromKey] then
        db.profiles[toKey] = db.profiles[fromKey]
        db.profiles[fromKey] = nil
    end
    if profileKey == fromKey then profileKey = toKey end
    Changed()
end

function Settings.DeleteProfile(key)
    if not db or not key then return end
    db.profiles[key] = nil
end

---------------------------------------------------------------------------
-- Editing
---------------------------------------------------------------------------

function Settings.GetSortedPaths()
    local paths = {}
    for path in pairs(Settings.GetEntries()) do paths[#paths + 1] = path end
    table.sort(paths, function(a, b) return a:lower() < b:lower() end)
    return paths
end

-- Sets one field (nil clears it). An entry with nothing set is removed.
function Settings.Set(path, key, value)
    local entries = WritableEntries()
    if not entries then
        EditModePlus.Print(L.NOT_READY)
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
    Changed(path)
    if EditModePlus.Frames.GetStatus(path) == "pending" then
        EditModePlus.Print(L.LOCKED_IN_COMBAT)
    end
end

function Settings.Clear(path)
    local entries = WritableEntries()
    if not entries or not entries[path] then return end
    entries[path] = nil
    Changed(path)
end

-- Puts one object's staged settings back to what's saved.
function Settings.RevertPath(path)
    if not staged then return end
    local saved = Committed()[path]
    if saved then
        local copy = {}
        for k, v in pairs(saved) do copy[k] = v end
        staged[path] = copy
    else
        staged[path] = nil
    end
    Changed(path)
end

-- Removes one field from an object's settings in every layout, saved or
-- staged. Returns the value the active layout had (or any layout's, if the
-- active one had none), or nil if none had it.
function Settings.DropField(path, field)
    if not db then return nil end
    local found
    local function Drop(entries)
        local e = entries and entries[path]
        if not e or e[field] == nil then return end
        if found == nil then found = e[field] end
        e[field] = nil
        if IsEmptyEntry(e) then entries[path] = nil end
    end
    Drop(staged)
    Drop(Committed())
    for _, profile in pairs(db.profiles) do Drop(profile.entries) end
    if found ~= nil then Changed(path) end
    return found
end

-- Every object with settings in any layout, saved or staged.
function Settings.AllPaths()
    local seen, paths = {}, {}
    local function Add(entries)
        for path in pairs(entries or EMPTY) do
            if not seen[path] then seen[path] = true; paths[#paths + 1] = path end
        end
    end
    Add(staged)
    for _, profile in pairs(db and db.profiles or EMPTY) do Add(profile.entries) end
    table.sort(paths)
    return paths
end

function Settings.ClearAll()
    local entries = WritableEntries()
    if not entries then return end
    for path in pairs(entries) do entries[path] = nil end
    Changed()
end

-- /emp debug
function Settings.IsDebug()
    return db and db.debug and true or false
end

function Settings.ToggleDebug()
    if not db then return nil end
    db.debug = not db.debug
    return db.debug
end

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            EditModePlusDB = EditModePlusDB or {}
            db = EditModePlusDB
            db.profiles = db.profiles or {}
            db.version = 1
        end
    elseif event == "PLAYER_LOGIN" then
        C_Timer.After(5, function()
            -- No Edit Mode layout after 5 seconds: fall back to one set of settings.
            if not profileKey then Settings.SetProfile("default") end
        end)
    end
end)
