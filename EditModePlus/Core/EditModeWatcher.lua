-- Watching Edit Mode (Core): settings follow Edit Mode's layouts, Save and
-- Revert, and the rest of the addon hears when Edit Mode closes
-- (EditModeExited).
--
-- Everything here only reads Edit Mode's state and hooks it after the fact
-- (hooksecurefunc / HookScript). Nothing writes into Blizzard's frames or
-- tables, which keeps Edit Mode and the action bars free of taint. The one
-- thing done to Blizzard's UI is enabling Save and Revert All Changes, a
-- widget method, when only our settings changed.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local L = EditModePlus.L
local Paths = EditModePlus.Paths
local Settings = EditModePlus.Settings
local Frames = EditModePlus.Frames
local SafeCall = EditModePlus.SafeCall
local Events = EditModePlus.Events

local EditModeWatcher = {}
EditModePlus.EditModeWatcher = EditModeWatcher

local initialized = false
local copyFrom        -- entries to give a layout that's being created
local renameFromKey   -- profile key of a layout being renamed
local deleteKey       -- profile key of a layout being deleted

---------------------------------------------------------------------------
-- Layout identity
---------------------------------------------------------------------------

-- Profiles are keyed by layout type and name. Character layouts also carry
-- the character, since each character has its own set. Right after login the
-- realm's name can still be empty: then the key isn't known yet (nil), and the
-- layout is looked up again once it is.
function EditModeWatcher.LayoutKey(layoutType, layoutName)
    layoutName = tostring(EditModePlus.Readable(layoutName) or "?")
    local types = Enum and Enum.EditModeLayoutType
    if types then
        if layoutType == types.Character then
            local name, realm = EditModePlus.Readable(UnitName("player")), EditModePlus.Readable(GetRealmName())
            if not name or name == "" or not realm or realm == "" then return nil end
            return ("char:%s-%s:%s"):format(name, realm, layoutName)
        elseif layoutType == types.Account then
            return "account:" .. layoutName
        elseif layoutType == types.Preset then
            return "preset:" .. layoutName
        end
    end
    return ("layout:%s:%s"):format(tostring(layoutType), layoutName)
end

local function KeyForInfo(info)
    if type(info) ~= "table" then return nil end
    return EditModeWatcher.LayoutKey(info.layoutType, info.layoutName)
end

local function ActiveLayoutInfo()
    return EditModeManagerFrame and SafeCall(EditModeManagerFrame, "GetActiveLayoutInfo")
end

---------------------------------------------------------------------------
-- Edit Mode's own settings
---------------------------------------------------------------------------

-- Our fields that one of Edit Mode's own settings already does, by that
-- setting's name in its system's enum (Enum.EditMode<System>Setting). Every
-- such name in Forever's Edit Mode (build 71346): Opacity (unit frames,
-- buffs, the objective tracker, swing timer, cooldown viewers, personal
-- resource display), Transparency (damage meter, encounter events),
-- VisibleSetting, Visibility and Hidden. BackgroundTransparency only fades a
-- background, so it isn't one.
local OWN_SETTING_FIELDS = {
    Opacity = "alpha",
    Transparency = "alpha",
    VisibleSetting = "visibility",
    Visibility = "visibility",
    Hidden = "visibility",  -- the gryphons' (MainActionBarEndCap)
}

-- Which of our fields (field -> true) Edit Mode's own settings dialog already
-- offers for this frame: the settings it would show for it, as its dialog
-- decides (EditModeSystemSettingsDialogMixin:UpdateSettings).
function EditModeWatcher.OwnSettings(obj)
    local fields = {}
    local system = type(obj) == "table" and obj.system
    local manager = EditModeSettingDisplayInfoManager
    if system == nil or type(manager) ~= "table" or not (Enum and Enum.EditModeSystem) then return fields end
    local enum
    for name, value in pairs(Enum.EditModeSystem) do
        if value == system then enum = Enum["EditMode" .. name .. "Setting"] end
    end
    if type(enum) ~= "table" then return fields end
    local names = {}
    for name, value in pairs(enum) do names[value] = name end
    for _, info in ipairs(SafeCall(manager, "GetSystemSettingDisplayInfo", system) or {}) do
        local field = OWN_SETTING_FIELDS[names[info.setting] or ""]
        if field and SafeCall(obj, "ShouldShowSetting", info.setting) then fields[field] = true end
    end
    return fields
end

-- The active layout's settings, once its key is known.
local function SwitchToLayout()
    local key = KeyForInfo(ActiveLayoutInfo())
    if key and key ~= Settings.GetProfileKey() then Settings.SetProfile(key) end
    return key
end

-- A character layout read before the realm's name was known: ask again each
-- second, for up to 30 seconds (forever-notes.md: the realm can read "" for
-- the first moments after login). One chain of retries at a time.
local retrying = false
local function RetryLayout(triesLeft)
    if SwitchToLayout() or triesLeft <= 0 or not ActiveLayoutInfo() then
        retrying = false
        return
    end
    C_Timer.After(1, function() RetryLayout(triesLeft - 1) end)
end

-- Whether Edit Mode can select this frame (an Edit Mode system): the only
-- frames Edit Mode Plus changes.
local function IsSystem(obj)
    return type(obj) == "table" and obj.system ~= nil
end

-- Saved settings Edit Mode Plus no longer offers are removed, in every
-- layout, and chat names each once, so nothing keeps applying that can't be
-- seen or changed:
--  * settings on anything that isn't an Edit Mode system (picked with the
--    picker, before it went);
--  * a setting on a system whose own Edit Mode settings already do the same
--    (saved before those rows were left out); the frame then follows Edit
--    Mode's own setting.
-- Runs after Blizzard has applied a layout, when its systems know their
-- settings (HasSetting), and after other addons load. Objects that don't
-- exist (yet) are left alone.
local function TidySettings()
    for _, path in ipairs(Settings.AllPaths()) do
        local obj = Paths.Resolve(path)
        if obj and not IsSystem(obj) then
            if Settings.DropPath(path) then EditModePlus.Print(L.NOT_A_SYSTEM_DROPPED:format(path)) end
        elseif obj then
            for field in pairs(EditModeWatcher.OwnSettings(obj)) do
                local old = Settings.DropField(path, field)
                if old ~= nil then
                    local name, value = L.VISIBILITY, old == "hide" and L.HIDDEN or L.ALWAYS_SHOWN
                    if field == "alpha" then
                        name, value = L.OPACITY, ("%d%%"):format(math.floor(old * 100 + 0.5))
                    end
                    EditModePlus.Print(L.OWN_SETTING_DROPPED:format(name, path, value))
                end
            end
        end
    end
end
Events.Listen("SettingsApplied", function() TidySettings() end)

local function SyncProfile()
    TidySettings()
    local key = KeyForInfo(ActiveLayoutInfo())
    if key and key ~= Settings.GetProfileKey() then
        Settings.SetProfile(key)
    else
        Frames.ApplyAll()
    end
    if not key and ActiveLayoutInfo() and not retrying then
        retrying = true
        C_Timer.After(1, function() RetryLayout(29) end)
    end
end

---------------------------------------------------------------------------
-- Blizzard's Save / Revert buttons
---------------------------------------------------------------------------

-- Blizzard only enables Save and Revert for its own changes. Enable them for
-- ours too; clicking them runs Blizzard's normal handlers, which we hook.
local function SyncButtons()
    local mgr = EditModeManagerFrame
    if not mgr or not Settings.IsEditMode() then return end
    local enable = Settings.HasUnsavedChanges() or SafeCall(mgr, "HasActiveChanges") or false
    if mgr.SaveChangesButton then mgr.SaveChangesButton:SetEnabled(enable and true or false) end
    if mgr.RevertAllChangesButton then mgr.RevertAllChangesButton:SetEnabled(enable and true or false) end
end

Events.Listen("SettingsChanged", SyncButtons)
Events.Listen("SettingsApplied", SyncButtons)

---------------------------------------------------------------------------
-- Entering and leaving Edit Mode
---------------------------------------------------------------------------

StaticPopupDialogs["EDITMODEPLUS_UNSAVED_CHANGES"] = {
    text = L.UNSAVED_ON_EXIT,
    button1 = SAVE or L.SAVE,
    button2 = L.DISCARD,
    OnAccept = function() Settings.CommitStaged() end,
    OnCancel = function() Settings.DiscardStaged() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    preferredIndex = 3,
}

local function OnEnter()
    if Settings.SetEditMode(true) then Frames.ApplyAll() end
    SyncButtons()
end

local function OnExit()
    Events.Send("EditModeExited")
    if Settings.SetEditMode(false) then Frames.ApplyAll() end
    if Settings.HasUnsavedChanges() then
        -- Blizzard already reverted its own changes; ours wait for an answer.
        StaticPopup_Show("EDITMODEPLUS_UNSAVED_CHANGES")
    else
        Settings.DiscardStaged()
    end
end

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

local function Init()
    if initialized then return true end
    local mgr = EditModeManagerFrame
    if not mgr then return false end
    initialized = true

    local function hook(method, fn)
        if type(mgr[method]) == "function" then hooksecurefunc(mgr, method, fn) end
    end

    -- Layouts
    hook("UpdateLayoutInfo", SyncProfile)

    hook("RevertAllChanges", function(self)
        -- Exiting Edit Mode reverts too; that case is handled in OnExit.
        if SafeCall(self, "IsEditModeActive") then Settings.DiscardStaged() end
    end)

    -- The dialog's own Revert Changes button reverts our edits to that system too.
    hook("RevertSystemChanges", function(_, systemFrame)
        local path = Paths.GetPath(systemFrame)
        if path then Settings.RevertPath(path) end
    end)

    hook("ShowNewLayoutDialog", function(_, layoutInfo)
        -- A new layout starts as a copy of the one it's made from, including
        -- unsaved EditModePlus changes when that's the active layout.
        local source = KeyForInfo(layoutInfo or ActiveLayoutInfo())
        if source == Settings.GetProfileKey() then
            copyFrom = Settings.CopyEntries(Settings.GetEntries())
        else
            copyFrom = Settings.CopyEntries(Settings.EntriesOf(source))
        end
    end)
    hook("MakeNewLayout", function(self, _, layoutType, layoutName)
        -- Only if Blizzard actually created it (it rejects invalid names).
        local created = false
        for _, info in ipairs(self.layoutInfo and self.layoutInfo.layouts or {}) do
            if info.layoutType == layoutType and info.layoutName == layoutName then created = true end
        end
        if copyFrom and created then
            Settings.CopyProfile(copyFrom, EditModeWatcher.LayoutKey(layoutType, layoutName))
        end
        copyFrom = nil
    end)

    hook("ShowRenameLayoutDialog", function(_, _, layoutInfo)
        renameFromKey = KeyForInfo(layoutInfo)
    end)
    hook("RenameLayout", function(self, layoutIndex, layoutName)
        local info = self.layoutInfo and self.layoutInfo.layouts and self.layoutInfo.layouts[layoutIndex]
        if renameFromKey and info then
            Settings.RenameProfile(renameFromKey, EditModeWatcher.LayoutKey(info.layoutType, layoutName))
        end
        renameFromKey = nil
    end)

    hook("ShowDeleteLayoutDialog", function(_, _, layoutInfo)
        deleteKey = KeyForInfo(layoutInfo)
    end)
    hook("DeleteLayout", function()
        if deleteKey then Settings.DeleteProfile(deleteKey) end
        deleteKey = nil
    end)

    hook("SetHasActiveChanges", SyncButtons)

    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter", OnEnter, EditModeWatcher)
        EventRegistry:RegisterCallback("EditMode.Exit", OnExit, EditModeWatcher)
        EventRegistry:RegisterCallback("EditMode.SavedLayouts", function() Settings.CommitStaged() end, EditModeWatcher)
        EventRegistry:RegisterCallback("EditMode.NewLayoutCancel", function() copyFrom = nil end, EditModeWatcher)
    end

    -- The layout may already be loaded.
    if ActiveLayoutInfo() then SyncProfile() end
    if SafeCall(mgr, "IsEditModeActive") then OnEnter() end
    return true
end

-- Blizzard_EditMode normally loads before EditModePlus; keep trying until it has.
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event)
    if Init() and ActiveLayoutInfo() then SyncProfile() end
    if event == "PLAYER_LOGIN" and initialized then self:UnregisterAllEvents() end
end)

-- And after each loading screen (Core applies everything then anyway).
local world = CreateFrame("Frame")
world:RegisterEvent("PLAYER_ENTERING_WORLD")
world:SetScript("OnEvent", function()
    if initialized then SwitchToLayout() end
end)
