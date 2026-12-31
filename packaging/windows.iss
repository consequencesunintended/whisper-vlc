; Per-user installer, no administrator rights needed.
; Build: iscc /DVersion=1.0.0 packaging\windows.iss
[Setup]
AppId={{6D0C7C3E-5A55-4B0B-9E0C-9B0B6C1F7A21}
AppName=Whisper Subtitles for VLC
AppVersion={#Version}
DefaultDirName={localappdata}\Programs\WhisperSubtitles
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=WhisperSubtitles-{#Version}-Windows-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[InstallDelete]
Type: filesandordirs; Name: "{app}\_internal"
Type: filesandordirs; Name: "{app}\licenses"

[Files]
Source: "..\dist\whisper-subs\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Messages]
FinishedLabelNoIcons=Restart VLC and play a video.%n%nSettings are in VLC under View > Whisper Subtitles. The first video downloads the Whisper model (about 260 MB).

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/f /im whisper-subs.exe /im whisper-engine.exe"; Flags: runhidden; RunOnceId: "stop"
Filename: "{app}\whisper-subs.exe"; Parameters: "--uninstall"; RunOnceId: "unregister"

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var Code: Integer;
begin
  { The helper outlives VLC by a minute and would keep its files locked. }
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/f /im whisper-subs.exe /im whisper-engine.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var Code: Integer;
begin
  if CurStep = ssPostInstall then
    if not Exec(ExpandConstant('{app}\whisper-subs.exe'), '--install', '', SW_SHOW, ewWaitUntilTerminated, Code) or (Code <> 0) then
      RaiseException('Whisper Subtitles could not be added to VLC.');
end;
