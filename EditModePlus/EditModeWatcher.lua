-- Watching Edit Mode (Core): settings follow Edit Mode's layouts, Save and
-- Revert, and the rest of the addon hears when Edit Mode opens and closes
-- (EditModeEntered, EditModeExited).
--
-- Everything here only reads Edit Mode's state and hooks it after the fact
-- (hooksecurefunc / HookScript). Nothing writes into Blizzard's frames or
-- tables, which keeps Edit Mode and the action bars free of taint. The one
-- thing done to Blizzard's UI is enabling Save and Revert All Changes, a
-- widget method, when only our settings changed.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local L = EditModePlus.L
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

-- The active Edit Mode layout's name, or nil before Edit Mode has one.
function EditModeWatcher.LayoutName()
    local info = ActiveLayoutInfo()
    return info and EditModePlus.Readable(info.layoutName)
end

-- The active layout's settings, once its key is known.
local function SwitchToLayout()
    local key = KeyForInfo(ActiveLayoutInfo())
    if key and key ~= EditModePlus.GetProfileKey() then EditModePlus.SetProfile(key) end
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

local function SyncProfile()
    local key = KeyForInfo(ActiveLayoutInfo())
    if key and key ~= EditModePlus.GetProfileKey() then
        EditModePlus.SetProfile(key)
    else
        EditModePlus.ApplyAll()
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
    if not mgr or not EditModePlus.IsEditMode() then return end
    local enable = EditModePlus.HasUnsavedChanges() or SafeCall(mgr, "HasActiveChanges") or false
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
    OnAccept = function() EditModePlus.CommitStaged() end,
    OnCancel = function() EditModePlus.DiscardStaged() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    preferredIndex = 3,
}

local function OnEnter()
    EditModePlus.SetEditMode(true)
    Events.Send("EditModeEntered")
    SyncButtons()
end

local function OnExit()
    Events.Send("EditModeExited")
    EditModePlus.SetEditMode(false)
    if EditModePlus.HasUnsavedChanges() then
        -- Blizzard already reverted its own changes; ours wait for an answer.
        StaticPopup_Show("EDITMODEPLUS_UNSAVED_CHANGES")
    else
        EditModePlus.DiscardStaged()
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
        if SafeCall(self, "IsEditModeActive") then EditModePlus.DiscardStaged() end
    end)

    -- The dialog's own Revert Changes button reverts our edits to that system too.
    hook("RevertSystemChanges", function(_, systemFrame)
        local path = EditModePlus.GetPath(systemFrame)
        if path then EditModePlus.RevertPath(path) end
    end)

    hook("ShowNewLayoutDialog", function(_, layoutInfo)
        -- A new layout starts as a copy of the one it's made from, including
        -- unsaved EditModePlus changes when that's the active layout.
        local source = KeyForInfo(layoutInfo or ActiveLayoutInfo())
        if source == EditModePlus.GetProfileKey() then
            copyFrom = EditModePlus.CopyEntries(EditModePlus.GetEntries())
        else
            local profile = source and EditModePlus.db.profiles[source]
            copyFrom = EditModePlus.CopyEntries(profile and profile.entries)
        end
    end)
    hook("MakeNewLayout", function(self, _, layoutType, layoutName)
        -- Only if Blizzard actually created it (it rejects invalid names).
        local created = false
        for _, info in ipairs(self.layoutInfo and self.layoutInfo.layouts or {}) do
            if info.layoutType == layoutType and info.layoutName == layoutName then created = true end
        end
        if copyFrom and created then
            EditModePlus.CopyProfile(copyFrom, EditModeWatcher.LayoutKey(layoutType, layoutName))
        end
        copyFrom = nil
    end)

    hook("ShowRenameLayoutDialog", function(_, _, layoutInfo)
        renameFromKey = KeyForInfo(layoutInfo)
    end)
    hook("RenameLayout", function(self, layoutIndex, layoutName)
        local info = self.layoutInfo and self.layoutInfo.layouts and self.layoutInfo.layouts[layoutIndex]
        if renameFromKey and info then
            EditModePlus.RenameProfile(renameFromKey, EditModeWatcher.LayoutKey(info.layoutType, layoutName))
        end
        renameFromKey = nil
    end)

    hook("ShowDeleteLayoutDialog", function(_, _, layoutInfo)
        deleteKey = KeyForInfo(layoutInfo)
    end)
    hook("DeleteLayout", function()
        if deleteKey then EditModePlus.DeleteProfile(deleteKey) end
        deleteKey = nil
    end)

    hook("SetHasActiveChanges", SyncButtons)

    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter", OnEnter, EditModeWatcher)
        EventRegistry:RegisterCallback("EditMode.Exit", OnExit, EditModeWatcher)
        EventRegistry:RegisterCallback("EditMode.SavedLayouts", function() EditModePlus.CommitStaged() end, EditModeWatcher)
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
