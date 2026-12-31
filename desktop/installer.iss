; Installateur Inno Setup 6 — ENSET Vie Étudiante (installation sans droits administrateur)
#define MyAppName "ENSET Vie Étudiante"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "ENSET Mohammedia — Projet SGBDR"
#define MyAppExeName "ENSET-VieEtudiante.exe"

[Setup]
AppId={{8E74A2C4-3F11-4E56-9E8C-1D44A2B7E901}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Programs\ENSET-VieEtudiante
DefaultGroupName={#MyAppName}
OutputDir=..\dist
OutputBaseFilename=ENSET-VieEtudiante-Setup
SetupIconFile=app.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "Créer un raccourci sur le Bureau"; GroupDescription: "Raccourcis :"

[Files]
Source: "..\dist\ENSET-VieEtudiante\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\Réinitialiser la base de démo"; Filename: "{app}\{#MyAppExeName}"; Parameters: "--reset-db"
Name: "{group}\Désinstaller {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Lancer {#MyAppName}"; Flags: nowait postinstall skipifsilent

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: string;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    DataDir := ExpandConstant('{localappdata}\ENSET-VieEtudiante');
    if DirExists(DataDir) then
    begin
      if MsgBox('Voulez-vous également supprimer la base de données locale et les fichiers téléversés (' + DataDir + ') ?',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      begin
        DelTree(DataDir, True, True, True);
      end;
    end;
  end;
end;
