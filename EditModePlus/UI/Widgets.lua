-- The UI kit's widgets: labels, buttons, rows, dropdowns, sliders and
-- borders that look like Edit Mode's own (docs/ui-design.md). Every window of
-- the addon is built from these.

local _, ns = ...
local EditModePlus = ns.EditModePlus

local Widgets = {}
EditModePlus.Widgets = Widgets

-- A settings row: the label on the left, the control on the right.
Widgets.LABEL_WIDTH = 100
Widgets.CONTROL_WIDTH = 200
Widgets.ROW_HEIGHT = 32
local LABEL_WIDTH, CONTROL_WIDTH, ROW_HEIGHT = Widgets.LABEL_WIDTH, Widgets.CONTROL_WIDTH, Widgets.ROW_HEIGHT

function Widgets.Clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end
local Clamp = Widgets.Clamp

local function Label(parent, fontObject, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", fontObject or "GameFontHighlightMedium")
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    return fs
end
Widgets.Label = Label

local function Button(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height or 22)
    b:SetText(text)
    return b
end
Widgets.Button = Button

function Widgets.Row(parent, labelText, width)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, ROW_HEIGHT)
    row.label = Label(row, "GameFontHighlightMedium", labelText)
    row.label:SetWidth(LABEL_WIDTH)
    row.label:SetPoint("LEFT")
    return row
end

-- Edit Mode style dropdown. options() returns { {value=, text=}, ... }.
function Widgets.Dropdown(row, options, getValue, setValue)
    local dd = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
    dd:SetWidth(CONTROL_WIDTH)
    dd:SetPoint("LEFT", row.label, "RIGHT", 5, 0)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            for _, opt in ipairs(options()) do
                root:CreateRadio(opt.text,
                    function() return getValue() == opt.value end,
                    function() setValue(opt.value) end)
            end
        end)
    end
    function dd:Refresh()
        if self.GenerateMenu then self:GenerateMenu() end
    end
    return dd
end

-- Edit Mode style slider; falls back to - value + steppers if the template
-- isn't available.
function Widgets.Slider(row, minValue, maxValue, step, format, onChange)
    local quiet = false
    local ok, s = pcall(CreateFrame, "Frame", nil, row, "MinimalSliderWithSteppersTemplate")
    local Mixin = MinimalSliderWithSteppersMixin
    if ok and s and type(s.Init) == "function" and Mixin and Mixin.Event and Mixin.Label then
        s:SetSize(CONTROL_WIDTH, ROW_HEIGHT)
        s:SetPoint("LEFT", row.label, "RIGHT", 5, 0)
        local formatters = {}
        if CreateMinimalSliderFormatter then
            formatters[Mixin.Label.Right] = CreateMinimalSliderFormatter(Mixin.Label.Right, format)
        end
        s:Init(minValue, minValue, maxValue, (maxValue - minValue) / step, formatters)
        s:RegisterCallback(Mixin.Event.OnValueChanged, function(_, value)
            if not quiet then onChange(math.floor(value / step + 0.5) * step) end
        end, s)
        function s:SetValueQuiet(value)
            quiet = true
            self:SetValue(value)
            quiet = false
        end
        return s
    end

    local f = CreateFrame("Frame", nil, row)
    f:SetSize(CONTROL_WIDTH, ROW_HEIGHT)
    f:SetPoint("LEFT", row.label, "RIGHT", 5, 0)
    local value = minValue
    local text = Label(f, "GameFontHighlight")
    text:SetPoint("CENTER")
    local minus = Button(f, "-", 26)
    minus:SetPoint("LEFT")
    local plus = Button(f, "+", 26)
    plus:SetPoint("RIGHT")
    local function bump(sign)
        local amount = IsShiftKeyDown() and step * 5 or step
        onChange(Clamp(value + sign * amount, minValue, maxValue))
    end
    minus:SetScript("OnClick", function() bump(-1) end)
    plus:SetScript("OnClick", function() bump(1) end)
    function f:SetValueQuiet(v)
        value = v
        text:SetText(format(v))
    end
    return f
end

-- A plain colored rectangle.
function Widgets.Solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetColorTexture(r, g, b, a)
    return t
end

-- Same border and background as Edit Mode's own dialogs, or a dark
-- background if the template isn't there.
function Widgets.Border(frame, alpha)
    local ok, border = pcall(CreateFrame, "Frame", nil, frame, "DialogBorderTranslucentTemplate")
    if ok and border then
        border:SetAllPoints()
    else
        Widgets.Solid(frame, "BACKGROUND", 0.05, 0.05, 0.07, alpha or 0.9):SetAllPoints()
    end
end
