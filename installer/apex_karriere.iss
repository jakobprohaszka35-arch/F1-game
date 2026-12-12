; Inno Setup Script fuer den Windows Installer.
; Wird in GitHub Actions gebaut: iscc /DAppVersion=0.1.0 installer\apex_karriere.iss
; Ergebnis: build\ApexKarriere-<version>-setup.exe

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
; Feste AppId, sonst erkennt Windows Updates nicht als dieselbe App
AppId={{66446CEF-3EB3-481E-B58D-55834CBAAD5E}
AppName=Apex Karriere
AppVersion={#AppVersion}
AppPublisher=Apex Karriere Projekt
DefaultDirName={autopf}\Apex Karriere
DefaultGroupName=Apex Karriere
OutputDir=..\build
OutputBaseFilename=ApexKarriere-{#AppVersion}-setup
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Ohne Adminrechte installierbar, damit das Auto Update ohne UAC Abfrage durchläuft
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes
RestartApplications=no
UninstallDisplayName=Apex Karriere
WizardStyle=modern

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "Desktop Verknüpfung anlegen"; GroupDescription: "Zusätzlich:"

[Files]
Source: "..\build\windows\ApexKarriere.exe"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\Apex Karriere"; Filename: "{app}\ApexKarriere.exe"
Name: "{group}\Apex Karriere deinstallieren"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Apex Karriere"; Filename: "{app}\ApexKarriere.exe"; Tasks: desktopicon

[Run]
; Nach Installation oder Update direkt starten (auch im /SILENT Modus)
Filename: "{app}\ApexKarriere.exe"; Description: "Apex Karriere starten"; Flags: nowait postinstall
