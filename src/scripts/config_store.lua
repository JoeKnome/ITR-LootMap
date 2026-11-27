--[[
  Load player config.lua and merge with hard defaults from design.md.
  Thumb controls never write this file.
]]

local Paths = require("paths")

local ConfigStore = {}

--- Built-in defaults when config.lua is missing or incomplete.
local HARD_DEFAULTS = {
    pinsDefaultShown = true,
    pinScale = 0.4,
    types = {
        chests = { enabled = true, color = { R = 255, G = 114, B = 33 } },
        guns = { enabled = true, color = { R = 5, G = 33, B = 248 } },
        valuables = { enabled = true, color = { R = 3, G = 144, B = 48 } },
        artifacts = { enabled = true, color = { R = 146, G = 22, B = 223 } },
    },
}

--- Canonical cycle / config key order for loot kinds.
local TYPE_ORDER = { "chests", "guns", "valuables", "artifacts" }

--- Copy an RGB table; invalid input becomes white.
--- @param c any color table with R/G/B or nil
--- @return { R: number, G: number, B: number }
local function deepCopyColor(c)
    if type(c) ~= "table" then
        return { R = 255, G = 255, B = 255 }
    end
    return {
        R = tonumber(c.R) or 255,
        G = tonumber(c.G) or 255,
        B = tonumber(c.B) or 255,
    }
end

--- Merge enabled/color from src into dst type entry (mutates dst).
--- @param dst table destination type config { enabled, color }
--- @param src table|nil partial overrides from file
--- @return table dst
local function mergeType(dst, src)
    if type(src) ~= "table" then
        return dst
    end
    if src.enabled ~= nil then
        dst.enabled = src.enabled and true or false
    end
    if src.color ~= nil then
        dst.color = deepCopyColor(src.color)
    end
    return dst
end

--- Load a Lua file that returns a table (config format).
--- @param path string filesystem path
--- @return table|nil parsed table, or nil on missing/invalid file
local function readLuaTable(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local body = f:read("*a")
    f:close()
    if body == nil or body == "" then
        return nil
    end
    local chunk, err = load(body, "@" .. path)
    if not chunk then
        print(string.format("[LootMap] config parse error: %s\n", tostring(err)))
        return nil
    end
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

--- Load and merge config from disk; always returns a complete config table.
--- @return table config with pinsDefaultShown, pinScale, types, typeOrder
function ConfigStore.load()
    local cfg = {
        pinsDefaultShown = HARD_DEFAULTS.pinsDefaultShown,
        pinScale = HARD_DEFAULTS.pinScale,
        types = {},
    }
    for _, key in ipairs(TYPE_ORDER) do
        local t = HARD_DEFAULTS.types[key]
        cfg.types[key] = {
            enabled = t.enabled,
            color = deepCopyColor(t.color),
        }
    end

    local path = Paths.configFile()
    local fileCfg = readLuaTable(path)
    if fileCfg then
        if fileCfg.pinsDefaultShown ~= nil then
            cfg.pinsDefaultShown = fileCfg.pinsDefaultShown and true or false
        end
        if fileCfg.pinScale ~= nil then
            cfg.pinScale = tonumber(fileCfg.pinScale) or cfg.pinScale
        end
        if type(fileCfg.types) == "table" then
            for _, key in ipairs(TYPE_ORDER) do
                if fileCfg.types[key] then
                    mergeType(cfg.types[key], fileCfg.types[key])
                end
            end
        end
        print(string.format("[LootMap] config loaded from %s\n", path))
    else
        print(string.format("[LootMap] config missing at %s — using defaults\n", path))
    end

    cfg.typeOrder = TYPE_ORDER
    return cfg
end

--- Return the canonical loot-type key order (shared with visibility cycle).
--- @return string[]
function ConfigStore.typeOrder()
    return TYPE_ORDER
end

return ConfigStore
