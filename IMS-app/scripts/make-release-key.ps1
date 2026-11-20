# Creates YOUR release signing key for the phone app, once. Run it yourself:
#   powershell -ExecutionPolicy Bypass -File scripts\make-release-key.ps1
#
# The key is the app's identity: every update must be signed with the same key, or phones
# refuse to install it over the old app. So:
#   * it is created OUTSIDE the project: %USERPROFILE%\.ims\ims-release.jks
#   * its passwords go to %USERPROFILE%\.gradle\gradle.properties (outside the project)
#   * BACK UP the .jks file and the passwords somewhere safe (a password manager).
# If you publish on Google Play, Play App Signing also keeps a copy of the signing key.
$ErrorActionPreference = "Stop"
$dir = Join-Path $env:USERPROFILE ".ims"
$store = Join-Path $dir "ims-release.jks"
if (Test-Path $store) { throw "A release key already exists at $store. Keep using it (do not make a new one)." }

$keytool = @("$env:JAVA_HOME\bin\keytool.exe", "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe") |
    Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $keytool) { throw "keytool was not found. Install Android Studio (it includes it)." }

$secure = Read-Host "Choose a password for the release key (12+ characters)" -AsSecureString
$plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
if ($plain.Length -lt 12) { throw "Use at least 12 characters." }
$org = Read-Host "Your organisation name (shown in the certificate)"

New-Item -ItemType Directory -Force $dir | Out-Null
& $keytool -genkeypair -v -storetype JKS -keystore $store -alias ims-release -keyalg RSA -keysize 4096 `
    -validity 10000 -storepass $plain -keypass $plain -dname "CN=IMS Field, O=$org, C=IN"
if ($LASTEXITCODE -ne 0) { throw "keytool failed" }

$props = Join-Path $env:USERPROFILE ".gradle\gradle.properties"
New-Item -ItemType Directory -Force (Split-Path $props) | Out-Null
$path = $store.Replace([char]92, '/')
Add-Content -Encoding ascii $props @"

# IMS Field release signing (scripts/make-release-key.ps1)
IMS_RELEASE_STORE_FILE=$path
IMS_RELEASE_STORE_PASSWORD=$plain
IMS_RELEASE_KEY_ALIAS=ims-release
IMS_RELEASE_KEY_PASSWORD=$plain
"@
Write-Host ""
Write-Host "Release key created: $store"
Write-Host "Passwords saved in:  $props"
Write-Host "BACK UP BOTH NOW. Without them you can never update the app on people's phones."
