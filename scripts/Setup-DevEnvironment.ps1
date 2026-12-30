#Requires -Version 5.1
<#
.SYNOPSIS
  One-time / refresh setup for local dev tooling (never part of the mod package).

.DESCRIPTION
  - Creates local.paths.psd1 from the example if missing.
  - Links types/ and ue4ss-shared/ to one shared folder used by every ITR mod:
      <repo>\..\_shared\types         UE4SS "Generate Lua Types" dumps
      <repo>\..\_shared\ue4ss-shared  UE4SS Types.lua + UEHelpers (IntelliSense)
    Both links are directory junctions (no admin rights needed) and gitignored.
  - Downloads Types.lua / UEHelpers into the shared folder if missing.

.PARAMETER SeedTypesFrom
  Copy *.lua dumps from another folder into the shared types folder when it is
  empty, e.g. -SeedTypesFrom ..\FineDetailView\types
.PARAMETER SharedRoot
  Override the shared folder (default: sibling _shared next to this repo).
#>
[CmdletBinding()]
param(
    [string] $SeedTypesFrom,
    [string] $SharedRoot
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common.ps1")

if (-not $SharedRoot) { $SharedRoot = Join-Path (Split-Path $script:RepoRoot -Parent) "_shared" }
$sharedTypes = Join-Path $SharedRoot "types"
$sharedStubs = Join-Path $SharedRoot "ue4ss-shared"
New-Item -ItemType Directory -Force -Path $sharedTypes, (Join-Path $sharedStubs "UEHelpers") | Out-Null

<#
.SYNOPSIS
  Make <repo>\<Name> a junction to Target unless it already exists.
.PARAMETER Name
  Link name inside the repo.
.PARAMETER Target
  Existing directory to point at.
#>
function New-RepoJunction {
    param([string] $Name, [string] $Target)
    $link = Join-Path $script:RepoRoot $Name
    if (Test-Path $link) {
        if ((Get-Item $link -Force).LinkType) {
            Write-Host "  $Name exists (leaving as is)"
        } else {
            Write-Warning "$Name is a separate copy, not a link. To share it, rename or delete that folder and run this script again."
        }
        return
    }
    New-Item -ItemType Junction -Path $link -Target $Target | Out-Null
    Write-Host "  $Name -> $Target"
}

if ($SeedTypesFrom) {
    $hasDumps = Get-ChildItem $sharedTypes -Filter "*.lua" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hasDumps) {
        Write-Host "Shared types already populated; not seeding."
    } else {
        Write-Host "Seeding shared types from $SeedTypesFrom"
        Copy-Item -Path (Join-Path $SeedTypesFrom "*.lua") -Destination $sharedTypes
    }
}

$typesLua = Join-Path $sharedStubs "Types.lua"
if (-not (Test-Path $typesLua)) {
    Write-Host "Downloading UE4SS Types.lua"
    Invoke-WebRequest -UseBasicParsing -OutFile $typesLua `
        -Uri "https://raw.githubusercontent.com/UE4SS-RE/RE-UE4SS/main/assets/Mods/shared/Types.lua"
}
$helpers = Join-Path $sharedStubs "UEHelpers\UEHelpers.lua"
if (-not (Test-Path $helpers)) {
    Write-Host "Downloading UEHelpers.lua"
    Invoke-WebRequest -UseBasicParsing -OutFile $helpers `
        -Uri "https://raw.githubusercontent.com/UE4SS-RE/RE-UE4SS/main/assets/Mods/shared/UEHelpers/UEHelpers.lua"
}

Write-Host "Linking shared folders:"
New-RepoJunction -Name "types" -Target $sharedTypes
New-RepoJunction -Name "ue4ss-shared" -Target $sharedStubs

$localPaths = Join-Path $script:RepoRoot "local.paths.psd1"
if (-not (Test-Path $localPaths)) {
    Copy-Item (Join-Path $script:RepoRoot "local.paths.psd1.example") $localPaths
    Write-Host "Created local.paths.psd1 from example. Edit LuaMods if your install differs."
}

$n = @(Get-ChildItem $sharedTypes -Filter "*.lua" -ErrorAction SilentlyContinue).Count
if ($n -eq 0) {
    Write-Warning "Shared types folder is empty. In game: UE4SS GUI > Dumpers > Generate Lua Types, then copy LuaMods\shared\types\*.lua into $sharedTypes"
} else {
    Write-Host "types: $n dump files"
}
Write-Host "Done. Reload the editor window so the Lua language server picks up the stubs."
