--[[
  Load player config.lua and merge with hard defaults from design.md.
  Thumb controls never write this file.
]]

local Paths = require("paths")
local Log = require("log")

local ConfigStore = {}

--- Built-in defaults when config.lua is missing or incomplete.
local HARD_DEFAULTS = {
    pinsDefaultShown = true,
    pinScale = 0.4,
    -- End-user / omitted-key default. Dev repo config.lua sets debugLogs = true.
    debugLogs = false,
    filterLabel = {
        x = -39, -- paper-local; +X up, +Y right — above coord row, bottom-right
        y = 35,
    },
    types = {
        chests = { enabled = true, color = { R = 255, G = 114, B = 33 } },
        guns = { enabled = true, color = { R = 5, G = 33, B = 248 } },
        ammoCrates = { enabled = true, color = { R = 64, G = 224, B = 208 } },
        valuables = { enabled = true, color = { R = 3, G = 144, B = 48 } },
        artifacts = { enabled = true, color = { R = 146, G = 22, B = 223 } },
    },
}

--- Canonical cycle / config key order for loot kinds.
local TYPE_ORDER = { "chests", "guns", "valuables", "artifacts" }

--- Pin kinds that have config enabled/color but are not ThumbUp cycle steps.
--- @type string[]
local EXTRA_TYPES = { "ammoCrates" }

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
        -- Log may still be disabled during first load; message deferred via return nil.
        return nil
    end
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

--- Load and merge config from disk; always returns a complete config table.
--- Seeds and merges both TYPE_ORDER cycle categories and EXTRA_TYPES pin kinds.
--- Does not enable logging itself — call Log.setEnabled(cfg.debugLogs) from main after load.
--- @return table config with pinsDefaultShown, pinScale, debugLogs, filterLabel, types, typeOrder, configPath, configLoaded, configParseError
function ConfigStore.load()
    local cfg = {
        pinsDefaultShown = HARD_DEFAULTS.pinsDefaultShown,
        pinScale = HARD_DEFAULTS.pinScale,
        debugLogs = HARD_DEFAULTS.debugLogs,
        filterLabel = {
            x = HARD_DEFAULTS.filterLabel.x,
            y = HARD_DEFAULTS.filterLabel.y,
        },
        types = {},
        configPath = nil,
        configLoaded = false,
        configParseError = false,
    }
    for _, key in ipairs(TYPE_ORDER) do
        local t = HARD_DEFAULTS.types[key]
        cfg.types[key] = {
            enabled = t.enabled,
            color = deepCopyColor(t.color),
        }
    end
    for _, key in ipairs(EXTRA_TYPES) do
        local t = HARD_DEFAULTS.types[key]
        cfg.types[key] = {
            enabled = t.enabled,
            color = deepCopyColor(t.color),
        }
    end

    local path = Paths.configFile()
    cfg.configPath = path
    local f = io.open(path, "r")
    local fileExists = f ~= nil
    if f then
        f:close()
    end
    local fileCfg = readLuaTable(path)
    if fileCfg then
        if fileCfg.pinsDefaultShown ~= nil then
            cfg.pinsDefaultShown = fileCfg.pinsDefaultShown and true or false
        end
        if fileCfg.pinScale ~= nil then
            cfg.pinScale = tonumber(fileCfg.pinScale) or cfg.pinScale
        end
        if fileCfg.debugLogs ~= nil then
            cfg.debugLogs = fileCfg.debugLogs and true or false
        end
        if type(fileCfg.filterLabel) == "table" then
            local fl = fileCfg.filterLabel
            if fl.x ~= nil then
                cfg.filterLabel.x = tonumber(fl.x) or cfg.filterLabel.x
            end
            if fl.y ~= nil then
                cfg.filterLabel.y = tonumber(fl.y) or cfg.filterLabel.y
            end
        end
        if type(fileCfg.types) == "table" then
            for _, key in ipairs(TYPE_ORDER) do
                if fileCfg.types[key] then
                    mergeType(cfg.types[key], fileCfg.types[key])
                end
            end
            for _, key in ipairs(EXTRA_TYPES) do
                if fileCfg.types[key] then
                    mergeType(cfg.types[key], fileCfg.types[key])
                end
            end
        end
        cfg.configLoaded = true
    else
        cfg.configLoaded = false
        cfg.configParseError = fileExists
    end

    cfg.typeOrder = TYPE_ORDER
    return cfg
end

--- Emit deferred config-load debug lines after Log.setEnabled.
--- @param cfg table result of ConfigStore.load
--- @return nil
function ConfigStore.logStatus(cfg)
    if cfg.configLoaded then
        Log.debug("config loaded from %s", tostring(cfg.configPath))
    elseif cfg.configParseError then
        Log.debug("config parse failed at %s — using defaults", tostring(cfg.configPath))
    else
        Log.debug("config missing at %s — using defaults", tostring(cfg.configPath))
    end
end

--- Return the canonical loot-type key order (shared with visibility cycle).
--- @return string[]
function ConfigStore.typeOrder()
    return TYPE_ORDER
end

return ConfigStore
