--[[
  Persisted visibility state. Separate from config.lua so player edits are never clobbered.
  Written to <LuaMods>/LootMap/runtime.lua
]]

local Paths = require("paths")

local RuntimeStore = {}

local function readLuaTable(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local body = f:read("*a")
    f:close()
    if not body or body == "" then
        return nil
    end
    local chunk = load(body, "@" .. path)
    if not chunk then
        return nil
    end
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function serialize(state)
    local cat = state.category
    if type(cat) ~= "string" then
        cat = "all"
    end
    return string.format(
        "return {\n    shown = %s,\n    category = %q,\n}\n",
        state.shown and "true" or "false",
        cat
    )
end

--- Seed from config when runtime file is absent.
--- @param config table
--- @return { shown: boolean, category: string }
function RuntimeStore.load(config)
    local path = Paths.runtimeFile()
    local data = readLuaTable(path)
    if data then
        local category = data.category
        if category ~= "all"
            and category ~= "chests"
            and category ~= "guns"
            and category ~= "valuables"
            and category ~= "artifacts"
        then
            category = "all"
        end
        print(string.format("[LootMap] runtime loaded from %s\n", path))
        return {
            shown = data.shown ~= false,
            category = category,
        }
    end

    return {
        shown = config.pinsDefaultShown ~= false,
        category = "all",
    }
end

--- @param state { shown: boolean, category: string }
--- @return boolean
function RuntimeStore.save(state)
    local path = Paths.runtimeFile()
    local f = io.open(path, "w")
    if not f then
        print(string.format("[LootMap] failed to write runtime %s\n", path))
        return false
    end
    f:write(serialize(state))
    f:close()
    return true
end

return RuntimeStore
