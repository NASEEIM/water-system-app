; ملف تثبيت نسخة الويندوز (Inno Setup). يتبنى من .github/workflows/build_windows.yml
; التثبيت للمستخدم الحالي بدون صلاحيات مدير، مع أيقونة على سطح المكتب.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{6E0B7C2A-4D57-4B8E-9C1D-DA0D1A7A2026}
AppName=مياه الداودية
AppVersion={#AppVersion}
AppPublisher=مشروع مياه الداودية
AppPublisherURL=https://app.aldawadiya.org
DefaultDirName={localappdata}\Programs\Dawadiya
DefaultGroupName=مياه الداودية
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\build\installer
OutputBaseFilename=Dawadiya-Setup-{#AppVersion}
SetupIconFile=..\..\branding\app_icon.ico
UninstallDisplayIcon={app}\water_system_app.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
#if FileExists(CompilerPath + "Languages\Arabic.isl")
Name: "ar"; MessagesFile: "compiler:Languages\Arabic.isl"
#endif
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\مياه الداودية"; Filename: "{app}\water_system_app.exe"
Name: "{autodesktop}\مياه الداودية"; Filename: "{app}\water_system_app.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\water_system_app.exe"; Description: "{cm:LaunchProgram,مياه الداودية}"; Flags: nowait postinstall skipifsilent
; التحديث من داخل البرنامج (تثبيت صامت): يرجع يفتح البرنامج لحاله
Filename: "{app}\water_system_app.exe"; Flags: nowait skipifnotsilent
