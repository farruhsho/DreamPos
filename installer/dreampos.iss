; DreamPOS Windows installer (SA ПР-130, §11.5): Inno Setup 6.
; Build: powershell -File tool/build_installer.ps1   (after `flutter build windows --release`)
;
; Identifiers follow D-020: company "Dream Dev", product "DreamPOS". The program goes to
; Program Files; the data stays in %APPDATA%\Dream Dev\DreamPOS and is NEVER touched by the
; installer or the uninstaller (owner rule: never delete user data).
; The updater runs this installer elevated with /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- after
; the SHA-256 check and the backup (lib/modules/m22_data/application/updater.dart).
; AppId below is also Updater.installerAppId.
; Code signing (Authenticode) waits for the certificate decision РВ-10.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef AppBuild
  #define AppBuild "0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#ifndef RuntimeDir
  ; ISCC is 32-bit: System32 would be redirected to the 32-bit DLLs.
  #define RuntimeDir "C:\Windows\Sysnative"
#endif
#ifndef OutputDir
  #define OutputDir "..\build\installer"
#endif

[Setup]
; AppId must never change: Windows uses it to find the installed copy for updates/uninstall.
AppId={{66845015-4AF7-4D30-B560-B28EFD72CBF7}
AppName=DreamPOS
AppVersion={#AppVersion}
AppVerName=DreamPOS {#AppVersion}
VersionInfoVersion={#AppVersion}.{#AppBuild}
AppPublisher=Dream Dev
DefaultDirName={autopf}\Dream Dev\DreamPOS
DefaultGroupName=DreamPOS
DisableProgramGroupPage=yes
UninstallDisplayName=DreamPOS
UninstallDisplayIcon={app}\dreampos.exe
SetupIconFile=..\windows\runner\resources\app_icon.ico
OutputDir={#OutputDir}
OutputBaseFilename=DreamPOS-setup-{#AppVersion}
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
PrivilegesRequired=admin
WizardStyle=modern
; The till may be running during a silent update: close it, do not reboot.
CloseApplications=force
RestartApplications=no
SetupLogging=yes

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; MSVC runtime next to the exe (app-local), so a clean Windows needs nothing else.
Source: "{#RuntimeDir}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#RuntimeDir}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#RuntimeDir}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\DreamPOS"; Filename: "{app}\dreampos.exe"
Name: "{autodesktop}\DreamPOS"; Filename: "{app}\dreampos.exe"; Tasks: desktopicon

[Run]
; Interactive install: offer to start (postinstall runs as the original, not elevated, user).
; A silent update is NOT restarted from here: an elevated restart would run as the administrator
; who approved UAC. The app's non-elevated helper (Updater.relaunchScript) waits and restarts it.
Filename: "{app}\dreampos.exe"; Description: "{cm:LaunchProgram,DreamPOS}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Only files the program itself may create next to the exe; data in %APPDATA% is kept.
Type: filesandordirs; Name: "{app}\data"
