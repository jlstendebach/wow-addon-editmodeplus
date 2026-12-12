-- The Edit Mode panel: Edit Mode Plus's settings for the selected Edit Mode
-- system, in a panel docked to Blizzard's settings dialog. It's the addon's
-- only window: it shows when Blizzard's dialog does, and goes with it. How
-- settings follow Edit Mode's layouts, Save and Revert is Core's
-- (EditModeWatcher.lua).
--
-- Everything here only reads Edit Mode's state and hooks it after the fact
-- (hooksecurefunc / HookScript). Nothing writes into Blizzard's frames or
-- tables, which keeps Edit Mode and the action bars free of taint.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local L = EditModePlus.L
local Paths = EditModePlus.Paths
local Settings = EditModePlus.Settings
local SafeCall = EditModePlus.SafeCall
local Widgets = EditModePlus.Widgets
local FrameSettings = EditModePlus.FrameSettings

local EditModePanel = {}
EditModePlus.EditModePanel = EditModePanel

local PAD = 20
local PANEL_WIDTH = FrameSettings.WIDTH + PAD * 2
local HEADER_HEIGHT = 50
local FOOTER_HEIGHT = 46

local initialized = false

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------

local panel = CreateFrame("Frame", "EditModePlusPanel", UIParent)
panel.__editModePlusUI = true
panel:SetSize(PANEL_WIDTH, 200)
panel:SetFrameStrata("DIALOG")
panel:SetFrameLevel(210)
panel:SetClampedToScreen(true)
panel:EnableMouse(true)
panel:Hide()

Widgets.Border(panel)

local title = Widgets.Label(panel, "GameFontNormalLarge", L.ADDON_NAME)
title:SetPoint("TOP", 0, -15)

local subtitle = Widgets.Label(panel, "GameFontDisableSmall", "")
subtitle:SetPoint("TOP", title, "BOTTOM", 0, -4)
subtitle:SetWidth(PANEL_WIDTH - PAD * 2)
subtitle:SetJustifyH("CENTER")
subtitle:SetWordWrap(false)

local controls = FrameSettings.Create(panel)
controls:SetPoint("TOP", 0, -HEADER_HEIGHT)

local message = Widgets.Label(panel, "GameFontHighlight", "")
message:SetPoint("TOP", 0, -HEADER_HEIGHT - 6)
message:SetWidth(PANEL_WIDTH - PAD * 2)
message:SetJustifyH("CENTER")

local resetButton = Widgets.Button(panel, L.RESET_TO_DEFAULT, 200)
resetButton:SetPoint("BOTTOM", 0, 16)
resetButton:SetScript("OnClick", function()
    local path = controls and controls:GetTarget()
    if path then Settings.Clear(path) end
end)

-- Space below and above `anchor`, in `frame`'s units, or nil if unknown.
local function SpaceAround(frame, anchor)
    local bottom, top = anchor:GetBottom(), anchor:GetTop()
    local screenTop = UIParent:GetTop()
    if not bottom or not top or not screenTop then return nil end
    local frameScale = frame:GetEffectiveScale() or 1
    local scale = (anchor:GetEffectiveScale() or 1) / frameScale
    local screenScale = (UIParent:GetEffectiveScale() or 1) / frameScale
    return bottom * scale, screenTop * screenScale - top * scale
end

-- Centers `frame` under `anchor` (or over it with preferAbove). Switches
-- sides only when the preferred side is too small and the other one fits.
local function Attach(frame, anchor, preferAbove, gap)
    local below, above = SpaceAround(frame, anchor)
    local height = frame:GetHeight() or 0
    local placeAbove = preferAbove
    if below and above then
        if preferAbove and above < height and below >= height then placeAbove = false end
        if not preferAbove and below < height and above >= height then placeAbove = true end
    end
    frame:ClearAllPoints()
    if placeAbove then
        frame:SetPoint("BOTTOM", anchor, "TOP", 0, gap)
    else
        frame:SetPoint("TOP", anchor, "BOTTOM", 0, -gap)
    end
end

local function Reposition()
    local dialog = EditModeSystemSettingsDialog
    if not dialog then return end
    panel:SetWidth(math.max(PANEL_WIDTH, dialog:GetWidth() or 0))
    Attach(panel, dialog, false, 0)
end

-- Blizzard moves its dialog into place in the same call that selects a
-- system, and a frame's position isn't measurable until the next frame.
-- Place the panel now, then again once positions have settled.
local function RepositionSoon()
    Reposition()
    C_Timer.After(0, function()
        if panel:IsShown() then Reposition() end
    end)
end

local function UpdateHeight()
    local body = controls:IsShown() and controls:GetHeight() or (message:GetStringHeight() + 12)
    panel:SetHeight(HEADER_HEIGHT + body + FOOTER_HEIGHT)
end

local function RefreshPanel()
    if not panel:IsShown() then return end
    local path = controls:GetTarget()
    resetButton:SetEnabled(path ~= nil and Settings.GetEntry(path) ~= nil)
    if controls:IsShown() then controls:Refresh() end
    UpdateHeight()
end

-- Points the panel at an object. displayName is shown when it has no path.
local function SetPanelTarget(path, displayName)
    subtitle:SetText(path or displayName or "")
    if path then
        message:Hide()
        controls:Show()
        controls:SetTarget(path)
    else
        controls:SetTarget(nil)
        controls:Hide()
        message:SetText(L.NO_STABLE_NAME)
        message:Show()
    end
    panel:Show()
    RefreshPanel()
    RepositionSoon()
end

-- Follows Blizzard's settings dialog for a selected Edit Mode system.
function EditModePanel.ShowDocked(systemFrame)
    local name = SafeCall(systemFrame, "GetSystemName") or SafeCall(systemFrame, "GetDebugName")
    SetPanelTarget(Paths.GetPath(systemFrame), name)
end

function EditModePanel.HidePanel()
    panel:Hide()
end

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

EditModePlus.Events.Listen("EditModeExited", EditModePanel.HidePanel)
EditModePlus.Events.Listen("SettingsChanged", RefreshPanel)
EditModePlus.Events.Listen("SettingsApplied", RefreshPanel)

local function Init()
    if initialized then return true end
    local mgr, dialog = EditModeManagerFrame, EditModeSystemSettingsDialog
    if not mgr or not dialog then return false end
    initialized = true

    -- Selection
    if type(dialog.AttachToSystemFrame) == "function" then
        hooksecurefunc(dialog, "AttachToSystemFrame", function(_, systemFrame) EditModePanel.ShowDocked(systemFrame) end)
    end
    dialog:HookScript("OnHide", EditModePanel.HidePanel)
    dialog:HookScript("OnSizeChanged", function()
        if panel:IsShown() then Reposition() end
    end)
    -- The dialog can be dragged; re-check which side has room afterwards.
    dialog:HookScript("OnDragStop", function()
        if panel:IsShown() then Reposition() end
    end)
    return true
end

-- Blizzard_EditMode normally loads before EditModePlus; keep trying until it has.
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event)
    Init()
    if event == "PLAYER_LOGIN" and initialized then self:UnregisterAllEvents() end
end)

-- For tests only (docs/architecture.md, rule 6).
EditModePanel._test = {}

-- What the panel shows settings for, while it's shown.
function EditModePanel._test.Target()
    return panel:IsShown() and controls:GetTarget() or nil
end
