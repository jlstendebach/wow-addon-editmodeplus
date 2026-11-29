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
local SafeCall = EditModePlus.SafeCall

local RaidGroups = {}
EditModePlus.RaidGroups = RaidGroups

RaidGroups.PATH = "CompactRaidFrameContainer"
RaidGroups.FIELD = "groupsPerLine"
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
    local e = EditModePlus.GetEntry(RaidGroups.PATH)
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

-- True when a layout change has to wait for combat to end, which only
-- happens if the secure driver couldn't be set up.
function RaidGroups.IsPending()
    return pending and not driver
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
-- places each wrapped group at a measured offset instead of anchoring it to
-- another group. Groups up to `perline` stay where Blizzard put them.
local SNIPPET = [[
    if name ~= "statehidden" and name ~= "perline" then return end
    local perLine = self:GetAttribute("perline")
    if not perLine then return end
    local container = self:GetFrameRef("container")
    if not container or not container:IsVisible() then return end
    local cLeft, cBottom, cWidth, cHeight = container:GetRect()
    if not cLeft then return end
    local cTop = cBottom + cHeight
    local gap = self:GetAttribute("gap") or 0
    local intoColumns = self:GetAttribute("intocolumns")

    local xs, tops, widths, heights = newtable(), newtable(), newtable(), newtable()
    local n = 0
    for i = 1, 8 do
        local g = self:GetFrameRef("group" .. i)
        if g and g:IsShown() then
            local left, bottom, width, height = g:GetRect()
            if not left then return end
            n = n + 1
            widths[n], heights[n] = width, height
            local x, top = left - cLeft, bottom + height - cTop
            if n <= perLine then
                xs[n], tops[n] = x, top
            else
                local a = n - perLine
                if intoColumns then
                    xs[n], tops[n] = xs[a] + widths[a] + gap, tops[a]
                else
                    xs[n], tops[n] = xs[a], tops[a] - heights[a] - gap
                end
                local dx, dy = x - xs[n], top - tops[n]
                if dx > 0.5 or dx < -0.5 or dy > 0.5 or dy < -0.5 then
                    g:ClearAllPoints()
                    g:SetPoint("TOPLEFT", "$parent", "TOPLEFT", xs[n], tops[n])
                end
            end
        end
    end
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
RaidGroups.driver = driver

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
    if not driver or InCombatLockdown() then return end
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

-- Puts groups past the first `perLine` under (or beside) the group one line
-- back, and puts any group that's been moved back where Blizzard had it.
function RaidGroups.Apply()
    local container = CompactRaidFrameContainer
    if not container or container.flowPauseUpdates then return end
    local groups = ShownGroups(container)
    local perLine = RaidGroups.UsesSeparateGroups() and RaidGroups.GetPerLine() or nil
    local intoColumns = RaidGroups.WrapsIntoColumns()
    local gap = Gap(container, intoColumns)

    SyncDriver(perLine, intoColumns, gap)

    local needsWork = false
    for k, g in ipairs(groups) do
        if (perLine and k > perLine) or not IsAtBlizzardPoint(g) then needsWork = true end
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

    for k, g in ipairs(groups) do
        if perLine and k > perLine then
            local anchor = groups[k - perLine]
            g:ClearAllPoints()
            if intoColumns then
                g:SetPoint("TOPLEFT", anchor, "TOPRIGHT", gap, 0)
            else
                g:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
            end
        elseif not IsAtBlizzardPoint(g) then
            local p = blizzardPoint[g]
            g:ClearAllPoints()
            g:SetPoint(p[1], p[2], p[3], p[4], p[5])
        end
    end
    QueueSizeRefresh()
end

-- Runs after every Blizzard layout of the raid container.
local function OnBlizzardLayout(container)
    if container ~= CompactRaidFrameContainer or container.flowPauseUpdates then return end
    for _, g in ipairs(ShownGroups(container)) do
        -- Blizzard just placed every group itself.
        local point, relativeTo, relativePoint, x, y = g:GetPoint(1)
        blizzardPoint[g] = point and { point, relativeTo, relativePoint, x, y } or nil
    end
    RaidGroups.Apply()
end

if type(FlowContainer_DoLayout) == "function" then
    hooksecurefunc("FlowContainer_DoLayout", OnBlizzardLayout)
end

EditModePlus.RegisterListener(RaidGroups.Apply)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" or pending then
        local wasPending = pending
        RaidGroups.Apply()
        if wasPending then EditModePlus.Notify() end
    end
end)
