; Instalador de StreamBeat para Windows (Inno Setup 6), comun a Music y Radio.
; Lo llama .github/workflows/windows.yml con /D para cada valor sin definir.
;
; AppId identifica la instalacion: si cambia, una version nueva se instala al
; lado de la anterior en vez de actualizarla.

[Setup]
AppId={#AppId}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Victor Flores
AppPublisherURL=https://streambeat-web.vercel.app
VersionInfoVersion={#FileVersion}
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
; Se instala solo para el usuario: no pide permisos de administrador.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
CloseApplications=yes
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\flow_music.exe
UninstallDisplayName={#AppName}
OutputDir={#OutputDir}
OutputBaseFilename={#OutputName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[InstallDelete]
; Una version anterior puede traer bibliotecas que la nueva ya no usa.
Type: files; Name: "{app}\*.dll"
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\flow_music.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\flow_music.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\flow_music.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
