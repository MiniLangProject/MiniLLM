; Build with scripts\windows\build-installer.ps1, which supplies the version
; and the paths to the Windows Vulkan binaries and installer output.
; Inno Setup uses a doubled opening brace for literal braces in directive values.
#define AppIdValue "{{4C628CB2-E8E9-4450-BA18-F1A5BAE2C42E}"
#define ProjectUrl "https://github.com/MiniLangProject/MiniLLM"

[Setup]
AppId={#AppIdValue}
AppName=MiniLLM
AppVersion={#AppVersion}
AppPublisher=MiniLangProject
AppPublisherURL={#ProjectUrl}
AppSupportURL={#ProjectUrl}/issues
AppUpdatesURL={#ProjectUrl}/releases
DefaultDirName={localappdata}\Programs\MiniLLM
DefaultGroupName=MiniLLM
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir={#OutputDir}
OutputBaseFilename=MiniLLM-{#AppVersion}-win-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
CloseApplications=yes
RestartApplications=no
UninstallDisplayIcon={app}\MiniLLMGui.exe
VersionInfoVersion={#AppVersion}.0
VersionInfoCompany=MiniLangProject
VersionInfoDescription=MiniLLM Setup
VersionInfoProductName=MiniLLM
VersionInfoProductVersion={#AppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\MiniLLMGui.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\MiniLLCli.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\minillm_plugin_abi.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\model-plugins\minillm-model-*.dll"; DestDir: "{app}\model-plugins"; Flags: ignoreversion
Source: "{#SourceDir}\MiniLLMCpu.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\VERSION"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\scripts\generators.csv"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "..\scripts\windows\setup-generators.ps1"; DestDir: "{app}\scripts\windows"; Flags: ignoreversion
Source: "..\scripts\windows\setup-compat.ps1"; DestDir: "{app}\scripts\windows"; Flags: ignoreversion
Source: "..\scripts\nemotron-assets.csv"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "..\scripts\windows\install-nemotron.ps1"; DestDir: "{app}\scripts\windows"; Flags: ignoreversion

; Inno only uninstalls the files it installed. User settings, chat history and
; models downloaded after setup are kept for a later reinstall.
[Icons]
Name: "{group}\MiniLLM"; Filename: "{app}\MiniLLMGui.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\MiniLLM"; Filename: "{app}\MiniLLMGui.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\MiniLLMGui.exe"; Description: "{cm:LaunchProgram,MiniLLM}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
