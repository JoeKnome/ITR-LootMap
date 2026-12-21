--[[
  Load the player's config.ini and merge it over hard defaults.

  The zip ships no config file. On first load, when config.ini is missing,
  the mod writes a commented default file, so later updates never overwrite
  the player's settings. If a config.lua from LootMap 1.x is still there, its
  values are carried into the new file and the old file is renamed to
  config.lua.old.

  Missing settings fall back to defaults silently. A value that isn't usable,
  an unknown setting name (likely a typo) or a line that can't be read falls
  back too, with a player-facing warning printed even with debugLogs off.
  Loading never throws.
]]

local Paths = require("paths")
local Log = require("log")
local Ini = require("ini")

local ConfigStore = {}

--- Canonical cycle / config key order for loot kinds (B-button filter cycle).
--- Large ammo crates are not a cycle step; they show with Guns and All.
--- @type string[]
local TYPE_ORDER = { "chests", "guns", "valuables", "artifacts" }

--- Every pin kind, in the order the config file lists them.
--- @type string[]
local FILE_TYPES = { "chests", "guns", "ammoCrates", "valuables", "artifacts" }

--- Built-in defaults when config.ini is missing or incomplete.
--- debugLogs and filterLabel are not in the generated file; they're read if present.
local HARD_DEFAULTS = {
    pinScale = 0.4,
    debugLogs = false,
    filterLabel = {
        x = -39, -- paper-local; +X up, +Y right (above coord row, bottom-right)
        y = 35,
    },
    types = {
        chests = { enabled = true, color = { R = 255, G = 114, B = 33 } }, -- orange
        guns = { enabled = true, color = { R = 5, G = 33, B = 248 } }, -- royal blue
        ammoCrates = { enabled = true, color = { R = 64, G = 224, B = 208 } }, -- turquoise
        valuables = { enabled = true, color = { R = 3, G = 144, B = 48 } }, -- emerald green
        artifacts = { enabled = true, color = { R = 146, G = 22, B = 223 } }, -- grape purple
    },
}

--- Recognised settings, by lowercased name.
--- @type table<string, boolean>
local KNOWN_KEYS = {
    pinscale = true,
    debuglogs = true,
    filterlabelx = true,
    filterlabely = true,
}
for _, key in ipairs(FILE_TYPES) do
    KNOWN_KEYS[key:lower()] = true
    KNOWN_KEYS[key:lower() .. "color"] = true
end

--- Copy an RGB color table.
--- @param c { R: number, G: number, B: number }
--- @return { R: number, G: number, B: number }
local function copyColor(c)
    return { R = c.R, G = c.G, B = c.B }
end

--- Build a complete settings table from the hard defaults.
--- @return table settings with pinScale, debugLogs, filterLabel, types
local function defaults()
    local s = {
        pinScale = HARD_DEFAULTS.pinScale,
        debugLogs = HARD_DEFAULTS.debugLogs,
        filterLabel = { x = HARD_DEFAULTS.filterLabel.x, y = HARD_DEFAULTS.filterLabel.y },
        types = {},
    }
    for _, key in ipairs(FILE_TYPES) do
        local t = HARD_DEFAULTS.types[key]
        s.types[key] = { enabled = t.enabled, color = copyColor(t.color) }
    end
    return s
end

--- Format a number without float noise (0.4, not 0.40000000000000002).
--- @param n number
--- @return string
local function num(n)
    return string.format("%g", n)
end

--- Render config.ini text for the given settings. Player settings always;
--- debugLogs and filterLabel only when they differ from the defaults (migration).
--- @param s table settings as returned by defaults()
--- @return string CRLF text
function ConfigStore.renderText(s)
    local lines = {
        "; LootMap settings",
        "; Change a value, save, then restart the game.",
        "; Delete this file to get the defaults back.",
        "",
        "; Size of the loot pins on the map. Default 0.4; raise it for bigger pins.",
        "pinScale = " .. num(s.pinScale),
        "",
        "; Which loot gets pins. Set a type to false to hide its pins and skip it",
        "; when you press B on the map. Large ammo crates show with Guns and All.",
    }
    for _, key in ipairs(FILE_TYPES) do
        table.insert(lines, key .. " = " .. tostring(s.types[key].enabled))
    end
    table.insert(lines, "")
    table.insert(lines, "; Pin colors as red, green, blue, each from 0 to 255.")
    for _, key in ipairs(FILE_TYPES) do
        local c = s.types[key].color
        table.insert(lines, string.format("%sColor = %d, %d, %d", key, c.R, c.G, c.B))
    end
    local extra = {}
    if s.debugLogs ~= HARD_DEFAULTS.debugLogs then
        table.insert(extra, "debugLogs = " .. tostring(s.debugLogs))
    end
    if s.filterLabel.x ~= HARD_DEFAULTS.filterLabel.x or s.filterLabel.y ~= HARD_DEFAULTS.filterLabel.y then
        table.insert(extra, "filterLabelX = " .. num(s.filterLabel.x))
        table.insert(extra, "filterLabelY = " .. num(s.filterLabel.y))
    end
    if #extra > 0 then
        table.insert(lines, "")
        for _, line in ipairs(extra) do
            table.insert(lines, line)
        end
    end
    table.insert(lines, "")
    return table.concat(lines, "\r\n")
end

--- Text of the config.ini written on first load (all defaults).
--- @type string
ConfigStore.DEFAULT_TEXT = ConfigStore.renderText(defaults())

--- Parse a color written as three whole numbers 0-255 ("255, 114, 33").
--- Commas, spaces and surrounding parentheses are all accepted.
--- @param value string
--- @return { R: integer, G: integer, B: integer }|nil color, or nil when unreadable
function ConfigStore.parseColor(value)
    local inner = value:gsub("^%s*%(", ""):gsub("%)%s*$", "")
    local parts = {}
    for part in inner:gmatch("[^,%s]+") do
        table.insert(parts, part)
    end
    if #parts ~= 3 then
        return nil
    end
    local rgb = {}
    for i, part in ipairs(parts) do
        local n = tonumber(part)
        if n == nil or n ~= n or n < 0 or n > 255 or n % 1 ~= 0 then
            return nil
        end
        rgb[i] = math.tointeger(n) or n
    end
    return { R = rgb[1], G = rgb[2], B = rgb[3] }
end

--- Parse a true/false setting.
--- @param entry IniEntry the setting's entry
--- @param fallback boolean value to use when unreadable
--- @param warnings string[] list to append a warning to
--- @return boolean
local function parseBool(entry, fallback, warnings)
    local v = entry.value:lower()
    if v == "true" or v == "yes" or v == "on" or v == "1" then
        return true
    end
    if v == "false" or v == "no" or v == "off" or v == "0" then
        return false
    end
    table.insert(warnings, string.format(
        "config.ini line %d: %s = %q is not true or false; using %s",
        entry.line, entry.key, entry.value, tostring(fallback)))
    return fallback
end

--- Parse a number setting.
--- @param entry IniEntry the setting's entry
--- @param fallback number value to use when unreadable
--- @param positive boolean when true, 0 and negatives are rejected
--- @param warnings string[] list to append a warning to
--- @return number
local function parseNumber(entry, fallback, positive, warnings)
    local n = tonumber(entry.value)
    if n ~= nil and n == n and n ~= math.huge and n ~= -math.huge and (not positive or n > 0) then
        return n
    end
    table.insert(warnings, string.format(
        "config.ini line %d: %s = %q is not %s; using %s",
        entry.line, entry.key, entry.value, positive and "a number above 0" or "a number", num(fallback)))
    return fallback
end

--- Apply parsed INI text over a settings table.
--- @param s table settings to update in place (from defaults())
--- @param text string config.ini contents
--- @param warnings string[] list to append warnings to
--- @return table s
function ConfigStore.applyText(s, text, warnings)
    local entries, problems = Ini.parse(text)
    for _, problem in ipairs(problems) do
        table.insert(warnings, "config.ini " .. problem)
    end
    for lower, entry in pairs(entries) do
        if not KNOWN_KEYS[lower] then
            table.insert(warnings, string.format(
                "config.ini line %d: unknown setting %q (ignored; check the spelling)", entry.line, entry.key))
        end
    end

    --- Look up a non-empty entry by setting name.
    --- @param name string setting name in any case
    --- @return IniEntry|nil
    local function get(name)
        local e = entries[name:lower()]
        if e and e.value ~= "" then
            return e
        end
        return nil
    end

    local e = get("pinScale")
    if e then
        s.pinScale = parseNumber(e, s.pinScale, true, warnings)
    end
    e = get("debugLogs")
    if e then
        s.debugLogs = parseBool(e, s.debugLogs, warnings)
    end
    e = get("filterLabelX")
    if e then
        s.filterLabel.x = parseNumber(e, s.filterLabel.x, false, warnings)
    end
    e = get("filterLabelY")
    if e then
        s.filterLabel.y = parseNumber(e, s.filterLabel.y, false, warnings)
    end
    for _, key in ipairs(FILE_TYPES) do
        local t = s.types[key]
        e = get(key)
        if e then
            t.enabled = parseBool(e, t.enabled, warnings)
        end
        e = get(key .. "Color")
        if e then
            local color = ConfigStore.parseColor(e.value)
            if color then
                t.color = color
            else
                table.insert(warnings, string.format(
                    "config.ini line %d: %s = %q is not red, green, blue (three numbers from 0 to 255); using %d, %d, %d",
                    e.line, e.key, e.value, t.color.R, t.color.G, t.color.B))
            end
        end
    end
    return s
end

--- Read settings from a LootMap 1.x config.lua (a Lua table). Runs the file in
--- an empty environment, so it can't reach game or library functions.
--- @param text string config.lua contents
--- @return table|nil settings (from defaults(), overridden), or nil when unreadable
function ConfigStore.settingsFromLegacy(text)
    local chunk = load(text, "@config.lua", "t", {})
    if not chunk then
        return nil
    end
    local ok, data = pcall(chunk)
    if not ok or type(data) ~= "table" then
        return nil
    end
    local s = defaults()
    if type(data.pinScale) == "number" and data.pinScale > 0 then
        s.pinScale = data.pinScale
    end
    if type(data.debugLogs) == "boolean" then
        s.debugLogs = data.debugLogs
    end
    if type(data.filterLabel) == "table" then
        s.filterLabel.x = tonumber(data.filterLabel.x) or s.filterLabel.x
        s.filterLabel.y = tonumber(data.filterLabel.y) or s.filterLabel.y
    end
    if type(data.types) == "table" then
        for _, key in ipairs(FILE_TYPES) do
            local src = data.types[key]
            if type(src) == "table" then
                if type(src.enabled) == "boolean" then
                    s.types[key].enabled = src.enabled
                end
                if type(src.color) == "table" then
                    local c = ConfigStore.parseColor(string.format("%s, %s, %s",
                        tostring(src.color.R), tostring(src.color.G), tostring(src.color.B)))
                    if c then
                        s.types[key].color = c
                    end
                end
            end
        end
    end
    return s
end

--- Read a whole file.
--- @param path string filesystem path
--- @return string|nil text contents, or nil when the file can't be opened
local function readFile(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local text = f:read("a")
    f:close()
    return text or ""
end

--- Write a whole file.
--- @param path string filesystem path
--- @param text string contents
--- @return boolean written
--- @return string|nil err reason when not written
local function writeFile(path, text)
    local f, err = io.open(path, "wb")
    if not f then
        return false, tostring(err)
    end
    local ok, writeErr = f:write(text)
    f:close()
    if not ok then
        return false, tostring(writeErr)
    end
    return true, nil
end

--- Load config.ini (creating it when missing, from a 1.x config.lua if one is
--- there); always returns a complete config table. Does not log; call
--- ConfigStore.logStatus after Log.setEnabled.
--- @return table config with pinScale, debugLogs, filterLabel, types, typeOrder, configPath, status ("loaded"|"created"|"migrated"|"missing"), warnings
function ConfigStore.load()
    local cfg = defaults()
    cfg.configPath = Paths.configFile()
    cfg.status = "loaded"
    cfg.warnings = {}
    cfg.typeOrder = TYPE_ORDER

    local text = readFile(cfg.configPath)
    if text == nil then
        local legacyPath = Paths.legacyConfigFile()
        local legacyText = readFile(legacyPath)
        local legacy = legacyText and ConfigStore.settingsFromLegacy(legacyText)
        text = ConfigStore.renderText(legacy or defaults())
        local written, err = writeFile(cfg.configPath, text)
        if not written then
            cfg.status = "missing"
            table.insert(cfg.warnings, string.format(
                "could not create config.ini (%s); using default settings", tostring(err)))
        elseif legacyText then
            cfg.status = "migrated"
            if not legacy then
                table.insert(cfg.warnings,
                    "could not read the old config.lua; config.ini starts with default settings")
            end
            os.remove(legacyPath .. ".old")
            os.rename(legacyPath, legacyPath .. ".old")
        else
            cfg.status = "created"
        end
    end

    ConfigStore.applyText(cfg, text, cfg.warnings)
    return cfg
end

--- Print config warnings (always) and status lines (debug only).
--- Call once after Log.setEnabled.
--- @param cfg table result of ConfigStore.load
--- @return nil
function ConfigStore.logStatus(cfg)
    for _, warning in ipairs(cfg.warnings or {}) do
        Log.always("WARNING: %s", warning)
    end
    Log.debug("config %s: %s", tostring(cfg.status), tostring(cfg.configPath))
    Log.debug("pinScale=%s filterLabel=%s,%s", num(cfg.pinScale), num(cfg.filterLabel.x), num(cfg.filterLabel.y))
end

return ConfigStore
