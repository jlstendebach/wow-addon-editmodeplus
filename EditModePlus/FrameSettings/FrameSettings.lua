-- Frame settings: the block of settings for one frame or texture
-- (visibility, opacity, strata/level or draw layer). Used by both the Edit Mode
-- panel and the overview window, styled after Edit Mode's own settings rows.
-- Features add rows of their own (AddRow).

local _, ns = ...
local EditModePlus = ns.EditModePlus
local L = EditModePlus.L
local Paths = EditModePlus.Paths
local Settings = EditModePlus.Settings
local Frames = EditModePlus.Frames
local SafeCall = EditModePlus.SafeCall
local Widgets = EditModePlus.Widgets
local Label, Button, Dropdown, Slider = Widgets.Label, Widgets.Button, Widgets.Dropdown, Widgets.Slider
local Clamp = Widgets.Clamp

local FrameSettings = {}
EditModePlus.FrameSettings = FrameSettings

FrameSettings.WIDTH = 343
local ROW_HEIGHT = Widgets.ROW_HEIGHT
local DEFAULT = "default"

local function Row(parent, labelText)
    return Widgets.Row(parent, labelText, FrameSettings.WIDTH)
end

---------------------------------------------------------------------------
-- The control block
---------------------------------------------------------------------------

local VISIBILITY = {
    { value = DEFAULT, text = L.DEFAULT },
    { value = "hide", text = L.HIDDEN },
    { value = "show", text = L.ALWAYS_SHOWN },
}

local function PercentText(v) return ("%d%%"):format(v) end

-- Rows features add for settings of their own (Raid groups' Wrap groups), so
-- the block never calls up into a feature (docs/architecture.md). A row edits
-- one field of the entry with a dropdown. Its spec:
--   label, field
--   offText: the first choice's text, which saves nothing (default L.DEFAULT)
--   options(): the other choices, { { value =, text = }, ... }
--   appliesTo(path): whether the row shows for this frame
--   notes(entry): hint lines while it shows (optional)
--   summary(value): how the overview's list shows the setting (optional)
local extensions = {}

function FrameSettings.AddRow(spec)
    extensions[#extensions + 1] = spec
end

-- One line for the overview's list: what's changed, and whether it's applied.
function FrameSettings.Summary(path)
    local e = Settings.GetEntry(path) or {}
    local parts = {}
    if e.visibility == "hide" then parts[#parts + 1] = L.SUMMARY_HIDDEN end
    if e.visibility == "show" then parts[#parts + 1] = L.SUMMARY_SHOWN end
    if e.alpha then parts[#parts + 1] = ("%d%%"):format(math.floor(e.alpha * 100 + 0.5)) end
    if e.strata then parts[#parts + 1] = e.strata end
    if e.level then parts[#parts + 1] = L.SUMMARY_LEVEL:format(e.level) end
    if e.layer then parts[#parts + 1] = e.layer end
    if e.sublevel then parts[#parts + 1] = L.SUMMARY_SUBLEVEL:format(e.sublevel) end
    for _, spec in ipairs(extensions) do
        local value = e[spec.field]
        if value ~= nil and spec.summary then parts[#parts + 1] = spec.summary(value) end
    end
    local status = Frames.GetStatus(path)
    if status == "missing" then parts[#parts + 1] = L.SUMMARY_NOT_LOADED end
    if status == "pending" then parts[#parts + 1] = L.SUMMARY_AFTER_COMBAT end
    return table.concat(parts, ", ")
end

-- onSelectPath(path) is called when the block asks to edit another object
-- (its parent frame).
function FrameSettings.Create(parent, onSelectPath)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(FrameSettings.WIDTH, 1)
    local path

    local function Entry() return path and Settings.GetEntry(path) or {} end
    local function Obj() return path and Paths.Resolve(path) end
    local function Live() local o = Obj(); return o and Frames.Describe(o) or {} end
    local function Set(key, value)
        if path then Settings.Set(path, key, value) end
    end

    -- Visibility
    local visRow = Row(c, L.VISIBILITY)
    local visDropdown = Dropdown(visRow,
        function() return VISIBILITY end,
        function() return Entry().visibility or DEFAULT end,
        function(v) Set("visibility", v ~= DEFAULT and v or nil) end)

    -- Opacity
    local alphaRow = Row(c, L.OPACITY)
    local alphaSlider = Slider(alphaRow, 0, 100, 5, PercentText, function(v)
        local alpha = v / 100
        Set("alpha", alpha < 1 and alpha or nil)
    end)

    -- Strata (frames)
    local strataRow = Row(c, L.STRATA)
    local strataDropdown = Dropdown(strataRow,
        function()
            local opts = { { value = DEFAULT, text = L.DEFAULT_IS:format(Live().strata or "?") } }
            for _, s in ipairs(EditModePlus.STRATA) do opts[#opts + 1] = { value = s, text = s } end
            return opts
        end,
        function() return Entry().strata or DEFAULT end,
        function(v) Set("strata", v ~= DEFAULT and v or nil) end)

    -- Frame level (frames)
    local levelRow = Row(c, L.FRAME_LEVEL)
    local levelMinus = Button(levelRow, "-", 26)
    levelMinus:SetPoint("LEFT", levelRow.label, "RIGHT", 5, 0)
    local levelBox = CreateFrame("EditBox", nil, levelRow, "InputBoxTemplate")
    levelBox:SetSize(60, 20)
    levelBox:SetAutoFocus(false)
    levelBox:SetJustifyH("CENTER")
    levelBox:SetPoint("LEFT", levelMinus, "RIGHT", 10, 0)
    local levelPlus = Button(levelRow, "+", 26)
    levelPlus:SetPoint("LEFT", levelBox, "RIGHT", 6, 0)
    local levelReset = Button(levelRow, L.DEFAULT, 70)
    levelReset:SetPoint("LEFT", levelPlus, "RIGHT", 8, 0)

    local function SetLevel(v)
        Set("level", Clamp(math.floor(v + 0.5), EditModePlus.MIN_LEVEL, EditModePlus.MAX_LEVEL))
    end
    local function StepLevel(sign)
        local current = Entry().level or Live().level or 0
        SetLevel(current + sign * (IsShiftKeyDown() and 10 or 1))
    end
    levelMinus:SetScript("OnClick", function() StepLevel(-1) end)
    levelPlus:SetScript("OnClick", function() StepLevel(1) end)
    levelReset:SetScript("OnClick", function() Set("level", nil) end)
    levelBox:SetScript("OnEnterPressed", function(self)
        local n = tonumber(self:GetText())
        self:ClearFocus()
        if n then SetLevel(n) else c:Refresh() end
    end)
    levelBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        c:Refresh()
    end)

    -- Draw layer (textures)
    local layerRow = Row(c, L.DRAW_LAYER)
    local layerDropdown = Dropdown(layerRow,
        function()
            local opts = { { value = DEFAULT, text = L.DEFAULT_IS:format(Live().layer or "?") } }
            for _, l in ipairs(EditModePlus.LAYERS) do opts[#opts + 1] = { value = l, text = l } end
            return opts
        end,
        function() return Entry().layer or DEFAULT end,
        function(v) Set("layer", v ~= DEFAULT and v or nil) end)

    -- Sublevel (textures)
    local sublevelRow = Row(c, L.SUBLEVEL)
    local sublevelSlider = Slider(sublevelRow, EditModePlus.MIN_SUBLEVEL, EditModePlus.MAX_SUBLEVEL, 1, tostring, function(v)
        -- Back at Blizzard's own value means no override.
        Set("sublevel", v ~= Live().sublevel and v or nil)
    end)

    local hint = Label(c, "GameFontHighlightSmall")
    hint:SetWidth(FrameSettings.WIDTH)
    hint:SetTextColor(0.65, 0.65, 0.65)

    local parentButton = Button(c, L.EDIT_PARENT, 170)
    parentButton:SetScript("OnClick", function()
        local obj = Obj()
        local parentObj = obj and Paths.GetParentOf(obj)
        local parentPath = parentObj and Paths.GetPath(parentObj)
        if parentPath and onSelectPath then
            onSelectPath(parentPath)
        else
            EditModePlus.Print(L.PARENT_UNNAMED)
        end
    end)

    local allRows = { visRow, alphaRow, strataRow, levelRow, layerRow, sublevelRow }

    -- Features' rows, made the first time they're needed.
    local extraRows = {}  -- spec -> { row =, dropdown = }
    local function ExtraRow(spec)
        local x = extraRows[spec]
        if not x then
            local row = Row(c, spec.label)
            local dropdown = Dropdown(row,
                function()
                    local opts = { { value = DEFAULT, text = spec.offText or L.DEFAULT } }
                    for _, o in ipairs(spec.options()) do opts[#opts + 1] = o end
                    return opts
                end,
                function() return Entry()[spec.field] or DEFAULT end,
                function(v) Set(spec.field, v ~= DEFAULT and v or nil) end)
            x = { row = row, dropdown = dropdown }
            extraRows[spec] = x
            allRows[#allRows + 1] = row
        end
        return x
    end
    local function ExtraSpecs(kind)
        local specs = {}
        if kind ~= "frame" or not path then return specs end
        for _, spec in ipairs(extensions) do
            if spec.appliesTo(path) then specs[#specs + 1] = spec end
        end
        return specs
    end

    -- Shows the rows that apply and stacks them; sets the block's height.
    local function Layout(rows, showParentButton)
        for _, r in ipairs(allRows) do r:Hide() end
        local y = 0
        for _, r in ipairs(rows) do
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:Show()
            y = y + ROW_HEIGHT + 2
        end
        hint:ClearAllPoints()
        hint:SetPoint("TOPLEFT", 0, -(y + 4))
        y = y + 8 + (hint:GetStringHeight() or 24)
        parentButton:ClearAllPoints()
        parentButton:SetShown(showParentButton)
        if showParentButton then
            parentButton:SetPoint("TOPLEFT", 0, -(y + 6))
            y = y + 32
        end
        c:SetHeight(y)
    end

    function c:SetTarget(newPath)
        path = newPath
        self:Refresh()
    end

    function c:GetTarget()
        return path
    end

    function c:Refresh()
        local e, obj, live = Entry(), Obj(), Live()
        local kind = live.kind or ((e.layer or e.sublevel) and "region" or "frame")
        local specs = ExtraSpecs(kind)

        -- Edit Mode Plus adds to Edit Mode, never repeats it: a row Edit
        -- Mode's own dialog already has for this frame is left out, unless
        -- ours holds a value (set before), so it can still be reset.
        -- (The watcher loads after this file, so it's looked up here.)
        local own = EditModePlus.EditModeWatcher.OwnSettings(obj)
        local showVis = not own.visibility or e.visibility ~= nil
        local showAlpha = not own.alpha or e.alpha ~= nil
        local repeated = {}
        if own.visibility and showVis then repeated[#repeated + 1] = L.VISIBILITY end
        if own.alpha and showAlpha then repeated[#repeated + 1] = L.OPACITY end

        visDropdown:Refresh()
        alphaSlider:SetValueQuiet(math.floor((e.alpha or 1) * 100 + 0.5))

        local notes = {}
        if #repeated > 0 then
            notes[#notes + 1] = L.HINT_OWN_SETTING:format(table.concat(repeated, L.AND))
        end
        if kind == "frame" then
            strataDropdown:Refresh()
            if not levelBox:HasFocus() then
                levelBox:SetText(tostring(e.level or live.level or ""))
                if e.level then levelBox:SetTextColor(1, 1, 1) else levelBox:SetTextColor(0.6, 0.6, 0.6) end
            end
            levelReset:SetEnabled(e.level ~= nil)
            notes[#notes + 1] = L.HINT_STRATA
            for _, spec in ipairs(specs) do
                ExtraRow(spec).dropdown:Refresh()
                for _, note in ipairs(spec.notes and spec.notes(e) or {}) do notes[#notes + 1] = note end
            end
        else
            layerDropdown:Refresh()
            sublevelSlider:SetValueQuiet(e.sublevel or live.sublevel or 0)
            notes[#notes + 1] = L.HINT_LAYER
        end
        if Settings.IsEditMode() then
            local floor = math.floor(EditModePlus.GHOST_ALPHA * 100 + 0.5)
            if e.visibility == "hide" then
                notes[#notes + 1] = L.HINT_GHOST_HIDDEN:format(floor)
            elseif e.alpha and e.alpha < EditModePlus.GHOST_ALPHA then
                notes[#notes + 1] = L.HINT_GHOST_FAINT:format(floor)
            end
        end
        if path and not obj then
            notes[#notes + 1] = L.HINT_NOT_LOADED
        elseif path and Frames.GetStatus(path) == "pending" then
            notes[#notes + 1] = L.HINT_LOCKED
        end
        hint:SetText(table.concat(notes, "\n"))

        local common = {}
        if showVis then common[#common + 1] = visRow end
        if showAlpha then common[#common + 1] = alphaRow end
        if kind == "frame" then
            local rows = { unpack(common) }
            rows[#rows + 1] = strataRow
            rows[#rows + 1] = levelRow
            for _, spec in ipairs(specs) do rows[#rows + 1] = ExtraRow(spec).row end
            Layout(rows, false)
        else
            local rows = { unpack(common) }
            rows[#rows + 1] = layerRow
            rows[#rows + 1] = sublevelRow
            Layout(rows, obj ~= nil)
        end
    end

    Layout({ visRow, alphaRow, strataRow, levelRow }, false)
    return c
end
