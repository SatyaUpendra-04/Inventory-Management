; Inno Setup script: turns dist\IMS (from PyInstaller) into IMS-Setup-<version>.exe.
; Built by packaging\build_installer.ps1, which passes /DAppVersion=<version>.
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{6E2C3D1A-8F4B-4C2E-9B7A-1D5E3F9A2C41}
AppName=Inventory Management
AppVersion={#AppVersion}
AppPublisher=IMS
DefaultDirName={autopf}\Inventory Management
DefaultGroupName=Inventory Management
UninstallDisplayIcon={app}\IMS.exe
OutputDir=..\dist
OutputBaseFilename=IMS-Setup-{#AppVersion}
SetupIconFile=ims.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequiredOverridesAllowed=dialog
; The data (settings, local database, backups, logs) lives in %LOCALAPPDATA%\IMS and is
; never removed by an update or an uninstall.

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\dist\IMS\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Inventory Management"; Filename: "{app}\IMS.exe"
Name: "{group}\Uninstall Inventory Management"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Inventory Management"; Filename: "{app}\IMS.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\IMS.exe"; Description: "Start Inventory Management now"; Flags: nowait postinstall skipifsilent
