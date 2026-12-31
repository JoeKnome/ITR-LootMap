#Requires -Version 5.1
<#
.SYNOPSIS
  Unit tests for the pure Lua modules and a smoke test of the whole mod
  against a fake UE4SS (tests\*.lua), no game needed.

.DESCRIPTION
  Needs a `lua` (5.3/5.4) executable on PATH. Without one it prints SKIP and
  exits 0, so it never blocks a release on a machine without Lua.
  Install option: `winget install DEVCOM.Lua`.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common.ps1")

$lua = Get-Command lua, lua5.4, lua54 -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $lua) {
    # winget's DEVCOM.Lua install, for shells started before it was added to PATH.
    $lua = Get-Command (Join-Path $env:LOCALAPPDATA "Programs\Lua\bin\lua.exe") -ErrorAction SilentlyContinue
}
if (-not $lua) {
    Write-Host "SKIP: no lua executable on PATH (winget install DEVCOM.Lua)"
    exit 0
}

$scripts = (Join-Path $script:RepoRoot "src\scripts").Replace("\", "/")
$tests = Join-Path $script:RepoRoot "tests"
$tmpDir = Join-Path $env:TEMP "$($script:ModInfo.Name)-tests"
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$tmp = $tmpDir.Replace("\", "/")

foreach ($test in @("test_pure.lua", "test_map.lua")) {
    & $lua.Source (Join-Path $tests $test) $scripts $tmp
    if ($LASTEXITCODE -ne 0) { throw "FAIL: $test exited $LASTEXITCODE" }
}
# Again with the fallback timer (the player's tick can't be hooked) and with the
# slow search only (the engine's own can't be hooked), and with the collectibles on.
foreach ($mode in @("notick", "slow", "collectibles")) {
    & $lua.Source (Join-Path $tests "test_map.lua") $scripts $tmp $mode
    if ($LASTEXITCODE -ne 0) { throw "FAIL: test_map.lua $mode exited $LASTEXITCODE" }
}
