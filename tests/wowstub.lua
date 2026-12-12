-- Minimal WoW client stub: enough of the frame/region model to exercise EditModePlus.
local stub = {}
_G.__stub = stub

local allFrames = {}
local eventFrames = {}
local timers = {}
stub.combat = false
stub.cursor = { 0, 0 }
stub.blocked = {}

local Object = {}
local FrameMethods = {}
local RegionMethods = {}
-- Like the client, a widget's metatable __index is a table of its built-in
-- methods, so getmetatable(obj).__index.Hide bypasses Lua replacements.
local FrameIndex = setmetatable({}, { __index = function(t, k) local v = FrameMethods[k]; if v ~= nil then return v end return Object[k] end })
local RegionIndex = setmetatable({}, { __index = function(t, k) local v = RegionMethods[k]; if v ~= nil then return v end return Object[k] end })
local FrameMT = { __index = FrameIndex }
local RegionMT = { __index = RegionIndex }

local function new(kind, objType, name, parent)
  local o = setmetatable({}, kind == "frame" and FrameMT or RegionMT)
  rawset(o, "__kind", kind)
  rawset(o, "__type", objType)
  rawset(o, "__name", name)
  rawset(o, "__shown", true)
  rawset(o, "__alpha", 1)
  rawset(o, "__rect", { 0, 0, 100, 20 })
  rawset(o, "__scripts", {})
  rawset(o, "__regions", {})
  rawset(o, "__protected", false)
  if kind == "frame" then
    rawset(o, "__strata", parent and parent.__strata or "MEDIUM")
    rawset(o, "__level", parent and (parent.__level + 1) or 0)
    allFrames[#allFrames + 1] = o
  else
    rawset(o, "__layer", "ARTWORK")
    rawset(o, "__sub", 0)
  end
  rawset(o, "__parent", parent)
  if name then _G[name] = o end
  return o
end
stub.new = new

local function protectedCheck(self, what)
  if stub.combat and not stub.secure and self:IsProtected() then
    stub.blocked[#stub.blocked + 1] = what
    error("ADDON_ACTION_BLOCKED " .. what)
  end
end

function Object:GetObjectType() return self.__type end
function Object:GetName() return self.__name end
function Object:GetDebugName()
  if self.__name then return self.__name end
  local p = self.__parent
  if p then
    for k, v in pairs(p) do if v == self and type(k) == "string" then return (p:GetDebugName()) .. "." .. k end end
    return (p:GetDebugName()) .. ".anon"
  end
  return "anon"
end
function Object:GetParentKey()
  local p = self.__parent
  if p then for k, v in pairs(p) do if v == self and type(k) == "string" then return k end end end
end
function Object:IsForbidden() return false end
function Object:GetParent() return self.__parent end
function Object:SetParent(p) protectedCheck(self, "SetParent"); self.__parent = p end
function Object:Show() protectedCheck(self, "Show"); local was = self.__shown; self.__shown = true
  if not was and self.__scripts.OnShow then self.__scripts.OnShow(self) end end
function Object:Hide() protectedCheck(self, "Hide"); local was = self.__shown; self.__shown = false
  if was and self.__scripts.OnHide then self.__scripts.OnHide(self) end end
function Object:SetShown(v) if v then self:Show() else self:Hide() end end
function Object:IsShown() return self.__shown end
function Object:IsVisible()
  if not self.__shown then return false end
  if self.__parent then return self.__parent:IsVisible() end
  return true
end
function Object:GetAlpha() return self.__alpha end
function Object:GetEffectiveAlpha() return self.__alpha end
function Object:SetAlpha(a) self.__alpha = a end
function Object:GetRect() local r = self.__rect; return r[1], r[2], r[3], r[4] end
function Object:GetWidth() return self.__rect[3] end
function Object:GetHeight() return self.__rect[4] end
-- Positions follow the first anchor when it's relative to another frame,
-- so tests can measure layouts built from anchors.
local function frac(point)
  local fx = point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5
  local fy = point:find("TOP") and 1 or point:find("BOTTOM") and 0 or 0.5
  return fx, fy
end
function Object:__Origin()
  local p = self.__points and self.__points[1]
  if p and type(p[2]) == "table" and p[2] ~= UIParent then
    local rl, rb = p[2]:__Origin()
    local rfx, rfy = frac(p[3] or p[1])
    local fx, fy = frac(p[1])
    return rl + rfx * p[2].__rect[3] + (p[4] or 0) - fx * self.__rect[3],
           rb + rfy * p[2].__rect[4] + (p[5] or 0) - fy * self.__rect[4]
  end
  return self.__rect[1], self.__rect[2]
end
function Object:GetBottom() return select(2, self:__Origin()) end
function Object:GetTop() return select(2, self:__Origin()) + self.__rect[4] end
local function resized(self, w, h)
  local old = self.__rect
  self.__rect = { old[1], old[2], w, h }
  if (old[3] ~= w or old[4] ~= h) and self.__scripts.OnSizeChanged then self.__scripts.OnSizeChanged(self, w, h) end
end
function Object:SetWidth(w) resized(self, w, self.__rect[4]) end
function Object:SetHeight(h) resized(self, self.__rect[3], h) end
function Object:SetSize(w, h) resized(self, w, h or w) end
function Object:GetLeft() return (self:__Origin()) end
function Object:GetRight() return (self:__Origin()) + self.__rect[3] end
function Object:SetPoint(point, relativeTo, relativePoint, x, y)
  protectedCheck(self, "SetPoint")
  self.__points = self.__points or {}
  table.insert(self.__points, { point, relativeTo, relativePoint, x, y })
end
function Object:ClearAllPoints() protectedCheck(self, "ClearAllPoints"); self.__points = {} end
-- Like the game: explicitly protected (a secure template), or implicitly,
-- because a frame under it is (a secure frame protects its parents).
-- __implicitProtected stands in for secure children the stub doesn't model.
function Object:IsProtected()
  if self.__protected or self.__implicitProtected then return true, self.__protected end
  for _, f in ipairs(allFrames) do
    if f.__parent == self and f:IsProtected() then return true, false end
  end
  return false, false
end
function Object:GetPoint(i) local p = (self.__points or {})[i or 1]; if p then return unpack(p) end end
function Object:GetEffectiveScale() return 1 end
function Object:IsMouseOver()
  local r = self.__rect; local x, y = stub.cursor[1], stub.cursor[2]
  return x >= r[1] and x <= r[1] + r[3] and y >= r[2] and y <= r[2] + r[4]
end
function FrameMethods:SetFrameStrata(s)
  protectedCheck(self, "SetFrameStrata"); self.__strata = s
  for _, f in ipairs(allFrames) do
    if f.__parent == self and not f.__fixedStrata then f:SetFrameStrata(s) end
  end
end
function FrameMethods:GetFrameStrata() return self.__strata end
function FrameMethods:SetFrameLevel(l) protectedCheck(self, "SetFrameLevel"); self.__level = l end
function FrameMethods:GetFrameLevel() return self.__level end
function FrameMethods:SetFixedFrameStrata(v) self.__fixedStrata = v end
function FrameMethods:HasFixedFrameStrata() return self.__fixedStrata or false end
function FrameMethods:SetFixedFrameLevel(v) self.__fixedLevel = v end
function FrameMethods:HasFixedFrameLevel() return self.__fixedLevel or false end
function RegionMethods:SetDrawLayer(l, s) self.__layer = l; self.__sub = s or 0 end
function RegionMethods:GetDrawLayer() return self.__layer, self.__sub end
function FrameMethods:CreateTexture(name, layer)
  local t = new("region", "Texture", name, self)
  t.__layer = layer or "ARTWORK"
  table.insert(self.__regions, t)
  return t
end
function FrameMethods:CreateFontString(name, layer)
  local t = new("region", "FontString", name, self)
  t.__layer = layer or "ARTWORK"
  table.insert(self.__regions, t)
  return t
end
function Object:GetRegions() return unpack(self.__regions) end
function Object:SetScript(name, fn) self.__scripts[name] = fn end
function Object:HookScript(name, fn)
  local prev = self.__scripts[name]
  self.__scripts[name] = function(...) if prev then prev(...) end fn(...) end
end
function Object:SetEnabled(v) self.__enabled = v and true or false end
function Object:IsEnabled() return self.__enabled ~= false end
function Object:Enable() self.__enabled = true end
function Object:Disable() self.__enabled = false end
function Object:SetupMenu(gen) self.__menu = gen end
-- Test helper: choose a dropdown option by its text.
function Object:__Choose(text)
  local radios = {}
  local root = { CreateRadio = function(_, t, isSel, setSel) radios[#radios + 1] = { t, isSel, setSel } end }
  self.__menu(self, root)
  for _, r in ipairs(radios) do if r[1] == text then r[3]() return true end end
  local names = {} for _, r in ipairs(radios) do names[#names + 1] = r[1] end
  error("no option " .. text .. " in: " .. table.concat(names, ", "))
end
function Object:__Selected()
  local sel
  local root = { CreateRadio = function(_, t, isSel) if isSel() then sel = t end end }
  self.__menu(self, root)
  return sel
end
function Object:GetScript(name) return self.__scripts[name] end
function Object:RegisterEvent(e) eventFrames[#eventFrames + 1] = { self, e } end
function Object:UnregisterEvent(e)
  for i = #eventFrames, 1, -1 do
    if eventFrames[i][1] == self and eventFrames[i][2] == e then table.remove(eventFrames, i) end
  end
end
function Object:UnregisterAllEvents()
  for i = #eventFrames, 1, -1 do
    if eventFrames[i][1] == self then table.remove(eventFrames, i) end
  end
end
function Object:Click() local f = self.__scripts.OnClick; if f then f(self, "LeftButton") end end
function Object:GetText() return self.__text or "" end
function Object:SetText(t) self.__text = t end
function Object:HasFocus() return false end
function Object:GetStringWidth() return 100 end
function Object:GetStringHeight() return 40 end
-- everything else is a no-op
local KIND = { SetFrameStrata=1, GetFrameStrata=1, SetFrameLevel=1, GetFrameLevel=1, SetFixedFrameStrata=1,
  HasFixedFrameStrata=1, SetFixedFrameLevel=1, HasFixedFrameLevel=1, SetDrawLayer=1, GetDrawLayer=1, CreateTexture=1, CreateFontString=1 }
setmetatable(Object, { __index = function(_, k) if KIND[k] or not k:match("^%u") then return nil end return function() end end })

stub.Fire = function(event, ...)
  local pairs_ = {}
  for i, pair in ipairs(eventFrames) do pairs_[i] = pair end   -- a handler may unregister
  for _, pair in ipairs(pairs_) do
    if pair[2] == event then
      local fn = pair[1].__scripts.OnEvent
      if fn then fn(pair[1], event, ...) end
    end
  end
end
stub.RunTimers = function()
  local t = timers; timers = {}
  for _, fn in ipairs(t) do fn() end
end

function CreateFrame(objType, name, parent, template)
  local f = new("frame", objType, name, parent)
  if template == "SecureHandlerAttributeTemplate" then
    f.__protected = true
    function f:SetFrameRef(label, ref)
      -- A frame's handle is made once, the first time it's referenced, and
      -- stays "explicitly protected" or not from then on
      -- (RestrictedInfrastructure.lua, FrameHandleLookup_index).
      if stub.handleExplicit[ref] == nil then stub.handleExplicit[ref] = ref.__protected and true or false end
      self:SetAttribute("frameref-" .. label, ref)
    end
  end
  return f
end

-- Secure handler snippets run as plain Lua against handle wrappers that only
-- offer what Blizzard's restricted environment offers, with its rules:
--  * in combat, SetPoint can only be relative to "$parent" for these frames;
--  * a handle to a frame that wasn't explicitly protected when the handle was
--    made works in combat only while the frame is protected (implicitly, by a
--    secure frame under it); otherwise every method raises "Invalid frame
--    handle" (RestrictedFrames.lua, GetPossiblyForbiddenHandleFrame);
--  * attributes starting with "_" can't be read or set.
stub.handleExplicit = setmetatable({}, { __mode = "k" })
local function Handle(frame, explicit)
  if not frame then return nil end
  if explicit == nil then explicit = stub.handleExplicit[frame] end
  local function F()
    if stub.combat and not explicit and not frame:IsProtected() then error("Invalid frame handle") end
    return frame
  end
  local h = {}
  function h:IsShown() return F():IsShown() end
  function h:IsVisible() return F():IsVisible() end
  function h:GetRect() local f = F(); local l, b = f:__Origin(); return l, b, f.__rect[3], f.__rect[4] end
  function h:GetAttribute(name)
    if name:find("^_") then return nil end
    local f = F()
    return f.__attrs and f.__attrs[name]
  end
  function h:SetAttribute(name, value)
    if name:find("^_") then error("Invalid attribute name") end
    F():SetAttribute(name, value)
  end
  function h:GetFrameRef(label)
    local f = F()
    local ref = f.__attrs and f.__attrs["frameref-" .. label]
    return ref and Handle(ref)
  end
  function h:ClearAllPoints()
    stub.snippetMoves = (stub.snippetMoves or 0) + 1
    F():ClearAllPoints()
  end
  function h:SetPoint(point, relframe, relpoint, x, y)
    assert(relframe == "$parent", "only $parent is allowed as a relative frame here")
    local f = F()
    f:SetPoint(point, f.__parent, relpoint, x, y)
  end
  return h
end

function Object:SetAttribute(name, value)
  if stub.combat and self.__protected and not stub.secure then
    stub.blocked[#stub.blocked + 1] = "SetAttribute"
    error("ADDON_ACTION_BLOCKED SetAttribute")
  end
  self.__attrs = self.__attrs or {}
  self.__attrs[name] = value
  local body = self.__attrs._onattributechanged
  if body and not name:find("^_") then
    local chunk = assert(loadstring("local self, name, value = ...\n" .. body, "snippet"))
    setfenv(chunk, { newtable = function() return {} end })
    local wasSecure = stub.secure
    stub.secure = true
    local ok, err = pcall(chunk, Handle(self, self.__protected), name, value)
    stub.secure = wasSecure
    if not ok then error(err, 0) end
  end
end
function Object:GetAttribute(name) return self.__attrs and self.__attrs[name] end

-- Blizzard's state driver: every check shows the frame and re-sets
-- "statehidden", which fires OnAttributeChanged.
stub.stateDrivers = {}
function RegisterStateDriver(frame, state, values) table.insert(stub.stateDrivers, frame) end
-- A snippet's error is reported, as the game's error handler would, and the
-- driver goes on ticking (SecureStateDriver.lua's OnUpdate).
function stub.TickStateDrivers()
  local wasSecure = stub.secure
  stub.secure = true
  for _, f in ipairs(stub.stateDrivers) do
    xpcall(function() f:Show(); f:SetAttribute("statehidden", nil) end, geterrorhandler())
  end
  stub.secure = wasSecure
end

UIParent = new("frame", "Frame", "UIParent", nil)
UIParent.__rect = { 0, 0, 1920, 1080 }
WorldFrame = new("frame", "Frame", "WorldFrame", nil)

function hooksecurefunc(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  local orig = t[name]
  rawset(t, name, function(...) local r = { orig(...) }; fn(...); return unpack(r) end)
end
function InCombatLockdown() return stub.combat end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
function GetTime() return os.clock() + 1000 end
function GetCursorPosition() return stub.cursor[1], stub.cursor[2] end
function EnumerateFrames(f)
  if not f then return allFrames[1] end
  for i, x in ipairs(allFrames) do if x == f then return allFrames[i + 1] end end
end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strlower = string.lower
tinsert = table.insert
UISpecialFrames = {}
StaticPopupDialogs = {}
stub.popups = {}
function StaticPopup_Show(which) stub.popups[#stub.popups + 1] = which end
function IsShiftKeyDown() return false end
SlashCmdList = {}
YES, NO = "Yes", "No"
stub.printed = {}
-- The game's Settings panel: the pages under Options > AddOns.
stub.categories = {}
Settings = {
  RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end,
  RegisterAddOnCategory = function(category) table.insert(stub.categories, category.name) end,
}
-- Errors the game would report (a listener's, say), as the client's error
-- handler would show them.
stub.errors = {}
function geterrorhandler() return function(err) stub.errors[#stub.errors + 1] = tostring(err) end end
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end stub.printed[#stub.printed + 1] = table.concat(t, " ") end

-- Fake Forever bottom bar: protected main bar, end caps that are Edit Mode systems.
MainActionBar = CreateFrame("Frame", "MainActionBar", UIParent)
MainActionBar.__protected = true
MainActionBar.__rect = { 600, 0, 700, 60 }
MainActionBar.__level = 50
MainActionBar.system = 0
function MainActionBar:GetSystemName() return "Action Bar 1" end
local endCaps = CreateFrame("Frame", nil, MainActionBar)
MainActionBar.EndCaps = endCaps
endCaps.__rect = { 600, 0, 700, 60 }
endCaps.__level = 100
local left = CreateFrame("Frame", nil, endCaps)
endCaps.LeftEndCap = left
left.system = 30
left.__level = 100
left.__rect = { 520, 0, 100, 100 }  -- hangs outside the bar
function left:GetSystemName() return "Left End Cap" end
local leftTex = left:CreateTexture(nil, "OVERLAY")
left.Texture = leftTex
leftTex.__rect = { 520, 0, 100, 100 }
leftTex.__sub = 5
local sel = CreateFrame("Frame", nil, left)   -- Edit Mode selection box
left.Selection = sel
sel.__rect = { 518, -2, 104, 104 }
ActionButton1 = CreateFrame("CheckButton", "ActionButton1", MainActionBar)
ActionButton1.__protected = true
ActionButton1.__rect = { 640, 10, 40, 40 }
ActionButton1.__level = 51
MultiBarBottomLeft = CreateFrame("Frame", "MultiBarBottomLeft", UIParent)
MultiBarBottomLeft.__protected = true
MultiBarBottomLeft.__level = 50
MultiBarBottomLeft.system = 0
function MultiBarBottomLeft:GetSystemName() return "Action Bar 2" end
-- Edit Mode systems replace Hide/SetShown with Lua versions
-- (EditModeSystemMixin:SetupVisibilityFunctionOverrides).
stub.snapBreaks = 0
MultiBarBottomLeft.SetShownBase = MultiBarBottomLeft.SetShown
MultiBarBottomLeft.HideBase = MultiBarBottomLeft.Hide
function MultiBarBottomLeft:HideOverride() stub.snapBreaks = stub.snapBreaks + 1; return self:HideBase() end
function MultiBarBottomLeft:SetShownOverride(shown) if shown then return self:Show() else return self:Hide() end end
MultiBarBottomLeft.SetShown = MultiBarBottomLeft.SetShownOverride
MultiBarBottomLeft.Hide = MultiBarBottomLeft.HideOverride
-- The bags bar: an Edit Mode system with no visibility setting of its own,
-- protected here and with the same Lua Hide overrides.
BagsBar = CreateFrame("Frame", "BagsBar", UIParent)
BagsBar.__protected = true
BagsBar.system = 14
function BagsBar:GetSystemName() return "Bags" end
BagsBar.SetShownBase = BagsBar.SetShown
BagsBar.HideBase = BagsBar.Hide
BagsBar.HideOverride = MultiBarBottomLeft.HideOverride
BagsBar.SetShownOverride = MultiBarBottomLeft.SetShownOverride
BagsBar.SetShown = BagsBar.SetShownOverride
BagsBar.Hide = BagsBar.HideOverride
Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap.system = 2  -- in the game the system is MinimapCluster; the stub keeps one frame
Minimap.__rect = { 1700, 860, 200, 200 }

-- Raid frames: a flow container of group frames that hold secure unit buttons.
-- FlowContainer_DoLayout mimics Blizzard's: every group gets its own line.
function FlowContainer_DoLayout(container)
  if container.flowPauseUpdates then return end
  -- Blizzard's code is secure, so it may move protected frames in combat.
  local wasSecure = stub.secure
  stub.secure = true
  local offset = 0
  for i, obj in ipairs(container.flowFrames) do
    if container.flowFrameTypes[i] == "object" then
      obj:ClearAllPoints()
      if container.flowOrientation == "horizontal" then
        obj:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -offset)
        offset = offset + obj.__rect[4]
      else
        obj:SetPoint("TOPLEFT", container, "TOPLEFT", offset, 0)
        offset = offset + obj.__rect[3]
      end
    end
  end
  stub.secure = wasSecure
end
CompactRaidFrameContainer = CreateFrame("Frame", "CompactRaidFrameContainer", UIParent)
CompactRaidFrameContainer.__rect = { 10, 600, 576, 120 }
CompactRaidFrameContainer.system = 3  -- the raid frames' Edit Mode system (UnitFrame, Raid)
-- Protected only through its group frames (below), which hold secure unit
-- buttons, as in the game.
CompactRaidFrameContainer.flowOrientation = "vertical"
CompactRaidFrameContainer.groupMode = "discrete"
function CompactRaidFrameContainer:GetGroupMode() return self.groupMode end
-- members[i] is group i's member count (default 5); a group's height follows
-- it like CompactRaidGroup_UpdateLayout: title (20) + 20 per member.
function CompactRaidFrameContainer:SetRaidGroups(n, members)
  self.flowFrames, self.flowFrameTypes = {}, {}
  for i = 1, n do
    local g = _G["CompactRaidGroup" .. i] or CreateFrame("Frame", "CompactRaidGroup" .. i, self)
    g.isFlowGroup = true
    g.__implicitProtected = true
    local count = members and members[i] or 5
    g.__rect = { 10 + (i - 1) * 72, 600, 72, 20 + 20 * count }
    table.insert(self.flowFrames, g)
    table.insert(self.flowFrameTypes, "object")
  end
  FlowContainer_DoLayout(self)
end
CompactRaidFrameContainer:SetRaidGroups(8)

-- No raid this session yet: Blizzard hasn't made any raid group frames, so
-- nothing secure is under the container and it isn't protected.
function stub.NoRaidFramesYet()
  for i = 1, 8 do
    local g = _G["CompactRaidGroup" .. i]
    if g then g.__parent = nil; _G["CompactRaidGroup" .. i] = nil end
  end
  CompactRaidFrameContainer.flowFrames, CompactRaidFrameContainer.flowFrameTypes = {}, {}
end

-- Status Bar 2, as in Blizzard_StatusTrackingBar: the container finds its
-- manager through GetParent() and calls a method on it.
StatusTrackingBarManager = CreateFrame("Frame", "StatusTrackingBarManager", UIParent)
stub.layoutChecks = 0
rawset(StatusTrackingBarManager, "CheckForLayoutChange", function() stub.layoutChecks = stub.layoutChecks + 1 end)
SecondaryStatusTrackingBarContainer = CreateFrame("Frame", "SecondaryStatusTrackingBarContainer", StatusTrackingBarManager)
SecondaryStatusTrackingBarContainer.system = 15
SecondaryStatusTrackingBarContainer.shownBarIndex = 1   -- e.g. reputation
SecondaryStatusTrackingBarContainer.__rect = { 700, 80, 500, 12 }
function SecondaryStatusTrackingBarContainer:GetStatusTrackingManager() return self:GetParent() end
function SecondaryStatusTrackingBarContainer:UpdateShownState()
  self:SetShown(self.shownBarIndex ~= 0 or self.isInEditMode)
  local manager = self:GetStatusTrackingManager()
  -- A real method lookup: errors like the client does if the parent is wrong.
  rawget(manager, "CheckForLayoutChange")(manager)
end

-- EventRegistry
EventRegistry = { callbacks = {} }
function EventRegistry:RegisterCallback(event, fn, owner)
  self.callbacks[event] = self.callbacks[event] or {}
  table.insert(self.callbacks[event], { fn, owner })
end
function EventRegistry:TriggerEvent(event, ...)
  for _, c in ipairs(self.callbacks[event] or {}) do c[1](c[2], ...) end
end

Enum = { EditModeLayoutType = { Preset = 0, Account = 1, Character = 2, Override = 3 } }

-- Edit Mode's own settings, per system (EditModeSettingDisplayInfo.lua), and
-- each system's enum of them (Enum.EditMode<System>Setting). Only a few, with
-- the stub's own values. Systems say which they show (ShouldShowSetting).
Enum.EditModeSystem = { ActionBar = 0, Minimap = 2, UnitFrame = 3, AuraFrame = 6, Bags = 14, StatusTrackingBar = 15,
  MainActionBarEndCap = 30, DamageMeter = 33 }
Enum.EditModeMainActionBarEndCapSetting = { Hidden = 0 }
Enum.EditModeDamageMeterSetting = { Style = 0, Transparency = 6, BackgroundTransparency = 7, Visibility = 9 }
Enum.EditModeActionBarSetting = { Orientation = 0, NumRows = 1, VisibleSetting = 5, HideBarArt = 6 }
Enum.EditModeAuraFrameSetting = { Orientation = 0, IconSize = 4, Opacity = 7, VisibleSetting = 8 }
EditModeSettingDisplayInfoManager = { systemSettingDisplayInfo = {
  [0] = { { setting = 0 }, { setting = 1 }, { setting = 5 }, { setting = 6 } },
  [6] = { { setting = 0 }, { setting = 4 }, { setting = 7 }, { setting = 8 } },
  [33] = { { setting = 0 }, { setting = 6 }, { setting = 7 }, { setting = 9 } },
  [30] = { { setting = 0 } },
} }
function EditModeSettingDisplayInfoManager:GetSystemSettingDisplayInfo(system)
  return self.systemSettingDisplayInfo[system]
end
local function ShowsEverySetting() return true end
MainActionBar.ShouldShowSetting = ShowsEverySetting
MainActionBar.EndCaps.LeftEndCap.ShouldShowSetting = ShowsEverySetting
MultiBarBottomLeft.ShouldShowSetting = ShowsEverySetting
-- The buff frame: an Edit Mode system with its own Opacity and Visibility.
-- __hidesOpacity stands for a system that has the setting but doesn't show it.
BuffFrame = CreateFrame("Frame", "BuffFrame", UIParent)
BuffFrame.__rect = { 1300, 900, 400, 100 }
BuffFrame.system = 6
function BuffFrame:GetSystemName() return "Buffs" end
-- The damage meter calls its Opacity "Transparency"; its Background
-- transparency fades only the background.
DamageMeter = CreateFrame("Frame", "DamageMeter", UIParent)
DamageMeter.__rect = { 1500, 200, 300, 200 }
DamageMeter.system = 33
function DamageMeter:GetSystemName() return "Damage Meter" end
DamageMeter.ShouldShowSetting = ShowsEverySetting
function BuffFrame:ShouldShowSetting(setting)
  return not (self.__hidesOpacity and setting == Enum.EditModeAuraFrameSetting.Opacity)
end
function UnitName() return "Josten" end
stub.metadata = {}
C_AddOns = { GetAddOnMetadata = function(name, field) return (stub.metadata[name] or {})[field] end }
function GetRealmName() return "Realm" end

-- Edit Mode, following Blizzard's call order in EditModeManager.lua.
EditModeManagerFrame = CreateFrame("Frame", "EditModeManagerFrame", UIParent)
EditModeManagerFrame:Hide()
local mgr = EditModeManagerFrame
mgr.SaveChangesButton = CreateFrame("Button", nil, mgr)
mgr.RevertAllChangesButton = CreateFrame("Button", nil, mgr)
mgr.layoutInfo = { activeLayout = 3, layouts = {
  { layoutType = 0, layoutName = "Modern", systems = {} },
  { layoutType = 0, layoutName = "Classic", systems = {} },
  { layoutType = 1, layoutName = "Josten", systems = {} },
} }
stub.blizzChanges = false
function mgr:GetActiveLayoutInfo() return self.layoutInfo.layouts[self.layoutInfo.activeLayout] end
function mgr:UpdateLayoutInfo(info) if info then self.layoutInfo = info end end
function mgr:IsEditModeActive() return self.editModeActive end
function mgr:HasActiveChanges() return self.hasActiveChanges end
function mgr:SetHasActiveChanges(v)
  self.hasActiveChanges = v and true or false
  self.SaveChangesButton:SetEnabled(v)
  self.RevertAllChangesButton:SetEnabled(v)
end
function mgr:ClearSelectedSystem() EditModeSystemSettingsDialog:Hide() end
function mgr:RevertAllChanges() self:ClearSelectedSystem(); self:UpdateLayoutInfo(self.layoutInfo); self:SetHasActiveChanges(false) end
function mgr:RevertSystemChanges(systemFrame) end
function mgr:SaveLayouts() self:SetHasActiveChanges(false); EventRegistry:TriggerEvent("EditMode.SavedLayouts") end
function mgr:IsActiveLayoutPreset() return self:GetActiveLayoutInfo().layoutType == 0 end
function mgr:SaveLayoutChanges() if self:IsActiveLayoutPreset() then self:ShowNewLayoutDialog() else self:SaveLayouts() end end
function mgr:ShowNewLayoutDialog(layoutInfo) self:ClearSelectedSystem() end
function mgr:MakeNewLayout(newLayoutInfo, layoutType, layoutName)
  self:RevertAllChanges()
  newLayoutInfo.layoutType = layoutType; newLayoutInfo.layoutName = layoutName
  table.insert(self.layoutInfo.layouts, newLayoutInfo)
  self:SaveLayouts()
  self.layoutInfo.activeLayout = #self.layoutInfo.layouts
  self:UpdateLayoutInfo(self.layoutInfo)
end
function mgr:SelectLayout(i) self.layoutInfo.activeLayout = i; self:UpdateLayoutInfo(self.layoutInfo) end
function mgr:ShowRenameLayoutDialog(i, info) end
function mgr:RenameLayout(i, name) self.layoutInfo.layouts[i].layoutName = name end
function mgr:ShowDeleteLayoutDialog(i, info) end
function mgr:DeleteLayout(i) table.remove(self.layoutInfo.layouts, i); self.layoutInfo.activeLayout = 3; self:UpdateLayoutInfo(self.layoutInfo) end
-- RefreshStatusTrackingBar2 runs on every enter and exit, as in EditModeManager.lua.
function mgr:RefreshStatusTrackingBar2()
  SecondaryStatusTrackingBarContainer.isInEditMode = self.editModeActive
  SecondaryStatusTrackingBarContainer:UpdateShownState()
end
function mgr:EnterEditMode() self.editModeActive = true; self:Show(); self:SetHasActiveChanges(false); self:RefreshStatusTrackingBar2(); EventRegistry:TriggerEvent("EditMode.Enter") end
function mgr:ExitEditMode() self.editModeActive = false; self:RevertAllChanges(); self:Hide(); self:RefreshStatusTrackingBar2(); EventRegistry:TriggerEvent("EditMode.Exit") end
function mgr:SelectSystemFrame(f) f.isSelected = true; EditModeSystemSettingsDialog:AttachToSystemFrame(f) end

EditModeSystemSettingsDialog = CreateFrame("Frame", "EditModeSystemSettingsDialog", UIParent)
EditModeSystemSettingsDialog:Hide()
EditModeSystemSettingsDialog.__rect = { 300, 400, 383, 350 }
mgr.__rect = { 728, 330, 465, 690 }
function EditModeSystemSettingsDialog:AttachToSystemFrame(f) self.attachedToSystem = f; self:Show() end
EditModeSystemSettingsDialog:SetScript("OnHide", function(self) self.attachedToSystem = nil end)
