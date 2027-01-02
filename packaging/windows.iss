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
FinishedLabelNoIcons=Restart VLC and play a video.%n%nSettings are in VLC under View > SubAhead. 

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/f /im subahead.exe /im whisper-subs.exe /im whisper-engine.exe"; Flags: runhidden; RunOnceId: "stop"
Filename: "{app}\subahead.exe"; Parameters: "--uninstall"; RunOnceId: "unregister"

[Code]
var
  ModelPage: TInputOptionWizardPage;
  DownloadPage: TDownloadWizardPage;
  New: Boolean; { rather than an update, which keeps the settings }

function Settings: String;
begin
  Result := ExpandConstant('{userappdata}\vlc\whisper_subs\');
end;

procedure InitializeWizard;
begin
  ModelPage := CreateInputOptionPage(wpInstalling, 'Choose a speech model', 'A bigger one translates better, but needs a faster computer.',
    'The one you choose is downloaded next. You can change it later in VLC, under View > SubAhead.', True, False);
  ModelPage.Add('small: good on most computers (264 MB)');
  ModelPage.Add('medium: more accurate (823 MB)');
  ModelPage.Add('large-v3: the biggest (1.1 GB)');
  ModelPage.SelectedValueIndex := 0;
  DownloadPage := CreateDownloadPage('Downloading the speech model', 'If you stop this, VLC downloads it with the first video instead.', nil);
  DownloadPage.ShowBaseNameInsteadOfUrl := True;
end;

function ModelName(Index: Integer): String;
begin
  case Index of
    1: Result := 'medium';
    2: Result := 'large-v3';
  else
    Result := 'small';
  end;
end;

procedure Recommend;
var Lines: TArrayOfString; I, J: Integer;
begin
  if LoadStringsFromFile(Settings + 'speed.txt', Lines) then
    for I := 0 to GetArrayLength(Lines) - 1 do
      for J := 0 to 2 do
        if Lines[I] = 'model=' + ModelName(J) then begin
          ModelPage.SelectedValueIndex := J;
          ModelPage.CheckListBox.ItemCaption[J] := ModelPage.CheckListBox.ItemCaption[J] + ' - recommended for this computer';
        end;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = ModelPage.ID) and not New;
end;

{ The same files as in helper.py, MODELS. }
procedure Download(Index: Integer);
var Name, Hash, Folder, Got: String;
begin
  case Index of
    1: begin Name := 'ggml-medium-q8_0.bin'; Hash := '42a1ffcbe4167d224232443396968db4d02d4e8e87e213d3ee2e03095dea6502'; end;
    2: begin Name := 'ggml-large-v3-q5_0.bin'; Hash := 'd75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1'; end;
  else
    begin Name := 'ggml-small-q8_0.bin'; Hash := '49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f'; end;
  end;
  Folder := ExpandConstant('{localappdata}\SubAhead\models\');
  if FileExists(Folder + Name) then exit;
  DownloadPage.Clear;
  DownloadPage.Add('https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/' + Name, Name, Hash);
  DownloadPage.Show;
  try
    try
      DownloadPage.Download;
      ForceDirectories(Folder);
      Got := ExpandConstant('{tmp}\') + Name;
      { A copy, for when that is another disk, only gets its name once it is complete. }
      if not RenameFile(Got, Folder + Name) then
        if FileCopy(Got, Folder + Name + '.part', False) then RenameFile(Folder + Name + '.part', Folder + Name);
    except
      if not DownloadPage.AbortedByUser then
        SuppressibleMsgBox('The model could not be downloaded: ' + GetExceptionMessage + #13#10#13#10 + 'VLC will try again with the first video.', mbInformation, MB_OK, IDOK);
    end;
  finally
    DownloadPage.Hide;
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var Code: Integer;
begin
  Result := True;
  if (CurPageID = ModelPage.ID) and not WizardSilent then begin
    Exec(ExpandConstant('{app}\subahead.exe'), '--use-model ' + ModelName(ModelPage.SelectedValueIndex), '', SW_SHOW, ewWaitUntilTerminated, Code);
    Download(ModelPage.SelectedValueIndex);
  end;
end;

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
    New := not FileExists(Settings + 'settings.txt');
    WizardForm.StatusLabel.Caption := 'Checking how fast this computer is. This can take a minute...';
    WizardForm.FilenameLabel.Caption := '';
    WizardForm.ProgressGauge.Style := npbstMarquee; { keeps moving, so it does not look stuck }
    WizardForm.Refresh;
    if not Exec(ExpandConstant('{app}\subahead.exe'), '--install', '', SW_SHOW, ewWaitUntilTerminated, Code) or (Code <> 0) then
      RaiseException('SubAhead could not be added to VLC.');
    WizardForm.ProgressGauge.Style := npbstNormal;
    Recommend;
    { The folder of versions up to 1.9.0. }
    DelTree(ExpandConstant('{localappdata}\Programs\WhisperSubtitles'), True, True, True);
  end;
end;
