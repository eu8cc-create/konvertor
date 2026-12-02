# Shared helpers for project scripts. Keep this file ASCII-only:
# Windows PowerShell 5.1 may read BOM-less .ps1 files as ANSI.
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Read-Utf8Text([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "File not found: $Path" }
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8Text([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

function Get-AppVersion([string]$Root) {
    $text = Read-Utf8Text (Join-Path $Root 'src\index.html')
    $m = [regex]::Match($text, "const APP_VERSION = '([^']+)'")
    if (-not $m.Success) { throw 'APP_VERSION not found in src/index.html' }
    return $m.Groups[1].Value
}

function Get-ManifestVersion([string]$Root) {
    $text = Read-Utf8Text (Join-Path $Root 'android\AndroidManifest.xml')
    $code = [regex]::Match($text, 'android:versionCode="(\d+)"')
    $name = [regex]::Match($text, 'android:versionName="([^"]+)"')
    if (-not $code.Success -or -not $name.Success) {
        throw 'versionCode/versionName not found in android/AndroidManifest.xml'
    }
    return [pscustomobject]@{
        Code = [int]$code.Groups[1].Value
        Name = $name.Groups[1].Value
    }
}

function Get-GitExe {
    $portable = 'D:\android-build\git\cmd\git.exe'
    if (Test-Path -LiteralPath $portable) { return $portable }
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-GitCommit([string]$Root) {
    $git = Get-GitExe
    if (-not $git) { return $null }
    $out = & $git -C $Root rev-parse --short HEAD 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return (($out -join '') -replace '\s', '')
}

function Copy-TreeFiltered([string]$Source, [string]$Destination) {
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Get-ChildItem -LiteralPath $Source -Force | ForEach-Object {
        if ($_.Name -in @('__pycache__', '.pytest_cache')) { return }
        $target = Join-Path $Destination $_.Name
        if ($_.PSIsContainer) {
            Copy-TreeFiltered -Source $_.FullName -Destination $target
        } else {
            Copy-Item -LiteralPath $_.FullName -Destination $target -Force
        }
    }
}

function Get-VersionFile([string]$Root) {
    $path = Join-Path $Root 'VERSION'
    if (-not (Test-Path -LiteralPath $path)) { throw 'VERSION file not found' }
    return (Read-Utf8Text $path).Trim()
}

function Assert-Version([string]$Version) {
    if ($Version -notmatch '^\d+\.\d+\.\d+$') {
        throw "Invalid version '$Version'. Expected MAJOR.MINOR.PATCH"
    }
}
