--[[
  Unit tests for the modules that don't touch UE4SS: ini.lua, config_store.lua,
  visibility.lua, runtime_store.lua and the filter label text. No game needed.

  Usage: lua tests/test_pure.lua <src/scripts dir> <scratch dir>
  Run by scripts/Test-Config.ps1 on Windows; works with any Lua 5.3/5.4.
]]

local scripts, scratch = arg[1], arg[2]
assert(scripts and scratch, "usage: lua test_pure.lua <scripts dir> <scratch dir>")
package.path = scripts .. "/?.lua;" .. package.path
local cfgPath, legacyPath, runtimePath = scratch .. "/config.ini", scratch .. "/config.lua", scratch .. "/runtime.lua"
package.preload["paths"] = function()
  return {
    configFile = function() return cfgPath end,
    legacyConfigFile = function() return legacyPath end,
    runtimeFile = function() return runtimePath end,
  }
end

--- Write a scratch file.
--- @param path string
--- @param text string
--- @return nil
local function write(path, text)
  local fh = assert(io.open(path, "wb"))
  fh:write(text)
  fh:close()
end
--- Read a scratch file.
--- @param path string
--- @return string|nil contents, or nil when missing
local function read(path)
  local fh = io.open(path, "rb")
  if not fh then return nil end
  local text = fh:read("a")
  fh:close()
  return text
end
--- Delete every scratch config file.
--- @return nil
local function clean()
  os.remove(cfgPath)
  os.remove(legacyPath)
  os.remove(legacyPath .. ".old")
end
--- Assert that a color has these channels.
--- @param c { R: integer, G: integer, B: integer }
--- @param r integer
--- @param g integer
--- @param b integer
--- @param msg string what is checked
--- @return nil
local function color(c, r, g, b, msg)
  assert(c.R == r and c.G == g and c.B == b,
    msg .. ": got " .. tostring(c.R) .. "," .. tostring(c.G) .. "," .. tostring(c.B))
end

-- ini
local Ini = require("ini")
local entries, problems = Ini.parse(table.concat({
  "\239\187\191; comment with a BOM before it",
  "# hash comment",
  "[Settings]",
  "PinScale = 0.6   ; inline comment",
  "chests=\"false\"",
  "  debugLogs =  true  \r",
  "",
  "not a setting",
  "= 4",
  "pinScale = 0.7",
}, "\n"))
assert(entries.pinscale.value == "0.7", "last duplicate wins, keys case-insensitive")
assert(entries.pinscale.line == 10, "line number of the kept entry")
assert(entries.chests.value == "false", "quotes stripped")
assert(entries.debuglogs.value == "true", "whitespace and CR trimmed")
assert(#problems == 3, "malformed, empty key, duplicate: got " .. #problems)
assert(problems[1]:find("line 8", 1, true), problems[1])
entries = Ini.parse("chestsColor = 255, 114, 33 ; orange\r\n")
assert(entries.chestscolor.value == "255, 114, 33", "inline comment after a color")

-- parseColor
local C = require("config_store")
color(C.parseColor("255, 114, 33"), 255, 114, 33, "comma and space")
color(C.parseColor("255,114,33"), 255, 114, 33, "commas only")
color(C.parseColor("255 114 33"), 255, 114, 33, "spaces only")
color(C.parseColor("(0, 0, 0)"), 0, 0, 0, "parentheses")
assert(math.type(C.parseColor("1, 2, 3").R) == "integer", "integers")
assert(C.parseColor("256, 0, 0") == nil, "above 255")
assert(C.parseColor("-1, 0, 0") == nil, "negative")
assert(C.parseColor("1.5, 0, 0") == nil, "fraction")
assert(C.parseColor("1, 2") == nil, "two numbers")
assert(C.parseColor("1, 2, 3, 4") == nil, "four numbers")
assert(C.parseColor("orange") == nil, "word")

-- default file
local text = C.DEFAULT_TEXT
assert(text:find("pinScale = 0.4", 1, true), "pinScale in default file")
assert(text:find("ammoCrates = true", 1, true), "ammo crates toggle in default file")
assert(text:find("chestsColor = 255, 70, 8", 1, true), "chest color in default file")
assert(text:find("press B", 1, true), "file calls the button B")
assert(not text:find("debugLogs", 1, true) and not text:find("filterLabel", 1, true), "dev keys not in the player file")
assert(not text:find("pinsDefaultShown", 1, true), "pinsDefaultShown is gone")
assert(text:find("\r\n", 1, true), "CRLF for Notepad")

-- load: first run creates the file
--- Whether any config warning contains a fragment.
--- @param cfg table loaded config
--- @param needle string
--- @return boolean
local function warned(cfg, needle)
  for _, w in ipairs(cfg.warnings) do
    if w:find(needle, 1, true) then return true end
  end
  return false
end
clean()
local cfg = C.load()
assert(cfg.status == "created", "missing file -> created, got " .. cfg.status)
assert(#cfg.warnings == 0, "creating is not a warning")
assert(read(cfgPath) == C.DEFAULT_TEXT, "created file is the default text")
assert(cfg.pinScale == 0.4 and cfg.debugLogs == false, "defaults")
assert(cfg.filterLabel.x == -39 and cfg.filterLabel.y == 35, "filter label default")
assert(cfg.typeOrder[1] == "chests" and cfg.typeOrder[5] == "collectibles" and #cfg.typeOrder == 5, "cycle order")
for _, key in ipairs({ "chests", "guns", "ammoCrates", "valuables", "artifacts" }) do
  assert(cfg.types[key].enabled == true, key .. " enabled by default")
end
for _, key in ipairs({ "lore", "decorations" }) do
  assert(cfg.types[key].enabled == false, key .. " off by default")
  assert(text:find("\r\n" .. key .. " = false\r\n", 1, true), key .. " in default file")
end
color(cfg.types.lore.color, 255, 220, 20, "lore default color")
color(cfg.types.decorations.color, 150, 95, 8, "decorations default color")
color(cfg.types.guns.color, 5, 33, 248, "guns default color")
assert(cfg.pinsDefaultShown == nil, "no pinsDefaultShown")
cfg = C.load()
assert(cfg.status == "loaded" and #cfg.warnings == 0, "created file reads back cleanly")

-- load: player edits
--- Write config.ini text and load it.
--- @param t string file contents
--- @return table loaded config
local function loadText(t)
  write(cfgPath, t)
  return C.load()
end
cfg = loadText("pinScale = 0.8\nguns = false\nartifactsColor = 10, 20, 30\ndebugLogs = yes\nfilterLabelX = -20\n")
assert(cfg.pinScale == 0.8, "pinScale")
assert(cfg.types.guns.enabled == false and cfg.types.chests.enabled == true, "guns off only")
color(cfg.types.artifacts.color, 10, 20, 30, "artifact color")
assert(cfg.debugLogs == true and cfg.filterLabel.x == -20 and cfg.filterLabel.y == 35, "hidden keys read")
assert(#cfg.warnings == 0, "no warnings for a good config")

cfg = loadText("; nothing set\n")
assert(cfg.pinScale == 0.4 and #cfg.warnings == 0, "missing keys -> defaults, silently")
cfg = loadText("pinScale =\n")
assert(cfg.pinScale == 0.4 and #cfg.warnings == 0, "empty value -> default, silently")

cfg = loadText("pinScale = big\n")
assert(cfg.pinScale == 0.4 and #cfg.warnings == 1 and warned(cfg, "big"), "word scale warns")
cfg = loadText("pinScale = 0\n")
assert(cfg.pinScale == 0.4 and warned(cfg, "above 0"), "zero scale warns")
cfg = loadText("chestsColor = orange\n")
color(cfg.types.chests.color, 255, 70, 8, "bad color -> default")
assert(warned(cfg, "orange") and warned(cfg, "255, 70, 8"), "bad color warns with the default it uses")
cfg = loadText("valuables = maybe\n")
assert(cfg.types.valuables.enabled == true and warned(cfg, "maybe"), "bad boolean keeps default + warns")
cfg = loadText("chestColor = 1, 2, 3\n")
assert(#cfg.warnings == 1 and warned(cfg, "chestColor"), "typo key warns, naming it")
cfg = loadText("pinsDefaultShown = false\n")
assert(warned(cfg, "pinsDefaultShown"), "removed 1.x setting is reported as unknown")
cfg = loadText("pinScale 0.5\n")
assert(cfg.pinScale == 0.4 and warned(cfg, "line 1"), "malformed line warns with its line number")

-- load: settings a file from an older version lacks
clean()
cfg = C.load()
assert(#cfg.added == 0, "a new file lacks nothing")
cfg = C.load()
assert(#cfg.added == 0 and read(cfgPath) == C.DEFAULT_TEXT, "a complete file isn't touched")
local old = "\239\187\191; mine\r\npinScale = 0.8\r\nchests = true\r\nguns = false\r\nammoCrates = true\r\n"
  .. "valuables = true\r\nartifacts = true\r\nCHESTSCOLOR = 1, 2, 3\r\ngunsColor = 5, 33, 248\r\n"
  .. "ammoCratesColor = 64, 224, 208\r\nvaluablesColor = 3, 144, 48\r\nartifactsColor 9, 9, 9"
cfg = loadText(old)
assert(table.concat(cfg.added, ",") == "lore,decorations,loreColor,decorationsColor",
  "only what's missing is added, an unreadable line isn't missing: got " .. table.concat(cfg.added, ","))
assert(cfg.types.lore.enabled == false and cfg.types.guns.enabled == false and cfg.pinScale == 0.8, "values as before")
local grown = read(cfgPath)
assert(grown:sub(1, #old) == old, "the player's own text is kept byte for byte")
assert(grown:sub(#old + 1):find("^\r\n\r\n; Collectibles"), "added on new lines, with the comment")
assert(not grown:gsub("\r\n", ""):find("[\r\n]"), "CRLF kept")
cfg = C.load()
assert(#cfg.added == 0 and read(cfgPath) == grown, "added once")
assert(#cfg.warnings == 1, "the added lines read back cleanly")
loadText("pinScale = 0.5\n")
assert(not read(cfgPath):find("\r", 1, true), "LF kept")
cfg = loadText("\255\254p\0i\0n\0")
assert(#cfg.added == 0 and read(cfgPath) == "\255\254p\0i\0n\0", "a UTF-16 file is left alone")

-- load: values that are still an old default
local v203 = table.concat({ "; mine", "pinScale = 0.4", "chests = true", "guns = true", "ammoCrates = true",
  "valuables = true", "artifacts = true", "lore = false", "decorations = false", "%s", "gunsColor = 5, 33, 248",
  "ammoCratesColor = 64, 224, 208", "valuablesColor = 3, 144, 48", "artifactsColor = 146, 22, 223",
  "loreColor = 1, 2, 3", "decorationsColor = 4, 5, 6", "" }, "\r\n")
for before, after in pairs({
  ["chestsColor = 255, 114, 33"] = "chestsColor = 255, 70, 8",
  ["  CHESTSCOLOR=(255 114 33)  ; my note 255, 114, 33"] = "  CHESTSCOLOR=255, 70, 8  ; my note 255, 114, 33",
  ['chestsColor = "255,114,33"'] = 'chestsColor = "255, 70, 8"',
}) do
  cfg = loadText(v203:format(before))
  color(cfg.types.chests.color, 255, 70, 8, "old default replaced: " .. before)
  assert(read(cfgPath) == v203:format(after), "only the value changes: " .. before)
  assert(cfg.updated[1] == "chestsColor" and #cfg.updated == 1 and #cfg.added == 0 and #cfg.warnings == 0, "reported")
  assert(cfg.defaults == C.DEFAULTS_REVISION, "up to date")
end
for _, line in ipairs({ "chestsColor = 255, 114, 34", "chestsColor = 255, 70, 8", "chestsColor = red", "chestsColor =" }) do
  cfg = loadText(v203:format(line))
  assert(read(cfgPath) == v203:format(line) and #cfg.updated == 0, "left alone: " .. line)
end
write(cfgPath, v203:format("chestsColor = 255, 114, 33"))
cfg = C.load(C.DEFAULTS_REVISION)
color(cfg.types.chests.color, 255, 114, 33, "going back to the old color later is the player's choice")
assert(read(cfgPath) == v203:format("chestsColor = 255, 114, 33"), "and stays in the file")
cfg = loadText("chestsColor = 255, 114, 33")
color(cfg.types.chests.color, 255, 70, 8, "replaced")
assert(#cfg.added == 14, "and missing settings are added in the same load, got " .. #cfg.added)
assert(read(cfgPath):find("^chestsColor = 255, 70, 8\r\n"), "both changes are in the file")

-- migration from a 1.x config.lua
clean()
write(legacyPath, [[
return {
    pinsDefaultShown = false,
    pinScale = 0.6,
    debugLogs = false,
    filterLabel = { x = -39, y = 35 },
    types = {
        chests = { enabled = true, color = { R = 1, G = 2, B = 3 } },
        guns = { enabled = false, color = { R = 5, G = 33, B = 248 } },
        valuables = { enabled = true },
    },
}
]])
cfg = C.load()
assert(cfg.status == "migrated", "legacy config -> migrated, got " .. cfg.status)
assert(#cfg.warnings == 0, "migration is not a warning")
assert(cfg.pinScale == 0.6, "pinScale carried over")
color(cfg.types.chests.color, 1, 2, 3, "chest color carried over")
assert(cfg.types.guns.enabled == false, "guns toggle carried over")
color(cfg.types.valuables.color, 3, 144, 48, "missing color -> default")
assert(cfg.types.ammoCrates.enabled == true, "missing type -> default")
local migrated = read(cfgPath)
assert(migrated:find("pinScale = 0.6", 1, true) and migrated:find("guns = false", 1, true), "values written to config.ini")
assert(not migrated:find("debugLogs", 1, true) and not migrated:find("filterLabel", 1, true), "default dev keys not written")
assert(read(legacyPath) == nil, "old config.lua moved away")
assert(read(legacyPath .. ".old"), "old config.lua kept as config.lua.old")
cfg = C.load()
assert(cfg.status == "loaded" and cfg.pinScale == 0.6, "migrated file reads back")

clean()
write(legacyPath, "return { debugLogs = true, filterLabel = { x = -10, y = 5 } }")
cfg = C.load()
migrated = read(cfgPath)
assert(migrated:find("debugLogs = true", 1, true), "non-default debugLogs written")
assert(migrated:find("filterLabelX = -10", 1, true) and migrated:find("filterLabelY = 5", 1, true), "moved label written")
assert(cfg.debugLogs == true and cfg.filterLabel.x == -10, "hidden keys applied")

clean()
write(legacyPath, "return { types = { chests = { enabled = true, color = { R = 255, G = 114, B = 33 } } } }")
cfg = C.load()
color(cfg.types.chests.color, 255, 70, 8, "an old default in config.lua isn't carried over")
assert(read(cfgPath) == C.DEFAULT_TEXT, "so nothing was customized")

clean()
write(legacyPath, "return { this is not lua")
cfg = C.load()
assert(cfg.status == "migrated" and warned(cfg, "config.lua"), "broken legacy file warns")
assert(read(cfgPath) == C.DEFAULT_TEXT, "broken legacy file -> defaults")

clean()
write(legacyPath, "os.remove('x') return {}")
cfg = C.load()
assert(warned(cfg, "config.lua"), "legacy file can't reach os (empty environment)")

clean()

-- visibility: which kinds are drawn
local V = require("visibility")

--- Config with some types switched off.
--- @param off string[] type keys to disable
--- @return table config
local function cfgWithout(off)
  clean()
  local c = C.load()
  for _, key in ipairs(off) do c.types[key].enabled = false end
  return c
end

--- Kinds drawn for a filter, as one string.
--- @param c table config
--- @param shown boolean
--- @param category string
--- @return string comma-separated kinds
local function drawn(c, shown, category)
  return table.concat(V.activeTypes(c, { shown = shown, category = category }), ",")
end

local all = cfgWithout({})
color(all.types.ammoCrates.color, 64, 224, 208, "ammo crates are turquoise")
assert(drawn(all, true, "all") == "chests,guns,ammoCrates,valuables,artifacts", "All draws every type")
assert(drawn(all, true, "guns") == "guns,ammoCrates", "Guns includes large ammo crates")
assert(drawn(all, true, "chests") == "chests", "single filter")
assert(drawn(all, false, "guns") == "", "hidden draws nothing")
assert(drawn(cfgWithout({ "ammoCrates" }), true, "guns") == "guns", "ammoCrates off")
assert(drawn(cfgWithout({ "guns" }), true, "all") == "chests,valuables,artifacts", "guns off takes the crates with it")

local extras = cfgWithout({})
extras.types.lore.enabled = true
assert(drawn(extras, true, "all") == "chests,guns,ammoCrates,valuables,artifacts,lore", "All includes enabled collectibles")
assert(drawn(extras, true, "collectibles") == "lore", "one collectible kind on")
extras.types.decorations.enabled = true
assert(drawn(extras, true, "collectibles") == "lore,decorations", "both on")
for category, want in pairs({ collectibles = "all", guns = "guns", all = "all" }) do
  local s = { shown = false, category = category }
  V.dropDisabled(all, s)
  assert(s.category == want and s.shown == false, "remembered " .. category .. " with collectibles off")
end

-- visibility: the B button cycle
--- Filters seen on n presses from a state.
--- @param c table config
--- @param state { shown: boolean, category: string }
--- @param present table<string, boolean>|nil kinds in the zone
--- @param n integer presses
--- @return string comma-separated filters
local function cycle(c, state, present, n)
  local seen = {}
  for _ = 1, n do
    V.cycleForward(c, state, present)
    seen[#seen + 1] = state.shown and state.category or "hidden"
  end
  return table.concat(seen, ",")
end
assert(cycle(all, { shown = true, category = "all" }, nil, 6) == "chests,guns,valuables,artifacts,hidden,all", "full cycle")
assert(cycle(all, { shown = true, category = "all" }, { guns = true }, 3) == "guns,hidden,all", "kinds not in the zone are skipped")
assert(cycle(all, { shown = true, category = "chests" }, { guns = true }, 1) == "guns", "current kind ran out: step from All")
assert(cycle(extras, { shown = true, category = "artifacts" }, nil, 3) == "collectibles,hidden,all", "collectibles come last")
assert(cycle(extras, { shown = true, category = "artifacts" }, {}, 1) == "hidden", "no collectibles in the zone")
assert(cycle(cfgWithout({ "chests" }), { shown = true, category = "all" }, nil, 1) == "guns", "disabled types are skipped")

-- runtime_store
local R = require("runtime_store")
os.remove(runtimePath)
local st = R.load()
assert(st.shown and st.category == "all", "first run: shown on All")
assert(R.save({ shown = false, category = "guns" }), "saved")
st = R.load()
assert(st.shown == false and st.category == "guns" and st.defaults == 0, "filter remembered")
R.save({ shown = true, category = "guns", defaults = 1 })
assert(R.load().defaults == 1, "defaults revision remembered")
write(runtimePath, "return { shown = false, category = 'guns' }")
assert(R.load().defaults == 0 and R.load().category == "guns", "a file from 2.0.3 reads as before")
R.save({ shown = true, category = "collectibles" })
assert(R.load().category == "collectibles", "collectibles filter remembered")
write(runtimePath, "return { shown = true, category = 'nonsense' }")
assert(R.load().category == "all", "unknown category falls back to All")
os.remove(runtimePath)

-- filter label text
package.preload["pins"] = function() return {} end
local L = require("filter_label")
for category, name in pairs({ all = "All", chests = "Chests", guns = "Guns", valuables = "Valuables",
  artifacts = "Artifacts", collectibles = "Collectibles", unknown = "All" }) do
  assert(L.displayText({ shown = true, category = category }) == "LootMap: " .. name, "label for " .. category)
end
assert(L.displayText({ shown = false, category = "guns" }) == "LootMap: Hidden", "label when hidden")

clean()
print("PASS: test_pure")
