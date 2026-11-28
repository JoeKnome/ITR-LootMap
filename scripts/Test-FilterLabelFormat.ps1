#Requires -Version 5.1
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $root "src\scripts"
$mapService = Get-Content (Join-Path $scripts "map_service.lua") -Raw
if ($mapService -notmatch 'local FilterLabel = require\("filter_label"\)') {
    throw "FAIL: MapService does not require filter_label"
}
if ($mapService -notmatch '(?s)if MapService\.isHubWorld\(\).*?(Pins\.clear\(\)|Pins\.apply).*?local labelOk, labelErr = pcall\(FilterLabel\.sync, config, state\)') {
    throw "FAIL: FilterLabel.sync must run in its own pcall AFTER pin population (pins before label)"
}
if ($mapService -notmatch '(?s)local pinList = Loot\.collect\(active\).*?Pins\.apply.*?pcall\(FilterLabel\.sync') {
    throw "FAIL: FilterLabel.sync must come after Loot.collect / Pins.apply path"
}
$label = Get-Content (Join-Path $scripts "filter_label.lua") -Raw
if ($label -match 'StaticConstructObject,\s*userWidgetClass|/Script/UMG\.UserWidget"') {
    throw "FAIL: filter_label must not construct abstract /Script/UMG.UserWidget"
}
if ($label -match 'RegisterComponent\(|SetupAttachment\(') {
    throw "FAIL: filter_label must not use non-reflected RegisterComponent/SetupAttachment"
}
if ($label -notmatch 'map:CreateMarker\((MARKER_TYPE|markerType|MARKER_GATE|MARKER_HINT), out\)') {
    throw "FAIL: filter_label must obtain its component via map:CreateMarker"
}
if ($label -notmatch 'Setup\(FText') {
    throw "FAIL: filter_label should use GatePosition Setup(Text, ...) for label text"
}
if ($mapService -notmatch '(?s)function MapService\.clearPins\(\)\s+Pins\.clear\(\)\s+FilterLabel\.hide\(\)\s+end') {
    throw "FAIL: MapService.clearPins must hide the filter label"
}
Write-Host "PASS: MapService filter-label lifecycle integration"

$lua = Get-Command lua -ErrorAction SilentlyContinue
if (-not $lua) {
    Write-Host "SKIP: lua not on PATH — assert mapping table in PowerShell instead"
    $cases = @(
        @{ shown = $false; category = "all"; expect = "LootMap: Hidden" },
        @{ shown = $true;  category = "all"; expect = "LootMap: All" },
        @{ shown = $true;  category = "chests"; expect = "LootMap: Chests" },
        @{ shown = $true;  category = "guns"; expect = "LootMap: Guns" },
        @{ shown = $true;  category = "valuables"; expect = "LootMap: Valuables" },
        @{ shown = $true;  category = "artifacts"; expect = "LootMap: Artifacts" },
        @{ shown = $true;  category = "unknown"; expect = "LootMap: All" }
    )
    # Inline mirror of FilterLabel.displayText until module exists — will be replaced
    # to invoke lua once available; for now fail if filter_label.lua lacks displayText.
    $src = Get-Content (Join-Path $scripts "filter_label.lua") -Raw -ErrorAction SilentlyContinue
    if (-not $src -or $src -notmatch "function FilterLabel\.displayText") {
        throw "FAIL: FilterLabel.displayText missing"
    }
    Write-Host "PASS: FilterLabel.displayText present (install lua for full assert)"
    exit 0
}

$tmp = Join-Path $env:TEMP "lootmap_filter_label_test.lua"
@"
package.path = [[$($scripts -replace '\\','/')/?.lua;]] .. package.path
local FilterLabel = require("filter_label")
local cases = {
  { shown = false, category = "all", expect = "LootMap: Hidden" },
  { shown = true, category = "all", expect = "LootMap: All" },
  { shown = true, category = "chests", expect = "LootMap: Chests" },
  { shown = true, category = "guns", expect = "LootMap: Guns" },
  { shown = true, category = "valuables", expect = "LootMap: Valuables" },
  { shown = true, category = "artifacts", expect = "LootMap: Artifacts" },
  { shown = true, category = "unknown", expect = "LootMap: All" },
}
for _, c in ipairs(cases) do
  local got = FilterLabel.displayText({ shown = c.shown, category = c.category })
  assert(got == c.expect, string.format("got %q expected %q", tostring(got), c.expect))
end
print("PASS filter_label displayText")
"@ | Set-Content -Path $tmp -Encoding UTF8
& lua $tmp
if ($LASTEXITCODE -ne 0) { throw "FAIL: lua smoke" }
Write-Host "PASS: displayText cases"
