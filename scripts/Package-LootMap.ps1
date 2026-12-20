#Requires -Version 5.1
<#
.SYNOPSIS
  Build a Vortex-ready LootMap zip for Nexus upload.

.DESCRIPTION
  Stages the shipped mod layout plus a top-level README, then writes
  dist/LootMap-<version>.zip.

  Zip layout:
    README.md
    LootMap/
      enabled.txt
      config.lua
      Scripts/*.lua

  Repo src/config.lua keeps debugLogs = true for development. The packaged
  config.lua ships with debugLogs = false. Does not include types/,
  ue4ss-shared/, docs/, or other repo tooling.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$srcRoot = Join-Path $repoRoot "src"
$srcScripts = Join-Path $srcRoot "scripts"
$enabledSrc = Join-Path $srcRoot "enabled.txt"
$configSrc = Join-Path $srcRoot "config.lua"
$versionSrc = Join-Path $srcScripts "version.lua"
$readmeSrc = Join-Path $repoRoot "packaging\README.md"
$distRoot = Join-Path $repoRoot "dist"
$modName = "LootMap"

# Throw if a required package input is missing.
function Assert-PackageFile {
    param([Parameter(Mandatory = $true)][string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Missing required package file: $Path"
    }
}

Assert-PackageFile $enabledSrc
Assert-PackageFile $configSrc
Assert-PackageFile $versionSrc
Assert-PackageFile $readmeSrc
if (-not (Test-Path -LiteralPath $srcScripts -PathType Container)) {
    throw "Missing mod scripts folder: $srcScripts"
}
Assert-PackageFile (Join-Path $srcScripts "main.lua")

$versionText = Get-Content -LiteralPath $versionSrc -Raw
if ($versionText -notmatch 'return\s+"([^"]+)"') {
    throw "Could not read semver from $versionSrc"
}
$version = $Matches[1]
if ($version -notmatch '^\d+\.\d+\.\d+$') {
    throw "version.lua must be MAJOR.MINOR.PATCH, got: $version"
}

$luaFiles = @(Get-ChildItem -LiteralPath $srcScripts -Filter "*.lua" -File)
if ($luaFiles.Count -lt 1) {
    throw "No Lua scripts found in $srcScripts"
}

$stageRoot = Join-Path $distRoot ".stage"
$modRoot = Join-Path $stageRoot $modName
$modScripts = Join-Path $modRoot "Scripts"
$zipName = "$modName-$version.zip"
$zipPath = Join-Path $distRoot $zipName

Write-Host "Package $modName $version"
Write-Host "  from: $srcRoot"
Write-Host "  zip:  $zipPath"

if (Test-Path -LiteralPath $stageRoot) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $modScripts | Out-Null

Copy-Item -LiteralPath $enabledSrc -Destination (Join-Path $modRoot "enabled.txt") -Force
Copy-Item -LiteralPath $readmeSrc -Destination (Join-Path $stageRoot "README.md") -Force

foreach ($lua in $luaFiles) {
    Copy-Item -LiteralPath $lua.FullName -Destination (Join-Path $modScripts $lua.Name) -Force
}

# Ship end-user logging defaults; leave the repo config unchanged for development.
$configText = Get-Content -LiteralPath $configSrc -Raw
if ($configText -notmatch '(?m)^(\s*debugLogs\s*=\s*)(true|false)(\s*,?\s*)$') {
    throw "config.lua is missing a debugLogs = true/false assignment"
}
$configText = [regex]::Replace(
    $configText,
    '(?m)^(\s*debugLogs\s*=\s*)(true|false)(\s*,?\s*)$',
    '${1}false${3}'
)
if ($configText -notmatch '(?m)^\s*debugLogs\s*=\s*false\s*,?\s*$') {
    throw "Failed to set packaged debugLogs = false"
}
$utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText((Join-Path $modRoot "config.lua"), $configText, $utf8NoBom)

if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

# ZIP spec uses forward slashes; CreateFromDirectory on .NET Framework writes backslashes.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -LiteralPath $stageRoot -Recurse -File | ForEach-Object {
        $relative = $_.FullName.Substring($stageRoot.Length).TrimStart("\", "/")
        $entryName = $relative.Replace("\", "/")
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip,
            $_.FullName,
            $entryName,
            [System.IO.Compression.CompressionLevel]::Optimal
        )
    }
} finally {
    $zip.Dispose()
}

Remove-Item -LiteralPath $stageRoot -Recurse -Force

# Drop older LootMap zips so dist only holds the current version.
Get-ChildItem -LiteralPath $distRoot -Filter "$modName-*.zip" -File |
    Where-Object { $_.FullName -ne $zipPath } |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }

$zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    $entries = @($zip.Entries | ForEach-Object { $_.FullName.Replace("\", "/") })
} finally {
    $zip.Dispose()
}

$required = @(
    "README.md",
    "$modName/enabled.txt",
    "$modName/config.lua",
    "$modName/Scripts/main.lua",
    "$modName/Scripts/version.lua"
)
foreach ($need in $required) {
    if ($entries -notcontains $need) {
        throw "Packaged zip is missing $need"
    }
}

Write-Host "  entries: $($entries.Count)"
Write-Host "Done. Upload $zipPath to Nexus."
