#ifndef AppVersion
  #define AppVersion "3.98.0"
#endif

[Setup]
AppId={{7B6E8C2A-91D4-4E53-A19F-4C2B8D09E4F1}
AppName=Pinceflix
AppVersion={#AppVersion}
AppPublisher=Pinceflix
AppPublisherURL=https://b8df8ty7fw-art.github.io/Pinceflix/
AppSupportURL=https://github.com/b8df8ty7fw-art/Pinceflix
DefaultDirName={localappdata}\Programs\Pinceflix
DefaultGroupName=Pinceflix
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
OutputDir=dist
OutputBaseFilename=Pinceflix-Windows-Setup
SetupIconFile=PinceflixWindows\Assets\pinceflix.ico
UninstallDisplayIcon={app}\Pinceflix.exe
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=yes

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "Créer une icône Pinceflix sur le Bureau"; GroupDescription: "Raccourcis :"

[Files]
Source: "publish\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Pinceflix"; Filename: "{app}\Pinceflix.exe"; IconFilename: "{app}\Pinceflix.exe"
Name: "{autodesktop}\Pinceflix"; Filename: "{app}\Pinceflix.exe"; IconFilename: "{app}\Pinceflix.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Pinceflix.exe"; Description: "Lancer Pinceflix maintenant"; Flags: nowait postinstall skipifsilent
