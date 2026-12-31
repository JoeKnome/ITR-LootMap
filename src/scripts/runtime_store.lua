--[[
  Persisted visibility state, and which defaults config.ini is up to. Separate from config.ini so player edits are never clobbered.
  Written to <LuaMods>/LootMap/runtime.lua
]]

local Paths = require("paths")
local Log = require("log")

local RuntimeStore = {}

--- Load a Lua file that returns a table.
--- @param path string filesystem path
--- @return table|nil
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

--- Serialize visibility state to a Lua return-table source string.
--- @param state { shown: boolean, category: string, defaults: integer|nil }
--- @return string file body
local function serialize(state)
    local cat = state.category
    if type(cat) ~= "string" then
        cat = "all"
    end
    return string.format(
        "return {\n    shown = %s,\n    category = %q,\n    defaults = %d,\n}\n",
        state.shown and "true" or "false",
        cat,
        state.defaults or 0
    )
end

--- Load runtime visibility. Without runtime.lua (first run) pins start shown on All.
--- defaults is the ConfigStore.DEFAULTS_REVISION that config.ini is up to.
--- @return { shown: boolean, category: string, defaults: integer }
function RuntimeStore.load()
    local path = Paths.runtimeFile()
    local data = readLuaTable(path)
    if data then
        local category = data.category
        if category ~= "all"
            and category ~= "chests"
            and category ~= "guns"
            and category ~= "valuables"
            and category ~= "artifacts"
            and category ~= "collectibles"
        then
            category = "all"
        end
        return {
            shown = data.shown ~= false,
            category = category,
            defaults = math.tointeger(data.defaults) or 0,
        }
    end

    return {
        shown = true,
        category = "all",
        defaults = 0,
    }
end

--- Persist visibility state to runtime.lua (does not touch config.ini).
--- @param state { shown: boolean, category: string, defaults: integer|nil }
--- @return boolean true if write succeeded
function RuntimeStore.save(state)
    local path = Paths.runtimeFile()
    local f = io.open(path, "w")
    if not f then
        Log.debug("failed to write runtime %s", path)
        return false
    end
    f:write(serialize(state))
    f:close()
    return true
end

return RuntimeStore
