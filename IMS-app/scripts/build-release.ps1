# Builds the phone app for release: dist-apk\IMS-Field-<version>.apk (install directly) and
# dist-apk\IMS-Field-<version>.aab (upload to Google Play).
#   powershell -ExecutionPolicy Bypass -File scripts\build-release.ps1
#
# Windows limits path lengths, and the native build of this project goes past them in a
# folder as deep as "D:\Coding Projects\IMS\IMS-app". So the project is copied to a short
# folder (default D:\imsb) and built there; the results are copied back.
# Needs: Node, Android Studio (SDK, NDK, CMake 3.31.6), and .env.local with the Supabase
# URL and publishable key. Signed with your release key if scripts\make-release-key.ps1
# was run, else with the debug key (testing only).
param([string]$BuildDir = "D:\imsb")
$ErrorActionPreference = "Stop"
$app = Split-Path $PSScriptRoot -Parent
if (-not (Test-Path "$app\.env.local")) { throw ".env.local is missing (EXPO_PUBLIC_SUPABASE_URL and EXPO_PUBLIC_SUPABASE_ANON_KEY)" }
$version = (Get-Content "$app\app.json" -Raw | ConvertFrom-Json).expo.version
Write-Host "Building IMS Field $version in $BuildDir"

robocopy $app $BuildDir /MIR /XD node_modules android .expo dist coverage dist-apk /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "copying the project failed" }
Push-Location $BuildDir
try {
    npm ci --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) { throw "npm ci failed" }
    $env:CI = "1"
    npx expo prebuild --platform android --clean --no-install
    if ($LASTEXITCODE -ne 0) { throw "expo prebuild failed" }

    # local.properties wants forward slashes and an escaped colon: C\:/Users/...
    $sdk = "$env:LOCALAPPDATA\Android\Sdk".Replace([char]92, '/').Replace(':', '\:')
    $cmake = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\cmake" -Directory | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    $lines = @("sdk.dir=$sdk")
    # CMake 3.31+ brings a ninja that handles long paths; older ones break the build.
    if ($cmake) { $lines += "cmake.dir=$($cmake.FullName.Replace([char]92, '/').Replace(':', '\:'))" }
    Set-Content -Encoding ascii android\local.properties $lines

    if (-not $env:JAVA_HOME) { $env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr" }
    $env:NODE_ENV = "production"
    Push-Location android
    .\gradlew.bat assembleRelease bundleRelease "-PreactNativeArchitectures=arm64-v8a,armeabi-v7a" --console=plain
    if ($LASTEXITCODE -ne 0) { throw "the Gradle build failed" }
    Pop-Location
    New-Item -ItemType Directory -Force "$app\dist-apk" | Out-Null
    Copy-Item android\app\build\outputs\apk\release\app-release.apk "$app\dist-apk\IMS-Field-$version.apk" -Force
    Copy-Item android\app\build\outputs\bundle\release\app-release.aab "$app\dist-apk\IMS-Field-$version.aab" -Force
    Write-Host "Done: dist-apk\IMS-Field-$version.apk and .aab"
} finally {
    Pop-Location
}
