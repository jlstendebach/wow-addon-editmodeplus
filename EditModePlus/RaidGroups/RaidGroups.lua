-- Raid group wrapping: with separate raid groups, Blizzard puts every group in
-- one long line (side-by-side columns, or stacked rows with horizontal
-- groups). This starts a new line after a set number of groups, so groups
-- 5-8 can sit under groups 1-4.
--
-- Blizzard's flow layout always gives each group its own line and can't wrap
-- lines, so instead of changing its settings this re-anchors the groups after
-- each Blizzard layout, in two ways:
--
--  * Out of combat, a hook on FlowContainer_DoLayout moves them right away.
--  * In combat, group frames (which hold secure unit buttons) can only be
--    moved by secure code. A secure handler snippet does it there: Blizzard's
--    state driver re-checks its frames right after every roster change (and
--    every 0.2s), and each check runs the snippet, so the groups re-wrap on
--    the frame after Blizzard resets them.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local L = EditModePlus.L
local Settings = EditModePlus.Settings
local SafeCall = EditModePlus.SafeCall

local RaidGroups = {}
EditModePlus.RaidGroups = RaidGroups

RaidGroups.PATH = "CompactRaidFrameContainer"
RaidGroups.FIELD = "groupsPerLine"
Settings.AddField(RaidGroups.FIELD)
RaidGroups.MAX_GROUPS = 8

local driver              -- secure frame that re-wraps groups in combat (below)
local blizzardPoint = {}  -- group frame -> anchor from Blizzard's last layout
local pending = false     -- waiting for combat to end
local sizeQueued = false

function RaidGroups.IsContainer(path)
    return path == RaidGroups.PATH
end

-- Groups per line, or nil for Blizzard's single line.
function RaidGroups.GetPerLine()
    local e = Settings.GetEntry(RaidGroups.PATH)
    return e and e[RaidGroups.FIELD]
end

-- Only Blizzard's "Separate Groups" display types lay out whole groups.
function RaidGroups.UsesSeparateGroups()
    local container = CompactRaidFrameContainer
    return container ~= nil and SafeCall(container, "GetGroupMode") == "discrete"
end

-- Blizzard's horizontal groups are rows, so wrapping starts a new column.
function RaidGroups.WrapsIntoColumns()
    local container = CompactRaidFrameContainer
    return container ~= nil and container.flowOrientation == "horizontal"
end

-- Whether the secure driver can re-wrap groups in combat: it was set up, and
-- its snippet hasn't stopped after an error (see SNIPPET).
local function DriverWorks()
    return driver ~= nil and not driver:GetAttribute("wrapfailed")
end

-- True when a layout change has to wait for combat to end, which only
-- happens if the secure driver couldn't be set up or has stopped.
function RaidGroups.IsPending()
    return pending and not DriverWorks()
end

-- Shown frames Blizzard laid out in the container, in display order.
-- With groupsOnly, just the group frames (empty groups are skipped).
local function ShownObjects(container, groupsOnly)
    local result = {}
    local frames, types = container.flowFrames, container.flowFrameTypes
    if type(frames) ~= "table" then return result end
    for i = 1, #frames do
        local obj = frames[i]
        if (not types or types[i] == "object") and type(obj) == "table"
            and (obj.isFlowGroup or not groupsOnly) and SafeCall(obj, "IsShown") then
            result[#result + 1] = obj
        end
    end
    return result
end

local function ShownGroups(container)
    return ShownObjects(container, true)
end

local function IsLocked(frame)
    return InCombatLockdown() and SafeCall(frame, "IsProtected") and true or false
end

local function Gap(container, intoColumns)
    return (intoColumns and container.flowVerticalSpacing or container.flowHorizontalSpacing) or 0
end

local function IsAtBlizzardPoint(g)
    local p = blizzardPoint[g]
    if not p then return true end
    local point, relativeTo, relativePoint, x, y = g:GetPoint(1)
    return point == p[1] and relativeTo == p[2] and relativePoint == p[3] and x == p[4] and y == p[5]
end

---------------------------------------------------------------------------
-- Secure driver (combat)
---------------------------------------------------------------------------

-- Runs in Blizzard's restricted environment. In combat it may move the group
-- frames but can only anchor them to "$parent" (the raid container), so it
-- places each wrapped group at a measured offset. Same grid as
-- WrappedPositions below: groups up to `perline` stay where Blizzard put them;
-- each later line starts past the tallest (or widest) group of the line
-- before, in the same column (or row) as the first line.
--
-- Handles to frames that aren't explicitly protected (the container and the
-- groups) only work in combat while the frame is protected; otherwise every
-- method on them raises "Invalid frame handle" (RestrictedFrames.lua,
-- GetPossiblyForbiddenHandleFrame). A group frame always is (its unit buttons
-- are secure), but the container only once Blizzard has made a group frame
-- under it: before the first raid of a session, solo or in a party, it isn't.
-- So the groups are measured first, and the container is only touched when
-- there are groups to wrap.
--
-- Restricted code can't catch an error, and the state driver runs this every
-- 0.2 seconds, so an error would repeat five times a second. "wrapping" is
-- set while it runs: if it's still set the next time, the last run failed,
-- and the snippet stops for good ("wrapfailed"); RaidGroups then waits for
-- combat to end instead, and says so once.
local SNIPPET = [[
    if name ~= "statehidden" and name ~= "perline" then return end
    if self:GetAttribute("wrapfailed") then return end
    if self:GetAttribute("wrapping") then
        self:SetAttribute("wrapfailed", true)
        return
    end
    local perLine = self:GetAttribute("perline")
    if not perLine then return end
    self:SetAttribute("wrapping", true)

    repeat
        local groups, lefts, tops, widths, heights = newtable(), newtable(), newtable(), newtable(), newtable()
        local count, measured = 0, true
        for i = 1, 8 do
            local g = self:GetFrameRef("group" .. i)
            if g and g:IsShown() then
                local left, bottom, width, height = g:GetRect()
                if not left then
                    measured = false
                    break
                end
                count = count + 1
                groups[count], widths[count], heights[count] = g, width, height
                lefts[count], tops[count] = left, bottom + height
            end
        end
        if not measured or count <= perLine then break end

        -- Groups to wrap are under the container, so it's protected now.
        local container = self:GetFrameRef("container")
        if not container or not container:IsVisible() then break end
        local cLeft, cBottom, cWidth, cHeight = container:GetRect()
        if not cLeft then break end
        local cTop = cBottom + cHeight
        local gap = self:GetAttribute("gap") or 0
        local intoColumns = self:GetAttribute("intocolumns")

        local xs = newtable()
        for k = 1, count do
            xs[k] = lefts[k] - cLeft
            tops[k] = tops[k] - cTop
        end
        local lineStart = tops[1]
        if intoColumns then lineStart = xs[1] end
        local lineMax, col = 0, 0
        for k = 1, count do
            col = col + 1
            if col > perLine then
                if intoColumns then
                    lineStart = lineStart + lineMax + gap
                else
                    lineStart = lineStart - lineMax - gap
                end
                lineMax, col = 0, 1
            end
            local size = heights[k]
            if intoColumns then size = widths[k] end
            if size > lineMax then lineMax = size end
            if k > perLine then
                local x, top = xs[col], lineStart
                if intoColumns then x, top = lineStart, tops[col] end
                local dx, dy = xs[k] - x, tops[k] - top
                if dx > 0.5 or dx < -0.5 or dy > 0.5 or dy < -0.5 then
                    groups[k]:ClearAllPoints()
                    groups[k]:SetPoint("TOPLEFT", "$parent", "TOPLEFT", x, top)
                end
            end
        end
    until true

    self:SetAttribute("wrapping", nil)
]]

-- Set up at load. A /reload during combat can't set up secure frames; then
-- wrapping just waits for combat to end, as it does without the driver.
pcall(function()
    local frame = CreateFrame("Frame", "EditModePlusRaidDriver", UIParent, "SecureHandlerAttributeTemplate")
    if type(frame.SetFrameRef) ~= "function" or not RegisterStateDriver then return end
    frame:SetAttribute("_onattributechanged", SNIPPET)
    -- Never hides it; the point is the re-check that runs the snippet.
    RegisterStateDriver(frame, "visibility", "show")
    driver = frame
end)

local driverRefs = {}     -- frame ref label -> frame already given to the driver
local driverAttrs = {}    -- attribute -> last value given to the driver

local function SetDriverAttribute(name, value)
    if driverAttrs[name] == value then return end
    driverAttrs[name] = value
    driver:SetAttribute(name, value)
end

-- Gives the driver the frames and settings it needs. Attributes on a secure
-- frame can only change out of combat, which is when settings change anyway.
local function SyncDriver(perLine, intoColumns, gap)
    if not DriverWorks() or InCombatLockdown() then return end
    local container = CompactRaidFrameContainer
    if not container then return end
    if driverRefs.container ~= container then
        driver:SetFrameRef("container", container)
        driverRefs.container = container
    end
    for i = 1, RaidGroups.MAX_GROUPS do
        local g = _G["CompactRaidGroup" .. i]
        if g and driverRefs[i] ~= g then
            driver:SetFrameRef("group" .. i, g)
            driverRefs[i] = g
        end
    end
    SetDriverAttribute("gap", gap)
    SetDriverAttribute("intocolumns", intoColumns or nil)
    -- Last: changing it runs the snippet once with everything in place.
    SetDriverAttribute("perline", perLine)
end

---------------------------------------------------------------------------
-- Layout (out of combat)
---------------------------------------------------------------------------

-- Shrinks or grows the container to fit the groups, so Edit Mode's selection
-- box and anything snapped to the raid frames match. Runs a frame later,
-- once the new anchors have been measured.
local function QueueSizeRefresh()
    if sizeQueued then return end
    sizeQueued = true
    C_Timer.After(0, function()
        sizeQueued = false
        local container = CompactRaidFrameContainer
        if not container or IsLocked(container) then return end
        local left, top = SafeCall(container, "GetLeft"), SafeCall(container, "GetTop")
        if not left or not top then return end
        local right, bottom
        for _, g in ipairs(ShownObjects(container, false)) do
            local gr, gb = SafeCall(g, "GetRight"), SafeCall(g, "GetBottom")
            if gr and gb then
                right = math.max(right or gr, gr)
                bottom = math.min(bottom or gb, gb)
            end
        end
        if right and bottom and right > left and top > bottom then
            container:SetSize(right - left, top - bottom)
        end
    end)
end

-- Where groups past the first line go: each new line starts below the
-- tallest group of the line before (or right of the widest, when groups are
-- rows), lined up with the first line's columns (or rows). Groups that aren't
-- full are shorter, so measuring only the group above would leave gaps.
-- Returns group -> { x, y } (TOPLEFT offsets from the container's TOPLEFT),
-- or nil if Blizzard's anchors aren't the ones its flow layout makes.
local function WrappedPositions(container, groups, perLine, intoColumns, gap)
    local first = {}
    for c = 1, math.min(perLine, #groups) do
        local p = blizzardPoint[groups[c]]
        if not p or p[1] ~= "TOPLEFT" or p[2] ~= container or p[3] ~= "TOPLEFT" then return nil end
        first[c] = p
    end
    local positions = {}
    if #groups <= perLine then return positions end

    local lineStart = intoColumns and first[1][4] or first[1][5]
    local lineMax, col = 0, 0
    for k, g in ipairs(groups) do
        col = col + 1
        if col > perLine then
            lineStart = intoColumns and (lineStart + lineMax + gap) or (lineStart - lineMax - gap)
            lineMax, col = 0, 1
        end
        local size = SafeCall(g, intoColumns and "GetWidth" or "GetHeight") or 0
        if size > lineMax then lineMax = size end
        if k > perLine then
            if intoColumns then
                positions[g] = { lineStart, first[col][5] }
            else
                positions[g] = { first[col][4], lineStart }
            end
        end
    end
    return positions
end

local function IsAt(g, container, x, y)
    local point, relativeTo, relativePoint, px, py = g:GetPoint(1)
    return point == "TOPLEFT" and relativeTo == container and relativePoint == "TOPLEFT"
        and px and py and math.abs(px - x) < 0.01 and math.abs(py - y) < 0.01
end

-- Puts groups past the first `perLine` into the grid, and puts any group
-- that's been moved back where Blizzard had it.
function RaidGroups.Apply()
    local container = CompactRaidFrameContainer
    if not container or container.flowPauseUpdates then return end
    local groups = ShownGroups(container)
    local perLine = RaidGroups.UsesSeparateGroups() and RaidGroups.GetPerLine() or nil
    local intoColumns = RaidGroups.WrapsIntoColumns()
    local gap = Gap(container, intoColumns)

    SyncDriver(perLine, intoColumns, gap)

    local positions = perLine and WrappedPositions(container, groups, perLine, intoColumns, gap) or {}
    local needsWork = false
    for _, g in ipairs(groups) do
        local pos = positions[g]
        if pos and not IsAt(g, container, pos[1], pos[2]) then needsWork = true end
        if not pos and not IsAtBlizzardPoint(g) then needsWork = true end
    end
    if not needsWork then
        pending = false
        return
    end
    for _, g in ipairs(groups) do
        if IsLocked(g) then
            -- The secure driver takes over until combat ends.
            pending = true
            return
        end
    end
    pending = false

    for _, g in ipairs(groups) do
        local pos = positions[g]
        if pos then
            if not IsAt(g, container, pos[1], pos[2]) then
                g:ClearAllPoints()
                g:SetPoint("TOPLEFT", container, "TOPLEFT", pos[1], pos[2])
            end
        elseif not IsAtBlizzardPoint(g) then
            local p = blizzardPoint[g]
            g:ClearAllPoints()
            g:SetPoint(p[1], p[2], p[3], p[4], p[5])
        end
    end
    QueueSizeRefresh()
end

-- A group's height follows its member count, and Blizzard resizes it on
-- roster changes without always laying the container out again. In combat
-- the secure driver catches it instead.
local sizeHooked = {}
local function WatchSize(g)
    if sizeHooked[g] or type(g.HookScript) ~= "function" then return end
    sizeHooked[g] = true
    g:HookScript("OnSizeChanged", function()
        if RaidGroups.GetPerLine() then RaidGroups.Apply() end
    end)
end

-- Runs after every Blizzard layout of the raid container.
local function OnBlizzardLayout(container)
    if container ~= CompactRaidFrameContainer or container.flowPauseUpdates then return end
    for _, g in ipairs(ShownGroups(container)) do
        WatchSize(g)
        -- Blizzard just placed every group itself.
        local point, relativeTo, relativePoint, x, y = g:GetPoint(1)
        blizzardPoint[g] = point and { point, relativeTo, relativePoint, x, y } or nil
    end
    RaidGroups.Apply()
end

if type(FlowContainer_DoLayout) == "function" then
    hooksecurefunc("FlowContainer_DoLayout", OnBlizzardLayout)
end

-- The Wrap groups row in the settings block, for the raid frame container.
EditModePlus.FrameSettings.AddRow({
    label = L.WRAP_GROUPS,
    field = RaidGroups.FIELD,
    offText = L.OFF,
    options = function()
        local opts = {}
        for n = 1, RaidGroups.MAX_GROUPS - 1 do
            opts[#opts + 1] = { value = n, text = n == 1 and L.WRAP_AFTER_ONE or L.WRAP_AFTER:format(n) }
        end
        return opts
    end,
    appliesTo = RaidGroups.IsContainer,
    notes = function(e)
        local perLine = e[RaidGroups.FIELD]
        if not RaidGroups.UsesSeparateGroups() then
            return { L.HINT_WRAP_NEEDS_GROUPS }
        elseif RaidGroups.IsPending() then
            return { L.HINT_WRAP_PENDING }
        elseif perLine then
            local hint = RaidGroups.WrapsIntoColumns() and L.HINT_WRAP_COLUMN or L.HINT_WRAP_ROW
            return { hint:format(perLine + 1) }
        end
    end,
    summary = function(perLine) return L.SUMMARY_WRAP:format(perLine) end,
})

EditModePlus.Events.Listen("SettingsChanged", RaidGroups.Apply)
EditModePlus.Events.Listen("SettingsApplied", RaidGroups.Apply)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
local failureReported = false
events:SetScript("OnEvent", function(_, event)
    if driver and not DriverWorks() and not failureReported then
        failureReported = true
        EditModePlus.Print(L.RAID_DRIVER_STOPPED)
    end
    if event == "PLAYER_LOGIN" or pending then
        local wasPending = pending
        RaidGroups.Apply()
        if wasPending then EditModePlus.Events.Send("SettingsApplied") end
    end
end)

-- For tests only (docs/architecture.md, rule 6).
RaidGroups._test = {}

function RaidGroups._test.Driver()
    return driver
end
