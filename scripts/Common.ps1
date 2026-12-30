#Requires -Version 5.1
<#
.SYNOPSIS
  Shared helpers for the repo scripts (dot-source: . "$PSScriptRoot\Common.ps1").
#>

$script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$script:ModInfo = Import-PowerShellDataFile -Path (Join-Path $PSScriptRoot "ModInfo.psd1")

<#
.SYNOPSIS
  Resolve the game's LuaMods folder.
.DESCRIPTION
  Order: explicit argument, local.paths.psd1 (gitignored), env ITR_LUAMODS.
  Throws with setup instructions when none is set or the folder is missing.
.PARAMETER LuaMods
  Optional explicit path from the caller's -LuaMods parameter.
.OUTPUTS
  [string] absolute LuaMods path.
#>
function Get-LuaModsPath {
    param([string] $LuaMods)
    if (-not $LuaMods) {
        $localPaths = Join-Path $script:RepoRoot "local.paths.psd1"
        if (Test-Path $localPaths) {
            $LuaMods = (Import-PowerShellDataFile -Path $localPaths).LuaMods
        }
    }
    if (-not $LuaMods) { $LuaMods = $env:ITR_LUAMODS }
    if (-not $LuaMods) {
        throw @"
LuaMods path not set. Do one of:
  1) Copy local.paths.psd1.example to local.paths.psd1 and edit LuaMods
  2) Set env ITR_LUAMODS
  3) Pass -LuaMods '...\IntoTheRadius\Content\Paks\LuaMods'
"@
    }
    if (-not (Test-Path $LuaMods)) { throw "LuaMods folder does not exist: $LuaMods" }
    return (Resolve-Path $LuaMods).Path
}

<#
.SYNOPSIS
  Read MAJOR.MINOR.PATCH from src/scripts/version.lua.
.OUTPUTS
  [string] semver.
#>
function Get-ModVersion {
    $versionSrc = Join-Path $script:RepoRoot "src\scripts\version.lua"
    $text = Get-Content -LiteralPath $versionSrc -Raw
    if ($text -notmatch 'return\s+"([^"]+)"') { throw "Could not read semver from $versionSrc" }
    $v = $Matches[1]
    if ($v -notmatch '^\d+\.\d+\.\d+$') { throw "version.lua must be MAJOR.MINOR.PATCH, got: $v" }
    return $v
}
