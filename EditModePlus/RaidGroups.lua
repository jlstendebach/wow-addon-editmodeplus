-- Raid group wrapping: with separate raid groups, Blizzard puts every group in
-- one long line (side-by-side columns, or stacked rows with horizontal
-- groups). This starts a new line after a set number of groups, so groups
-- 5-8 can sit under groups 1-4.
--
-- Blizzard's flow layout always gives each group its own line and can't wrap
-- lines, so instead of changing its settings this re-anchors the groups right
-- after each Blizzard layout. Group frames hold secure unit buttons, so they
-- can't be moved in combat: a roster change mid-fight shows Blizzard's layout
-- until combat ends.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local SafeCall = EditModePlus.SafeCall

local RaidGroups = {}
EditModePlus.RaidGroups = RaidGroups

RaidGroups.PATH = "CompactRaidFrameContainer"
RaidGroups.FIELD = "groupsPerLine"
RaidGroups.MAX_GROUPS = 8

local blizzardPoint = {}  -- group frame -> anchor from Blizzard's last layout
local moved = {}          -- group frame -> true while re-anchored by us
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

function RaidGroups.IsPending()
    return pending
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
-- back, and puts any group we moved earlier back where Blizzard had it.
function RaidGroups.Apply()
    local container = CompactRaidFrameContainer
    if not container or container.flowPauseUpdates then return end
    local groups = ShownGroups(container)
    local perLine = RaidGroups.UsesSeparateGroups() and RaidGroups.GetPerLine() or nil

    local needsWork = false
    for k, g in ipairs(groups) do
        if (perLine and k > perLine) or moved[g] then needsWork = true end
    end
    if not needsWork then
        pending = false
        return
    end
    for _, g in ipairs(groups) do
        if IsLocked(g) then
            pending = true
            return
        end
    end
    pending = false

    local intoColumns = RaidGroups.WrapsIntoColumns()
    local gap = (intoColumns and container.flowVerticalSpacing or container.flowHorizontalSpacing) or 0
    for k, g in ipairs(groups) do
        if perLine and k > perLine then
            local anchor = groups[k - perLine]
            g:ClearAllPoints()
            if intoColumns then
                g:SetPoint("TOPLEFT", anchor, "TOPRIGHT", gap, 0)
            else
                g:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -gap)
            end
            moved[g] = true
        elseif moved[g] then
            local p = blizzardPoint[g]
            if p then
                g:ClearAllPoints()
                g:SetPoint(p[1], p[2], p[3], p[4], p[5])
            end
            moved[g] = nil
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
        moved[g] = nil
    end
    RaidGroups.Apply()
end

if type(FlowContainer_DoLayout) == "function" then
    hooksecurefunc("FlowContainer_DoLayout", OnBlizzardLayout)
end

EditModePlus.RegisterListener(RaidGroups.Apply)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function()
    if pending then
        RaidGroups.Apply()
        EditModePlus.Notify()
    end
end)
