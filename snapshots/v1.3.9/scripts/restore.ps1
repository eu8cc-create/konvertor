param(
    [string]$Version,
    [switch]$Latest,
    [switch]$List,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

$Root = Split-Path $PSScriptRoot -Parent
$snapshotsRoot = Join-Path $Root 'snapshots'

function Get-Snapshots {
    $result = @()
    if (-not (Test-Path -LiteralPath $snapshotsRoot)) { return $result }
    Get-ChildItem -LiteralPath $snapshotsRoot -Directory -Force | ForEach-Object {
        $metaPath = Join-Path $_.FullName 'snapshot.json'
        if (Test-Path -LiteralPath $metaPath) {
            $meta = Get-Content -Raw -Encoding UTF8 -LiteralPath $metaPath | ConvertFrom-Json
            $result += [pscustomobject]@{
                Version = [string]$meta.version
                Code = $meta.versionCode
                Created = [string]$meta.createdAt
                Commit = [string]$meta.gitCommit
                Path = $_.FullName
            }
        } else {
            $result += [pscustomobject]@{
                Version = $_.Name.TrimStart('v')
                Code = ''
                Created = $_.LastWriteTime.ToString('o')
                Commit = ''
                Path = $_.FullName
            }
        }
    }
    return @($result | Sort-Object { [version]$_.Version })
}

$snapshots = Get-Snapshots

if ($List -or (-not $Version -and -not $Latest)) {
    if ($snapshots.Count -eq 0) {
        Write-Host 'No snapshots yet. Run scripts\snapshot.ps1 first.'
        exit 0
    }
    Write-Host 'Available snapshots:'
    $snapshots | Format-Table Version, Code, Created, Commit -AutoSize | Out-Host
    if (-not $List) {
        Write-Host 'Use: scripts\restore.ps1 -Version <version> [-Force]'
        Write-Host '  or scripts\restore.ps1 -Latest [-Force]'
    }
    exit 0
}

if ($Latest) {
    if ($snapshots.Count -eq 0) { throw 'No snapshots found' }
    $targetMeta = $snapshots[$snapshots.Count - 1]
} else {
    $targetMeta = $snapshots | Where-Object { $_.Version -eq $Version } | Select-Object -First 1
    if (-not $targetMeta) { throw "Snapshot v$Version not found. Use -List to see available versions." }
}

$target = $targetMeta.Path

if (-not $Force) {
    $answer = Read-Host "Restore v$($targetMeta.Version) over current files? Type YES to continue"
    if ($answer -ne 'YES') { Write-Host 'Restore cancelled.'; exit 1 }
}

$backupRoot = Join-Path $Root 'build'
New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
$backup = Join-Path $backupRoot ('restore-backup-' + (Get-Date).ToString('yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force -Path $backup | Out-Null
foreach ($item in @('src', 'android', 'docs', 'tests', 'VERSION', 'README.md')) {
    $source = Join-Path $Root $item
    if (-not (Test-Path -LiteralPath $source)) { continue }
    if (Test-Path -LiteralPath $source -PathType Container) {
        Copy-TreeFiltered -Source $source -Destination (Join-Path $backup $item)
    } else {
        Copy-Item -LiteralPath $source -Destination (Join-Path $backup $item) -Force
    }
}
Write-Host "Current state backed up to: $backup"

# Tooling (scripts/) and snapshots/ stay current; app source, docs and tests are rolled back.
foreach ($item in @('src', 'android', 'docs', 'tests')) {
    $current = Join-Path $Root $item
    $snapshotItem = Join-Path $target $item
    if (Test-Path -LiteralPath $current) { Remove-Item -Recurse -Force -LiteralPath $current }
    if (Test-Path -LiteralPath $snapshotItem) {
        Copy-TreeFiltered -Source $snapshotItem -Destination $current
    }
}
foreach ($item in @('VERSION', 'README.md')) {
    $snapshotItem = Join-Path $target $item
    if (Test-Path -LiteralPath $snapshotItem) {
        Copy-Item -LiteralPath $snapshotItem -Destination (Join-Path $Root $item) -Force
    }
}

$restoredVersion = Get-AppVersion $Root
$restoredManifest = Get-ManifestVersion $Root
Write-Host ''
Write-Host "Restored v$restoredVersion (versionCode $($restoredManifest.Code))."
Write-Host 'Next: scripts\build.ps1 -CheckOnly -RunTests, then a full build when ready.'
