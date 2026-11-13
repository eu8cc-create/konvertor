param(
    [string]$Keystore = 'D:\android-build\app\release.keystore',
    [string]$Alias = 'konvertor',
    [string]$JdkRoot = 'D:\android-build\jdk\jdk-17.0.20.1+1'
)

$ErrorActionPreference = 'Stop'
$keytool = Join-Path $JdkRoot 'bin\keytool.exe'
if (-not (Test-Path -LiteralPath $keytool)) { throw "keytool not found: $keytool" }
if (-not (Test-Path -LiteralPath $Keystore)) { throw "keystore not found: $Keystore" }

function Read-PlainPassword([string]$Prompt) {
    $secure = Read-Host -AsSecureString $Prompt
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

$old = Read-PlainPassword 'Current keystore password'
$new = Read-PlainPassword 'New keystore/key password'
$repeat = Read-PlainPassword 'Repeat new password'
if ($new -ne $repeat) { throw 'Passwords do not match' }
if ($new.Length -lt 12) { throw 'Use at least 12 characters' }

& $keytool -storepasswd -keystore $Keystore -storepass $old -new $new
if ($LASTEXITCODE -ne 0) { throw 'storepasswd failed' }
& $keytool -keypasswd -alias $Alias -keystore $Keystore -storepass $new -keypass $old -new $new
if ($LASTEXITCODE -ne 0) { throw 'keypasswd failed; store password was changed' }

Write-Host 'Keystore password changed. Store the new password in a password manager and set KEYSTORE_PASS for builds.'
