param(
    [string]$Version,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

$Root = Split-Path $PSScriptRoot -Parent

if (-not $Version) {
    $Version = Get-VersionFile $Root
}
Assert-Version $Version

$appVersion = Get-AppVersion $Root
if ($appVersion -ne $Version) {
    throw "APP_VERSION '$appVersion' does not match VERSION '$Version'. Run scripts\version.ps1 first."
}
$manifest = Get-ManifestVersion $Root

$snapshotsRoot = Join-Path $Root 'snapshots'
$dest = Join-Path $snapshotsRoot ("v" + $Version)

if (Test-Path -LiteralPath $dest) {
    if (-not $Force) {
        Write-Host "Snapshot v$Version already exists: $dest"
        exit 0
    }
    Remove-Item -Recurse -Force -LiteralPath $dest
}

New-Item -ItemType Directory -Force -Path $dest | Out-Null

# Source-only snapshot: never include build output, caches or VCS metadata.
$items = @(
    'src',
    'android',
    'docs',
    'tests',
    'scripts',
    'README.md',
    'VERSION',
    'update.json',
    '.gitignore',
    '.gitattributes'
)
foreach ($item in $items) {
    $source = Join-Path $Root $item
    if (-not (Test-Path -LiteralPath $source)) { continue }
    if (Test-Path -LiteralPath $source -PathType Container) {
        Copy-TreeFiltered -Source $source -Destination (Join-Path $dest $item)
    } else {
        Copy-Item -LiteralPath $source -Destination (Join-Path $dest $item) -Force
    }
}

$fileCount = @(Get-ChildItem -LiteralPath $dest -Recurse -File | Where-Object { $_.Name -ne 'snapshot.json' }).Count
$meta = [ordered]@{
    version = $Version
    versionCode = $manifest.Code
    versionName = $manifest.Name
    createdAt = (Get-Date).ToString('o')
    gitCommit = Get-GitCommit $Root
    files = $fileCount
}
Write-Utf8Text (Join-Path $dest 'snapshot.json') (($meta | ConvertTo-Json) + "`r`n")

Write-Host "Snapshot v$Version created: $dest"
Write-Host "Files: $fileCount, versionCode: $($manifest.Code)"
