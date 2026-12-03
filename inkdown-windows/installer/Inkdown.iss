; Inkdown for Windows — installer definition for Inno Setup 6.
;
; Built by scripts/build-installer.ps1, which publishes the folder builds into
; build/windows/win-x64 and build/windows/win-x86 at the repository root before
; compiling this script. The setup is written to the root release/ folder.
;
; The install is per-user (PrivilegesRequired=lowest), so Windows shows no
; administrator prompt. A single installer covers both architectures and
; installs only the payload that matches the machine.

#define AppName "Inkdown"
; build-installer.ps1 passes the version from Inkdown.Windows.csproj as /DAppVersion.
#ifndef AppVersion
#define AppVersion "0.1.2"
#endif
#define AppPublisher "Oliver Wellstead"
#define AppUrl "https://github.com/OliverWellstead/Inkdown"
#define PayloadX64 "..\..\build\windows\win-x64"
#define PayloadX86 "..\..\build\windows\win-x86"
#define IconFile "..\src\Inkdown.Windows\Assets\inkdown.ico"

[Setup]
; A stable AppId keeps upgrades and uninstall entries together.
AppId={{3F2C6A51-5B0D-4E7A-9C1D-8A4E2C9B7D31}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}/issues
AppUpdatesURL={#AppUrl}/releases
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
; Per-user install in a fixed folder: the directory and program-group pages
; would only add clicks. The ready page is skipped too, leaving
; welcome, install, and finish.
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\release
OutputBaseFilename=Inkdown-{#AppVersion}-Setup
SetupIconFile={#IconFile}
WizardImageFile=wizard-large.png
WizardSmallImageFile=wizard-small.png
UninstallDisplayIcon={app}\Inkdown.exe
UninstallDisplayName={#AppName} {#AppVersion}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x86compatible
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#AppVersion}.0
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} Setup
VersionInfoProductName={#AppName}
VersionInfoProductVersion={#AppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "{#PayloadX64}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: IsWin64
Source: "{#PayloadX86}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: not IsWin64
Source: "..\..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\THIRD_PARTY_NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\README.md"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\Inkdown.exe"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\Inkdown.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Inkdown.exe"; Description: "Launch {#AppName}"; Flags: nowait postinstall skipifsilent
