# Builds the Windows installer: dist\IMS-Setup-<version>.exe and dist\latest.json.
#   1. PyInstaller packs the app and Python into dist\IMS (one folder).
#   2. Inno Setup turns that folder into an installer.
#   3. latest.json is written for the update check (upload both, see DEVELOPER_GUIDE.md).
# Run from the project folder:  powershell -ExecutionPolicy Bypass -File packaging\build_installer.ps1
param(
    [string]$DownloadBase = "https://example.com/ims"   # where you will upload the installer
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

$uv = (Get-Command uv -ErrorAction SilentlyContinue).Source
if (-not $uv) { $uv = Get-ChildItem "$env:APPDATA\Python\Python3*\Scripts\uv.exe" | Select-Object -First 1 -ExpandProperty FullName }
if (-not $uv) { throw "uv was not found. Install it from https://docs.astral.sh/uv/" }

$version = (& $uv run python -c "from importlib.metadata import version; print(version('ims'))").Trim()
Write-Host "Building IMS $version"

& $uv run --with pyinstaller pyinstaller --noconfirm --clean --distpath dist --workpath build packaging\ims.spec
if ($LASTEXITCODE -ne 0) { throw "PyInstaller failed" }

# Every non-code file of the app must be in the bundle (screens, icons, help articles ...).
$src = Resolve-Path src\ims
$missing = Get-ChildItem $src -Recurse -File | Where-Object { $_.Extension -notin ".py", ".pyc" -and $_.FullName -notmatch "__pycache__" } |
    Where-Object { -not (Test-Path (Join-Path "dist\IMS\_internal\ims" $_.FullName.Substring($src.Path.Length))) }
if ($missing) { throw "Files missing from the bundle: $($missing.FullName -join ', ')" }

$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw "Inno Setup 6 was not found. Install it from https://jrsoftware.org/isinfo.php" }
& $iscc "/DAppVersion=$version" packaging\ims.iss
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed" }

$setup = "IMS-Setup-$version.exe"
@{ version = $version; url = "$DownloadBase/$setup"; notes = "" } | ConvertTo-Json | Set-Content -Encoding utf8 dist\latest.json
Write-Host "Done: dist\$setup and dist\latest.json"
