-- Paths (Core): naming any frame or texture so it can be found again after a
-- reload. A path is a global name followed by parentKey steps, e.g.
-- "MainActionBar.EndCaps.LeftEndCap". Paths never depend on table
-- addresses, so they survive reloads.

local _, ns = ...
local EditModePlus = ns.EditModePlus
local SafeCall = EditModePlus.SafeCall

local Paths = {}
EditModePlus.Paths = Paths

local known = {}   -- object -> the path settings were applied to it by

-- "frame" for anything with a strata, "region" for textures and font strings.
function Paths.GetKind(obj)
    if type(obj) ~= "table" then return nil end
    if type(obj.SetFrameStrata) == "function" then return "frame" end
    if type(obj.SetDrawLayer) == "function" then return "region" end
    return nil
end

function Paths.Resolve(path)
    if type(path) ~= "string" or path == "" then return nil end
    local obj
    for part in path:gmatch("[^%.]+") do
        if obj == nil then
            obj = _G[part]
        else
            if type(obj) ~= "table" then return nil end
            local nextObj = rawget(obj, part)
            if nextObj == nil and tonumber(part) then
                nextObj = rawget(obj, tonumber(part))
            end
            obj = nextObj
        end
        if obj == nil then return nil end
    end
    if Paths.GetKind(obj) then return obj end
    return nil
end

function Paths.GetParentOf(obj)
    return SafeCall(obj, "GetParent")
end

local function FindKey(parent, child)
    if type(parent) ~= "table" then return nil end
    local key = SafeCall(child, "GetParentKey")
    if type(key) == "string" and rawget(parent, key) == child then return key end
    for k, v in pairs(parent) do
        if v == child then
            if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
            if type(k) == "number" then return tostring(k) end
        end
    end
    return nil
end

-- An object's path stays the one its settings were applied by (Frames).
function Paths.Remember(obj, path)
    known[obj] = path
end

-- Returns a stable path for obj, or nil if it has no name we can find again.
function Paths.GetPath(obj)
    if type(obj) ~= "table" or SafeCall(obj, "IsForbidden") then return nil end
    if known[obj] then return known[obj] end

    local debugName = SafeCall(obj, "GetDebugName")
    if type(debugName) == "string" and Paths.Resolve(debugName) == obj then
        return debugName
    end

    local parts, cur = {}, obj
    for _ = 1, 25 do
        local name = SafeCall(cur, "GetName")
        if type(name) == "string" and not name:find("%.") and _G[name] == cur then
            table.insert(parts, 1, name)
            local path = table.concat(parts, ".")
            if Paths.Resolve(path) == obj then return path end
            return nil
        end
        local parent = Paths.GetParentOf(cur)
        local key = parent and FindKey(parent, cur)
        if not key then return nil end
        table.insert(parts, 1, key)
        cur = parent
    end
    return nil
end
