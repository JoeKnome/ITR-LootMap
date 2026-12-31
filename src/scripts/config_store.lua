--[[
  Load the player's config.ini and merge it over hard defaults.

  The zip ships no config file. On first load, when config.ini is missing,
  the mod writes a commented default file, so later updates never overwrite
  the player's settings. A player setting that an existing file lacks (a new
  one after an update) is added to it at its default, and a value that is still
  the default of an earlier version is replaced by the new default, once. If a config.lua from LootMap 1.x is still there, its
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

--- Filter categories in the order the B button steps through them. What each
--- one shows is in visibility.lua.
--- @type string[]
local TYPE_ORDER = { "chests", "guns", "valuables", "artifacts", "collectibles" }

--- Every pin kind, in the order the config file lists them.
--- @type string[]
local FILE_TYPES = { "chests", "guns", "ammoCrates", "valuables", "artifacts", "lore", "decorations" }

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
        chests = { enabled = true, color = { R = 255, G = 70, B = 8 } }, -- orange
        guns = { enabled = true, color = { R = 5, G = 33, B = 248 } }, -- royal blue
        ammoCrates = { enabled = true, color = { R = 64, G = 224, B = 208 } }, -- turquoise
        valuables = { enabled = true, color = { R = 3, G = 144, B = 48 } }, -- emerald green
        artifacts = { enabled = true, color = { R = 146, G = 22, B = 223 } }, -- grape purple
        lore = { enabled = false, color = { R = 255, G = 220, B = 20 } }, -- yellow
        decorations = { enabled = false, color = { R = 150, G = 95, B = 8 } }, -- dijon mustard
    },
}

--- Player settings whose default changed: the value that earlier releases wrote
--- to config.ini. When a default changes, add its old value here with the next
--- revision number.
--- @type { revision: integer, key: string, old: string }[]
local CHANGED_DEFAULTS = {
    { revision = 1, key = "chestsColor", old = "255, 114, 33" }, -- until 2.0.3
}

--- Latest revision of the defaults. runtime.lua remembers which one a config.ini
--- has been brought up to, so a player can go back to an old default for good.
--- @type integer
ConfigStore.DEFAULTS_REVISION = CHANGED_DEFAULTS[#CHANGED_DEFAULTS].revision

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

--- One type's on/off line.
--- @param s table settings as returned by defaults()
--- @param key string pin kind
--- @return string
local function toggleLine(s, key)
    return key .. " = " .. tostring(s.types[key].enabled)
end

--- One type's color line.
--- @param s table settings as returned by defaults()
--- @param key string pin kind
--- @return string
local function colorLine(s, key)
    local c = s.types[key].color
    return string.format("%sColor = %d, %d, %d", key, c.R, c.G, c.B)
end

--- Player settings as written to config.ini: sections of a comment and its
--- settings. A setting that an existing file lacks is added to it, so a new one
--- needs an entry here (plus KNOWN_KEYS and its parsing; types have both).
--- @type { comment: string[], settings: { key: string, line: fun(s: table): string }[] }[]
local SECTIONS = {
    {
        comment = { "; Size of the loot pins on the map. Default 0.4; raise it for bigger pins." },
        settings = { { key = "pinScale", line = function(s) return "pinScale = " .. num(s.pinScale) end } },
    },
    {
        comment = {
            "; Which loot gets pins. Set a type to false to hide its pins and skip it",
            "; when you press B on the map. Large ammo crates show with Guns and All.",
        },
        settings = {},
    },
    {
        comment = {
            "; Collectibles are off by default. Set them to true to get their pins, and",
            "; a Collectibles step when you press B on the map.",
            "; lore: notes and cassette tapes.",
            "; decorations: collectible paintings, Pecho toys and pure white objects.",
        },
        settings = {},
    },
    {
        comment = { "; Pin colors as red, green, blue, each from 0 to 255." },
        settings = {},
    },
}
for _, key in ipairs(FILE_TYPES) do
    local toggles = SECTIONS[(key == "lore" or key == "decorations") and 3 or 2].settings
    table.insert(toggles, { key = key, line = function(s) return toggleLine(s, key) end })
    table.insert(SECTIONS[4].settings, { key = key .. "Color", line = function(s) return colorLine(s, key) end })
end

--- Lines for the sections' settings, each section after a blank line. Sections
--- with nothing to write are left out.
--- @param s table settings as returned by defaults()
--- @param wanted (fun(key: string): boolean)|nil which settings; nil for all
--- @return string[] lines
--- @return string[] keys the settings written
local function sectionLines(s, wanted)
    local lines, keys = {}, {}
    for _, section in ipairs(SECTIONS) do
        local started = false
        for _, setting in ipairs(section.settings) do
            if not wanted or wanted(setting.key) then
                if not started then
                    started = true
                    table.insert(lines, "")
                    for _, comment in ipairs(section.comment) do
                        table.insert(lines, comment)
                    end
                end
                table.insert(lines, setting.line(s))
                table.insert(keys, setting.key)
            end
        end
    end
    return lines, keys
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
    }
    for _, line in ipairs((sectionLines(s))) do
        table.insert(lines, line)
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

--- Add the player settings an existing config.ini doesn't have, at their
--- defaults. Only appends, so what the player wrote can't be lost. Without write
--- access nothing changes and the defaults apply anyway.
--- One that is there on a line that can't be read (no =) doesn't count as
--- missing: once the player fixes that line, an added one would override it.
--- @param path string filesystem path
--- @param text string its current contents
--- @return string[] added names of the settings written
local function addMissing(path, text)
    if text:find("\0", 1, true) then
        return {} -- saved as UTF-16: plain text would garble it
    end
    local present = {}
    for lower in pairs((Ini.parse(text))) do
        present[lower] = true
    end
    for line in text:gsub("^\239\187\191", ""):gmatch("[^\r\n]+") do
        local word = line:match("^%s*([%w_]+)")
        if word then
            present[word:lower()] = true
        end
    end
    local lines, keys = sectionLines(defaults(), function(key)
        return not present[key:lower()]
    end)
    if #keys == 0 then
        return {}
    end
    local newline = (text:find("\r\n", 1, true) or not text:find("\n", 1, true)) and "\r\n" or "\n"
    local f = io.open(path, "ab")
    if not f then
        return {}
    end
    local lead = (text == "" or text:sub(-1) == "\n") and "" or newline
    local ok = f:write(lead .. table.concat(lines, newline) .. newline)
    return f:close() and ok and keys or {}
end

--- Whether two values of a setting mean the same, however they are written.
--- @param a string
--- @param b string
--- @return boolean
local function sameValue(a, b)
    local x, y = ConfigStore.parseColor(a), ConfigStore.parseColor(b)
    if x and y then
        return x.R == y.R and x.G == y.G and x.B == y.B
    end
    local m, n = tonumber(a), tonumber(b)
    return a:lower() == b:lower() or (m ~= nil and m == n)
end

--- Replace values that are still the default of an earlier version: the player
--- never changed those. Only the value itself changes, not the rest of its line.
--- @param text string config.ini contents
--- @param seen integer defaults revision the file is up to
--- @return string text
--- @return string[] updated names of the settings replaced
local function replaceOldDefaults(text, seen)
    local entries = Ini.parse(text)
    local new = {}
    for _, section in ipairs(SECTIONS) do
        for _, setting in ipairs(section.settings) do
            new[setting.key] = setting.line(defaults()):match("= (.*)$")
        end
    end
    local updated = {}
    for _, change in ipairs(CHANGED_DEFAULTS) do
        local entry = entries[change.key:lower()]
        if change.revision > seen and entry and sameValue(entry.value, change.old) then
            local lineNo = 0
            text = text:gsub("[^\n]*\n?", function(line)
                lineNo = lineNo + 1
                if lineNo ~= entry.line then
                    return nil
                end
                local from, to = line:find(entry.value, line:find("=", 1, true) + 1, true)
                return line:sub(1, from - 1) .. new[change.key] .. line:sub(to + 1)
            end)
            entry.value = new[change.key] -- it may have changed more than once
            table.insert(updated, change.key)
        end
    end
    return text, updated
end

--- Load config.ini (creating it when missing, from a 1.x config.lua if one is
--- there, adding player settings it lacks and replacing old defaults); always returns a complete config table. Does not log; call
--- ConfigStore.logStatus after Log.setEnabled.
--- @param seen integer|nil defaults revision the file is up to, from runtime.lua
--- @return table config with pinScale, debugLogs, filterLabel, types, typeOrder, configPath, status ("loaded"|"created"|"migrated"|"missing"), added and updated (names of settings added to the file, or moved to a new default), defaults (revision the file is up to now), warnings
function ConfigStore.load(seen)
    local cfg = defaults()
    cfg.configPath = Paths.configFile()
    cfg.status = "loaded"
    cfg.added, cfg.updated = {}, {}
    cfg.defaults = ConfigStore.DEFAULTS_REVISION
    seen = seen or 0
    cfg.warnings = {}
    cfg.typeOrder = TYPE_ORDER

    local text = readFile(cfg.configPath)
    if text == nil then
        local legacyPath = Paths.legacyConfigFile()
        local legacyText = readFile(legacyPath)
        local legacy = legacyText and ConfigStore.settingsFromLegacy(legacyText)
        text, cfg.updated = replaceOldDefaults(ConfigStore.renderText(legacy or defaults()), 0)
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
    else
        text, cfg.updated = replaceOldDefaults(text, seen)
        if #cfg.updated > 0 and not writeFile(cfg.configPath, text) then
            cfg.defaults = seen -- can't be written: try again next time
        end
        cfg.added = addMissing(cfg.configPath, text)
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
    if #cfg.added > 0 then
        Log.debug("config.ini: added %s", table.concat(cfg.added, ", "))
    end
    if #cfg.updated > 0 then
        Log.debug("config.ini: new default for %s", table.concat(cfg.updated, ", "))
    end
    Log.debug("pinScale=%s filterLabel=%s,%s", num(cfg.pinScale), num(cfg.filterLabel.x), num(cfg.filterLabel.y))
end

return ConfigStore
