; Instalador da Pinstalgia para Windows. Quem o usa é o publicar.ps1, que diz a versão.
#ifndef Versao
  #define Versao "0.27.0"
#endif

[Setup]
AppId={{6B0E5A0C-9C1B-4E57-8F0D-3A7C5D2E41B7}
AppName=Pinstalgia
AppVersion={#Versao}
AppPublisher=rmmr111
AppPublisherURL=https://github.com/rmmr111/pinstalgia
AppSupportURL=https://github.com/rmmr111/pinstalgia/issues
VersionInfoVersion={#Versao}
DefaultDirName={autopf}\Pinstalgia
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes
ChangesAssociations=yes
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\pinstalgia.exe
OutputDir=..\publicar
OutputBaseFilename=Pinstalgia_Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\Portuguese.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Uma versão nova não fica misturada com restos da antiga. As viagens estão em Documentos e não se tocam.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Registry]
; Duplo clique numa viagem recebida abre-a na app.
Root: HKA; Subkey: "Software\Classes\.pinstalgia"; ValueType: string; ValueName: ""; ValueData: "Pinstalgia.Viagem"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.pinstalgia\OpenWithProgids"; ValueType: string; ValueName: "Pinstalgia.Viagem"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\Pinstalgia.Viagem"; ValueType: string; ValueName: ""; ValueData: "Viagem da Pinstalgia"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Pinstalgia.Viagem\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\pinstalgia.exe,0"
Root: HKA; Subkey: "Software\Classes\Pinstalgia.Viagem\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\pinstalgia.exe"" ""%1"""

[Icons]
Name: "{autoprograms}\Pinstalgia"; Filename: "{app}\pinstalgia.exe"
Name: "{autodesktop}\Pinstalgia"; Filename: "{app}\pinstalgia.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\pinstalgia.exe"; Description: "{cm:LaunchProgram,Pinstalgia}"; Flags: nowait postinstall skipifsilent
