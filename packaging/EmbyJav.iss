; Windows 安装程序（Inno Setup）。GitHub Actions 里自动编译，见 .github/workflows/release.yml。
; 装到当前用户的目录，不需要管理员权限；设置和缓存在用户数据目录，卸载重装不丢。
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\client\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{B1921D22-8624-48BB-8304-173550FCC764}
AppName=EmbyJav
AppVersion={#AppVersion}
AppPublisher=sgyx
DefaultDirName={localappdata}\Programs\EmbyJav
DefaultGroupName=EmbyJav
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=EmbyJav-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayName=EmbyJav
; 安装程序和「添加或删除程序」里显示的图标，和客户端程序共用一个 .ico（packaging/icons/make_icons.swift 生成）
SetupIconFile=..\client\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\EmbyJav.exe

[Languages]
Name: "default"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "在桌面创建快捷方式"; GroupDescription: "快捷方式:"

[Files]
; 客户端（Flutter 构建产物）+ tools\embyjav-tool\（导入与刮削，Python 已打包在里面）
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; 2026-10-28 程序文件从 localemby.exe 改名为 EmbyJav.exe：覆盖安装时删掉旧的，免得目录里留两个
Type: files; Name: "{app}\localemby.exe"

[Icons]
Name: "{group}\EmbyJav"; Filename: "{app}\EmbyJav.exe"
Name: "{autodesktop}\EmbyJav"; Filename: "{app}\EmbyJav.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\EmbyJav.exe"; Description: "打开 EmbyJav"; Flags: nowait postinstall skipifsilent
