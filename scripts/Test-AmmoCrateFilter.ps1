#Requires -Version 5.1
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $root "src\scripts"
$tmpDir = Join-Path $env:TEMP "LootMap-tests"
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$configPath = Join-Path $tmpDir "ammo-config.ini"
if (Test-Path $configPath) { Remove-Item $configPath -Force }
$storePath = Join-Path $scripts "config_store.lua"

$storeSrc = Get-Content $storePath -Raw
if ($storeSrc -notmatch "ammoCrates") {
    throw "FAIL: config_store.lua missing ammoCrates"
}
if ($storeSrc -notmatch 'FILE_TYPES\s*=\s*\{[^}]*"ammoCrates"') {
    throw "FAIL: config_store.lua FILE_TYPES must list ammoCrates"
}
if ($storeSrc -match 'TYPE_ORDER\s*=\s*\{[^}]*ammoCrates') {
    throw "FAIL: ammoCrates must not appear in TYPE_ORDER"
}

$visPath = Join-Path $scripts "visibility.lua"
$visSrc = Get-Content $visPath -Raw
$expandFnMatch = [regex]::Match($visSrc, '(?s)local function expandGunSubtypes\(config,\s*keys\)(.*?)\r?\nend')
if (-not $expandFnMatch.Success) {
    throw "FAIL: visibility.lua missing expandGunSubtypes(config, keys)"
}
$expandBody = $expandFnMatch.Groups[1].Value
if ($expandBody -notmatch 'key\s*==\s*"guns"' -or $expandBody -notmatch 'config\.types\.ammoCrates' -or $expandBody -notmatch 'table\.insert\(out,\s*"ammoCrates"\)') {
    throw "FAIL: expandGunSubtypes must append ammoCrates after guns when config.types.ammoCrates.enabled"
}
$activeTypesMatch = [regex]::Match($visSrc, '(?s)function Visibility\.activeTypes\(config,\s*state\)(.*?)\r?\nend')
if (-not $activeTypesMatch.Success) {
    throw "FAIL: visibility.lua missing Visibility.activeTypes(config, state)"
}
$activeBody = $activeTypesMatch.Groups[1].Value
$expandCalls = [regex]::Matches($activeBody, 'return\s+expandGunSubtypes\(config,\s*(enabled|\{\s*key\s*\})\)')
if ($expandCalls.Count -ne 3) {
    throw "FAIL: Visibility.activeTypes must route all 3 active return paths through expandGunSubtypes"
}
if ($activeBody -match 'return\s+enabled\b' -or $activeBody -match 'return\s+\{\s*key\s*\}') {
    throw "FAIL: Visibility.activeTypes has unexpanded active return path"
}

$lootSrc = Get-Content (Join-Path $scripts "loot.lua") -Raw
if ($lootSrc -notmatch 'BPA_AmmoBox_L_C') {
    throw "FAIL: loot.lua must FindAllOf BPA_AmmoBox_L_C"
}
if ($lootSrc -notmatch 'kind\s*=\s*"ammoCrates"') {
    throw "FAIL: loot.lua must emit kind ammoCrates"
}
if ($lootSrc -notmatch 'present\.guns\s*=\s*true') {
    throw "FAIL: presentKinds must map ammoCrates -> present.guns"
}
# Guard: do not scan the small-box parent as the primary FindAllOf target
if ($lootSrc -match 'foreachFound\(\s*"BPA_AmmoBox_C"') {
    throw "FAIL: do not FindAllOf BPA_AmmoBox_C (small boxes)"
}
if ($lootSrc -match 'GetAmmoCount|IsFull') {
    throw "FAIL: do not call GetAmmoCount or IsFull on ammo crates (empty crates still pin)"
}
$crateBlockMatch = [regex]::Match($lootSrc, '(?s)if\s+want\.ammoCrates\s+then(.*?)\r?\n\s{4}end')
if (-not $crateBlockMatch.Success) {
    throw "FAIL: loot.lua missing if want.ammoCrates then block"
}
if ($crateBlockMatch.Groups[1].Value -match 'Bot\s*Owner|BotOwner') {
    throw "FAIL: want.ammoCrates block must not check Bot Owner"
}
$presentFnMatch = [regex]::Match($lootSrc, '(?s)function Loot\.presentKinds\(config\)(.*?)\r?\nend')
if (-not $presentFnMatch.Success) {
    throw "FAIL: loot.lua missing Loot.presentKinds(config)"
}
$presentBody = $presentFnMatch.Groups[1].Value
if ($presentBody -notmatch 'gunsCfg\s+and\s+gunsCfg\.enabled\s+and\s+ammoCfg\s+and\s+ammoCfg\.enabled') {
    throw "FAIL: Loot.presentKinds must require both guns.enabled and ammoCrates.enabled to scan ammoCrates"
}
if ($presentBody -notmatch 'pin\.kind\s*==\s*"ammoCrates"\s+then\s+present\.guns\s*=\s*true') {
    throw "FAIL: Loot.presentKinds must map pin.kind == `"ammoCrates`" to present.guns = true"
}

$lua = Get-Command lua, lua5.4, lua54 -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $lua) {
    $lua = Get-Command (Join-Path $env:LOCALAPPDATA "Programs\Lua\bin\lua.exe") -ErrorAction SilentlyContinue
}
if (-not $lua) {
    Write-Host "PASS: config + visibility + loot shape checks (install lua for Visibility/Loot logic asserts)"
    exit 0
}

$tmp = Join-Path $env:TEMP "lootmap_ammo_crate_filter_test.lua"
$luaSrc = @"
package.path = [[$($scripts -replace '\\','/')/?.lua;]] .. package.path

-- Stub Paths so ConfigStore.load does not need a real game path.
package.preload["paths"] = function()
  return {
    configFile = function() return [[$($configPath -replace '\\','/')]] end,
    legacyConfigFile = function() return [[$($configPath -replace '\\','/')]] .. ".none" end,
    runtimeFile = function() return "" end,
  }
end
package.preload["log"] = function()
  return { debug = function() end, always = function() end, setEnabled = function() end }
end

local ConfigStore = require("config_store")
local cfg = ConfigStore.load()
assert(cfg.types.ammoCrates, "missing types.ammoCrates")
assert(cfg.types.ammoCrates.enabled == true, "ammoCrates should default enabled")
assert(cfg.types.ammoCrates.color.R == 64, "turquoise R")
assert(cfg.types.ammoCrates.color.G == 224, "turquoise G")
assert(cfg.types.ammoCrates.color.B == 208, "turquoise B")
for _, k in ipairs(cfg.typeOrder) do
  assert(k ~= "ammoCrates", "ammoCrates must not be in typeOrder")
end
print("PASS config ammoCrates")

local Visibility = require("visibility")

--- Load a fresh merged config and override ammoCrates and guns enabled flags for testing.
--- Reads a temp config.ini via the stubbed Paths module without mutating shared fixtures.
--- @param ammoEnabled boolean whether types.ammoCrates.enabled is enabled
--- @param gunsEnabled boolean whether types.guns.enabled is enabled
--- @return table merged config table with overridden enabled flags
local function cfgWith(ammoEnabled, gunsEnabled)
  local c = ConfigStore.load()
  c.types.ammoCrates.enabled = ammoEnabled
  c.types.guns.enabled = gunsEnabled
  return c
end

--- Check whether a sequential string array contains a target kind key.
--- @param list string[] ordered list of loot kind keys
--- @param key string kind key to search for
--- @return boolean true when key appears in list, false otherwise
local function contains(list, key)
  for _, k in ipairs(list) do
    if k == key then return true end
  end
  return false
end

local c1 = cfgWith(true, true)
local all = Visibility.activeTypes(c1, { shown = true, category = "all" })
assert(contains(all, "guns"), "all should include guns")
assert(contains(all, "ammoCrates"), "all should expand guns → ammoCrates")

local gunsOnly = Visibility.activeTypes(c1, { shown = true, category = "guns" })
assert(#gunsOnly == 2 and gunsOnly[1] == "guns" and gunsOnly[2] == "ammoCrates",
  "guns filter should be {guns, ammoCrates}")

local c2 = cfgWith(false, true)
local gunsNoAmmo = Visibility.activeTypes(c2, { shown = true, category = "guns" })
assert(#gunsNoAmmo == 1 and gunsNoAmmo[1] == "guns", "disabled ammoCrates must not expand")

local c3 = cfgWith(true, false)
local allNoGuns = Visibility.activeTypes(c3, { shown = true, category = "all" })
assert(not contains(allNoGuns, "guns"), "disabled guns omitted")
assert(not contains(allNoGuns, "ammoCrates"), "ammoCrates must not expand without guns")

local hidden = Visibility.activeTypes(c1, { shown = false, category = "guns" })
assert(#hidden == 0, "hidden → empty")

print("PASS visibility ammoCrates expand")
"@
[System.IO.File]::WriteAllText($tmp, $luaSrc, (New-Object System.Text.UTF8Encoding($false)))
& lua $tmp
if ($LASTEXITCODE -ne 0) { throw "FAIL: lua config + visibility smoke" }
Write-Host "PASS: ammoCrates config + visibility"
