#Requires -Version 5.1
# Pins.clear must forget tracked widgets before SetHiddenInGame, and resync must
# arm an abort watchdog before that work. A UE4SS nullptr member call aborts the
# game-thread callback despite pcall; without these, busy stays true and every
# later resync no-ops until the mod is reloaded.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $root "src\scripts"
$pins = Get-Content (Join-Path $scripts "pins.lua") -Raw
$map = Get-Content (Join-Path $scripts "map_service.lua") -Raw

if ($pins -notmatch '(?s)function Pins\.clear\(\).*?applied = \{\}.*?ExecuteWithDelay\(0,.*?forceHide\(widget\)') {
    throw "FAIL: Pins.clear must drop applied and arm a deferred continuation before forceHide"
}
if ($map -notmatch '(?s)function MapService\.resync\(config, state, source\).*?ExecuteWithDelay\(0,.*?local ok, err = pcall\(function') {
    throw "FAIL: MapService.resync must arm an abort watchdog before the pin pcall"
}

$luaCmd = Get-Command lua, lua54, luajit -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $luaCmd) {
    Write-Host "PASS: pin-clear resilience structure (SKIP behavioral: lua not on PATH)"
    exit 0
}

$lua = $luaCmd.Source
$tmp = Join-Path $env:TEMP "lootmap_pin_clear_resilience_test.lua"
$scriptsLua = ($scripts -replace '\\', '/')
@"
package.path = [[$scriptsLua/?.lua;]] .. package.path

local function readApplied(clearFn)
  local i = 1
  while true do
    local name, value = debug.getupvalue(clearFn, i)
    if not name then
      return nil
    end
    if name == "applied" then
      return value
    end
    i = i + 1
  end
end

do
  local valid = {}
  package.loaded["util"] = {
    isValidUObject = function(v) return valid[v] == true end,
    vec3 = function() return { X = 0, Y = 0, Z = 0 } end,
    foreachFound = function(_, fn)
      fn({ levelCenterLocation = { X = 0, Y = 0, Z = 0 } })
    end,
  }
  package.loaded["colors"] = {
    tintFromRgb255 = function() return { R = 1, G = 1, B = 1, A = 1 } end,
  }

  local queue = {}
  function ExecuteWithDelay(_, fn)
    queue[#queue + 1] = fn
  end

  local Pins = require("pins")
  local map = {}
  local n = 0
  local phase = "place"
  local sizes = {}
  local hides = 0
  function map:CreateMarker(_, out)
    n = n + 1
    local widget = {}
    function widget:SetHiddenInGame()
      hides = hides + 1
      if phase == "clear" then
        local applied = readApplied(Pins.clear)
        sizes[#sizes + 1] = applied and #applied or -1
      end
    end
    function widget:GetUserWidgetObject()
      return nil
    end
    valid[widget] = true
    out.WidgetComponent = widget
  end
  function map:UpdateMarker() end
  valid[map] = true

  package.loaded["util"].foreachFound = function(_, fn)
    fn(map)
  end

  local config = {
    pinScale = 0.4,
    types = { chests = { color = { R = 255, G = 0, B = 0 } } },
  }
  local pinList = {
    { kind = "chests", world = { X = 1, Y = 2, Z = 3 } },
    { kind = "chests", world = { X = 4, Y = 5, Z = 6 } },
  }
  local placed = Pins.apply(config, pinList)
  assert(placed == 2, "expected 2 placed pins, got " .. tostring(placed))

  phase = "clear"
  hides = 0
  queue = {}
  Pins.clear()
  assert(#sizes == 2, "expected 2 hide calls during clear, got " .. tostring(#sizes))
  assert(sizes[1] == 0 and sizes[2] == 0, "applied must be empty before SetHiddenInGame")
  assert(#queue == 1, "clear of 2 widgets must arm one deferred continuation")
  local hidesAfter = hides
  queue[1]()
  assert(hides == hidesAfter, "finished clear continuation must not hide again")
  print("PASS pins.clear drops applied before hide")
end

do
  package.loaded["pins"] = nil
  package.loaded["map_service"] = nil
  package.loaded["loot"] = nil
  package.loaded["visibility"] = nil
  package.loaded["filter_label"] = nil
  package.loaded["UEHelpers"] = nil
  package.loaded["util"] = nil
  package.loaded["log"] = nil
  package.loaded["colors"] = nil

  local clears = 0
  package.loaded["UEHelpers"] = {}
  package.loaded["pins"] = {
    clear = function()
      clears = clears + 1
    end,
    apply = function()
      error("apply should not run when no types are active")
    end,
    getCurrentMap = function()
      return nil
    end,
  }
  package.loaded["loot"] = { collect = function() return {} end }
  package.loaded["visibility"] = { activeTypes = function() return {} end }
  package.loaded["filter_label"] = { sync = function() end, hide = function() end }

  local saved = nil
  local mode = "throw"
  local later = {}
  function ExecuteWithDelay(_, fn)
    if mode == "throw" then
      mode = "queue"
      saved = fn
      error("hard-abort")
    end
    later[#later + 1] = fn
  end
  function ExecuteInGameThread(fn)
    local ok = pcall(fn)
    return ok
  end

  local MapService = require("map_service")
  local config = { types = {}, typeOrder = {} }
  local state = { shown = true, category = "all" }
  MapService.resync(config, state, "test")
  assert(saved ~= nil, "resync must schedule an abort watchdog")
  assert(clears == 0, "abort before pin work must not count as a finished clear")
  saved()
  assert(clears == 1, "watchdog must run one recovery resync, clears=" .. tostring(clears))
  MapService.resync(config, state, "test-again")
  assert(clears == 2, "busy must be clear after recovery, clears=" .. tostring(clears))
  for _, fn in ipairs(later) do
    fn()
  end
  assert(clears == 2, "a finished resync watchdog must not recover again, clears=" .. tostring(clears))
  print("PASS resync watchdog recovers a hard abort")
end
"@ | Set-Content -Path $tmp -Encoding UTF8

& $lua $tmp
if ($LASTEXITCODE -ne 0) { throw "FAIL: lua pin-clear resilience" }
Write-Host "PASS: pin-clear resilience"
