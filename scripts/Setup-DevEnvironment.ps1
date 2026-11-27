#Requires -Version 5.1
<#
.SYNOPSIS
  One-time / refresh setup for IntelliSense stubs (not the mod package).
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$shared = Join-Path $repoRoot "ue4ss-shared"
New-Item -ItemType Directory -Force -Path (Join-Path $shared "UEHelpers") | Out-Null

$typesUrl = "https://raw.githubusercontent.com/UE4SS-RE/RE-UE4SS/main/assets/Mods/shared/Types.lua"
$helpersUrl = "https://raw.githubusercontent.com/UE4SS-RE/RE-UE4SS/main/assets/Mods/shared/UEHelpers/UEHelpers.lua"

Write-Host "Downloading UE4SS Types.lua…"
Invoke-WebRequest -Uri $typesUrl -OutFile (Join-Path $shared "Types.lua") -UseBasicParsing

$gameHelpers = $null
$localPaths = Join-Path $repoRoot "local.paths.psd1"
if (Test-Path $localPaths) {
    $paths = Import-PowerShellDataFile -Path $localPaths
    if ($paths.LuaMods) {
        $candidate = Join-Path $paths.LuaMods "shared\UEHelpers\UEHelpers.lua"
        if (Test-Path $candidate) { $gameHelpers = $candidate }
    }
}
$destHelpers = Join-Path $shared "UEHelpers\UEHelpers.lua"
if ($gameHelpers) {
    Write-Host "Copying UEHelpers from game: $gameHelpers"
    Copy-Item -Force $gameHelpers $destHelpers
} else {
    Write-Host "Downloading UEHelpers from UE4SS GitHub…"
    Invoke-WebRequest -Uri $helpersUrl -OutFile $destHelpers -UseBasicParsing
}

if (-not (Test-Path $localPaths)) {
    Copy-Item (Join-Path $repoRoot "local.paths.psd1.example") $localPaths
    Write-Host "Created local.paths.psd1 from example — edit if your game path differs."
}

$typesDir = Join-Path $repoRoot "types"
if (-not (Test-Path $typesDir) -or -not (Get-ChildItem $typesDir -Filter "*.lua" -ErrorAction SilentlyContinue | Select-Object -First 1)) {
    Write-Host @"

WARNING: types/ is missing or empty.
  In-game: UE4SS GUI → Dumpers → Generate Lua Types
  Then copy Mods/shared/types/*.lua into this repo's types/ folder
  (or point a junction). types/ is gitignored.

"@
} else {
    $n = (Get-ChildItem $typesDir -Filter "*.lua").Count
    Write-Host "types/: $n Lua dump files present"
}

Write-Host "Done. Install the 'Lua' extension by sumneko if IntelliSense is missing, then reload the window."
