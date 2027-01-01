; Per-user installer, no administrator rights needed.
; Build: iscc /DVersion=1.0.0 packaging\windows.iss
[Setup]
AppId={{6D0C7C3E-5A55-4B0B-9E0C-9B0B6C1F7A21}
AppName=SubAhead for VLC
AppVersion={#Version}
DefaultDirName={localappdata}\Programs\SubAhead
UsePreviousAppDir=no
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=subahead-vlc-{#Version}-Windows-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[InstallDelete]
Type: filesandordirs; Name: "{app}\_internal"
Type: filesandordirs; Name: "{app}\licenses"

[Files]
Source: "..\dist\subahead\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Messages]
FinishedLabelNoIcons=Restart VLC and play a video.%n%nSettings are in VLC under View > SubAhead. The first video downloads the Whisper model (about 260 MB).

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/f /im subahead.exe /im whisper-subs.exe /im whisper-engine.exe"; Flags: runhidden; RunOnceId: "stop"
Filename: "{app}\subahead.exe"; Parameters: "--uninstall"; RunOnceId: "unregister"

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var Code: Integer;
begin
  { The helper outlives VLC by a minute and would keep its files locked. }
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/f /im subahead.exe /im whisper-subs.exe /im whisper-engine.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var Code: Integer;
begin
  if CurStep = ssPostInstall then begin
    if not Exec(ExpandConstant('{app}\subahead.exe'), '--install', '', SW_SHOW, ewWaitUntilTerminated, Code) or (Code <> 0) then
      RaiseException('SubAhead could not be added to VLC.');
    { The folder of versions up to 1.9.0. }
    DelTree(ExpandConstant('{localappdata}\Programs\WhisperSubtitles'), True, True, True);
  end;
end;
