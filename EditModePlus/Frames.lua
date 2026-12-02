-- Frames (Core): applying the settings in effect to the game's frames and
-- textures, and keeping them applied when Blizzard's own code changes them
-- back. Settings.lua says what's in effect; this listens for SettingsChanged.
--
-- Never reparents Blizzard's frames and never writes into them: hidden
-- objects are hidden in place with the widget's built-in Hide, and hooks
-- (hooksecurefunc / HookScript) re-apply what Blizzard changes. Protected
-- frames can't be changed in combat; they wait for it to end.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local SafeCall = EditModePlus.SafeCall
local Readable = EditModePlus.Readable
local Events = EditModePlus.Events
local Paths = EditModePlus.Paths
local Settings = EditModePlus.Settings

local Frames = {}
EditModePlus.Frames = Frames

local loggedIn = false
local pending = {}       -- path -> true while waiting for combat to end
local state = {}         -- object -> { orig = {}, touched = {} }
local pathOf = {}        -- object -> path
local hooked = {}        -- object -> true once hooks are installed
local busy = {}          -- object -> true while EditModePlus itself is changing it
local EMPTY = {}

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

-- Live values for display. Uses the value Blizzard last set, not EditModePlus's
-- override, where EditModePlus has changed something.
function Frames.Describe(obj)
    local s = state[obj]
    local orig = s and s.orig or EMPTY
    local touched = s and s.touched or EMPTY
    local d = {
        kind = Paths.GetKind(obj),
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
    if Paths.GetKind(obj) ~= "frame" then return false end
    return SafeCall(obj, "IsProtected") and true or false
end

-- While Edit Mode is open, "Hidden" objects stay findable as a ghost.
local function WantsHidden(e)
    return e ~= nil and e.visibility == "hide" and not Settings.IsEditMode()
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
    if Settings.IsEditMode() then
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
function Frames.Apply(path)
    if not Settings.IsLoaded() then return "missing" end
    local obj = Paths.Resolve(path)
    if not obj then return "missing" end
    if SafeCall(obj, "IsForbidden") then return "forbidden" end

    local e = Settings.GetEntries()[path]
    if not e and not state[obj] then return "ok" end

    pathOf[obj] = path
    Paths.Remember(obj, path)
    if e then Hook(obj) end

    if IsLocked(obj) then
        pending[path] = true
        -- Opacity isn't protected, so "Hidden" can still take effect now.
        if WantsHidden(e) then EnforceHidden(obj) end
        return "pending"
    end
    pending[path] = nil

    local kind = Paths.GetKind(obj)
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
local function ApplyEverything()
    if not Settings.IsLoaded() then return end
    local paths = {}
    for path in pairs(Settings.GetEntries()) do paths[path] = true end
    for _, path in pairs(pathOf) do paths[path] = true end
    for path in pairs(paths) do Frames.Apply(path) end
end

-- The same settings, applied again (another addon loaded, a loading screen,
-- Edit Mode opened): what's applied, waiting or missing may have changed.
function Frames.ApplyAll()
    if not Settings.IsLoaded() then return end
    ApplyEverything()
    Events.Send("SettingsApplied")
end
local ApplyAll = Frames.ApplyAll

local function ApplyPending()
    local paths = {}
    for path in pairs(pending) do paths[#paths + 1] = path end
    for _, path in ipairs(paths) do Frames.Apply(path) end
    if #paths > 0 then Events.Send("SettingsApplied") end
end

---------------------------------------------------------------------------
-- Re-applying after outside changes
---------------------------------------------------------------------------

local function Reapply(obj)
    local path = pathOf[obj]
    if path and Settings.GetEntries()[path] then Frames.Apply(path) end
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
        local e = Settings.GetEntries()[pathOf[self] or ""]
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
            local e = Settings.GetEntries()[pathOf[self] or ""]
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

    if Paths.GetKind(obj) == "frame" then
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
-- What's applied
---------------------------------------------------------------------------

-- "pending" (waiting for combat to end), "missing" (not created yet) or "ok".
function Frames.GetStatus(path)
    if pending[path] then return "pending" end
    if not Paths.Resolve(path) then return "missing" end
    return "ok"
end

-- A change to one object's settings, or to all of them, applies at once.
-- Frames listens first (it loads before every feature), so what others read
-- when they hear the change is already applied.
Events.Listen("SettingsChanged", function(path)
    if path then Frames.Apply(path) else ApplyEverything() end
end)

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if loggedIn then
            -- Load-on-demand addons create frames late; catch them as they appear.
            ApplyAll()
        end
    elseif event == "PLAYER_LOGIN" then
        loggedIn = true
        ApplyAll()
        -- Some Blizzard frames finish setting themselves up a moment after login.
        C_Timer.After(1, ApplyAll)
        C_Timer.After(5, ApplyAll)
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(0, ApplyAll)
    elseif event == "PLAYER_REGEN_ENABLED" then
        ApplyPending()
    end
end)
