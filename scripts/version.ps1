param(
    [string]$Version,
    [ValidateSet('patch', 'minor', 'major')]
    [string]$Bump,
    [int]$Code = 0,
    [string[]]$Message = @()
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

$Root = Split-Path $PSScriptRoot -Parent
$current = Get-VersionFile $Root
$appVersion = Get-AppVersion $Root
$manifest = Get-ManifestVersion $Root

if ($current -ne $appVersion -or $current -ne $manifest.Name) {
    throw "Version mismatch before bump: VERSION=$current APP_VERSION=$appVersion versionName=$($manifest.Name)"
}

if (-not $Version -and -not $Bump) {
    throw 'Specify -Version 1.4.0 or -Bump patch|minor|major'
}

$parts = $current.Split('.')
$major = [int]$parts[0]
$minor = [int]$parts[1]
$patch = [int]$parts[2]
switch ($Bump) {
    'major' { $major++; $minor = 0; $patch = 0 }
    'minor' { $minor++; $patch = 0 }
    'patch' { $patch++ }
}
$newVersion = if ($Version) { $Version } else { "$major.$minor.$patch" }
Assert-Version $newVersion

$newCode = if ($Code -gt 0) { $Code } else { $manifest.Code + 1 }

Write-Utf8Text (Join-Path $Root 'VERSION') ($newVersion + "`r`n")

$indexPath = Join-Path $Root 'src\index.html'
$index = Read-Utf8Text $indexPath
$index = [regex]::Replace($index, "const APP_VERSION = '[^']+'", "const APP_VERSION = '$newVersion'", 1)
Write-Utf8Text $indexPath $index

$manifestPath = Join-Path $Root 'android\AndroidManifest.xml'
$manifestText = Read-Utf8Text $manifestPath
$manifestText = [regex]::Replace($manifestText, 'android:versionCode="\d+"', ('android:versionCode="' + $newCode + '"'), 1)
$manifestText = [regex]::Replace($manifestText, 'android:versionName="[^"]+"', ('android:versionName="' + $newVersion + '"'), 1)
Write-Utf8Text $manifestPath $manifestText

# Bump the service worker cache name so stale caches are dropped on release.
$swPath = Join-Path $Root 'src\sw.js'
$sw = Read-Utf8Text $swPath
$cache = [regex]::Match($sw, "const CACHE = 'conv-v(\d+)'")
if ($cache.Success) {
    $nextCache = [int]$cache.Groups[1].Value + 1
    $sw = [regex]::Replace($sw, "const CACHE = 'conv-v\d+'", "const CACHE = 'conv-v$nextCache'", 1)
    Write-Utf8Text $swPath $sw
}

# Keep the Play checklist in sync (ASCII fields only).
$playPath = Join-Path $Root 'docs\PLAY.md'
if (Test-Path -LiteralPath $playPath) {
    $play = Read-Utf8Text $playPath
    $play = [regex]::Replace($play, 'versionCode \d+', ("versionCode " + $newCode), 1)
    $play = [regex]::Replace($play, 'versionName [0-9]+\.[0-9]+\.[0-9]+', ("versionName " + $newVersion), 1)
    Write-Utf8Text $playPath $play
}

$changelogPath = Join-Path $Root 'docs\CHANGELOG.md'
if (Test-Path -LiteralPath $changelogPath) {
    $changelog = Read-Utf8Text $changelogPath
    $heading = [regex]::Match($changelog, '\A(# [^\r\n]*\r?\n)')
    if (-not $heading.Success) { throw 'CHANGELOG.md: first heading not found' }
    $date = (Get-Date).ToString('dd.MM.yyyy')
    $dash = [char]0x2014
    $entry = "`r`n## $newVersion $dash $date`r`n`r`n"
    if ($Message.Count -gt 0) {
        foreach ($line in $Message) { $entry += "- $line`r`n" }
    } else {
        $entry += "- Changes for this release.`r`n"
    }
    $entry += "`r`n- Version: ``versionCode $newCode``, ``versionName $newVersion``.`r`n`r`n"
    $changelog = $heading.Groups[1].Value + $entry + $changelog.Substring($heading.Length)
    Write-Utf8Text $changelogPath $changelog
}

$updatePath = Join-Path $Root 'update.json'
if (Test-Path -LiteralPath $updatePath) {
    try {
        $feed = Read-Utf8Text $updatePath | ConvertFrom-Json
        $feed.version = $newVersion
        $feed.versionCode = $newCode
        $feed.versionName = $newVersion
        $feed.publishedAt = (Get-Date).ToUniversalTime().ToString('o')
        Write-Utf8Text $updatePath (($feed | ConvertTo-Json) + "`r`n")
    } catch {
        Write-Warning "Could not update update.json: $($_.Exception.Message)"
    }
}

Write-Host "Version: $current -> $newVersion"
Write-Host "versionCode: $($manifest.Code) -> $newCode"
Write-Host 'Updated: VERSION, src/index.html, src/sw.js, android/AndroidManifest.xml, docs/PLAY.md, docs/CHANGELOG.md, update.json'
Write-Host 'Review docs before release, then run scripts\build.ps1 -CheckOnly -RunTests.'
