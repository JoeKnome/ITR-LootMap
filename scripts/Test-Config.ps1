#Requires -Version 5.1
<#
.SYNOPSIS
  Unit tests for ini.lua and config_store.lua (pure Lua, no game).

.DESCRIPTION
  Needs a `lua` (5.3/5.4) executable on PATH. Without one it prints SKIP and
  exits 0, so it never blocks a release on a machine without Lua.
  Install option: `winget install DEVCOM.Lua`.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

$lua = Get-Command lua, lua5.4, lua54 -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $lua) {
    # winget's DEVCOM.Lua install, for shells started before it was added to PATH.
    $lua = Get-Command (Join-Path $env:LOCALAPPDATA "Programs\Lua\bin\lua.exe") -ErrorAction SilentlyContinue
}
if (-not $lua) {
    Write-Host "SKIP: no lua executable on PATH (winget install DEVCOM.Lua)"
    exit 0
}

$scripts = (Join-Path $root "src\scripts").Replace("\", "/")
$tmpDir = Join-Path $env:TEMP "LootMap-tests"
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$cfgPath = (Join-Path $tmpDir "config.ini").Replace("\", "/")
$legacyPath = (Join-Path $tmpDir "config.lua").Replace("\", "/")
$testFile = Join-Path $tmpDir "test_config.lua"

@"
package.path = [[$scripts/?.lua;]] .. package.path
package.preload["paths"] = function()
  return {
    configFile = function() return [[$cfgPath]] end,
    legacyConfigFile = function() return [[$legacyPath]] end,
  }
end

local function write(path, text)
  local fh = assert(io.open(path, "wb"))
  fh:write(text)
  fh:close()
end
local function read(path)
  local fh = io.open(path, "rb")
  if not fh then return nil end
  local text = fh:read("a")
  fh:close()
  return text
end
local function clean()
  os.remove([[$cfgPath]])
  os.remove([[$legacyPath]])
  os.remove([[$legacyPath]] .. ".old")
end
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
assert(text:find("chestsColor = 255, 114, 33", 1, true), "chest color in default file")
assert(text:find("press B", 1, true), "file calls the button B")
assert(not text:find("debugLogs", 1, true) and not text:find("filterLabel", 1, true), "dev keys not in the player file")
assert(not text:find("pinsDefaultShown", 1, true), "pinsDefaultShown is gone")
assert(text:find("\r\n", 1, true), "CRLF for Notepad")

-- load: first run creates the file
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
assert(read([[$cfgPath]]) == C.DEFAULT_TEXT, "created file is the default text")
assert(cfg.pinScale == 0.4 and cfg.debugLogs == false, "defaults")
assert(cfg.filterLabel.x == -39 and cfg.filterLabel.y == 35, "filter label default")
assert(cfg.typeOrder[1] == "chests" and #cfg.typeOrder == 4, "cycle order")
for _, key in ipairs({ "chests", "guns", "ammoCrates", "valuables", "artifacts" }) do
  assert(cfg.types[key].enabled == true, key .. " enabled by default")
end
color(cfg.types.guns.color, 5, 33, 248, "guns default color")
assert(cfg.pinsDefaultShown == nil, "no pinsDefaultShown")
cfg = C.load()
assert(cfg.status == "loaded" and #cfg.warnings == 0, "created file reads back cleanly")

-- load: player edits
local function loadText(t)
  write([[$cfgPath]], t)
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
color(cfg.types.chests.color, 255, 114, 33, "bad color -> default")
assert(warned(cfg, "orange") and warned(cfg, "255, 114, 33"), "bad color warns with the default it uses")
cfg = loadText("valuables = maybe\n")
assert(cfg.types.valuables.enabled == true and warned(cfg, "maybe"), "bad boolean keeps default + warns")
cfg = loadText("chestColor = 1, 2, 3\n")
assert(#cfg.warnings == 1 and warned(cfg, "chestColor"), "typo key warns, naming it")
cfg = loadText("pinsDefaultShown = false\n")
assert(warned(cfg, "pinsDefaultShown"), "removed 1.x setting is reported as unknown")
cfg = loadText("pinScale 0.5\n")
assert(cfg.pinScale == 0.4 and warned(cfg, "line 1"), "malformed line warns with its line number")

-- migration from a 1.x config.lua
clean()
write([[$legacyPath]], [[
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
local migrated = read([[$cfgPath]])
assert(migrated:find("pinScale = 0.6", 1, true) and migrated:find("guns = false", 1, true), "values written to config.ini")
assert(not migrated:find("debugLogs", 1, true) and not migrated:find("filterLabel", 1, true), "default dev keys not written")
assert(read([[$legacyPath]]) == nil, "old config.lua moved away")
assert(read([[$legacyPath]] .. ".old"), "old config.lua kept as config.lua.old")
cfg = C.load()
assert(cfg.status == "loaded" and cfg.pinScale == 0.6, "migrated file reads back")

clean()
write([[$legacyPath]], "return { debugLogs = true, filterLabel = { x = -10, y = 5 } }")
cfg = C.load()
migrated = read([[$cfgPath]])
assert(migrated:find("debugLogs = true", 1, true), "non-default debugLogs written")
assert(migrated:find("filterLabelX = -10", 1, true) and migrated:find("filterLabelY = 5", 1, true), "moved label written")
assert(cfg.debugLogs == true and cfg.filterLabel.x == -10, "hidden keys applied")

clean()
write([[$legacyPath]], "return { this is not lua")
cfg = C.load()
assert(cfg.status == "migrated" and warned(cfg, "config.lua"), "broken legacy file warns")
assert(read([[$cfgPath]]) == C.DEFAULT_TEXT, "broken legacy file -> defaults")

clean()
write([[$legacyPath]], "os.remove('x') return {}")
cfg = C.load()
assert(warned(cfg, "config.lua"), "legacy file can't reach os (empty environment)")

clean()
print("PASS: ini + config_store")
"@ | Set-Content -Path $testFile -Encoding ASCII

& $lua.Source $testFile
if ($LASTEXITCODE -ne 0) { throw "FAIL: Lua tests exited $LASTEXITCODE" }
