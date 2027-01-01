#ifndef AppVersion
  #define AppVersion "6.2.0"
#endif

[Setup]
AppId={{7B6E8C2A-91D4-4E53-A19F-4C2B8D09E4F1}
AppName=PirateFlix
AppVersion={#AppVersion}
AppPublisher=PirateFlix
AppPublisherURL=https://b8df8ty7fw-art.github.io/PirateFlix/
AppSupportURL=https://github.com/b8df8ty7fw-art/PirateFlix
DefaultDirName={localappdata}\Programs\PirateFlix
UsePreviousAppDir=no
DefaultGroupName=PirateFlix
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
OutputDir=dist
OutputBaseFilename=PirateFlix-Windows-Setup
SetupIconFile=PirateFlixWindows\Assets\pirateflix.ico
UninstallDisplayIcon={app}\PirateFlix.exe
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=yes

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "Créer une icône PirateFlix sur le Bureau"; GroupDescription: "Raccourcis :"

[Files]
Source: "publish\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\PirateFlix"; Filename: "{app}\PirateFlix.exe"; IconFilename: "{app}\PirateFlix.exe"
Name: "{autodesktop}\PirateFlix"; Filename: "{app}\PirateFlix.exe"; IconFilename: "{app}\PirateFlix.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\PirateFlix.exe"; Description: "Lancer PirateFlix maintenant"; Flags: nowait postinstall skipifsilent
