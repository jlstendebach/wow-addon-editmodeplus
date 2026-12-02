-- The Edit Mode panel: a panel docked to Blizzard's settings dialog for the
-- selected system, and a bar above the Edit Mode window for picking anything
-- else and opening the overview. How settings follow Edit Mode's layouts,
-- Save and Revert is Core's (EditModeWatcher.lua).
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
local Controls = EditModePlus.Controls

local EM = {}
EditModePlus.EditMode = EM

local PAD = 20
local PANEL_WIDTH = Controls.WIDTH + PAD * 2
local HEADER_HEIGHT = 50
local FOOTER_HEIGHT = 46

local initialized = false
local mode            -- "docked" (follows Blizzard's dialog) or "free" (picked)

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

-- Same border and background as Edit Mode's own dialogs.
local function AddBorder(frame)
    local ok, border = pcall(CreateFrame, "Frame", nil, frame, "DialogBorderTranslucentTemplate")
    if ok and border then
        border:SetAllPoints()
    else
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.07, 0.9)
    end
end
AddBorder(panel)

local title = Controls.Label(panel, "GameFontNormalLarge", L.ADDON_NAME)
title:SetPoint("TOP", 0, -15)

local subtitle = Controls.Label(panel, "GameFontDisableSmall", "")
subtitle:SetPoint("TOP", title, "BOTTOM", 0, -4)
subtitle:SetWidth(PANEL_WIDTH - PAD * 2)
subtitle:SetJustifyH("CENTER")
subtitle:SetWordWrap(false)

local closeButton = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
closeButton:SetPoint("TOPRIGHT", 0, 0)
closeButton:SetScript("OnClick", function() EM.HidePanel() end)

local controls -- created below (needs EM.ShowFree)

local message = Controls.Label(panel, "GameFontHighlight", "")
message:SetPoint("TOP", 0, -HEADER_HEIGHT - 6)
message:SetWidth(PANEL_WIDTH - PAD * 2)
message:SetJustifyH("CENTER")

local resetButton = Controls.Button(panel, L.RESET_TO_DEFAULT, 200)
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
    if mode == "docked" and dialog then
        panel:SetWidth(math.max(PANEL_WIDTH, dialog:GetWidth() or 0))
        Attach(panel, dialog, false, 0)
    elseif EditModeManagerFrame and EditModeManagerFrame:IsShown() then
        panel:SetWidth(PANEL_WIDTH)
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", EditModeManagerFrame, "TOPRIGHT", 6, 0)
    else
        panel:SetWidth(PANEL_WIDTH)
        panel:ClearAllPoints()
        panel:SetPoint("CENTER")
    end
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
    EditModePlus.Picker:RefreshHighlight()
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
    closeButton:SetShown(mode == "free")
    panel:Show()
    RefreshPanel()
    RepositionSoon()
end

-- Follows Blizzard's settings dialog for a selected Edit Mode system.
function EM.ShowDocked(systemFrame)
    mode = "docked"
    EditModePlus.Picker:ClearHighlight()
    local name = SafeCall(systemFrame, "GetSystemName") or SafeCall(systemFrame, "GetDebugName")
    SetPanelTarget(Paths.GetPath(systemFrame), name)
end

-- Shows the panel on its own for something picked with "Pick any frame".
function EM.ShowFree(path)
    if EditModeManagerFrame and EditModeSystemSettingsDialog and EditModeSystemSettingsDialog:IsShown() then
        -- Deselect Blizzard's system; this is Edit Mode's own entry point for it.
        pcall(EditModeManagerFrame.ClearSelectedSystem, EditModeManagerFrame)
    end
    mode = "free"
    SetPanelTarget(path)
    EditModePlus.Picker:Highlight(Paths.Resolve(path))
end


function EM.HidePanel()
    panel:Hide()
    EditModePlus.Picker:ClearHighlight()
    mode = nil
end

controls = Controls.Create(panel, function(path) EM.ShowFree(path) end)
controls:SetPoint("TOP", 0, -HEADER_HEIGHT)

---------------------------------------------------------------------------
-- Toolbar under the Edit Mode window
---------------------------------------------------------------------------

local toolbar = CreateFrame("Frame", "EditModePlusToolbar", UIParent)
toolbar.__editModePlusUI = true
toolbar:SetSize(380, 46)
toolbar:SetFrameStrata("DIALOG")
toolbar:SetFrameLevel(210)
toolbar:EnableMouse(true)
toolbar:Hide()

AddBorder(toolbar)

local toolbarLabel = Controls.Label(toolbar, "GameFontNormal", L.ADDON_NAME)
toolbarLabel:SetPoint("LEFT", 16, 0)

local overviewButton = Controls.Button(toolbar, L.ALL_CHANGES, 100)
overviewButton:SetPoint("RIGHT", -14, 0)
overviewButton:SetScript("OnClick", function()
    if EditModePlus.UI then EditModePlus.UI:Toggle() end
end)

local pickButton = Controls.Button(toolbar, L.PICK_ANY_FRAME, 120)
pickButton:SetPoint("RIGHT", overviewButton, "LEFT", -6, 0)
pickButton:SetScript("OnClick", function()
    local wasShown = panel:IsShown()
    panel:Hide()
    EditModePlus.Picker:Start(
        function(path) EM.ShowFree(path) end,
        function()
            -- Cancelled: bring back whatever was showing.
            if not panel:IsShown() and wasShown and mode then panel:Show() end
        end)
end)

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

-- Sized to its contents; above the Edit Mode window, where it covers less
-- than below it (the cast bar sits there by default).
local function PlaceToolbar()
    local width = 16 + (toolbarLabel:GetStringWidth() or 100) + 14
        + pickButton:GetWidth() + 6 + overviewButton:GetWidth() + 14
    toolbar:SetWidth(math.max(width, 300))
    if EditModeManagerFrame then Attach(toolbar, EditModeManagerFrame, true, 2) end
end

local function OnEnter()
    PlaceToolbar()
    toolbar:Show()
    C_Timer.After(0, function()
        if toolbar:IsShown() then PlaceToolbar() end
    end)
end

local function OnExit()
    toolbar:Hide()
    EM.HidePanel()
    EditModePlus.Picker:Stop()
end

EditModePlus.Events.Listen("EditModeEntered", OnEnter)
EditModePlus.Events.Listen("EditModeExited", OnExit)
EditModePlus.Events.Listen("SettingsChanged", RefreshPanel)
EditModePlus.Events.Listen("SettingsApplied", RefreshPanel)

local function Init()
    if initialized then return true end
    local mgr, dialog = EditModeManagerFrame, EditModeSystemSettingsDialog
    if not mgr or not dialog then return false end
    initialized = true

    -- Selection
    if type(dialog.AttachToSystemFrame) == "function" then
        hooksecurefunc(dialog, "AttachToSystemFrame", function(_, systemFrame) EM.ShowDocked(systemFrame) end)
    end
    dialog:HookScript("OnHide", function()
        if mode == "docked" then EM.HidePanel() end
    end)
    dialog:HookScript("OnSizeChanged", function()
        if mode == "docked" and panel:IsShown() then Reposition() end
    end)
    -- Both windows can be dragged; re-check which side has room afterwards.
    dialog:HookScript("OnDragStop", function()
        if mode == "docked" and panel:IsShown() then Reposition() end
    end)
    mgr:HookScript("OnDragStop", function()
        if toolbar:IsShown() then PlaceToolbar() end
        if mode == "free" and panel:IsShown() then Reposition() end
    end)

    if SafeCall(mgr, "IsEditModeActive") then OnEnter() end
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
EM._test = {}

-- What the panel shows settings for, while it's shown.
function EM._test.Target()
    return panel:IsShown() and controls:GetTarget() or nil
end
