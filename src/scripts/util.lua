--[[
  Shared UE4SS / UObject helpers. Keep this free of mod policy (no pin rules).
]]

local Util = {}

--- @param value any
--- @return boolean
function Util.isValidUObject(value)
    if type(value) ~= "userdata" then
        return false
    end
    local ok, valid = pcall(function()
        return value.IsValid ~= nil and value:IsValid()
    end)
    return ok and valid == true
end

--- @param v any
--- @return { X: number, Y: number, Z: number }
function Util.vec3(v)
    if type(v) ~= "userdata" and type(v) ~= "table" then
        return { X = 0, Y = 0, Z = 0 }
    end
    return {
        X = tonumber(v.X) or 0,
        Y = tonumber(v.Y) or 0,
        Z = tonumber(v.Z) or 0,
    }
end

--- Unwrap UE4SS out-params / TSharedRef-style wrappers when present.
--- @param value any
--- @return any
function Util.unwrapParam(value)
    if value == nil then
        return nil
    end
    if type(value) == "userdata" then
        local ok, got = pcall(function()
            if value.get ~= nil then
                return value:get()
            end
            return nil
        end)
        if ok and got ~= nil then
            return got
        end
    end
    return value
end

--- @param tag any
--- @return string
function Util.tagToString(tag)
    if tag == nil then
        return ""
    end
    local ok, s = pcall(function()
        if tag.TagName ~= nil then
            local name = tag.TagName
            if type(name) == "string" then
                return name
            end
            if name.ToString ~= nil then
                return name:ToString()
            end
        end
        if tag.ToString ~= nil then
            return tag:ToString()
        end
        return tostring(tag)
    end)
    if ok and type(s) == "string" then
        return s
    end
    return ""
end

--- FString → Lua string. Never use tostring() on FString (yields "FString: 0x…").
--- @param value any
--- @return string
function Util.fstringToLua(value)
    if value == nil then
        return ""
    end
    if type(value) == "string" then
        return value
    end
    local ok, s = pcall(function()
        if value.ToString ~= nil then
            return value:ToString()
        end
        return nil
    end)
    if ok and type(s) == "string" then
        return s
    end
    return ""
end

--- @param actor any
--- @return string
function Util.shortClassName(actor)
    if not Util.isValidUObject(actor) then
        return ""
    end
    local ok, full = pcall(function()
        return actor:GetFullName()
    end)
    if not ok or type(full) ~= "string" then
        return ""
    end
    -- "BP_Foo_C /Game/.../BP_Foo.BP_Foo_C" → BP_Foo_C
    local leaf = string.match(full, "([^%s%.]+)$")
    return leaf or full
end

--- @param actor any
--- @return { X: number, Y: number, Z: number }|nil
function Util.tryActorLocation(actor)
    if not Util.isValidUObject(actor) then
        return nil
    end
    local ok, loc = pcall(function()
        return actor:K2_GetActorLocation()
    end)
    if ok and loc ~= nil then
        return Util.vec3(loc)
    end
    return nil
end

--- @param obj any
--- @param field string
--- @return boolean|nil
function Util.readBool(obj, field)
    if not Util.isValidUObject(obj) then
        return nil
    end
    local ok, value = pcall(function()
        return obj[field]
    end)
    if ok and type(value) == "boolean" then
        return value
    end
    return nil
end

--- FindAllOf wrapper that tolerates 0 hits / errors.
--- @param className string
--- @param fn fun(actor: any)
function Util.foreachFound(className, fn)
    local ok, found = pcall(FindAllOf, className)
    if not ok or found == nil then
        return
    end
    if type(found) == "userdata" then
        -- Single hit sometimes returned as bare UObject
        if Util.isValidUObject(found) then
            fn(found)
        end
        return
    end
    if type(found) ~= "table" then
        return
    end
    for _, actor in pairs(found) do
        if Util.isValidUObject(actor) then
            fn(actor)
        end
    end
end

--- @return number
function Util.nowMs()
    return math.floor(os.clock() * 1000)
end

return Util
