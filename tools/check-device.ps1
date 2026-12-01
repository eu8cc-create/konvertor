param(
    [string]$Apk = (Join-Path (Split-Path $PSScriptRoot -Parent) 'dist\konvertor-rub-byn.apk'),
    [string]$OutDir = (Join-Path (Split-Path $PSScriptRoot -Parent) 'dist\device-check')
)

$ErrorActionPreference = 'Stop'
$adb = 'D:\android-build\sdk\platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) { $adb = 'adb' }
if (-not (Test-Path -LiteralPath $Apk)) { throw "APK not found: $Apk" }

$devices = @(& $adb devices | Select-String 'device$')
if ($devices.Count -eq 0) {
    Write-Host 'No Android device/emulator connected. Connect a device with USB debugging and repeat.'
    exit 2
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$api = (& $adb shell getprop ro.build.version.sdk).Trim()
Write-Host "Device API: $api"
if ([int]$api -lt 35) { Write-Warning 'Edge-to-edge test requires Android 15+ (API 35+).' }

& $adb install -r $Apk
if ($LASTEXITCODE -ne 0) { throw 'adb install failed' }
& $adb shell am force-stop ru.konvertor.rubyn
& $adb shell am start -n ru.konvertor.rubyn/.MainActivity
Start-Sleep -Seconds 3

function Capture([string]$Name) {
    $remote = "/sdcard/$Name.png"
    & $adb shell screencap -p $remote
    & $adb pull $remote (Join-Path $OutDir "$Name.png") | Out-Null
    & $adb shell rm -f $remote
}

& $adb shell cmd uimode night no
Start-Sleep -Seconds 2
Capture 'light'
& $adb shell cmd uimode night yes
Start-Sleep -Seconds 2
Capture 'dark'
& $adb shell cmd uimode night no

& $adb logcat -d -t 300 '*:E' | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $OutDir 'logcat-errors.txt')
& $adb shell dumpsys package ru.konvertor.rubyn | Select-String -Pattern 'versionCode|versionName' | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $OutDir 'package.txt')

Write-Host "Screenshots and logs: $OutDir"
