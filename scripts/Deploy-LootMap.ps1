#Requires -Version 5.1
<#
.SYNOPSIS
  Sync this repo's mod package into the game's LuaMods/LootMap folder.

.DESCRIPTION
  Repo layout:  src/scripts/*  + src/enabled.txt  (+ optional src/config later)
  Game layout:  <LuaMods>/LootMap/Scripts/*  + enabled.txt

  Does not copy types/, ue4ss-shared/, docs/, or anything outside src/.
  Ensures mods.txt lists "LootMap : 1" when present.
#>
[CmdletBinding()]
param(
    [string] $LuaMods,
    [switch] $WhatIf
)

$ErrorActionPreference = "Stop"
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$srcRoot = Join-Path $repoRoot "src"
$srcScripts = Join-Path $srcRoot "scripts"

if (-not (Test-Path $srcScripts)) {
    throw "Missing mod scripts folder: $srcScripts"
}

if (-not $LuaMods) {
    $localPaths = Join-Path $repoRoot "local.paths.psd1"
    if (Test-Path $localPaths) {
        $paths = Import-PowerShellDataFile -Path $localPaths
        $LuaMods = $paths.LuaMods
    }
}
if (-not $LuaMods) {
    $LuaMods = $env:ITR_LUAMODS
}
if (-not $LuaMods) {
    throw @"
LuaMods path not set. Do one of:
  1) Copy local.paths.psd1.example → local.paths.psd1 and edit LuaMods
  2) Set env ITR_LUAMODS
  3) Pass -LuaMods 'G:\...\Content\Paks\LuaMods'
"@
}

if (-not (Test-Path $LuaMods)) {
    throw "LuaMods folder does not exist: $LuaMods"
}

$modName = "LootMap"
$destRoot = Join-Path $LuaMods $modName
$destScripts = Join-Path $destRoot "Scripts"

Write-Host "Deploy $modName"
Write-Host "  from: $srcRoot"
Write-Host "  to:   $destRoot"

if ($WhatIf) {
    Write-Host "WhatIf: would mirror scripts → Scripts and copy enabled.txt"
    return
}

New-Item -ItemType Directory -Force -Path $destScripts | Out-Null

# Mirror scripts only (delete stale files in dest Scripts)
$robolog = Join-Path $env:TEMP "LootMap-deploy.log"
& robocopy $srcScripts $destScripts /MIR /NFL /NDL /NJH /NJS /NP /R:1 /W:1 /LOG:$robolog | Out-Null
$rc = $LASTEXITCODE
# robocopy: 0-7 success-ish; >=8 failure
if ($rc -ge 8) {
    throw "robocopy failed with exit code $rc (see $robolog)"
}

$enabledSrc = Join-Path $srcRoot "enabled.txt"
if (Test-Path $enabledSrc) {
    Copy-Item -Force $enabledSrc (Join-Path $destRoot "enabled.txt")
} else {
    # ITR/Vortex detect Lua mods via enabled.txt
    New-Item -ItemType File -Force -Path (Join-Path $destRoot "enabled.txt") | Out-Null
}

# Optional config / other non-script package files at src root (except scripts/)
Get-ChildItem -Path $srcRoot -File -Force | Where-Object {
    $_.Name -ne "enabled.txt"
} | ForEach-Object {
    Copy-Item -Force $_.FullName (Join-Path $destRoot $_.Name)
}

$modsTxt = Join-Path $LuaMods "mods.txt"
if (Test-Path $modsTxt) {
    $lines = Get-Content $modsTxt
    $found = $false
    $updated = foreach ($line in $lines) {
        if ($line -match '^\s*LootMap\s*:') {
            $found = $true
            "LootMap : 1"
        } else {
            $line
        }
    }
    if (-not $found) {
        # Insert before Keybinds block if present; else append
        $out = New-Object System.Collections.Generic.List[string]
        $inserted = $false
        foreach ($line in $updated) {
            if (-not $inserted -and $line -match '^\s*;\s*Built-in keybinds') {
                $out.Add("LootMap : 1")
                $out.Add("")
                $inserted = $true
            }
            $out.Add($line)
        }
        if (-not $inserted) {
            $out.Add("LootMap : 1")
        }
        $updated = $out
    }
    Set-Content -Path $modsTxt -Value $updated -Encoding UTF8
    Write-Host "  mods.txt: LootMap : 1"
} else {
    Write-Host "  mods.txt not found (enabled.txt alone may still load the mod)"
}

Write-Host "Done. Restart mods in UE4SS (or Ctrl+R if hot reload is enabled)."
