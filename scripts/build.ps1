param(
    [string]$BuildRoot = 'D:\android-build',
    [string]$BuildToolsVersion = '36.0.0',
    [string]$Platform = 'android-36',
    [switch]$RunTests,
    [switch]$CheckOnly,
    [switch]$PlayStore
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
$Src = Join-Path $Root 'src'
$BaseAppRoot = Join-Path $BuildRoot 'app'
$AppRoot = if ($PlayStore) { Join-Path $BuildRoot 'app-play' } else { $BaseAppRoot }
$JdkRoot = Join-Path $BuildRoot 'jdk\jdk-17.0.20.1+1'
$SdkRoot = Join-Path $BuildRoot 'sdk'
$BuildTools = Join-Path $SdkRoot "build-tools\$BuildToolsVersion"
$AndroidJar = Join-Path $SdkRoot "platforms\$Platform\android.jar"
$Keystore = Join-Path $BaseAppRoot 'release.keystore'
$AndroidSource = Join-Path $Root 'android'
$Bundletool = Join-Path $BuildRoot 'bundletool.jar'
$MakeModule = Join-Path $Root 'tools\make_aab_module.py'
$IndexPath = Join-Path $Src 'index.html'
$IcoPath = Join-Path $Src 'ico.png'
$ManifestJsonPath = Join-Path $Src 'manifest.json'
$SwPath = Join-Path $Src 'sw.js'
$ChangelogPath = Join-Path $Root 'docs\CHANGELOG.md'
$TestsDir = Join-Path $Root 'tests'
$SnapshotScript = Join-Path $PSScriptRoot 'snapshot.ps1'
$VersionPath = Join-Path $Root 'VERSION'
$UpdateJsonPath = Join-Path $Root 'update.json'
$Dist = Join-Path $Root 'dist'
$ArtifactBase = if ($PlayStore) { 'konvertor-rub-byn-play' } else { 'konvertor-rub-byn' }
$ChecksumName = if ($PlayStore) { 'SHA256SUMS-play.txt' } else { 'SHA256SUMS.txt' }
$ApkOut = Join-Path $Dist ($ArtifactBase + '.apk')
$AabOut = Join-Path $Dist ($ArtifactBase + '.aab')

function Fail([string]$Message) {
    throw "BUILD FAILED: $Message"
}

function Check-Exit([string]$Step) {
    if ($LASTEXITCODE -ne 0) { Fail "$Step (exit $LASTEXITCODE)" }
}

function Get-Sha256File([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLower()
}

Write-Host '== Converter build =='
if ($PlayStore) { Write-Host 'Mode: Google Play (no self-update, no REQUEST_INSTALL_PACKAGES)' }

foreach ($path in @($IndexPath, $IcoPath, $ManifestJsonPath, $SwPath, $ChangelogPath, $VersionPath, $UpdateJsonPath, $AndroidSource, $MakeModule)) {
    if (-not (Test-Path -LiteralPath $path)) { Fail "Missing: $path" }
}

if (-not $CheckOnly) {
    foreach ($path in @($Keystore, $AndroidJar, $BuildTools, $JdkRoot, $Bundletool)) {
        if (-not (Test-Path -LiteralPath $path)) { Fail "Missing: $path" }
    }
    $javac = Join-Path $JdkRoot 'bin\javac.exe'
    $java = Join-Path $JdkRoot 'bin\java.exe'
    $jarsigner = Join-Path $JdkRoot 'bin\jarsigner.exe'
    foreach ($path in @($javac, $java, $jarsigner, (Join-Path $BuildTools 'aapt2.exe'), (Join-Path $BuildTools 'aapt.exe'), (Join-Path $BuildTools 'zipalign.exe'), (Join-Path $BuildTools 'apksigner.bat'), (Join-Path $BuildTools 'd8.bat'))) {
        if (-not (Test-Path -LiteralPath $path)) { Fail "Missing tool: $path" }
    }
    $env:JAVA_HOME = $JdkRoot
    $env:PATH = "$JdkRoot\bin;$BuildTools;$env:PATH"
    if (-not (Get-Command python -ErrorAction SilentlyContinue)) { Fail 'python not found in PATH' }
    if (-not $env:KEYSTORE_PASS) { Fail 'Set KEYSTORE_PASS environment variable' }
}

$index = Get-Content -Raw -Encoding UTF8 -LiteralPath $IndexPath
$manifestJson = Get-Content -Raw -Encoding UTF8 -LiteralPath $ManifestJsonPath | ConvertFrom-Json
if (-not $manifestJson.name) { Fail 'manifest.json: missing name' }
foreach ($icon in $manifestJson.icons) {
    if (-not (Test-Path -LiteralPath (Join-Path $Src $icon.src))) { Fail "manifest.json: icon missing: $($icon.src)" }
}

$manifestText = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $AndroidSource 'AndroidManifest.xml')
$stringsText = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $AndroidSource 'res\values\strings.xml')
if ($stringsText -notmatch 'name="app_name"') { Fail 'strings.xml: app_name missing' }
if ($manifestText -notmatch 'android:label="@string/app_name"') { Fail 'AndroidManifest.xml: label must use @string/app_name' }
if ($manifestText -notmatch 'android.permission.VIBRATE') { Fail 'AndroidManifest.xml: VIBRATE permission missing' }
if ($manifestText -notmatch 'android:theme="@style/AppTheme"') { Fail 'AndroidManifest.xml: AppTheme missing' }
$mc = [regex]::Match($manifestText, 'android:versionCode="(\d+)"')
$mn = [regex]::Match($manifestText, 'android:versionName="([^"]+)"')
$mt = [regex]::Match($manifestText, 'android:targetSdkVersion="(\d+)"')
$mm = [regex]::Match($manifestText, 'android:minSdkVersion="(\d+)"')
if (-not $mc.Success -or -not $mn.Success -or -not $mt.Success -or -not $mm.Success) {
    Fail 'AndroidManifest.xml: version/min/target not found'
}
$versionCode = [int]$mc.Groups[1].Value
$versionName = $mn.Groups[1].Value
$targetSdk = [int]$mt.Groups[1].Value
$minSdk = [int]$mm.Groups[1].Value
if ($targetSdk -lt 36) { Fail "targetSdk $targetSdk < 36 (Play requirement)" }
if ($minSdk -ne 24) { Fail "minSdk $minSdk != 24" }
if ($versionCode -lt 2) { Fail 'versionCode must be >= 2' }

$av = [regex]::Match($index, "const APP_VERSION = '([^']+)'")
if (-not $av.Success) { Fail 'index.html: APP_VERSION not found' }
if ($av.Groups[1].Value -ne $versionName) { Fail "APP_VERSION $($av.Groups[1].Value) != versionName $versionName" }
$versionFile = (Get-Content -Raw -Encoding UTF8 -LiteralPath $VersionPath).Trim()
if ($versionFile -ne $versionName) { Fail "VERSION $versionFile != versionName $versionName" }
$changelog = Get-Content -Raw -Encoding UTF8 -LiteralPath $ChangelogPath
if ($changelog -notmatch [regex]::Escape($versionName)) { Fail "docs/CHANGELOG.md has no $versionName section" }

$scriptMatches = [regex]::Matches($index, '(?s)<script>(.*?)</script>')
$styleMatch = [regex]::Match($index, '(?s)<style>(.*?)</style>')
if ($scriptMatches.Count -eq 0 -or -not $styleMatch.Success) { Fail 'index.html: script/style not found' }
$js = $scriptMatches[$scriptMatches.Count - 1].Groups[1].Value
$css = $styleMatch.Groups[1].Value
if (([regex]::Matches($js, '\{')).Count -ne ([regex]::Matches($js, '\}')).Count) { Fail 'JS: brace mismatch' }
if (([regex]::Matches($js, '\(')).Count -ne ([regex]::Matches($js, '\)')).Count) { Fail 'JS: paren mismatch' }
if (([regex]::Matches($css, '\{')).Count -ne ([regex]::Matches($css, '\}')).Count) { Fail 'CSS: brace mismatch' }
if ($js -match '\basync\b|\bawait\b') { Fail 'JS: async/await is not allowed for Android 7 WebView' }
if ($index -match '\?\.') { Fail 'JS: optional chaining is not allowed' }
if ($js -notmatch 'window\.appBack') { Fail 'JS: appBack bridge missing' }

$funcNames = @([regex]::Matches($js, 'function\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*\(') | ForEach-Object { $_.Groups[1].Value })
$dupes = @($funcNames | Group-Object | Where-Object { $_.Count -gt 1 })
if ($dupes.Count -gt 0) { Fail ('Duplicate functions: ' + (($dupes | ForEach-Object { $_.Name }) -join ', ')) }

$ids = @([regex]::Matches($index, 'id="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
$refs = @([regex]::Matches($js, "getElementById\('([^']+)'") | ForEach-Object { $_.Groups[1].Value })
$missing = @($refs | Where-Object { $_ -ne 'amt_' -and $ids -notcontains $_ } | Select-Object -Unique)
if ($missing.Count -gt 0) { Fail ('Unknown ids: ' + ($missing -join ', ')) }

$sw = Get-Content -Raw -Encoding UTF8 -LiteralPath $SwPath
if ($sw -notmatch "req\.mode === 'navigate'") { Fail 'sw.js: navigation handling not found' }
if ($sw -notmatch "cache: 'no-cache'") { Fail 'sw.js: network-first fetch not found' }

$passwordPattern = '123' + '456'
$docsDir = Join-Path $Root 'docs'
$leaks = @(Get-ChildItem -LiteralPath $docsDir -Filter *.md -File | Select-String -SimpleMatch $passwordPattern)
if ($leaks.Count -eq 0 -and (Test-Path -LiteralPath (Join-Path $Root 'README.md'))) {
    $leaks = @(Select-String -LiteralPath (Join-Path $Root 'README.md') -SimpleMatch $passwordPattern)
}
if ($leaks.Count -gt 0) { Fail 'Keystore password found in Markdown documentation' }

Write-Host "Version $versionName ($versionCode), minSdk $minSdk, targetSdk $targetSdk"

if ($CheckOnly) {
    if ($RunTests) {
        Write-Host 'Running project tests...'
        & python -m pytest (Join-Path $TestsDir 'test_project.py') -q
        Check-Exit 'project tests'
        Write-Host 'Running browser tests...'
        & python (Join-Path $TestsDir 'test_app.py')
        Check-Exit 'browser tests'
    }
    Write-Host ''
    Write-Host 'CHECK OK (Android build skipped)'
    exit 0
}

Write-Host 'Syncing Android sources...'
New-Item -ItemType Directory -Force -Path $AppRoot | Out-Null
$manifestSourcePath = Join-Path $AndroidSource 'AndroidManifest.xml'
$manifestSourceText = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifestSourcePath
if ($PlayStore) {
    $manifestSourceText = [regex]::Replace($manifestSourceText, '\s*<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"\s*/>', '')
    $manifestSourceText = [regex]::Replace($manifestSourceText, '\s*<receiver\s+android:name="\.InstallResultReceiver"[\s\S]*?/>', '')
    [System.IO.File]::WriteAllText((Join-Path $AppRoot 'AndroidManifest.xml'), $manifestSourceText, (New-Object System.Text.UTF8Encoding($false)))
} else {
    Copy-Item -Force -LiteralPath $manifestSourcePath -Destination (Join-Path $AppRoot 'AndroidManifest.xml')
}
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $AppRoot 'java'), (Join-Path $AppRoot 'res')
Copy-Item -Recurse -Force -LiteralPath (Join-Path $AndroidSource 'java') -Destination (Join-Path $AppRoot 'java')
Copy-Item -Recurse -Force -LiteralPath (Join-Path $AndroidSource 'res') -Destination (Join-Path $AppRoot 'res')
if ($PlayStore) {
    Remove-Item -Force -LiteralPath (Join-Path $AppRoot 'java\ru\konvertor\rubyn\UpdateManager.java'), (Join-Path $AppRoot 'java\ru\konvertor\rubyn\InstallResultReceiver.java')
}

$assets = Join-Path $AppRoot 'assets'
New-Item -ItemType Directory -Force -Path $assets | Out-Null
$expectedIndexPath = $IndexPath
if ($PlayStore) {
    $playIndex = Get-Content -Raw -Encoding UTF8 -LiteralPath $IndexPath
    $playIndex = [regex]::Replace($playIndex, '(?s)\s*<!-- PLAY-EXCLUDE:START -->.*?<!-- PLAY-EXCLUDE:END -->', '')
    $playIndex = [regex]::Replace($playIndex, '(?s)\s*/\* PLAY-EXCLUDE:START \*/.*?/\* PLAY-EXCLUDE:END \*/', '')
    foreach ($forbidden in @('updateBox', 'checkForUpdates', 'downloadAndInstall', 'window.Update', 'update.json')) {
        if ($playIndex -match [regex]::Escape($forbidden)) { Fail "Play build still contains update code: $forbidden" }
    }
    $expectedIndexPath = Join-Path $AppRoot 'converter.play.html'
    [System.IO.File]::WriteAllText($expectedIndexPath, $playIndex, (New-Object System.Text.UTF8Encoding($false)))
}
Copy-Item -Force -LiteralPath $expectedIndexPath -Destination (Join-Path $assets 'converter.html')
Copy-Item -Force -LiteralPath $SwPath -Destination (Join-Path $assets 'sw.js')
Copy-Item -Force -LiteralPath $ManifestJsonPath -Destination (Join-Path $assets 'manifest.json')
Copy-Item -Force -LiteralPath $IcoPath -Destination (Join-Path $assets 'ico.png')
Copy-Item -Force -LiteralPath $IcoPath -Destination (Join-Path $assets 'icon.png')
Copy-Item -Force -LiteralPath (Join-Path $Src 'ico-192.png') -Destination (Join-Path $assets 'ico-192.png')
Copy-Item -Force -LiteralPath (Join-Path $Src 'ico-maskable-512.png') -Destination (Join-Path $assets 'ico-maskable-512.png')

$aapt2 = Join-Path $BuildTools 'aapt2.exe'
$aapt = Join-Path $BuildTools 'aapt.exe'
$zipalign = Join-Path $BuildTools 'zipalign.exe'
$apksigner = Join-Path $BuildTools 'apksigner.bat'
$d8 = Join-Path $BuildTools 'd8.bat'

$compiled = Join-Path $AppRoot 'compiled.zip'
$baseApk = Join-Path $AppRoot 'base.apk'
$unsigned = Join-Path $AppRoot 'unsigned.apk'
$aligned = Join-Path $AppRoot 'aligned.apk'
$signed = Join-Path $AppRoot 'konvertor-rub-byn.apk'
$protoRes = Join-Path $AppRoot 'proto-res.zip'
$protoApk = Join-Path $AppRoot 'base-proto.apk'
$moduleZip = Join-Path $AppRoot 'base-module.zip'
$unsignedAab = Join-Path $AppRoot 'unsigned.aab'
$signedAab = Join-Path $AppRoot 'konvertor-rub-byn.aab'
$gen = Join-Path $AppRoot 'gen'
$classes = Join-Path $AppRoot 'classes'
$dexDir = Join-Path $AppRoot 'dex'
$dex = Join-Path $dexDir 'classes.dex'

Remove-Item -Force -ErrorAction SilentlyContinue $compiled, $baseApk, $unsigned, $aligned, $protoRes, $protoApk, $moduleZip, $unsignedAab, $signedAab
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $gen, $classes
New-Item -ItemType Directory -Force -Path $gen, $classes, $dexDir | Out-Null
Remove-Item -Force -ErrorAction SilentlyContinue $dex

& $aapt2 compile --dir (Join-Path $AppRoot 'res') -o $compiled
Check-Exit 'aapt2 compile'
& $aapt2 link -o $baseApk -I $AndroidJar --manifest (Join-Path $AppRoot 'AndroidManifest.xml') --java $gen -A $assets --min-sdk-version $minSdk --target-sdk-version $targetSdk $compiled
Check-Exit 'aapt2 link'

$javaFiles = @(
    (Get-ChildItem -LiteralPath $gen -Recurse -Filter *.java | ForEach-Object { $_.FullName })
    (Get-ChildItem -LiteralPath (Join-Path $AppRoot 'java') -Recurse -Filter *.java | ForEach-Object { $_.FullName })
)
& $javac -encoding UTF-8 -classpath $AndroidJar -d $classes $javaFiles
Check-Exit 'javac'

$classFiles = @(Get-ChildItem -LiteralPath $classes -Recurse -Filter *.class | ForEach-Object { $_.FullName })
& $d8 --min-api $minSdk --output $dexDir $classFiles
Check-Exit 'd8'

$inject = "import zipfile,shutil; shutil.copy(r'$baseApk', r'$unsigned'); a=zipfile.ZipFile(r'$unsigned','a',zipfile.ZIP_DEFLATED); a.write(r'$dex','classes.dex'); a.close()"
& python -c $inject
Check-Exit 'dex injection'

& $zipalign -f 4 $unsigned $aligned
Check-Exit 'zipalign'

$keyPass = $env:KEYSTORE_KEY_PASS
if (-not $keyPass) { $keyPass = $env:KEYSTORE_PASS }
& $apksigner sign --ks $Keystore --ks-pass "pass:$env:KEYSTORE_PASS" --key-pass "pass:$keyPass" --out $signed $aligned
Check-Exit 'apksigner sign'
& $apksigner verify $signed
Check-Exit 'apksigner verify'

foreach ($name in @('converter.html', 'sw.js', 'manifest.json', 'ico.png', 'ico-192.png', 'ico-maskable-512.png')) {
    $source = if ($name -eq 'converter.html') { $expectedIndexPath } else { Join-Path $Src $name }
    $a = Get-Sha256File $source
    $b = Get-Sha256File (Join-Path $assets $name)
    if ($a -ne $b) { Fail "Asset mismatch: $name" }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($signed)
try {
    foreach ($name in @('assets/converter.html', 'assets/sw.js', 'assets/manifest.json', 'assets/ico.png', 'assets/ico-192.png', 'assets/ico-maskable-512.png')) {
        $entry = $zip.GetEntry($name)
        if (-not $entry) { Fail "APK missing $name" }
        $stream = $entry.Open()
        try {
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try { $hash = ([BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLower() }
            finally { $sha.Dispose() }
        } finally { $stream.Close() }
        $localName = $name.Substring('assets/'.Length)
        $localPath = if ($localName -eq 'converter.html') { $expectedIndexPath } else { Join-Path $Src $localName }
        if ($hash -ne (Get-Sha256File $localPath)) { Fail "APK asset mismatch: $name" }
    }
} finally {
    $zip.Dispose()
}

$badging = (& $aapt dump badging $signed) -join "`n"
Check-Exit 'aapt dump badging'
if ($badging -notmatch "versionCode='$versionCode'") { Fail 'APK versionCode mismatch' }
if ($badging -notmatch "versionName='$versionName'") { Fail 'APK versionName mismatch' }
if ($badging -notmatch "targetSdkVersion:'$targetSdk'") { Fail 'APK targetSdk mismatch' }
if ($badging -notmatch "sdkVersion:'$minSdk'") { Fail 'APK minSdk mismatch' }
if ($badging -notmatch 'application-label:') { Fail 'APK label missing' }
if ($PlayStore) {
    if ($badging -match 'REQUEST_INSTALL_PACKAGES') { Fail 'Play build contains REQUEST_INSTALL_PACKAGES' }
} elseif ($badging -notmatch 'REQUEST_INSTALL_PACKAGES') {
    Fail 'Sideload build missing REQUEST_INSTALL_PACKAGES'
}

Write-Host 'Building AAB...'
& $aapt2 compile --dir (Join-Path $AppRoot 'res') -o $protoRes
Check-Exit 'aapt2 compile (proto)'
& $aapt2 link --proto-format -o $protoApk -I $AndroidJar --manifest (Join-Path $AppRoot 'AndroidManifest.xml') -A $assets --min-sdk-version $minSdk --target-sdk-version $targetSdk $protoRes
Check-Exit 'aapt2 link (proto)'
& python $MakeModule $protoApk $dex $moduleZip
Check-Exit 'AAB module'
& $java -jar $Bundletool build-bundle --modules=$moduleZip --output=$unsignedAab --overwrite
Check-Exit 'bundletool build-bundle'
& $jarsigner -keystore $Keystore -storepass $env:KEYSTORE_PASS -keypass $keyPass -sigalg SHA256withRSA -digestalg SHA-256 $unsignedAab konvertor
Check-Exit 'jarsigner sign (AAB)'
& $jarsigner -verify $unsignedAab
Check-Exit 'jarsigner verify (AAB)'
& $java -jar $Bundletool validate --bundle=$unsignedAab
Check-Exit 'bundletool validate'

$zipAab = [System.IO.Compression.ZipFile]::OpenRead($unsignedAab)
try {
    if (-not $zipAab.GetEntry('base/dex/classes.dex')) { Fail 'AAB missing base/dex/classes.dex' }
    foreach ($name in @('base/assets/converter.html', 'base/assets/sw.js', 'base/assets/manifest.json', 'base/assets/ico.png', 'base/assets/ico-192.png', 'base/assets/ico-maskable-512.png')) {
        $entry = $zipAab.GetEntry($name)
        if (-not $entry) { Fail "AAB missing $name" }
        $stream = $entry.Open()
        try {
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try { $hash = ([BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLower() }
            finally { $sha.Dispose() }
        } finally { $stream.Close() }
        $localName = $name.Substring('base/assets/'.Length)
        $localPath = if ($localName -eq 'converter.html') { $expectedIndexPath } else { Join-Path $Src $localName }
        if ($hash -ne (Get-Sha256File $localPath)) { Fail "AAB asset mismatch: $name" }
    }
} finally {
    $zipAab.Dispose()
}
Copy-Item -Force -LiteralPath $unsignedAab -Destination $signedAab

New-Item -ItemType Directory -Force -Path $Dist | Out-Null
$distApk = Join-Path $Dist ("$ArtifactBase-$versionName.apk")
$distAab = Join-Path $Dist ("$ArtifactBase-$versionName.aab")
Copy-Item -Force -LiteralPath $signed -Destination $distApk
Copy-Item -Force -LiteralPath $signed -Destination $ApkOut
Copy-Item -Force -LiteralPath $signedAab -Destination $distAab
Copy-Item -Force -LiteralPath $signedAab -Destination $AabOut
$apkHash = Get-Sha256File $ApkOut
$aabHash = Get-Sha256File $AabOut
Set-Content -Encoding ASCII -LiteralPath (Join-Path $Dist $ChecksumName) -Value @(
    "$apkHash  $($ArtifactBase).apk"
    "$aabHash  $($ArtifactBase).aab"
)

# Публичный фид обновлений для sideload-приложения и PWA.
if (-not $PlayStore) {
    $notes = ''
    $section = [regex]::Match($changelog, ('(?ms)^## ' + [regex]::Escape($versionName) + ' .*?(?=^## )'))
    if ($section.Success) {
        $noteLines = New-Object System.Collections.ArrayList
        $currentNote = ''
        foreach ($raw in ($section.Value -split "`r?`n")) {
            $line = $raw.Trim()
            if ($line -match '^-\s+') {
                if ($currentNote) { [void]$noteLines.Add($currentNote) }
                $currentNote = ($line -replace '^-\s+', '').Trim()
            } elseif ($line -and $currentNote -and $line -notmatch '^#') {
                $currentNote += ' ' + $line
            } elseif (-not $line -and $currentNote) {
                [void]$noteLines.Add($currentNote)
                $currentNote = ''
            }
        }
        if ($currentNote) { [void]$noteLines.Add($currentNote) }
        $cleanNotes = @()
        foreach ($item in $noteLines) {
            $text = ($item -replace '\s+', ' ').Trim()
            if ($text -and $text -notmatch '[.!?]$') { $text += '.' }
            if ($text) { $cleanNotes += $text }
        }
        if ($cleanNotes.Count -gt 0) { $notes = ($cleanNotes -join ' ').Trim() }
    }
    if ($notes.Length -gt 500) { $notes = $notes.Substring(0, 497) + '...' }
    $feed = [ordered]@{
        version = $versionName
        versionCode = $versionCode
        versionName = $versionName
        apkUrl = 'https://github.com/eu8cc-create/konvertor/releases/latest/download/konvertor-rub-byn.apk'
        sha256 = $apkHash
        size = (Get-Item -LiteralPath $ApkOut).Length
        minSdk = $minSdk
        publishedAt = (Get-Date).ToUniversalTime().ToString('o')
        notes = $notes
        releaseUrl = 'https://github.com/eu8cc-create/konvertor/releases/latest'
    }
    $feedJson = ($feed | ConvertTo-Json) + "`r`n"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($UpdateJsonPath, $feedJson, $utf8NoBom)
    Copy-Item -Force -LiteralPath $UpdateJsonPath -Destination (Join-Path $Dist 'update.json')
}

if ($RunTests) {
    Write-Host 'Running project tests...'
    & python -m pytest (Join-Path $TestsDir 'test_project.py') -q
    Check-Exit 'project tests'
    Write-Host 'Running browser tests...'
    & python (Join-Path $TestsDir 'test_app.py')
    Check-Exit 'browser tests'
}

$snapshotOut = & $SnapshotScript
Check-Exit 'snapshot'
$snapshotOut | ForEach-Object { Write-Host $_ }

Write-Host ''
Write-Host 'BUILD OK'
Write-Host "APK: $ApkOut"
Write-Host "AAB: $AabOut"
Write-Host "Dist: $distApk"
Write-Host "SHA256 APK: $apkHash"
Write-Host "SHA256 AAB: $aabHash"
