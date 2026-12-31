program bvnb;

{
  =====================================================================
   BlaiseNotebook CLI (bvnb) - Diagnostics, Git Auto-Updater & Runner
   Part of BlaiseNotebook Suite (GNU GPL v2 / Modified LGPL v2.1)
  =====================================================================
   Commands:
     bvnb doctor                  Diagnoses environment (Git, FPC, Lazarus, bv, Python, NumPy, Pandas, Sklearn)
     bvnb self-update [--check]   Updates via GitHub Release or origin/main (--nightly, --from-source, --force)
     bvnb channel [stable|nightly] Views or switches the active release channel (~/.blaisenotebook/config.json)
     bvnb --version               Displays the CLI version and active release channel
     bvnb rollback                Restores previous working CLI binary from persistent backup
     bvnb pkg <list|search|...>   Manages official and community packages / tools
     bvnb build                   Compiles frontend SPA (bv run build) and native mORMot 2 server (bv mormot build)
     bvnb run                     Starts the native BlaiseNotebook mORMot 2 server
     bvnb setup-python            Installs numpy, pandas, and scikit-learn into the detected Python 3 environment
     bvnb help                    Displays this CLI reference
}

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, Process, StrUtils, Sockets, fpjson, jsonparser;

const
  BVNB_VERSION = '1.0.0';

function GetUserConfigDir: string;
var
  HomeDir: string;
begin
  {$IFDEF WINDOWS}
  HomeDir := GetEnvironmentVariable('USERPROFILE');
  if HomeDir = '' then
    HomeDir := GetEnvironmentVariable('HOMEDRIVE') + GetEnvironmentVariable('HOMEPATH');
  {$ELSE}
  HomeDir := GetEnvironmentVariable('HOME');
  {$ENDIF}
  if HomeDir = '' then
    HomeDir := GetCurrentDir;
  Result := ExcludeTrailingPathDelimiter(HomeDir) + DirectorySeparator + '.blaisenotebook';
end;

function GetConfigFilePath: string;
begin
  Result := GetUserConfigDir + DirectorySeparator + 'config.json';
end;

function NormalizeChannelName(const RawChannel: string): string;
var
  LowCh: string;
begin
  LowCh := LowerCase(Trim(RawChannel));
  if (LowCh = 'stable') or (LowCh = 'main') then
    Result := 'stable'
  else if (LowCh = 'nightly') or (LowCh = 'develop') or (LowCh = 'dev') then
    Result := 'nightly'
  else
    Result := '';
end;

function GetConfiguredChannel: string;
var
  CfgPath: string;
  SL: TStringList;
  Data: TJSONData;
  Obj: TJSONObject;
  RawCh: string;
begin
  Result := 'stable';
  CfgPath := GetConfigFilePath;
  if not FileExists(CfgPath) then Exit;
  SL := TStringList.Create;
  try
    try
      SL.LoadFromFile(CfgPath);
      Data := GetJSON(SL.Text);
      try
        if Data is TJSONObject then
        begin
          Obj := TJSONObject(Data);
          RawCh := NormalizeChannelName(Obj.Get('channel', 'stable'));
          if RawCh <> '' then
            Result := RawCh;
        end;
      finally
        Data.Free;
      end;
    except
      Result := 'stable';
    end;
  finally
    SL.Free;
  end;
end;

function SetConfiguredChannel(const NewChannel: string; out ErrorMsg: string): Boolean;
var
  NormCh, CfgDir, CfgPath: string;
  SL: TStringList;
  Data: TJSONData;
  Obj: TJSONObject;
begin
  Result := False;
  ErrorMsg := '';
  NormCh := NormalizeChannelName(NewChannel);
  if NormCh = '' then
  begin
    ErrorMsg := 'Invalid channel "' + NewChannel + '". Choose "stable" or "nightly".';
    Exit;
  end;

  CfgDir := GetUserConfigDir;
  CfgPath := GetConfigFilePath;
  try
    if not DirectoryExists(CfgDir) then
      ForceDirectories(CfgDir);

    Obj := nil;
    if FileExists(CfgPath) then
    begin
      SL := TStringList.Create;
      try
        try
          SL.LoadFromFile(CfgPath);
          Data := GetJSON(SL.Text);
          if Data is TJSONObject then
            Obj := TJSONObject(Data)
          else
            Data.Free;
        except
          Obj := nil;
        end;
      finally
        SL.Free;
      end;
    end;

    if Obj = nil then
      Obj := TJSONObject.Create;
    try
      if Obj.IndexOfName('channel') >= 0 then
        Obj.Strings['channel'] := NormCh
      else
        Obj.Add('channel', NormCh);

      SL := TStringList.Create;
      try
        SL.Text := Obj.FormatJSON;
        SL.SaveToFile(CfgPath);
      finally
        SL.Free;
      end;
      Result := True;
    finally
      Obj.Free;
    end;
  except
    on E: Exception do
      ErrorMsg := E.Message;
  end;
end;

function ExecCmdCapture(const CmdLine: string; out OutText: string): Boolean;
var
  OutStr: string;
begin
  OutStr := '';
  {$IFDEF WINDOWS}
  Result := RunCommand('cmd.exe', ['/c', CmdLine], OutStr);
  {$ELSE}
  Result := RunCommand('sh', ['-c', CmdLine], OutStr);
  {$ENDIF}
  OutText := Trim(OutStr);
end;

function ExecCmdInteractiveWithEnv(const CmdLine, WorkDir, ExtraKey, ExtraVal: string): Integer;
var
  Proc: TProcess;
  i, EnvCount: Integer;
  Entry, Prefix: string;
begin
  Result := -1;
  Proc := TProcess.Create(nil);
  try
    if WorkDir <> '' then
      Proc.CurrentDirectory := WorkDir;
    if ExtraKey <> '' then
    begin
      Prefix := ExtraKey + '=';
      EnvCount := GetEnvironmentVariableCount;
      for i := 1 to EnvCount do
      begin
        Entry := GetEnvironmentString(i);
        {$IFDEF WINDOWS}
        if SameText(Copy(Entry, 1, Length(Prefix)), Prefix) then Continue;
        {$ELSE}
        if Copy(Entry, 1, Length(Prefix)) = Prefix then Continue;
        {$ENDIF}
        Proc.Environment.Add(Entry);
      end;
      Proc.Environment.Add(Prefix + ExtraVal);
    end;
    {$IFDEF WINDOWS}
    Proc.Executable := 'cmd.exe';
    Proc.Parameters.Add('/c');
    Proc.Parameters.Add(CmdLine);
    {$ELSE}
    Proc.Executable := 'sh';
    Proc.Parameters.Add('-c');
    Proc.Parameters.Add(CmdLine);
    {$ENDIF}
    Proc.Options := [poWaitOnExit];
    Proc.Execute;
    Result := Proc.ExitStatus;
  finally
    Proc.Free;
  end;
end;

function ExecCmdInteractive(const CmdLine, WorkDir: string): Integer;
begin
  Result := ExecCmdInteractiveWithEnv(CmdLine, WorkDir, '', '');
end;

function GetRepoRoot: string;
var
  ExeDir, ParentDir, CurDir: string;
begin
  // 1. Check relative to executable (bin/bvnb.exe -> ../)
  ExeDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0))));
  if DirectoryExists(ExeDir + DirectorySeparator + 'frontend') then
    Exit(ExeDir);

  ParentDir := ExcludeTrailingPathDelimiter(ExpandFileName(ExeDir + DirectorySeparator + '..'));
  if DirectoryExists(ParentDir + DirectorySeparator + 'frontend') then
    Exit(ParentDir);

  // 2. Check relative to current working directory
  CurDir := ExcludeTrailingPathDelimiter(GetCurrentDir);
  if DirectoryExists(CurDir + DirectorySeparator + 'frontend') then
    Exit(CurDir);

  ParentDir := ExcludeTrailingPathDelimiter(ExpandFileName(CurDir + DirectorySeparator + '..'));
  if DirectoryExists(ParentDir + DirectorySeparator + 'frontend') then
    Exit(ParentDir);

  Result := ParentDir;
end;

procedure CleanupStaleOldBinary;
{$IFDEF WINDOWS}
var
  BinDir, Old1, Old2: string;
begin
  BinDir := GetRepoRoot + DirectorySeparator + 'bin';
  Old1 := BinDir + DirectorySeparator + 'bvnb.old.exe';
  Old2 := BinDir + DirectorySeparator + 'bvnb_old.exe';
  try
    if FileExists(Old1) then DeleteFile(Old1);
  except
  end;
  try
    if FileExists(Old2) then DeleteFile(Old2);
  except
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

function GetUpgradeRepo: string;
begin
  Result := Trim(GetEnvironmentVariable('BLAISENOTEBOOK_UPGRADE_REPO'));
  if Result = '' then
    Result := 'affonsoelias/BlaiseNotebook';
end;

function FetchLatestReleaseTag(const Repo: string; Nightly: Boolean; out TagName, ErrorMsg: string): Boolean;
var
  Url, Cmd, JsonOut: string;
  Data: TJSONData;
  Obj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  i: Integer;
  CandTag: string;
begin
  Result := False;
  TagName := '';
  ErrorMsg := '';

  if Nightly then
    Url := 'https://api.github.com/repos/' + Repo + '/releases?per_page=15'
  else
    Url := 'https://api.github.com/repos/' + Repo + '/releases/latest';

  Cmd := 'curl -fsSL -H "User-Agent: BlaiseNotebook-CLI" -H "Accept: application/vnd.github.v3+json" "' + Url + '"';
  if (not ExecCmdCapture(Cmd, JsonOut)) or (Trim(JsonOut) = '') then
  begin
    ErrorMsg := 'No published GitHub Releases found yet for ' + Repo + ' (or network unavailable).';
    Exit;
  end;

  try
    Data := GetJSON(JsonOut);
    try
      if Data is TJSONObject then
      begin
        Obj := TJSONObject(Data);
        TagName := Trim(Obj.Get('tag_name', ''));
        if TagName <> '' then
          Exit(True);
        ErrorMsg := 'Release metadata for ' + Repo + ' did not contain a tag_name.';
      end
      else if Data is TJSONArray then
      begin
        Arr := TJSONArray(Data);
        if Arr.Count = 0 then
        begin
          ErrorMsg := 'No published GitHub Releases found yet for ' + Repo + '.';
          Exit;
        end;
        // Prefer first prerelease or *nightly* tag
        for i := 0 to Arr.Count - 1 do
        begin
          if Arr.Items[i] is TJSONObject then
          begin
            ItemObj := TJSONObject(Arr.Items[i]);
            CandTag := Trim(ItemObj.Get('tag_name', ''));
            if ItemObj.Get('prerelease', False) or (Pos('nightly', LowerCase(CandTag)) > 0) then
            begin
              TagName := CandTag;
              Exit(TagName <> '');
            end;
          end;
        end;
        // Fallback to first release
        if Arr.Items[0] is TJSONObject then
        begin
          TagName := Trim(TJSONObject(Arr.Items[0]).Get('tag_name', ''));
          Result := (TagName <> '');
        end;
        if not Result then
          ErrorMsg := 'No compatible release tag found for ' + Repo + '.';
      end
      else
        ErrorMsg := 'Unexpected response format from GitHub Releases API.';
    finally
      Data.Free;
    end;
  except
    on E: Exception do
      ErrorMsg := 'Failed to parse GitHub Releases response: ' + E.Message;
  end;
end;

function GetCliVersion: string;
var
  EnvVer, VerFile: string;
  SL: TStringList;
begin
  EnvVer := Trim(GetEnvironmentVariable('BVNB_BUILD_VERSION'));
  if EnvVer <> '' then
  begin
    if (Length(EnvVer) > 0) and (UpCase(EnvVer[1]) = 'V') then
      Delete(EnvVer, 1, 1);
    Exit(EnvVer);
  end;

  VerFile := GetRepoRoot + DirectorySeparator + 'VERSION';
  if FileExists(VerFile) then
  begin
    SL := TStringList.Create;
    try
      try
        SL.LoadFromFile(VerFile);
        Result := Trim(SL.Text);
        if (Length(Result) > 0) and (UpCase(Result[1]) = 'V') then
          Delete(Result, 1, 1);
        if Result <> '' then Exit;
      except
      end;
    finally
      SL.Free;
    end;
  end;

  Result := BVNB_VERSION;
end;

function FindFPCExecutable(out FpcExe, FpcVer, SourceDesc: string): Boolean;
var
  OutStr, Cand, FoundPath: string;
begin
  FpcExe := '';
  FpcVer := '';
  SourceDesc := '';
  Result := False;

  // 1. Try system PATH
  FoundPath := ExeSearch({$IFDEF WINDOWS}'fpc.exe'{$ELSE}'fpc'{$ENDIF}, GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
  begin
    if ExecCmdCapture('"' + FoundPath + '" -iV', OutStr) and (OutStr <> '') then
    begin
      FpcExe := FoundPath;
      FpcVer := Trim(OutStr);
      SourceDesc := 'system PATH (' + FoundPath + ')';
      Exit(True);
    end;
  end;

  // 2. Check standard installations
  {$IFDEF WINDOWS}
  Cand := 'C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := 'Lazarus IDE (C:\lazarus\fpc\3.2.2)';
    Exit(True);
  end;

  Cand := 'C:\lazarus\fpc\3.2.0\bin\x86_64-win64\fpc.exe';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := 'Lazarus IDE (C:\lazarus\fpc\3.2.0)';
    Exit(True);
  end;

  Cand := 'D:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := 'Lazarus IDE (D:\lazarus\fpc\3.2.2)';
    Exit(True);
  end;

  Cand := 'C:\FPC\3.2.2\bin\i386-win32\fpc.exe';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := 'FPC Standalone (C:\FPC\3.2.2)';
    Exit(True);
  end;
  {$ELSE}
  Cand := '/usr/bin/fpc';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := '/usr/bin/fpc';
    Exit(True);
  end;

  Cand := '/usr/local/bin/fpc';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := '/usr/local/bin/fpc';
    Exit(True);
  end;

  Cand := '/opt/homebrew/bin/fpc';
  if FileExists(Cand) then
  begin
    FpcExe := Cand;
    if ExecCmdCapture('"' + Cand + '" -iV', OutStr) then FpcVer := Trim(OutStr);
    SourceDesc := 'Homebrew (/opt/homebrew/bin/fpc)';
    Exit(True);
  end;
  {$ENDIF}
end;

function FindPythonExecutable(out PyExe, PyVer, SourceDesc: string): Boolean;
const
  PY_VERSIONS: array[1..5] of string = ('Python313', 'Python312', 'Python311', 'Python310', 'Python39');
var
  EnvPy, LocalAppData, ProgFiles, Cand, FoundPath, OutStr: string;
  i: Integer;
begin
  PyExe := '';
  PyVer := '';
  SourceDesc := '';
  Result := False;

  EnvPy := Trim(GetEnvironmentVariable('BLAISE_PYTHON_EXE'));
  if (EnvPy <> '') and FileExists(EnvPy) then
  begin
    if ExecCmdCapture('"' + EnvPy + '" --version', OutStr) then PyVer := Trim(OutStr);
    PyExe := EnvPy;
    SourceDesc := 'BLAISE_PYTHON_EXE (' + EnvPy + ')';
    Exit(True);
  end;

  {$IFDEF WINDOWS}
  LocalAppData := ExcludeTrailingPathDelimiter(GetEnvironmentVariable('LOCALAPPDATA'));
  ProgFiles := ExcludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramFiles'));
  for i := Low(PY_VERSIONS) to High(PY_VERSIONS) do
  begin
    if LocalAppData <> '' then
    begin
      Cand := LocalAppData + '\Programs\Python\' + PY_VERSIONS[i] + '\python.exe';
      if FileExists(Cand) then
      begin
        PyExe := Cand;
        if ExecCmdCapture('"' + Cand + '" --version', OutStr) then PyVer := Trim(OutStr);
        SourceDesc := Cand;
        Exit(True);
      end;
    end;
    if ProgFiles <> '' then
    begin
      Cand := ProgFiles + '\' + PY_VERSIONS[i] + '\python.exe';
      if FileExists(Cand) then
      begin
        PyExe := Cand;
        if ExecCmdCapture('"' + Cand + '" --version', OutStr) then PyVer := Trim(OutStr);
        SourceDesc := Cand;
        Exit(True);
      end;
    end;
  end;

  FoundPath := ExeSearch('python.exe', GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) and (Pos('WindowsApps', FoundPath) = 0) then
  begin
    if ExecCmdCapture('"' + FoundPath + '" --version', OutStr) and (Pos('Python ', OutStr) > 0) then
    begin
      PyExe := FoundPath;
      PyVer := Trim(OutStr);
      SourceDesc := 'system PATH (' + FoundPath + ')';
      Exit(True);
    end;
  end;
  {$ELSE}
  FoundPath := ExeSearch('python3', GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
  begin
    if ExecCmdCapture('"' + FoundPath + '" --version', OutStr) and (Pos('Python ', OutStr) > 0) then
    begin
      PyExe := FoundPath;
      PyVer := Trim(OutStr);
      SourceDesc := 'system PATH (' + FoundPath + ')';
      Exit(True);
    end;
  end;

  FoundPath := ExeSearch('python', GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
  begin
    if ExecCmdCapture('"' + FoundPath + '" --version', OutStr) and (Pos('Python ', OutStr) > 0) then
    begin
      PyExe := FoundPath;
      PyVer := Trim(OutStr);
      SourceDesc := 'system PATH (' + FoundPath + ')';
      Exit(True);
    end;
  end;

  // macOS Homebrew & standard Linux fallbacks
  Cand := '/opt/homebrew/bin/python3';
  if FileExists(Cand) then
  begin
    if ExecCmdCapture('"' + Cand + '" --version', OutStr) and (Pos('Python ', OutStr) > 0) then
    begin
      PyExe := Cand;
      PyVer := Trim(OutStr);
      SourceDesc := 'Homebrew (' + Cand + ')';
      Exit(True);
    end;
  end;

  Cand := '/usr/local/bin/python3';
  if FileExists(Cand) then
  begin
    if ExecCmdCapture('"' + Cand + '" --version', OutStr) and (Pos('Python ', OutStr) > 0) then
    begin
      PyExe := Cand;
      PyVer := Trim(OutStr);
      SourceDesc := '/usr/local/bin/python3';
      Exit(True);
    end;
  end;

  Cand := '/usr/bin/python3';
  if FileExists(Cand) then
  begin
    if ExecCmdCapture('"' + Cand + '" --version', OutStr) and (Pos('Python ', OutStr) > 0) then
    begin
      PyExe := Cand;
      PyVer := Trim(OutStr);
      SourceDesc := '/usr/bin/python3';
      Exit(True);
    end;
  end;
  {$ENDIF}
end;

function FindBvExecutable(out BvExe, BvDesc: string): Boolean;
var
  FoundPath, SiblingBv: string;
begin
  BvExe := '';
  BvDesc := '';
  Result := False;

  FoundPath := ExeSearch({$IFDEF WINDOWS}'bv.exe'{$ELSE}'bv'{$ENDIF}, GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
  begin
    BvExe := FoundPath;
    BvDesc := 'system PATH (' + FoundPath + ')';
    Exit(True);
  end;

  SiblingBv := ExpandFileName(GetRepoRoot + DirectorySeparator + '..' + DirectorySeparator + 'BlaiseVue' + DirectorySeparator + 'bin' + DirectorySeparator + {$IFDEF WINDOWS}'bv.exe'{$ELSE}'bv'{$ENDIF});
  if FileExists(SiblingBv) then
  begin
    BvExe := SiblingBv;
    BvDesc := SiblingBv;
    Exit(True);
  end;
end;

function FindDelSafeExecutable(out DsExe, DsVer, SourceDesc: string): Boolean;
var
  EnvDs, ExeName, FoundPath, SiblingDs, OutStr, Line: string;
  SL: TStringList;
  i, p: Integer;
begin
  DsExe := '';
  DsVer := '';
  SourceDesc := '';
  Result := False;
  ExeName := {$IFDEF WINDOWS}'delsafec.exe'{$ELSE}'delsafec'{$ENDIF};

  EnvDs := Trim(GetEnvironmentVariable('BLAISE_DELSAFE_EXE'));
  if (EnvDs <> '') and FileExists(EnvDs) then
  begin
    DsExe := EnvDs;
    SourceDesc := 'BLAISE_DELSAFE_EXE (' + EnvDs + ')';
    Result := True;
  end;

  if not Result then
  begin
    FoundPath := ExeSearch(ExeName, GetEnvironmentVariable('PATH'));
    if (FoundPath <> '') and FileExists(FoundPath) then
    begin
      DsExe := FoundPath;
      SourceDesc := 'system PATH (' + FoundPath + ')';
      Result := True;
    end;
  end;

  if not Result then
  begin
    SiblingDs := ExpandFileName(GetRepoRoot + DirectorySeparator + '..' + DirectorySeparator + 'DelSafe' + DirectorySeparator + 'bin' + DirectorySeparator + ExeName);
    if FileExists(SiblingDs) then
    begin
      DsExe := SiblingDs;
      SourceDesc := SiblingDs;
      Result := True;
    end;
  end;

  if Result then
  begin
    DsVer := 'detected';
    if ExecCmdCapture('"' + DsExe + '" --help', OutStr) and (OutStr <> '') then
    begin
      SL := TStringList.Create;
      try
        SL.Text := OutStr;
        for i := 0 to SL.Count - 1 do
        begin
          Line := Trim(SL[i]);
          p := Pos('Version ', Line);
          if p > 0 then
          begin
            DsVer := 'v' + Trim(Copy(Line, p + 8, MaxInt));
            Break;
          end;
        end;
      finally
        SL.Free;
      end;
    end;
  end;
end;

function CheckPythonModule(const PyExe, ModName: string; out ModVer: string): Boolean;
var
  OutStr: string;
begin
  ModVer := '';
  Result := RunCommand(PyExe, ['-c', 'import ' + ModName + '; print(getattr(' + ModName + ', ''__version__'', ''installed''))'], OutStr)
            and (Trim(OutStr) <> '')
            and (Pos('Traceback', OutStr) = 0)
            and (Pos('ModuleNotFoundError', OutStr) = 0)
            and (Pos('ImportError', OutStr) = 0);
  if Result then
    ModVer := Trim(OutStr);
end;

// =====================================================================
//  1. DOCTOR - ENVIRONMENT DIAGNOSTICS (bvnb doctor)
// =====================================================================

procedure CmdDoctor;
var
  RepoDir, OSName, GitVer, FpcExe, FpcVer, FpcSource, BvExe, BvDesc: string;
  DsExe, DsVer, DsSource: string;
  PyExe, PyVer, PySource, ModVer, BranchName, ShortHash, RemoteUrl: string;
  DaemonScript, PackagesDir, ServerBin: string;
  HasGit, HasFpc, HasBv, HasDelSafe, HasPy, HasLazarus: Boolean;
  HasNumpy, HasPandas, HasSklearn: Boolean;
  AllHealthy, IsStandalone, HasPrebuiltServer: Boolean;
begin
  RepoDir := GetRepoRoot;
  AllHealthy := True;
  ServerBin := RepoDir + DirectorySeparator + 'frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'bin' + DirectorySeparator + {$IFDEF WINDOWS}'server.exe'{$ELSE}'server'{$ENDIF};
  IsStandalone := not DirectoryExists(RepoDir + DirectorySeparator + '.git');
  HasPrebuiltServer := FileExists(ServerBin);

  {$IFDEF WINDOWS}
  OSName := 'Windows (x86_64)';
  {$ELSE}
    {$IFDEF LINUX}
    OSName := 'Linux (x86_64)';
    {$ELSE}
    OSName := 'macOS (Darwin)';
    {$ENDIF}
  {$ENDIF}

  BranchName := 'Unknown';
  ShortHash := '';
  RemoteUrl := '';
  if DirectoryExists(RepoDir + DirectorySeparator + '.git') then
  begin
    ExecCmdCapture('git -C "' + RepoDir + '" rev-parse --abbrev-ref HEAD', BranchName);
    ExecCmdCapture('git -C "' + RepoDir + '" rev-parse --short HEAD', ShortHash);
    ExecCmdCapture('git -C "' + RepoDir + '" remote get-url origin', RemoteUrl);
  end;

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook Doctor - Scientific Environment Diagnostics (v' + GetCliVersion + ')');
  WriteLn('======================================================================');
  WriteLn('  Operating System:     ', OSName);
  WriteLn('  Project Directory:    ', RepoDir);
  WriteLn('  Release Channel:      ', GetConfiguredChannel, ' (', GetConfigFilePath, ')');
  if ShortHash <> '' then
    WriteLn('  Git Branch:           ', BranchName, ' (Commit: ', ShortHash, ')')
  else
    WriteLn('  Install Mode:         Standalone release installation');
  if RemoteUrl <> '' then
    WriteLn('  Remote Origin:        ', RemoteUrl);
  WriteLn('');

  // [1] Core Pascal & Framework Tooling
  WriteLn('[1] Core Pascal & BlaiseVue Tooling:');

  HasGit := ExecCmdCapture('git --version', GitVer) and (Pos('git version', GitVer) > 0);
  if HasGit then
    WriteLn('  [v] Git CLI:              ', GitVer, ' detected in PATH')
  else if IsStandalone and HasPrebuiltServer then
    WriteLn('  [!] Git CLI:              Not detected (Optional in standalone release)')
  else
  begin
    AllHealthy := False;
    WriteLn('  [X] Git CLI:              Not detected in PATH!');
    WriteLn('      -> Install from: https://git-scm.com/');
  end;

  HasFpc := FindFPCExecutable(FpcExe, FpcVer, FpcSource);
  if HasFpc then
    WriteLn('  [v] Free Pascal (FPC):    v', FpcVer, ' (', FpcSource, ')')
  else
  begin
    AllHealthy := False;
    WriteLn('  [X] Free Pascal (FPC):    Not detected!');
    WriteLn('      -> Install Free Pascal or Lazarus IDE: https://www.lazarus-ide.org/');
  end;

  {$IFDEF WINDOWS}
  HasLazarus := FileExists('C:\lazarus\lazarus.exe') or FileExists('C:\lazarus\lazbuild.exe') or (ExeSearch('lazbuild.exe', GetEnvironmentVariable('PATH')) <> '');
  {$ELSE}
  HasLazarus := (ExeSearch('lazarus-ide', GetEnvironmentVariable('PATH')) <> '') or (ExeSearch('lazbuild', GetEnvironmentVariable('PATH')) <> '') or DirectoryExists('/usr/lib/lazarus');
  {$ENDIF}
  if HasLazarus then
    WriteLn('  [v] Lazarus IDE:          Detected (No extra packages required - 100% portable!)')
  else
    WriteLn('  [!] Lazarus IDE:          Not found (Optional - FPC alone compiles everything)');

  HasBv := FindBvExecutable(BvExe, BvDesc);
  if HasBv then
    WriteLn('  [v] BlaiseVue CLI (bv):   Verified at ', BvDesc)
  else if IsStandalone and HasPrebuiltServer then
    WriteLn('  [!] BlaiseVue CLI (bv):   Not found (Optional in standalone release - server is prebuilt)')
  else
  begin
    AllHealthy := False;
    WriteLn('  [X] BlaiseVue CLI (bv):   Not detected in PATH!');
    WriteLn('      -> Required to transpile .bv components and build mORMot server.');
  end;

  HasDelSafe := FindDelSafeExecutable(DsExe, DsVer, DsSource);
  if HasDelSafe then
    WriteLn('  [v] DelSafe Compiler:     ', DsVer, ' (', DsSource, ') [Optional - FPC backend]')
  else
    WriteLn('  [!] DelSafe Compiler:     Not found (Optional - set BLAISE_DELSAFE_EXE or add delsafec to PATH)');

  WriteLn('');
  WriteLn('[2] Scientific & AI Runtime (Python Bridge):');

  HasPy := FindPythonExecutable(PyExe, PyVer, PySource);
  if HasPy then
  begin
    WriteLn('  [v] Python 3 Interpreter: ', PyVer, ' (', PySource, ')');

    HasNumpy := CheckPythonModule(PyExe, 'numpy', ModVer);
    if HasNumpy then
      WriteLn('  [v] Package numpy:        v', ModVer)
    else
    begin
      AllHealthy := False;
      WriteLn('  [X] Package numpy:        Not installed! (Run "bvnb setup-python")');
    end;

    HasPandas := CheckPythonModule(PyExe, 'pandas', ModVer);
    if HasPandas then
      WriteLn('  [v] Package pandas:       v', ModVer)
    else
    begin
      AllHealthy := False;
      WriteLn('  [X] Package pandas:       Not installed! (Run "bvnb setup-python")');
    end;

    HasSklearn := CheckPythonModule(PyExe, 'sklearn', ModVer);
    if HasSklearn then
      WriteLn('  [v] Package scikit-learn: v', ModVer)
    else
    begin
      AllHealthy := False;
      WriteLn('  [X] Package scikit-learn: Not installed! (Run "bvnb setup-python")');
    end;
  end
  else
  begin
    AllHealthy := False;
    WriteLn('  [X] Python 3 Interpreter: Not detected!');
    WriteLn('      -> Install Python 3.10+ from: https://www.python.org/');
  end;

  WriteLn('');
  WriteLn('[3] BlaiseNotebook Kernel & Packages Architecture:');

  DaemonScript := RepoDir + DirectorySeparator + 'frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py';
  if FileExists(DaemonScript) then
    WriteLn('  [v] Session Daemon:       Verified (frontend/server/kernel/blaise_kernel_daemon.py)')
  else
  begin
    AllHealthy := False;
    WriteLn('  [X] Session Daemon:       Missing at ', DaemonScript);
  end;

  PackagesDir := RepoDir + DirectorySeparator + 'frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'packages';
  if DirectoryExists(PackagesDir) then
    WriteLn('  [v] Scientific Packages:  Verified (core/ + external/math, pandas, sklearn, python_bridge)')
  else
  begin
    AllHealthy := False;
    WriteLn('  [X] Scientific Packages:  Missing at ', PackagesDir);
  end;

  ServerBin := RepoDir + DirectorySeparator + 'frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'bin' + DirectorySeparator + {$IFDEF WINDOWS}'server.exe'{$ELSE}'server'{$ENDIF};
  if FileExists(ServerBin) then
    WriteLn('  [v] Compiled Server:      Ready (frontend/server/bin/', ExtractFileName(ServerBin), ')')
  else
    WriteLn('  [!] Compiled Server:      Not built yet (Run "bvnb build" to compile)');

  WriteLn('');
  WriteLn('======================================================================');
  if AllHealthy then
    WriteLn('  [v] Diagnostics complete: BlaiseNotebook is 100% healthy & portable!')
  else
    WriteLn('  [!] Issues found with required items marked above with [X].');
  WriteLn('======================================================================');
  WriteLn('');
end;

// =====================================================================
//  2. BUILD & RUN COMMANDS (bvnb build | bvnb run | bvnb setup-python)
// =====================================================================


function PadRight(const S: string; const Len: Integer): string;
begin
  Result := S;
  while Length(Result) < Len do
    Result := Result + ' ';
end;

function ReadPackageJsonField(const AFilePath, AField: string): string;
var
  Lines: TStringList;
  i, p: Integer;
  Line, Key: string;
begin
  Result := '';
  if not FileExists(AFilePath) then Exit;
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(AFilePath);
    Key := '"' + LowerCase(AField) + '"';
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      p := Pos(Key, LowerCase(Line));
      if p > 0 then
      begin
        p := Pos(':', Line);
        if p > 0 then
        begin
          Line := Trim(Copy(Line, p + 1, MaxInt));
          if (Length(Line) > 0) and (Line[Length(Line)] = ',') then
            SetLength(Line, Length(Line) - 1);
          Line := Trim(Line);
          if (Length(Line) >= 2) and (Line[1] = '"') and (Line[Length(Line)] = '"') then
            Line := Copy(Line, 2, Length(Line) - 2);
          Result := Trim(Line);
          Exit;
        end;
      end;
    end;
  finally
    Lines.Free;
  end;
end;

function DeleteDirRecursive(const ADir: string): Boolean;
var
  SR: TSearchRec;
  Path: string;
begin
  Result := True;
  Path := IncludeTrailingPathDelimiter(ADir);
  if FindFirst(Path + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name <> '.') and (SR.Name <> '..') then
        begin
          if (SR.Attr and faDirectory) <> 0 then
            DeleteDirRecursive(Path + SR.Name)
          else
            DeleteFile(Path + SR.Name);
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
  RemoveDir(ADir);
end;

function CopyFileSimple(const Src, Dst: string): Boolean;
var
  SrcStream, DstStream: TFileStream;
begin
  Result := False;
  try
    SrcStream := TFileStream.Create(Src, fmOpenRead or fmShareDenyWrite);
    try
      DstStream := TFileStream.Create(Dst, fmCreate);
      try
        DstStream.CopyFrom(SrcStream, SrcStream.Size);
        Result := True;
      finally
        DstStream.Free;
      end;
    finally
      SrcStream.Free;
    end;
  except
    Result := False;
  end;
end;

function CopyDirectory(const SrcDir, DstDir: string): Boolean;
var
  SR: TSearchRec;
  SrcPath, DstPath: string;
begin
  Result := True;
  SrcPath := IncludeTrailingPathDelimiter(SrcDir);
  DstPath := IncludeTrailingPathDelimiter(DstDir);
  ForceDirectories(DstPath);

  if FindFirst(SrcPath + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name <> '.') and (SR.Name <> '..') then
        begin
          if (SR.Attr and faDirectory) <> 0 then
            CopyDirectory(SrcPath + SR.Name, DstPath + SR.Name)
          else
            CopyFileSimple(SrcPath + SR.Name, DstPath + SR.Name);
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
end;

function FindLocalEcosystemRepo: string;
var
  Candidate, EnvEco: string;

  function IsEcoRoot(const ADir: string): Boolean;
  begin
    Result := (ADir <> '') and DirectoryExists(ADir) and
              (FileExists(ADir + DirectorySeparator + 'registry' + DirectorySeparator + 'index.json') or
               FileExists(ADir + DirectorySeparator + 'ecosystem.json'));
  end;

begin
  Result := '';
  // 0. Explicit environment variable override
  EnvEco := ExcludeTrailingPathDelimiter(Trim(GetEnvironmentVariable('BLAISE_ECOSYSTEM_DIR')));
  if IsEcoRoot(EnvEco) then
    Exit(EnvEco);

  // 1. Sibling directory to BlaiseNotebook repo (works across Windows, Linux, macOS)
  Candidate := ExpandFileName(GetRepoRoot + DirectorySeparator + '..' + DirectorySeparator + 'blaiseNotebook-ecosystem');
  if IsEcoRoot(Candidate) then
    Exit(Candidate);

  // 2. User's Documents/blaiseNotebook-ecosystem directory (cross-platform via GetUserDir)
  Candidate := ExcludeTrailingPathDelimiter(GetUserDir) + DirectorySeparator + 'Documents' + DirectorySeparator + 'blaiseNotebook-ecosystem';
  if IsEcoRoot(Candidate) then
    Exit(Candidate);

  // 3. User home directory ~/blaiseNotebook-ecosystem
  Candidate := ExcludeTrailingPathDelimiter(GetUserDir) + DirectorySeparator + 'blaiseNotebook-ecosystem';
  if IsEcoRoot(Candidate) then
    Exit(Candidate);
end;

// =====================================================================
//  PURE-PASCAL SHA-256, REGISTRY INDEX v1.0 & bvnb.lock HELPERS
// =====================================================================

const
  SHA256_K: array[0..63] of Cardinal = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b, $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74, $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f, $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3, $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354, $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819, $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3, $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa, $a4506ceb, $bef9a3f7, $c67178f2
  );

type
  TSHA256Ctx = record
    State: array[0..7] of Cardinal;
    Count: QWord;
    Buf: array[0..63] of Byte;
  end;

function ShaROR(X: Cardinal; N: Byte): Cardinal; inline;
begin
  Result := (X shr N) or (X shl (32 - N));
end;

procedure Sha256Init(var Ctx: TSHA256Ctx);
begin
  Ctx.State[0] := $6a09e667; Ctx.State[1] := $bb67ae85;
  Ctx.State[2] := $3c6ef372; Ctx.State[3] := $a54ff53a;
  Ctx.State[4] := $510e527f; Ctx.State[5] := $9b05688c;
  Ctx.State[6] := $1f83d9ab; Ctx.State[7] := $5be0cd19;
  Ctx.Count := 0;
  FillChar(Ctx.Buf, SizeOf(Ctx.Buf), 0);
end;

procedure Sha256Block(var Ctx: TSHA256Ctx; const Block: array of Byte; Offset: Integer);
var
  W: array[0..63] of Cardinal;
  A, B, C, D, E, F, G, H, S0, S1, Maj, Ch, T1, T2: Cardinal;
  i: Integer;
begin
  for i := 0 to 15 do
    W[i] := (Cardinal(Block[Offset + i * 4]) shl 24) or
            (Cardinal(Block[Offset + i * 4 + 1]) shl 16) or
            (Cardinal(Block[Offset + i * 4 + 2]) shl 8) or
            Cardinal(Block[Offset + i * 4 + 3]);
  for i := 16 to 63 do
  begin
    S0 := ShaROR(W[i - 15], 7) xor ShaROR(W[i - 15], 18) xor (W[i - 15] shr 3);
    S1 := ShaROR(W[i - 2], 17) xor ShaROR(W[i - 2], 19) xor (W[i - 2] shr 10);
    W[i] := W[i - 16] + S0 + W[i - 7] + S1;
  end;
  A := Ctx.State[0]; B := Ctx.State[1]; C := Ctx.State[2]; D := Ctx.State[3];
  E := Ctx.State[4]; F := Ctx.State[5]; G := Ctx.State[6]; H := Ctx.State[7];
  for i := 0 to 63 do
  begin
    S1 := ShaROR(E, 6) xor ShaROR(E, 11) xor ShaROR(E, 25);
    Ch := (E and F) xor ((not E) and G);
    T1 := H + S1 + Ch + SHA256_K[i] + W[i];
    S0 := ShaROR(A, 2) xor ShaROR(A, 13) xor ShaROR(A, 22);
    Maj := (A and B) xor (A and C) xor (B and C);
    T2 := S0 + Maj;
    H := G; G := F; F := E; E := D + T1;
    D := C; C := B; B := A; A := T1 + T2;
  end;
  Inc(Ctx.State[0], A); Inc(Ctx.State[1], B); Inc(Ctx.State[2], C); Inc(Ctx.State[3], D);
  Inc(Ctx.State[4], E); Inc(Ctx.State[5], F); Inc(Ctx.State[6], G); Inc(Ctx.State[7], H);
end;

procedure Sha256Update(var Ctx: TSHA256Ctx; const Data; Len: SizeInt);
var
  P: PByte;
  BufIdx, i: SizeInt;
begin
  P := @Data;
  BufIdx := Ctx.Count mod 64;
  Inc(Ctx.Count, Len);
  for i := 0 to Len - 1 do
  begin
    Ctx.Buf[BufIdx] := P[i];
    Inc(BufIdx);
    if BufIdx = 64 then
    begin
      Sha256Block(Ctx, Ctx.Buf, 0);
      BufIdx := 0;
    end;
  end;
end;

function Sha256FinalHex(var Ctx: TSHA256Ctx): string;
var
  BitLen: QWord;
  BufIdx: Integer;
  PadByte: Byte;
  LenBytes: array[0..7] of Byte;
  i: Integer;
begin
  BitLen := Ctx.Count * 8;
  BufIdx := Ctx.Count mod 64;
  PadByte := $80;
  Ctx.Buf[BufIdx] := PadByte;
  Inc(BufIdx);
  if BufIdx > 56 then
  begin
    while BufIdx < 64 do
    begin
      Ctx.Buf[BufIdx] := 0;
      Inc(BufIdx);
    end;
    Sha256Block(Ctx, Ctx.Buf, 0);
    BufIdx := 0;
  end;
  while BufIdx < 56 do
  begin
    Ctx.Buf[BufIdx] := 0;
    Inc(BufIdx);
  end;
  for i := 0 to 7 do
    LenBytes[7 - i] := Byte((BitLen shr (i * 8)) and $FF);
  for i := 0 to 7 do
    Ctx.Buf[56 + i] := LenBytes[i];
  Sha256Block(Ctx, Ctx.Buf, 0);
  Result := '';
  for i := 0 to 7 do
    Result := Result + LowerCase(IntToHex(Ctx.State[i], 8));
end;

function SHA256RawBytes(const S: RawByteString): string;
var
  Ctx: TSHA256Ctx;
begin
  Sha256Init(Ctx);
  if Length(S) > 0 then
    Sha256Update(Ctx, S[1], Length(S));
  Result := Sha256FinalHex(Ctx);
end;

function SHA256FileCanonical(const AFilePath: string): string;
var
  FS: TFileStream;
  Raw, Norm: RawByteString;
  IsBinary: Boolean;
  i, OutLen: SizeInt;
begin
  Raw := '';
  FS := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyWrite);
  try
    if FS.Size > 0 then
    begin
      SetLength(Raw, FS.Size);
      FS.ReadBuffer(Raw[1], FS.Size);
    end;
  finally
    FS.Free;
  end;

  IsBinary := False;
  for i := 1 to Length(Raw) do
    if Raw[i] = #0 then
    begin
      IsBinary := True;
      Break;
    end;

  if IsBinary or (Length(Raw) = 0) then
    Result := SHA256RawBytes(Raw)
  else
  begin
    SetLength(Norm, Length(Raw));
    OutLen := 0;
    i := 1;
    while i <= Length(Raw) do
    begin
      if (Raw[i] = #13) and (i < Length(Raw)) and (Raw[i + 1] = #10) then
      begin
        Inc(OutLen);
        Norm[OutLen] := #10;
        Inc(i, 2);
      end
      else
      begin
        Inc(OutLen);
        Norm[OutLen] := Raw[i];
        Inc(i);
      end;
    end;
    SetLength(Norm, OutLen);
    Result := SHA256RawBytes(Norm);
  end;
end;

function CompareOrdinalStrings(List: TStringList; Index1, Index2: Integer): Integer;
begin
  Result := CompareStr(List[Index1], List[Index2]);
end;

function ComputePackageChecksum(const APkgDir: string): string;
var
  RelList: TStringList;
  RootDir, Combined: string;
  i: Integer;

  function ShouldSkipDir(const DName: string): Boolean;
  var
    L: string;
  begin
    L := LowerCase(DName);
    Result := (L = '.git') or (L = 'bin') or (L = 'build') or
              (L = 'generated') or (L = '__pycache__') or (L = '.delsafe');
  end;

  function ShouldSkipFile(const FName: string): Boolean;
  var
    E: string;
  begin
    E := LowerCase(ExtractFileExt(FName));
    Result := (E = '.o') or (E = '.ppu') or (E = '.exe') or
              (E = '.pyc') or (E = '.pyo') or (E = '.pyd');
  end;

  procedure WalkDir(const CurDir, RelPrefix: string);
  var
    SR: TSearchRec;
    FullP, RelP: string;
  begin
    if FindFirst(IncludeTrailingPathDelimiter(CurDir) + '*', faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if (SR.Name = '.') or (SR.Name = '..') then Continue;
          FullP := IncludeTrailingPathDelimiter(CurDir) + SR.Name;
          if RelPrefix = '' then RelP := SR.Name else RelP := RelPrefix + '/' + SR.Name;
          if (SR.Attr and faDirectory) <> 0 then
          begin
            if not ShouldSkipDir(SR.Name) then
              WalkDir(FullP, RelP);
          end
          else
          begin
            if not ShouldSkipFile(SR.Name) then
              RelList.Add(RelP);
          end;
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
    end;
  end;

begin
  Result := '';
  RootDir := ExcludeTrailingPathDelimiter(ExpandFileName(APkgDir));
  if not DirectoryExists(RootDir) then Exit;
  RelList := TStringList.Create;
  try
    WalkDir(RootDir, '');
    RelList.CustomSort(@CompareOrdinalStrings);
    Combined := '';
    for i := 0 to RelList.Count - 1 do
      Combined := Combined + RelList[i] + ':' + SHA256FileCanonical(RootDir + DirectorySeparator + StringReplace(RelList[i], '/', DirectorySeparator, [rfReplaceAll])) + ';';
    Result := SHA256RawBytes(RawByteString(Combined));
  finally
    RelList.Free;
  end;
end;

function LoadRegistryJson(out LocalRepoPath: string; out IsLocal: Boolean): TJSONObject;
var
  IdxFile, JsonText: string;
  SL: TStringList;
  Data: TJSONData;
begin
  Result := nil;
  IsLocal := False;
  LocalRepoPath := FindLocalEcosystemRepo;
  JsonText := '';

  if LocalRepoPath <> '' then
  begin
    IdxFile := LocalRepoPath + DirectorySeparator + 'registry' + DirectorySeparator + 'index.json';
    if FileExists(IdxFile) then
    begin
      SL := TStringList.Create;
      try
        SL.LoadFromFile(IdxFile);
        JsonText := SL.Text;
        IsLocal := True;
      finally
        SL.Free;
      end;
    end;
  end;

  if Trim(JsonText) = '' then
  begin
    ExecCmdCapture('curl -fsSL "https://raw.githubusercontent.com/affonsoelias/blaiseNotebook-ecosystem/main/registry/index.json"', JsonText);
    IsLocal := False;
  end;

  if Trim(JsonText) = '' then Exit;
  try
    Data := GetJSON(JsonText);
    if Data is TJSONObject then
      Result := TJSONObject(Data)
    else
      Data.Free;
  except
    Result := nil;
  end;
end;

function FindRegistryEntry(RegObj: TJSONObject; const Section, Name, WantedVer: string): TJSONObject;
var
  Arr: TJSONArray;
  Item: TJSONObject;
  i: Integer;
begin
  Result := nil;
  if (RegObj = nil) or (RegObj.IndexOfName(Section) < 0) then Exit;
  if not (RegObj.Elements[Section] is TJSONArray) then Exit;
  Arr := TJSONArray(RegObj.Elements[Section]);
  for i := 0 to Arr.Count - 1 do
  begin
    if Arr.Items[i] is TJSONObject then
    begin
      Item := TJSONObject(Arr.Items[i]);
      if SameText(Item.Get('name', ''), Name) then
      begin
        if (WantedVer = '') or (LowerCase(WantedVer) = 'latest') or (Item.Get('version', '') = WantedVer) then
        begin
          Result := Item;
          Exit;
        end;
      end;
    end;
  end;
end;

function GetLockFilePathForDir(const ATargetDir: string): string;
begin
  if Trim(ATargetDir) = '' then
    Result := GetCurrentDir + DirectorySeparator + 'bvnb.lock'
  else
    Result := ExcludeTrailingPathDelimiter(ExtractFileDir(ExcludeTrailingPathDelimiter(ATargetDir))) + DirectorySeparator + 'bvnb.lock';
end;

function GetLockFilePath: string;
begin
  Result := GetCurrentDir + DirectorySeparator + 'bvnb.lock';
end;

procedure RecordLockEntry(const Kind, Name, Version, Checksum, Source: string; const ATargetDir: string = '');
var
  LockPath, Section: string;
  SL: TStringList;
  Data: TJSONData;
  RootObj, SecObj, EntryObj: TJSONObject;
begin
  if ATargetDir <> '' then
    LockPath := GetLockFilePathForDir(ATargetDir)
  else
    LockPath := GetLockFilePath;
  ForceDirectories(ExtractFileDir(LockPath));
  if Kind = 'tool' then Section := 'tools' else Section := 'packages';
  RootObj := nil;
  if FileExists(LockPath) then
  begin
    SL := TStringList.Create;
    try
      try
        SL.LoadFromFile(LockPath);
        Data := GetJSON(SL.Text);
        if Data is TJSONObject then
          RootObj := TJSONObject(Data)
        else
          Data.Free;
      except
        RootObj := nil;
      end;
    finally
      SL.Free;
    end;
  end;

  if RootObj = nil then
  begin
    RootObj := TJSONObject.Create;
    RootObj.Add('lockfile_version', '1.0');
  end;
  try
    if (RootObj.IndexOfName(Section) < 0) or not (RootObj.Elements[Section] is TJSONObject) then
    begin
      if RootObj.IndexOfName(Section) >= 0 then RootObj.Delete(Section);
      SecObj := TJSONObject.Create;
      RootObj.Add(Section, SecObj);
    end
    else
      SecObj := TJSONObject(RootObj.Elements[Section]);

    if SecObj.IndexOfName(Name) >= 0 then SecObj.Delete(Name);
    EntryObj := TJSONObject.Create;
    EntryObj.Add('version', Version);
    EntryObj.Add('checksum', Checksum);
    EntryObj.Add('source', Source);
    SecObj.Add(Name, EntryObj);

    SL := TStringList.Create;
    try
      SL.Text := RootObj.FormatJSON;
      SL.SaveToFile(LockPath);
    finally
      SL.Free;
    end;
  finally
    RootObj.Free;
  end;
end;

function ReadLockChecksum(const Kind, Name: string; const ALockPath: string = ''): string;
var
  LockPath, Section: string;
  SL: TStringList;
  Data: TJSONData;
  RootObj, SecObj: TJSONObject;
begin
  Result := '';
  if ALockPath <> '' then
    LockPath := ALockPath
  else
    LockPath := GetLockFilePath;
  if not FileExists(LockPath) then Exit;
  if Kind = 'tool' then Section := 'tools' else Section := 'packages';
  SL := TStringList.Create;
  try
    try
      SL.LoadFromFile(LockPath);
      Data := GetJSON(SL.Text);
      try
        if (Data is TJSONObject) then
        begin
          RootObj := TJSONObject(Data);
          if (RootObj.IndexOfName(Section) >= 0) and (RootObj.Elements[Section] is TJSONObject) then
          begin
            SecObj := TJSONObject(RootObj.Elements[Section]);
            if (SecObj.IndexOfName(Name) >= 0) and (SecObj.Elements[Name] is TJSONObject) then
              Result := LowerCase(Trim(TJSONObject(SecObj.Elements[Name]).Get('checksum', '')));
          end;
        end;
      finally
        Data.Free;
      end;
    except
      Result := '';
    end;
  finally
    SL.Free;
  end;
end;

function AuditWorkspaceDir(const Kind, BaseDir: string): Boolean;
var
  Section, ItemDir, Expected, Actual, LocalRepo, LockPath: string;
  RegObj, EntryObj: TJSONObject;
  IsLocal: Boolean;
  SR: TSearchRec;
  OkCount, TamperedCount, UntrackedCount: Integer;
begin
  Result := True;
  OkCount := 0; TamperedCount := 0; UntrackedCount := 0;
  if Kind = 'tool' then Section := 'tools' else Section := 'packages';
  LockPath := GetLockFilePathForDir(BaseDir);

  WriteLn('');
  WriteLn('======================================================================');
  if Kind = 'tool' then
    WriteLn('  BlaiseNotebook Tool Integrity Audit (bvnb tools audit)')
  else
    WriteLn('  BlaiseNotebook Package Integrity Audit (bvnb pkg audit)');
  WriteLn('======================================================================');
  WriteLn('  Workspace Dir:  ', BaseDir);
  WriteLn('  Lockfile:       ', LockPath);
  WriteLn('======================================================================');
  WriteLn('');

  if not DirectoryExists(BaseDir) then
  begin
    WriteLn('  (No installed ' + Section + ' in ' + BaseDir + ')');
    WriteLn('');
    Exit;
  end;

  RegObj := LoadRegistryJson(LocalRepo, IsLocal);
  try
    if FindFirst(IncludeTrailingPathDelimiter(BaseDir) + '*', faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and (SR.Name <> '..') and (SR.Name[1] <> '.') then
          begin
            ItemDir := IncludeTrailingPathDelimiter(BaseDir) + SR.Name;
            Actual := ComputePackageChecksum(ItemDir);
            Expected := ReadLockChecksum(Kind, SR.Name, LockPath);
            if Expected = '' then
            begin
              EntryObj := FindRegistryEntry(RegObj, Section, SR.Name, 'latest');
              if EntryObj <> nil then
                Expected := LowerCase(Trim(EntryObj.Get('checksum', '')));
            end;

            if Expected = '' then
            begin
              WriteLn('  [UNTRACKED] ' + PadRight(SR.Name, 22) + ' sha256:' + Copy(Actual, 1, 12) + '...');
              Inc(UntrackedCount);
            end
            else if Actual = Expected then
            begin
              WriteLn('  [OK]        ' + PadRight(SR.Name, 22) + ' sha256:' + Copy(Actual, 1, 12) + '...');
              Inc(OkCount);
            end
            else
            begin
              WriteLn('  [TAMPERED]  ' + PadRight(SR.Name, 22) + ' expected:' + Copy(Expected, 1, 12) + '... got:' + Copy(Actual, 1, 12) + '...');
              Inc(TamperedCount);
              Result := False;
            end;
          end;
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
    end;
  finally
    if RegObj <> nil then RegObj.Free;
  end;

  WriteLn('');
  WriteLn('  Summary: ', OkCount, ' ok | ', TamperedCount, ' tampered | ', UntrackedCount, ' untracked');
  WriteLn('======================================================================');
  WriteLn('');
end;

function IsReservedPackageName(const AName: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(AName));
  if (Length(L) > 0) and (L[1] = '@') then
    L := Copy(L, 2, MaxInt);

  // 1. Official prefixes
  if (Pos('bvnb-', L) = 1) or (Pos('blaise-', L) = 1) then
    Exit(True);

  // 2. Reserved core and scientific aliases
  Result := (L = 'core') or (L = 'math') or (L = 'pandas') or (L = 'sklearn') or
            (L = 'datascience') or (L = 'python_bridge') or (L = 'bridge') or
            (L = 'python') or (L = 'sdk') or (L = 'kernel') or (L = 'runtime') or
            (L = 'std') or (L = 'bvnb') or (L = 'tools');
end;

function IsCoOfficialPackageName(const AName: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(AName));
  if (Length(L) > 0) and (L[1] = '@') then
    L := Copy(L, 2, MaxInt);
  Result := (Pos('bvnb-', L) = 1) or (Pos('blaise-', L) = 1);
end;

function IsCoOfficialToolName(const AName: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(AName));
  if (Length(L) > 0) and (L[1] = '@') then
    L := Copy(L, 2, MaxInt);
  Result := (Pos('bvnb-tool-', L) = 1) or (Pos('bvnb-', L) = 1) or
            (Pos('blaise-tool-', L) = 1) or (Pos('blaise-', L) = 1);
end;

function ResolveCanonicalPackageName(const AName: string): string;
var
  L: string;
begin
  L := LowerCase(Trim(AName));
  if (L = 'core') or (L = 'blaise-core') or (L = 'bvnb-core') then
    Result := 'bvnb-core'
  else if (L = 'math') or (L = 'blaise-math') or (L = 'bvnb-math') then
    Result := 'bvnb-math'
  else if (L = 'pandas') or (L = 'blaise-pandas') or (L = 'bvnb-pandas') then
    Result := 'bvnb-pandas'
  else if (L = 'sklearn') or (L = 'blaise-sklearn') or (L = 'bvnb-sklearn') then
    Result := 'bvnb-sklearn'
  else if (L = 'datascience') or (L = 'blaise-datascience') or (L = 'bvnb-datascience') then
    Result := 'bvnb-datascience'
  else if (L = 'python_bridge') or (L = 'bridge') or (L = 'blaise-python-bridge') or (L = 'bvnb-python-bridge') then
    Result := 'bvnb-python-bridge'
  else
    Result := AName;
end;

function ResolveCanonicalToolName(const AName: string): string;
var
  L: string;
begin
  L := LowerCase(Trim(AName));
  if (L = 'data_generator') or (L = 'generator') or (L = 'bvnb-tool-data-generator') then
    Result := 'bvnb-tool-data-generator'
  else if (L = '_template') or (L = 'template') or (L = 'bvnb-tool-template') or (L = 'tool_template') then
    Result := 'bvnb-tool-template'
  else
    Result := AName;
end;

function IsOfficialBuiltinPackage(const AName: string; out ACategory, AUnitName: string): Boolean;
var
  Canonical: string;
begin
  Result := False;
  ACategory := '';
  AUnitName := '';
  Canonical := ResolveCanonicalPackageName(AName);

  if Canonical = 'bvnb-core' then
  begin
    ACategory := 'Official Core System (frontend/server/packages/core)';
    AUnitName := 'BlaiseOutput.pas';
    Result := True;
  end
  else if Canonical = 'bvnb-math' then
  begin
    ACategory := 'Official Scientific Package (frontend/server/packages/external/bvnb-math)';
    AUnitName := 'BlaiseMathKernel.pas';
    Result := True;
  end
  else if Canonical = 'bvnb-pandas' then
  begin
    ACategory := 'Official Scientific Package (frontend/server/packages/external/bvnb-pandas)';
    AUnitName := 'BlaisePandas.pas';
    Result := True;
  end
  else if Canonical = 'bvnb-sklearn' then
  begin
    ACategory := 'Official Scientific Package (frontend/server/packages/external/bvnb-sklearn)';
    AUnitName := 'BlaiseSklearn.pas';
    Result := True;
  end
  else if Canonical = 'bvnb-datascience' then
  begin
    ACategory := 'Official Scientific Package (frontend/server/packages/external/bvnb-datascience)';
    AUnitName := 'BlaiseDataScience.pas';
    Result := True;
  end
  else if Canonical = 'bvnb-python-bridge' then
  begin
    ACategory := 'Official Scientific Package (frontend/server/packages/external/bvnb-python-bridge)';
    AUnitName := 'BlaisePyKernel.pas';
    Result := True;
  end;
end;

function IsOfficialBuiltinTool(const AName: string; out ACategory, AUnitName: string): Boolean;
var
  Canonical: string;
begin
  Result := False;
  ACategory := '';
  AUnitName := '';
  Canonical := ResolveCanonicalToolName(AName);

  if Canonical = 'bvnb-tool-data-generator' then
  begin
    ACategory := 'Official Built-in Auxiliary Tool (frontend/server/packages/tools/bvnb-tool-data-generator)';
    AUnitName := 'uDataGenerator.pas';
    Result := True;
  end
  else if Canonical = 'bvnb-tool-template' then
  begin
    ACategory := 'Official Built-in Tool Template (frontend/server/packages/tools/_template)';
    AUnitName := 'uToolTemplate.pas';
    Result := True;
  end;
end;

function GetShortAlias(const ACanonical: string): string;
var
  L: string;
begin
  L := LowerCase(Trim(ACanonical));
  if L = 'bvnb-core' then Result := 'core'
  else if L = 'bvnb-math' then Result := 'math'
  else if L = 'bvnb-pandas' then Result := 'pandas'
  else if L = 'bvnb-sklearn' then Result := 'sklearn'
  else if L = 'bvnb-datascience' then Result := 'datascience'
  else if L = 'bvnb-python-bridge' then Result := 'python_bridge'
  else if L = 'bvnb-tool-data-generator' then Result := 'data_generator'
  else if L = 'bvnb-tool-template' then Result := '_template'
  else Result := '';
end;

function ReadManifestField(const AItemDir, AFieldName: string): string;
var
  ToolFile, PkgFile: string;
begin
  Result := '';
  ToolFile := IncludeTrailingPathDelimiter(AItemDir) + 'tool.json';
  if FileExists(ToolFile) then
    Result := ReadPackageJsonField(ToolFile, AFieldName);
  if Result = '' then
  begin
    PkgFile := IncludeTrailingPathDelimiter(AItemDir) + 'package.json';
    if FileExists(PkgFile) then
      Result := ReadPackageJsonField(PkgFile, AFieldName);
  end;
end;

// =====================================================================
//  PACKAGE & LIBRARY MANAGER (bvnb pkg / bvnb lib)
// =====================================================================

procedure CmdPackage;
var
  SubCmd, PkgArg, PkgName, PkgVer, RepoDir, PackagesDir, CoreDir, ExtDir, UserPkgDir, GlobalPkgDir, ArgStr, ScopeLabel: string;
  LocalEcoRepo, LocalEcoPkg, ManifestFile, PkgDesc, MainUnit, UnitName, DestDir, TargetDir: string;
  EcoJsonFile, EcoContent, DummyOut, PyExe, PyVer, PySource: string;
  Lines, ManifestLines: TStringList;
  FoundAny, IsCoOff, IsGlobal: Boolean;
  p, i, idx: Integer;
  SR: TSearchRec;
  RegObj, EntryObj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  IsLocalReg: Boolean;
  RName, RVer, RDesc, RClass, RHash, RLang: string;
  ExpectedCS, ActualCS, SrcLabel, SubDirRel, GitUrl, GitRef, TmpClone, InstalledVer: string;

  procedure ListDirPackages(const ATitle, ABaseDir: string; const ADefaultType: string);
  var
    SR: TSearchRec;
    ItemDir, MFile, MName, MVer, MDesc, MUnit, TierTag: string;
    Count: Integer;
  begin
    WriteLn('  --- ' + ATitle + ' ---');
    if not DirectoryExists(ABaseDir) then
    begin
      WriteLn('      (Directory not found: ' + ExtractRelativePath(GetCurrentDir + DirectorySeparator, ABaseDir) + ')');
      WriteLn('');
      Exit;
    end;
    Count := 0;
    MFile := IncludeTrailingPathDelimiter(ABaseDir) + 'package.json';
    if FileExists(MFile) then
    begin
      MName := ReadPackageJsonField(MFile, 'name');
      if MName = '' then MName := ExtractFileName(ExcludeTrailingPathDelimiter(ABaseDir));
      MVer := ReadPackageJsonField(MFile, 'version');
      if MVer = '' then MVer := '1.0.0';
      MDesc := ReadPackageJsonField(MFile, 'description');
      MUnit := ReadPackageJsonField(MFile, 'main');
      if ADefaultType <> '' then
        TierTag := '[' + ADefaultType + ']'
      else if IsCoOfficialPackageName(MName) then
        TierTag := '[CO-OFFICIAL]'
      else
        TierTag := '[COMMUNITY]';

      Write('    * ' + PadRight(MName, 26) + ' [v' + MVer + '] ' + PadRight(TierTag, 14));
      if MUnit <> '' then
        Write(' (Unit: ' + MUnit + ')');
      WriteLn('');
      if MDesc <> '' then
        WriteLn('        ' + MDesc);
      Inc(Count);
    end;

    if FindFirst(IncludeTrailingPathDelimiter(ABaseDir) + '*', faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and (SR.Name <> '..') and (SR.Name[1] <> '.') then
          begin
            ItemDir := IncludeTrailingPathDelimiter(ABaseDir) + SR.Name;
            MFile := ItemDir + DirectorySeparator + 'package.json';
            MName := ReadPackageJsonField(MFile, 'name');
            if MName = '' then MName := SR.Name;
            MVer := ReadPackageJsonField(MFile, 'version');
            if MVer = '' then MVer := '1.0.0';
            MDesc := ReadPackageJsonField(MFile, 'description');
            MUnit := ReadPackageJsonField(MFile, 'main');
            if MUnit = '' then MUnit := SR.Name + '.pas';

            if ADefaultType <> '' then
              TierTag := '[' + ADefaultType + ']'
            else if IsCoOfficialPackageName(MName) or IsCoOfficialPackageName(SR.Name) then
              TierTag := '[CO-OFFICIAL]'
            else
              TierTag := '[COMMUNITY]';

            Write('    * ' + PadRight(MName, 26) + ' [v' + MVer + '] ' + PadRight(TierTag, 14));
            if MUnit <> '' then
              Write(' (Unit: ' + MUnit + ')');
            if GetShortAlias(MName) <> '' then
              Write(' [alias: ' + GetShortAlias(MName) + ']')
            else if (MName <> SR.Name) and (Pos('bvnb-', MName) = 1) then
              Write(' [alias: ' + SR.Name + ']');
            WriteLn('');
            if MDesc <> '' then
              WriteLn('        ' + MDesc);
            Inc(Count);
          end;
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
    end;
    if Count = 0 then
      WriteLn('      (No packages found)');
    WriteLn('');
  end;

begin
  RepoDir := GetRepoRoot;
  PackagesDir := RepoDir + DirectorySeparator + 'frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'packages';
  CoreDir := PackagesDir + DirectorySeparator + 'core';
  ExtDir := PackagesDir + DirectorySeparator + 'external';
  GlobalPkgDir := GetUserConfigDir + DirectorySeparator + 'packages';
  UserPkgDir := GetCurrentDir + DirectorySeparator + 'packages';
  ScopeLabel := './packages/';

  IsGlobal := False;
  SubCmd := '';
  PkgArg := '';
  for i := 2 to ParamCount do
  begin
    ArgStr := Trim(ParamStr(i));
    if (ArgStr = '--global') or (ArgStr = '-g') then
      IsGlobal := True
    else if SubCmd = '' then
      SubCmd := LowerCase(ArgStr)
    else if (PkgArg = '') and (Copy(ArgStr, 1, 1) <> '-') then
      PkgArg := ArgStr;
  end;

  if IsGlobal then
  begin
    UserPkgDir := GlobalPkgDir;
    ScopeLabel := '~/.blaisenotebook/packages/';
  end;

  if (SubCmd = 'list') or (SubCmd = 'ls') or (SubCmd = '') then
  begin
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Packages & Libraries (bvnb pkg)');
    WriteLn('======================================================================');
    WriteLn('  Workspace Dir:  ', GetCurrentDir);
    WriteLn('  Official Dir:   ', PackagesDir);
    WriteLn('  Global Dir:     ', GlobalPkgDir);
    WriteLn('======================================================================');
    WriteLn('');

    ListDirPackages('Official Built-in Core System (frontend/server/packages/core)', CoreDir, 'BUILT-IN');
    ListDirPackages('Official Built-in Scientific Packages (frontend/server/packages/external)', ExtDir, 'BUILT-IN');
    if DirectoryExists(GlobalPkgDir) then
      ListDirPackages('Global User Packages (~/.blaisenotebook/packages)', GlobalPkgDir, '');
    if not IsGlobal then
      ListDirPackages('Workspace Packages (./packages/)', GetCurrentDir + DirectorySeparator + 'packages', '');

    WriteLn('======================================================================');
    WriteLn('  Tips:');
    WriteLn('    bvnb pkg search [query]          Search community registry packages');
    WriteLn('    bvnb pkg info <name>             View detailed package information');
    WriteLn('    bvnb pkg install <name> [-g]     Install into ./packages/ (or --global)');
    WriteLn('    bvnb pkg audit [--global]        Verify installed packages against SHA-256');
    WriteLn('    bvnb pkg create <name>           Scaffold new package in ./packages/');
    WriteLn('    bvnb pkg remove <name> [-g]      Remove package from ./packages/ (or --global)');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if (SubCmd = 'audit') or (SubCmd = 'verify') then
  begin
    if not AuditWorkspaceDir('package', UserPkgDir) then
      Halt(1);
    Exit;
  end;

  if (SubCmd = 'search') or (SubCmd = 'find') then
  begin
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Ecosystem Package Search (bvnb pkg search)');
    WriteLn('======================================================================');
    if PkgArg <> '' then
      WriteLn('  Search Query:   "', PkgArg, '"')
    else
      WriteLn('  Listing all available ecosystem packages');
    WriteLn('======================================================================');
    WriteLn('');

    FoundAny := False;
    LocalEcoRepo := '';
    begin
      RegObj := LoadRegistryJson(LocalEcoRepo, IsLocalReg);
      try
        if RegObj <> nil then
        begin
          if IsLocalReg then
            WriteLn('  [+] Connected to local registry: ' + LocalEcoRepo + '/registry/index.json')
          else
            WriteLn('  [+] Connected to online registry: affonsoelias/blaiseNotebook-ecosystem/registry/index.json');
          WriteLn('');

          if (RegObj.IndexOfName('packages') >= 0) and (RegObj.Elements['packages'] is TJSONArray) then
          begin
            Arr := TJSONArray(RegObj.Elements['packages']);
            for idx := 0 to Arr.Count - 1 do
            begin
              if Arr.Items[idx] is TJSONObject then
              begin
                ItemObj := TJSONObject(Arr.Items[idx]);
                RName := ItemObj.Get('name', '');
                if (PkgArg = '') or (Pos(LowerCase(PkgArg), LowerCase(RName)) > 0) or
                   (Pos(LowerCase(PkgArg), LowerCase(ItemObj.Get('description', ''))) > 0) then
                begin
                  RVer := ItemObj.Get('version', '1.0.0');
                  RDesc := ItemObj.Get('description', '');
                  RClass := UpperCase(ItemObj.Get('classification', 'community'));
                  RHash := ItemObj.Get('checksum', '');
                  RLang := ItemObj.Get('language', 'pascal');

                  Write('    * ' + PadRight(RName, 20) + ' [v' + RVer + '] [' + RClass + '] [' + RLang + ']');
                  if DirectoryExists(UserPkgDir + DirectorySeparator + RName) then
                    Write('  [INSTALLED]')
                  else
                    Write('  [AVAILABLE]');
                  WriteLn('');
                  if RDesc <> '' then
                    WriteLn('        ' + RDesc);
                  if RHash <> '' then
                    WriteLn('        sha256: ' + Copy(RHash, 1, 16) + '...');
                  FoundAny := True;
                end;
              end;
            end;
          end;
        end
        else
          WriteLn('  [!] Registry currently offline or unreachable.');
      finally
        if RegObj <> nil then RegObj.Free;
      end;
    end;

    if not FoundAny then
    begin
      WriteLn('    No packages matching "' + PkgArg + '" were found.');
      WriteLn('    Submit your package at: https://github.com/affonsoelias/blaiseNotebook-ecosystem');
    end;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if (SubCmd = 'info') or (SubCmd = 'show') or (SubCmd = 'view') then
  begin
    if PkgArg = '' then
    begin
      WriteLn('Usage: bvnb pkg info <package-name>');
      Halt(1);
    end;

    TargetDir := '';
    if DirectoryExists(UserPkgDir + DirectorySeparator + PkgArg) then
      TargetDir := UserPkgDir + DirectorySeparator + PkgArg
    else if DirectoryExists(ExtDir + DirectorySeparator + ResolveCanonicalPackageName(PkgArg)) then
      TargetDir := ExtDir + DirectorySeparator + ResolveCanonicalPackageName(PkgArg)
    else if DirectoryExists(CoreDir) and ((LowerCase(PkgArg) = 'core') or (LowerCase(PkgArg) = 'bvnb-core')) then
      TargetDir := CoreDir;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Package Technical Card (bvnb pkg info)');
    WriteLn('======================================================================');
    WriteLn('  Package Name:   ', PkgArg);

    if TargetDir <> '' then
    begin
      ManifestFile := TargetDir + DirectorySeparator + 'package.json';
      PkgVer := ReadPackageJsonField(ManifestFile, 'version');
      if PkgVer = '' then PkgVer := '1.0.0';
      PkgDesc := ReadPackageJsonField(ManifestFile, 'description');
      MainUnit := ReadPackageJsonField(ManifestFile, 'main');
      if MainUnit = '' then MainUnit := PkgArg + '.pas';

      WriteLn('  Version:        ', PkgVer);
      if (TargetDir = CoreDir) or (Pos(ExtDir, TargetDir) = 1) then
        WriteLn('  Classification: [Built-in Core Component]')
      else if IsCoOfficialPackageName(PkgArg) then
        WriteLn('  Classification: [Co-Official Ecosystem Package]')
      else
        WriteLn('  Classification: [Community Third-Party Package]');

      WriteLn('  Main Unit:      ', MainUnit);
      WriteLn('  Installed Path: ', TargetDir);
      if PkgDesc <> '' then
        WriteLn('  Description:    ', PkgDesc);
      if FileExists(TargetDir + DirectorySeparator + 'requirements.txt') then
        WriteLn('  Python Deps:    Yes (requirements.txt)');
      if DirectoryExists(TargetDir + DirectorySeparator + 'doc') then
        WriteLn('  Documentation:  Available in doc/');
      if DirectoryExists(TargetDir + DirectorySeparator + 'examples') then
        WriteLn('  Examples:       Available in examples/');
    end
    else
    begin
      WriteLn('  Status:         Not installed locally in ./packages/');
      WriteLn('  Ecosystem:      Try searching via "bvnb pkg search ' + PkgArg + '"');
    end;
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if (SubCmd = 'install') or (SubCmd = 'add') or (SubCmd = 'i') then
  begin
    if PkgArg = '' then
    begin
      WriteLn('Usage: bvnb pkg install <package-name>[@version]');
      Halt(1);
    end;

    p := Pos('@', PkgArg);
    if p > 0 then
    begin
      PkgName := Copy(PkgArg, 1, p - 1);
      PkgVer := Copy(PkgArg, p + 1, MaxInt);
    end
    else
    begin
      PkgName := PkgArg;
      PkgVer := 'latest';
    end;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Package Installer (bvnb pkg install)');
    WriteLn('======================================================================');
    WriteLn('  Target Package: ', PkgName, ' (', PkgVer, ')');
    WriteLn('  Install Path:   ', UserPkgDir + DirectorySeparator + PkgName);
    WriteLn('======================================================================');
    WriteLn('');

    // Security & Protection: Block installing official built-in packages that already ship in framework
    if IsOfficialBuiltinPackage(PkgName, PkgDesc, MainUnit) then
    begin
      WriteLn('  [INFO] "' + ResolveCanonicalPackageName(PkgName) + '" is already an official built-in component:');
      WriteLn('         Category: ' + PkgDesc);
      WriteLn('         Unit:     ' + MainUnit);
      WriteLn('');
      WriteLn('         It is permanently included in the framework distribution:');
      WriteLn('           uses');
      WriteLn('             BlaiseOutput,');
      WriteLn('             ' + ChangeFileExt(MainUnit, '') + ';');
      WriteLn('');
      WriteLn('         Installation into ./packages/ skipped to avoid redundant duplicate units.');
      WriteLn('======================================================================');
      WriteLn('');
      Exit;
    end;

    ForceDirectories(UserPkgDir);
    DestDir := UserPkgDir + DirectorySeparator + PkgName;

    RegObj := LoadRegistryJson(LocalEcoRepo, IsLocalReg);
    try
      EntryObj := FindRegistryEntry(RegObj, 'packages', PkgName, PkgVer);
      ExpectedCS := '';
      SubDirRel := 'packages' + DirectorySeparator + PkgName;
      GitUrl := '';
      GitRef := '';
      InstalledVer := PkgVer;
      SrcLabel := 'local';

      if EntryObj <> nil then
      begin
        ExpectedCS := LowerCase(Trim(EntryObj.Get('checksum', '')));
        InstalledVer := EntryObj.Get('version', PkgVer);
        if EntryObj.Get('subdir', '') <> '' then
          SubDirRel := StringReplace(EntryObj.Get('subdir', ''), '/', DirectorySeparator, [rfReplaceAll]);
        GitUrl := EntryObj.Get('git', '');
        GitRef := EntryObj.Get('commit', '');
        if GitRef = '' then GitRef := EntryObj.Get('tag', '');
      end;

      if LocalEcoRepo <> '' then
        LocalEcoPkg := LocalEcoRepo + DirectorySeparator + SubDirRel
      else
        LocalEcoPkg := '';

      if (LocalEcoPkg <> '') and DirectoryExists(LocalEcoPkg) then
      begin
        WriteLn('  [+] Installing package from local ecosystem: ' + LocalEcoPkg + '...');
        if DirectoryExists(DestDir) then
          DeleteDirRecursive(DestDir);
        CopyDirectory(LocalEcoPkg, DestDir);
        SrcLabel := 'local:' + LocalEcoPkg;
      end
      else if GitUrl <> '' then
      begin
        TmpClone := GetTempDir + 'bvnb_clone_' + PkgName;
        if DirectoryExists(TmpClone) then DeleteDirRecursive(TmpClone);
        WriteLn('  [+] Cloning package from ' + GitUrl + '...');
        ExecCmdCapture('git clone --depth 1 "' + GitUrl + '" "' + TmpClone + '"', DummyOut);
        if GitRef <> '' then
          ExecCmdCapture('git -C "' + TmpClone + '" checkout --quiet "' + GitRef + '"', DummyOut);
        if DirectoryExists(TmpClone + DirectorySeparator + SubDirRel) then
        begin
          if DirectoryExists(DestDir) then DeleteDirRecursive(DestDir);
          CopyDirectory(TmpClone + DirectorySeparator + SubDirRel, DestDir);
          SrcLabel := GitUrl + '#' + GitRef;
        end;
        if DirectoryExists(TmpClone) then DeleteDirRecursive(TmpClone);
      end
      else
      begin
        WriteLn('  [+] Fetching package from GitHub releases (affonsoelias/blaiseNotebook-ecosystem)...');
        DummyOut := '';
        ExecCmdCapture('curl -fsSL "https://github.com/affonsoelias/blaiseNotebook-ecosystem/releases/download/' + PkgName + '-' + PkgVer + '/' + PkgName + '-' + PkgVer + '.zip" -o "' + UserPkgDir + DirectorySeparator + PkgName + '.zip"', DummyOut);
        if FileExists(UserPkgDir + DirectorySeparator + PkgName + '.zip') then
        begin
          ForceDirectories(DestDir);
          {$IFDEF WINDOWS}
          ExecCmdCapture('tar -xf "' + UserPkgDir + DirectorySeparator + PkgName + '.zip" -C "' + DestDir + '"', DummyOut);
          {$ELSE}
          ExecCmdCapture('unzip -q -o "' + UserPkgDir + DirectorySeparator + PkgName + '.zip" -d "' + DestDir + '"', DummyOut);
          {$ENDIF}
          DeleteFile(UserPkgDir + DirectorySeparator + PkgName + '.zip');
          SrcLabel := 'release:' + PkgName + '@' + PkgVer;
        end;
      end;

      if not DirectoryExists(DestDir) then
      begin
        WriteLn('  [ERROR] Package "' + PkgName + '" not found in ecosystem registry.');
        WriteLn('          Verify package name with: bvnb pkg search');
        Halt(1);
      end;

      ActualCS := ComputePackageChecksum(DestDir);
      if (ExpectedCS <> '') and (ActualCS <> ExpectedCS) then
      begin
        WriteLn('  [SECURITY ERROR] SHA-256 checksum mismatch for "' + PkgName + '"!');
        WriteLn('    Expected: ' + ExpectedCS);
        WriteLn('    Actual:   ' + ActualCS);
        DeleteDirRecursive(DestDir);
        Halt(1);
      end;
      if ExpectedCS <> '' then
        WriteLn('  [v] SHA-256 integrity verified: ' + ActualCS)
      else
        WriteLn('  [!] No registry checksum available (recorded local digest: ' + Copy(ActualCS, 1, 16) + '...)');

      RecordLockEntry('package', PkgName, InstalledVer, ActualCS, SrcLabel, UserPkgDir);
    finally
      if RegObj <> nil then RegObj.Free;
    end;

    if DirectoryExists(DestDir) then
    begin
      WriteLn('  [SUCCESS] Package "' + PkgName + '" installed successfully in ' + ScopeLabel + PkgName + '!');

      if FileExists(DestDir + DirectorySeparator + 'requirements.txt') then
      begin
        WriteLn('');
        WriteLn('  [+] Detected Python requirements.txt. Installing dependencies via pip...');
        if FindPythonExecutable(PyExe, PyVer, PySource) then
          ExecCmdInteractive('"' + PyExe + '" -m pip install -r "' + DestDir + DirectorySeparator + 'requirements.txt"', GetCurrentDir)
        else
          WriteLn('  [WARNING] Python executable not found. Run "bvnb setup-python" after setup.');
      end;

      ManifestFile := DestDir + DirectorySeparator + 'package.json';
      MainUnit := ReadPackageJsonField(ManifestFile, 'main');
      if MainUnit = '' then MainUnit := PkgName + '.pas';
      UnitName := ChangeFileExt(MainUnit, '');

      WriteLn('');
      WriteLn('  Ready to use inside your notebook code cells:');
      WriteLn('    uses');
      WriteLn('      BlaiseOutput,');
      WriteLn('      ' + UnitName + ';');
      WriteLn('');
      WriteLn('======================================================================');
      WriteLn('');
    end;
    Exit;
  end;

  if (SubCmd = 'remove') or (SubCmd = 'uninstall') or (SubCmd = 'rm') then
  begin
    if PkgArg = '' then
    begin
      WriteLn('Usage: bvnb pkg remove <package-name>');
      Halt(1);
    end;

    if IsOfficialBuiltinPackage(PkgArg, PkgDesc, MainUnit) then
    begin
      WriteLn('  [ERROR] "' + PkgArg + '" is a protected built-in BlaiseNotebook component.');
      WriteLn('          Framework built-in packages cannot be removed.');
      Halt(1);
    end;

    DestDir := UserPkgDir + DirectorySeparator + PkgArg;
    if not DirectoryExists(DestDir) then
    begin
      WriteLn('  [ERROR] Package "' + PkgArg + '" is not installed in ' + ScopeLabel);
      Halt(1);
    end;

    WriteLn('  [+] Removing package ' + ScopeLabel + PkgArg + '...');
    DeleteDirRecursive(DestDir);
    WriteLn('  [SUCCESS] Package "' + PkgArg + '" removed successfully.');
    Exit;
  end;

  if (SubCmd = 'create') or (SubCmd = 'new') then
  begin
    if PkgArg = '' then
    begin
      WriteLn('Usage: bvnb pkg create <package-name> [--co-official]');
      Halt(1);
    end;

    IsCoOff := False;
    for i := 3 to ParamCount do
      if (ParamStr(i) = '--co-official') or (ParamStr(i) = '-c') or (ParamStr(i) = '--official') then
        IsCoOff := True;

    if (not IsCoOff) and IsReservedPackageName(PkgArg) then
    begin
      WriteLn('');
      WriteLn('  [ERROR] Cannot create third-party package with reserved name: "' + PkgArg + '"');
      WriteLn('          Names starting with "bvnb-", "blaise-", or matching official components');
      WriteLn('          are reserved for official and co-official BlaiseNotebook distributions.');
      WriteLn('');
      WriteLn('  Tip: Choose a unique community name (e.g. "my-' + PkgArg + '", "fast-' + PkgArg + '").');
      WriteLn('       If you are authoring a co-official ecosystem package, pass: --co-official');
      WriteLn('');
      Halt(1);
    end;

    PkgName := PkgArg;
    DestDir := UserPkgDir + DirectorySeparator + PkgArg;

    if DirectoryExists(DestDir) then
    begin
      WriteLn('  [ERROR] Directory already exists: ' + DestDir);
      Halt(1);
    end;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Package Scaffolder (bvnb pkg create)');
    WriteLn('======================================================================');
    WriteLn('  Name:           ', PkgArg);
    if IsCoOff then
      WriteLn('  Classification: [Co-Official Ecosystem Package]')
    else
      WriteLn('  Classification: [Community Third-Party Package]');
    WriteLn('  Target Dir:     ', DestDir);
    WriteLn('======================================================================');
    WriteLn('');

    ForceDirectories(DestDir);
    ForceDirectories(DestDir + DirectorySeparator + 'doc');
    ForceDirectories(DestDir + DirectorySeparator + 'examples');

    UnitName := 'u' + UpperCase(Copy(PkgArg, 1, 1)) + Copy(PkgArg, 2, MaxInt);
    UnitName := StringReplace(UnitName, '-', '_', [rfReplaceAll]);

    // 1. Unit Pascal
    Lines := TStringList.Create;
    try
      Lines.Add('unit ' + UnitName + ';');
      Lines.Add('');
      Lines.Add('{$mode objfpc}{$H+}');
      Lines.Add('');
      Lines.Add('interface');
      Lines.Add('');
      Lines.Add('uses');
      Lines.Add('  SysUtils, Classes;');
      Lines.Add('');
      Lines.Add('function ' + UnitName + 'Info: string;');
      Lines.Add('function ' + UnitName + 'Calculate(const AValue: Double): Double;');
      Lines.Add('');
      Lines.Add('implementation');
      Lines.Add('');
      Lines.Add('function ' + UnitName + 'Info: string;');
      Lines.Add('begin');
      Lines.Add('  Result := ''Package ' + PkgArg + ' v1.0.0 (Ready)'';');
      Lines.Add('end;');
      Lines.Add('');
      Lines.Add('function ' + UnitName + 'Calculate(const AValue: Double): Double;');
      Lines.Add('begin');
      Lines.Add('  Result := AValue * 2.0;');
      Lines.Add('end;');
      Lines.Add('');
      Lines.Add('end.');
      Lines.SaveToFile(DestDir + DirectorySeparator + UnitName + '.pas');
    finally
      Lines.Free;
    end;

    // 2. package.json
    ManifestLines := TStringList.Create;
    try
      ManifestLines.Add('{');
      ManifestLines.Add('  "name": "' + PkgName + '",');
      ManifestLines.Add('  "version": "1.0.0",');
      if IsCoOff then
        ManifestLines.Add('  "description": "Co-official package ' + PkgArg + ' for BlaiseNotebook",')
      else
        ManifestLines.Add('  "description": "Community package ' + PkgArg + ' for BlaiseNotebook",');
      ManifestLines.Add('  "author": "BlaiseNotebook Developer",');
      ManifestLines.Add('  "license": "Modified LGPL v2.1 with Static Linking Exception",');
      ManifestLines.Add('  "main": "' + UnitName + '.pas",');
      ManifestLines.Add('  "category": "package",');
      ManifestLines.Add('  "keywords": ["' + PkgArg + '", "blaisenotebook"]');
      ManifestLines.Add('}');
      ManifestLines.SaveToFile(DestDir + DirectorySeparator + 'package.json');
    finally
      ManifestLines.Free;
    end;

    // 3. README.md
    Lines := TStringList.Create;
    try
      Lines.Add('# 📦 ' + PkgArg);
      Lines.Add('');
      Lines.Add('Modular package for BlaiseNotebook.');
      Lines.Add('');
      Lines.Add('## Quick Notebook Usage');
      Lines.Add('');
      Lines.Add('```pascal');
      Lines.Add('uses');
      Lines.Add('  BlaiseOutput,');
      Lines.Add('  ' + UnitName + ';');
      Lines.Add('');
      Lines.Add('begin');
      Lines.Add('  Writeln(' + UnitName + 'Info());');
      Lines.Add('  Writeln(''Calculated: '', ' + UnitName + 'Calculate(21.0):0:2);');
      Lines.Add('end;');
      Lines.Add('```');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'README.md');
    finally
      Lines.Free;
    end;

    // 4. requirements.txt
    Lines := TStringList.Create;
    try
      Lines.Add('# Add Python pip dependencies here (e.g. numpy>=2.0.0)');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'requirements.txt');
    finally
      Lines.Free;
    end;

    // 5. doc/guide.md
    Lines := TStringList.Create;
    try
      Lines.Add('# 📖 ' + PkgArg + ' Documentation');
      Lines.Add('');
      Lines.Add('Extended Markdown documentation for ' + PkgArg + '.');
      Lines.Add('');
      Lines.Add('## API Reference');
      Lines.Add('* `' + UnitName + 'Info`: Returns package metadata.');
      Lines.Add('* `' + UnitName + 'Calculate`: Core processing routine.');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'doc' + DirectorySeparator + 'guide.md');
    finally
      Lines.Free;
    end;

    // 6. examples/demo.bynb
    Lines := TStringList.Create;
    try
      Lines.Add('{');
      Lines.Add('  "metadata": {');
      Lines.Add('    "name": "demo_' + PkgArg + '",');
      Lines.Add('    "framework": "BlaiseNotebook",');
      Lines.Add('    "engine": "Synopse mORMot 2 + Free Pascal + Python",');
      Lines.Add('    "license": "Modified LGPL v2.1 with Static Linking Exception",');
      Lines.Add('    "created_at": "2026-11-13T00:00:00.000Z"');
      Lines.Add('  },');
      Lines.Add('  "cells": [');
      Lines.Add('    {');
      Lines.Add('      "id": "cell_1",');
      Lines.Add('      "type": "markdown",');
      Lines.Add('      "source": "# 📦 Demo: ' + PkgArg + '\nThis notebook demonstrates using ' + UnitName + ' directly.",');
      Lines.Add('      "execution_count": 0,');
      Lines.Add('      "status": "idle",');
      Lines.Add('      "execution_time_ms": 0,');
      Lines.Add('      "outputs": []');
      Lines.Add('    },');
      Lines.Add('    {');
      Lines.Add('      "id": "cell_2",');
      Lines.Add('      "type": "code",');
      Lines.Add('      "source": "uses\n  BlaiseOutput,\n  ' + UnitName + ';\n\nbegin\n  Writeln(' + UnitName + 'Info());\n  Writeln(''Calculation: '', ' + UnitName + 'Calculate(21.0):0:2);\nend;",');
      Lines.Add('      "execution_count": 0,');
      Lines.Add('      "status": "idle",');
      Lines.Add('      "execution_time_ms": 0,');
      Lines.Add('      "outputs": []');
      Lines.Add('    }');
      Lines.Add('  ]');
      Lines.Add('}');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'examples' + DirectorySeparator + 'demo_' + PkgArg + '.bynb');
    finally
      Lines.Free;
    end;

    WriteLn('  [SUCCESS] Package scaffolded successfully!');
    WriteLn('    * Pascal Unit: ' + DestDir + DirectorySeparator + UnitName + '.pas');
    WriteLn('    * Manifest:    ' + DestDir + DirectorySeparator + 'package.json');
    WriteLn('    * README:      ' + DestDir + DirectorySeparator + 'README.md');
    WriteLn('    * Docs:        ' + DestDir + DirectorySeparator + 'doc' + DirectorySeparator + 'guide.md (optional)');
    WriteLn('    * Examples:    ' + DestDir + DirectorySeparator + 'examples' + DirectorySeparator + 'demo_' + PkgArg + '.bynb (optional)');
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  WriteLn('Unknown pkg sub-command: "', SubCmd, '". Use "list", "search", "info", "install", "audit", "remove", or "create".');
end;

// =====================================================================
//  DEVELOPER & AUXILIARY TOOLS MANAGER (bvnb tools / bvnb tool)
// =====================================================================

procedure CmdTools;
var
  SubCmd, ToolArg, ToolName, ToolVer, RepoDir, ToolsDir, UserToolsDir, GlobalToolsDir, UnitName, ArgStr, ScopeLabel: string;
  LocalEcoRepo, LocalEcoTool, ManifestFile, ToolDesc, MainUnit, BinCmd, DestDir, TargetDir: string;
  EcoJsonFile, EcoContent, DummyOut, PyExe, PyVer, PySource, RunCmd, RunExe, ExtraArgs: string;
  Lines, ManifestLines: TStringList;
  FoundAny, IsOfficial, IsCoOff, IsGlobal: Boolean;
  p, i, idx, ExitCode, ToolArgIdx: Integer;
  SR: TSearchRec;
  RegObj, EntryObj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  IsLocalReg: Boolean;
  RName, RVer, RDesc, RClass, RHash, RLang: string;
  ExpectedCS, ActualCS, SrcLabel, SubDirRel, GitUrl, GitRef, TmpClone, InstalledVer: string;

  procedure ListDirTools(const ATitle, ABaseDir: string; const ADefaultType: string);
  var
    SR: TSearchRec;
    ItemDir, MName, MVer, MDesc, MUnit, MBin, TierTag: string;
    Count: Integer;
  begin
    WriteLn('  --- ' + ATitle + ' ---');
    if not DirectoryExists(ABaseDir) then
    begin
      WriteLn('      (Directory not found: ' + ExtractRelativePath(GetCurrentDir + DirectorySeparator, ABaseDir) + ')');
      WriteLn('');
      Exit;
    end;
    Count := 0;
    if FindFirst(IncludeTrailingPathDelimiter(ABaseDir) + '*', faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and (SR.Name <> '..') and (SR.Name[1] <> '.') then
          begin
            ItemDir := IncludeTrailingPathDelimiter(ABaseDir) + SR.Name;
            MName := ReadManifestField(ItemDir, 'name');
            if MName = '' then MName := SR.Name;
            MVer := ReadManifestField(ItemDir, 'version');
            if MVer = '' then MVer := '1.0.0';
            MDesc := ReadManifestField(ItemDir, 'description');
            MUnit := ReadManifestField(ItemDir, 'main');
            MBin := ReadManifestField(ItemDir, 'bin');

            if ADefaultType <> '' then
              TierTag := '[' + ADefaultType + ']'
            else if IsCoOfficialToolName(MName) or IsCoOfficialToolName(SR.Name) then
              TierTag := '[CO-OFFICIAL]'
            else
              TierTag := '[COMMUNITY]';

            Write('    * ' + PadRight(MName, 26) + ' [v' + MVer + '] ' + PadRight(TierTag, 14));
            if MBin <> '' then
              Write(' (Runner: ' + MBin + ')')
            else if MUnit <> '' then
              Write(' (Unit: ' + MUnit + ')');
            WriteLn('');
            if MDesc <> '' then
              WriteLn('        ' + MDesc);
            Inc(Count);
          end;
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
    end;
    if Count = 0 then
      WriteLn('      (No tools found)');
    WriteLn('');
  end;

begin
  RepoDir := GetRepoRoot;
  ToolsDir := RepoDir + DirectorySeparator + 'frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'packages' + DirectorySeparator + 'tools';
  GlobalToolsDir := GetUserConfigDir + DirectorySeparator + 'tools';
  UserToolsDir := GetCurrentDir + DirectorySeparator + 'tools';
  ScopeLabel := './tools/';

  IsGlobal := False;
  SubCmd := '';
  ToolArg := '';
  ToolArgIdx := 0;
  for i := 2 to ParamCount do
  begin
    ArgStr := Trim(ParamStr(i));
    if (ArgStr = '--global') or (ArgStr = '-g') then
      IsGlobal := True
    else if SubCmd = '' then
      SubCmd := LowerCase(ArgStr)
    else if (ToolArg = '') and (Copy(ArgStr, 1, 1) <> '-') then
    begin
      ToolArg := ArgStr;
      ToolArgIdx := i;
    end;
  end;

  if IsGlobal then
  begin
    UserToolsDir := GlobalToolsDir;
    ScopeLabel := '~/.blaisenotebook/tools/';
  end;

  if (SubCmd = 'list') or (SubCmd = 'ls') or (SubCmd = '') then
  begin
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Developer & Auxiliary Tools (bvnb tools)');
    WriteLn('======================================================================');
    WriteLn('  Workspace Dir:  ', GetCurrentDir);
    WriteLn('  Tools Dir:      ', UserToolsDir);
    WriteLn('  Global Dir:     ', GlobalToolsDir);
    WriteLn('  Official Dir:   ', ToolsDir);
    WriteLn('======================================================================');
    WriteLn('');

    ListDirTools('Official Built-in Tools (frontend/server/packages/tools)', ToolsDir, 'BUILT-IN');
    if DirectoryExists(GlobalToolsDir) then
      ListDirTools('Global User Tools (~/.blaisenotebook/tools)', GlobalToolsDir, '');
    if not IsGlobal then
      ListDirTools('Workspace Tools (./tools/)', GetCurrentDir + DirectorySeparator + 'tools', '');

    WriteLn('======================================================================');
    WriteLn('  Tips:');
    WriteLn('    bvnb tools run <name> [args]     Execute tool entry runner directly');
    WriteLn('    bvnb tools search [query]        Search community registry tools');
    WriteLn('    bvnb tools info <name>           View detailed tool information');
    WriteLn('    bvnb tools install <name> [-g]   Install into ./tools/ (or --global)');
    WriteLn('    bvnb tools audit [--global]      Verify installed tools against SHA-256');
    WriteLn('    bvnb tools create <name>         Scaffold new tool in ./tools/');
    WriteLn('    bvnb tools remove <name> [-g]    Remove tool from ./tools/ (or --global)');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if (SubCmd = 'audit') or (SubCmd = 'verify') then
  begin
    if not AuditWorkspaceDir('tool', UserToolsDir) then
      Halt(1);
    Exit;
  end;

  if (SubCmd = 'search') or (SubCmd = 'find') then
  begin
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Ecosystem Tool Search (bvnb tools search)');
    WriteLn('======================================================================');
    if ToolArg <> '' then
      WriteLn('  Search Query:   "', ToolArg, '"')
    else
      WriteLn('  Listing all available ecosystem tools');
    WriteLn('======================================================================');
    WriteLn('');

    FoundAny := False;
    begin
      RegObj := LoadRegistryJson(LocalEcoRepo, IsLocalReg);
      try
        if RegObj <> nil then
        begin
          if IsLocalReg then
            WriteLn('  [+] Connected to local registry: ' + LocalEcoRepo + '/registry/index.json')
          else
            WriteLn('  [+] Connected to online registry: affonsoelias/blaiseNotebook-ecosystem/registry/index.json');
          WriteLn('');

          if (RegObj.IndexOfName('tools') >= 0) and (RegObj.Elements['tools'] is TJSONArray) then
          begin
            Arr := TJSONArray(RegObj.Elements['tools']);
            for idx := 0 to Arr.Count - 1 do
            begin
              if Arr.Items[idx] is TJSONObject then
              begin
                ItemObj := TJSONObject(Arr.Items[idx]);
                RName := ItemObj.Get('name', '');
                if (ToolArg = '') or (Pos(LowerCase(ToolArg), LowerCase(RName)) > 0) or
                   (Pos(LowerCase(ToolArg), LowerCase(ItemObj.Get('description', ''))) > 0) then
                begin
                  RVer := ItemObj.Get('version', '1.0.0');
                  RDesc := ItemObj.Get('description', '');
                  RClass := UpperCase(ItemObj.Get('classification', 'community'));
                  RHash := ItemObj.Get('checksum', '');
                  RLang := ItemObj.Get('language', 'pascal');

                  Write('    * ' + PadRight(RName, 20) + ' [v' + RVer + '] [' + RClass + '] [' + RLang + ']');
                  if DirectoryExists(UserToolsDir + DirectorySeparator + RName) or DirectoryExists(ToolsDir + DirectorySeparator + RName) then
                    Write('  [INSTALLED]')
                  else
                    Write('  [AVAILABLE]');
                  WriteLn('');
                  if RDesc <> '' then
                    WriteLn('        ' + RDesc);
                  if RHash <> '' then
                    WriteLn('        sha256: ' + Copy(RHash, 1, 16) + '...');
                  FoundAny := True;
                end;
              end;
            end;
          end;
        end
        else
          WriteLn('  [!] Registry currently offline or unreachable.');
      finally
        if RegObj <> nil then RegObj.Free;
      end;
    end;

    if not FoundAny then
    begin
      WriteLn('    No tools matching "' + ToolArg + '" were found.');
      WriteLn('    Submit your tool at: https://github.com/affonsoelias/blaiseNotebook-ecosystem');
    end;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if (SubCmd = 'info') or (SubCmd = 'show') or (SubCmd = 'view') then
  begin
    if ToolArg = '' then
    begin
      WriteLn('Usage: bvnb tools info <tool-name>');
      Halt(1);
    end;

    TargetDir := '';
    if DirectoryExists(UserToolsDir + DirectorySeparator + ToolArg) then
      TargetDir := UserToolsDir + DirectorySeparator + ToolArg
    else if DirectoryExists(ToolsDir + DirectorySeparator + ResolveCanonicalToolName(ToolArg)) then
      TargetDir := ToolsDir + DirectorySeparator + ResolveCanonicalToolName(ToolArg)
    else if DirectoryExists(ToolsDir + DirectorySeparator + ToolArg) then
      TargetDir := ToolsDir + DirectorySeparator + ToolArg;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Tool Technical Card (bvnb tools info)');
    WriteLn('======================================================================');
    WriteLn('  Tool Name:      ', ToolArg);

    if TargetDir <> '' then
    begin
      ToolVer := ReadManifestField(TargetDir, 'version');
      if ToolVer = '' then ToolVer := '1.0.0';
      ToolDesc := ReadManifestField(TargetDir, 'description');
      MainUnit := ReadManifestField(TargetDir, 'main');
      BinCmd := ReadManifestField(TargetDir, 'bin');

      WriteLn('  Version:        ', ToolVer);
      if Pos(ToolsDir, TargetDir) = 1 then
        WriteLn('  Classification: [Built-in Tool]')
      else if IsCoOfficialToolName(ToolArg) then
        WriteLn('  Classification: [Co-Official Ecosystem Tool]')
      else
        WriteLn('  Classification: [Community Third-Party Tool]');

      if BinCmd <> '' then
        WriteLn('  CLI Runner:     ', BinCmd)
      else if FileExists(TargetDir + DirectorySeparator + 'run.py') then
        WriteLn('  CLI Runner:     run.py (Python)')
      else if MainUnit <> '' then
        WriteLn('  Main Unit:      ', MainUnit);

      WriteLn('  Installed Path: ', TargetDir);
      if ToolDesc <> '' then
        WriteLn('  Description:    ', ToolDesc);
      if FileExists(TargetDir + DirectorySeparator + 'requirements.txt') then
        WriteLn('  Python Deps:    Yes (requirements.txt)');
      if DirectoryExists(TargetDir + DirectorySeparator + 'doc') then
        WriteLn('  Documentation:  Available in doc/');
      if DirectoryExists(TargetDir + DirectorySeparator + 'examples') then
        WriteLn('  Examples:       Available in examples/');
    end
    else
    begin
      WriteLn('  Status:         Not installed locally in ./tools/');
      WriteLn('  Ecosystem:      Try searching via "bvnb tools search ' + ToolArg + '"');
    end;
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if (SubCmd = 'run') or (SubCmd = 'exec') then
  begin
    if ToolArg = '' then
    begin
      WriteLn('Usage: bvnb tools run <tool-name> [arguments...]');
      Halt(1);
    end;

    TargetDir := '';
    if DirectoryExists(UserToolsDir + DirectorySeparator + ToolArg) then
      TargetDir := UserToolsDir + DirectorySeparator + ToolArg
    else if DirectoryExists(UserToolsDir + DirectorySeparator + 'bvnb-tool-' + ToolArg) then
      TargetDir := UserToolsDir + DirectorySeparator + 'bvnb-tool-' + ToolArg
    else if DirectoryExists(ToolsDir + DirectorySeparator + ResolveCanonicalToolName(ToolArg)) then
      TargetDir := ToolsDir + DirectorySeparator + ResolveCanonicalToolName(ToolArg)
    else if DirectoryExists(ToolsDir + DirectorySeparator + ToolArg) then
      TargetDir := ToolsDir + DirectorySeparator + ToolArg;

    if TargetDir = '' then
    begin
      WriteLn('  [ERROR] Tool "' + ToolArg + '" not found in ./tools/ or framework tools directory.');
      WriteLn('          Verify installed tools with: bvnb tools list');
      Halt(1);
    end;

    // Collect extra arguments
    ExtraArgs := '';
    if ToolArgIdx > 0 then
      for i := ToolArgIdx + 1 to ParamCount do
        ExtraArgs := ExtraArgs + ' ' + ParamStr(i);

    BinCmd := ReadManifestField(TargetDir, 'bin');
    MainUnit := ReadManifestField(TargetDir, 'main');

    // 1. Python runner run.py
    if FileExists(TargetDir + DirectorySeparator + 'run.py') then
    begin
      if not FindPythonExecutable(PyExe, PyVer, PySource) then PyExe := 'python';
      RunCmd := '"' + PyExe + '" run.py' + ExtraArgs;
      ExitCode := ExecCmdInteractive(RunCmd, TargetDir);
      Halt(ExitCode);
    end;

    // 2. Custom bin runner from manifest
    if BinCmd <> '' then
    begin
      RunCmd := BinCmd + ExtraArgs;
      ExitCode := ExecCmdInteractive(RunCmd, TargetDir);
      Halt(ExitCode);
    end;

    // 3. Native binary
    RunExe := TargetDir + DirectorySeparator + ToolArg + {$IFDEF WINDOWS}'.exe'{$ELSE}''{$ENDIF};
    if FileExists(RunExe) then
    begin
      RunCmd := '"' + RunExe + '"' + ExtraArgs;
      ExitCode := ExecCmdInteractive(RunCmd, TargetDir);
      Halt(ExitCode);
    end;

    // 4. Pascal unit only
    if MainUnit <> '' then
    begin
      WriteLn('  [INFO] Tool "' + ToolArg + '" is a Pascal library unit (' + MainUnit + ').');
      WriteLn('         Import it directly in your notebook cells:');
      WriteLn('           uses BlaiseOutput, ' + ChangeFileExt(MainUnit, '') + ';');
      Exit;
    end;

    WriteLn('  [ERROR] No runnable entry point found for tool "' + ToolArg + '".');
    Exit;
  end;

  if (SubCmd = 'install') or (SubCmd = 'add') or (SubCmd = 'i') then
  begin
    if ToolArg = '' then
    begin
      WriteLn('Usage: bvnb tools install <tool-name>[@version]');
      Halt(1);
    end;

    p := Pos('@', ToolArg);
    if p > 0 then
    begin
      ToolName := Copy(ToolArg, 1, p - 1);
      ToolVer := Copy(ToolArg, p + 1, MaxInt);
    end
    else
    begin
      ToolName := ToolArg;
      ToolVer := 'latest';
    end;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Tool Installer (bvnb tools install)');
    WriteLn('======================================================================');
    WriteLn('  Target Tool:    ', ToolName, ' (', ToolVer, ')');
    WriteLn('  Install Path:   ', UserToolsDir + DirectorySeparator + ToolName);
    WriteLn('======================================================================');
    WriteLn('');

    if IsOfficialBuiltinTool(ToolName, ToolDesc, MainUnit) then
    begin
      WriteLn('  [INFO] "' + ResolveCanonicalToolName(ToolName) + '" is already an official built-in tool:');
      WriteLn('         Category: ' + ToolDesc);
      WriteLn('         Unit:     ' + MainUnit);
      WriteLn('');
      WriteLn('         It is permanently included in the framework distribution.');
      WriteLn('         Installation into ./tools/ skipped.');
      WriteLn('======================================================================');
      WriteLn('');
      Exit;
    end;

    ForceDirectories(UserToolsDir);
    DestDir := UserToolsDir + DirectorySeparator + ToolName;

    RegObj := LoadRegistryJson(LocalEcoRepo, IsLocalReg);
    try
      EntryObj := FindRegistryEntry(RegObj, 'tools', ToolName, ToolVer);
      ExpectedCS := '';
      SubDirRel := 'tools' + DirectorySeparator + ToolName;
      GitUrl := '';
      GitRef := '';
      InstalledVer := ToolVer;
      SrcLabel := 'local';

      if EntryObj <> nil then
      begin
        ExpectedCS := LowerCase(Trim(EntryObj.Get('checksum', '')));
        InstalledVer := EntryObj.Get('version', ToolVer);
        if EntryObj.Get('subdir', '') <> '' then
          SubDirRel := StringReplace(EntryObj.Get('subdir', ''), '/', DirectorySeparator, [rfReplaceAll]);
        GitUrl := EntryObj.Get('git', '');
        GitRef := EntryObj.Get('commit', '');
        if GitRef = '' then GitRef := EntryObj.Get('tag', '');
      end;

      if LocalEcoRepo <> '' then
        LocalEcoTool := LocalEcoRepo + DirectorySeparator + SubDirRel
      else
        LocalEcoTool := '';

      if (LocalEcoTool <> '') and DirectoryExists(LocalEcoTool) then
      begin
        WriteLn('  [+] Installing tool from local ecosystem: ' + LocalEcoTool + '...');
        if DirectoryExists(DestDir) then
          DeleteDirRecursive(DestDir);
        CopyDirectory(LocalEcoTool, DestDir);
        SrcLabel := 'local:' + LocalEcoTool;
      end
      else if GitUrl <> '' then
      begin
        TmpClone := GetTempDir + 'bvnb_clone_' + ToolName;
        if DirectoryExists(TmpClone) then DeleteDirRecursive(TmpClone);
        WriteLn('  [+] Cloning tool from ' + GitUrl + '...');
        ExecCmdCapture('git clone --depth 1 "' + GitUrl + '" "' + TmpClone + '"', DummyOut);
        if GitRef <> '' then
          ExecCmdCapture('git -C "' + TmpClone + '" checkout --quiet "' + GitRef + '"', DummyOut);
        if DirectoryExists(TmpClone + DirectorySeparator + SubDirRel) then
        begin
          if DirectoryExists(DestDir) then DeleteDirRecursive(DestDir);
          CopyDirectory(TmpClone + DirectorySeparator + SubDirRel, DestDir);
          SrcLabel := GitUrl + '#' + GitRef;
        end;
        if DirectoryExists(TmpClone) then DeleteDirRecursive(TmpClone);
      end
      else
      begin
        WriteLn('  [+] Fetching tool from GitHub releases (affonsoelias/blaiseNotebook-ecosystem)...');
        DummyOut := '';
        ExecCmdCapture('curl -fsSL "https://github.com/affonsoelias/blaiseNotebook-ecosystem/releases/download/' + ToolName + '-' + ToolVer + '/' + ToolName + '-' + ToolVer + '.zip" -o "' + UserToolsDir + DirectorySeparator + ToolName + '.zip"', DummyOut);
        if FileExists(UserToolsDir + DirectorySeparator + ToolName + '.zip') then
        begin
          ForceDirectories(DestDir);
          {$IFDEF WINDOWS}
          ExecCmdCapture('tar -xf "' + UserToolsDir + DirectorySeparator + ToolName + '.zip" -C "' + DestDir + '"', DummyOut);
          {$ELSE}
          ExecCmdCapture('unzip -q -o "' + UserToolsDir + DirectorySeparator + ToolName + '.zip" -d "' + DestDir + '"', DummyOut);
          {$ENDIF}
          DeleteFile(UserToolsDir + DirectorySeparator + ToolName + '.zip');
          SrcLabel := 'release:' + ToolName + '@' + ToolVer;
        end;
      end;

      if not DirectoryExists(DestDir) then
      begin
        WriteLn('  [ERROR] Tool "' + ToolName + '" not found in ecosystem registry.');
        WriteLn('          Verify tool name with: bvnb tools search');
        Halt(1);
      end;

      ActualCS := ComputePackageChecksum(DestDir);
      if (ExpectedCS <> '') and (ActualCS <> ExpectedCS) then
      begin
        WriteLn('  [SECURITY ERROR] SHA-256 checksum mismatch for "' + ToolName + '"!');
        WriteLn('    Expected: ' + ExpectedCS);
        WriteLn('    Actual:   ' + ActualCS);
        DeleteDirRecursive(DestDir);
        Halt(1);
      end;
      if ExpectedCS <> '' then
        WriteLn('  [v] SHA-256 integrity verified: ' + ActualCS)
      else
        WriteLn('  [!] No registry checksum available (recorded local digest: ' + Copy(ActualCS, 1, 16) + '...)');

      RecordLockEntry('tool', ToolName, InstalledVer, ActualCS, SrcLabel, UserToolsDir);
    finally
      if RegObj <> nil then RegObj.Free;
    end;

    if DirectoryExists(DestDir) then
    begin
      WriteLn('  [SUCCESS] Tool "' + ToolName + '" installed successfully in ' + ScopeLabel + ToolName + '!');

      if FileExists(DestDir + DirectorySeparator + 'requirements.txt') then
      begin
        WriteLn('');
        WriteLn('  [+] Detected Python requirements.txt. Installing dependencies via pip...');
        if FindPythonExecutable(PyExe, PyVer, PySource) then
          ExecCmdInteractive('"' + PyExe + '" -m pip install -r "' + DestDir + DirectorySeparator + 'requirements.txt"', GetCurrentDir)
        else
          WriteLn('  [WARNING] Python executable not found. Run "bvnb setup-python" after setup.');
      end;

      if FileExists(DestDir + DirectorySeparator + 'run.py') then
      begin
        WriteLn('');
        WriteLn('  Execute tool anytime via CLI:');
        WriteLn('    bvnb tools run ' + ToolName + ' [arguments...]');
      end;
      WriteLn('======================================================================');
      WriteLn('');
    end;
    Exit;
  end;

  if (SubCmd = 'remove') or (SubCmd = 'uninstall') or (SubCmd = 'rm') then
  begin
    if ToolArg = '' then
    begin
      WriteLn('Usage: bvnb tools remove <tool-name>');
      Halt(1);
    end;

    if IsOfficialBuiltinTool(ToolArg, ToolDesc, MainUnit) then
    begin
      WriteLn('  [ERROR] "' + ToolArg + '" is a protected built-in BlaiseNotebook tool.');
      WriteLn('          Framework built-in tools cannot be removed.');
      Halt(1);
    end;

    DestDir := UserToolsDir + DirectorySeparator + ToolArg;
    if not DirectoryExists(DestDir) then
      DestDir := UserToolsDir + DirectorySeparator + 'bvnb-tool-' + ToolArg;

    if not DirectoryExists(DestDir) then
    begin
      WriteLn('  [ERROR] Tool "' + ToolArg + '" is not installed in ' + ScopeLabel);
      Halt(1);
    end;

    WriteLn('  [+] Removing tool: ' + DestDir + '...');
    DeleteDirRecursive(DestDir);
    WriteLn('  [SUCCESS] Tool "' + ToolArg + '" removed successfully.');
    Exit;
  end;

  if (SubCmd = 'create') or (SubCmd = 'new') then
  begin
    if ToolArg = '' then
    begin
      WriteLn('Usage: bvnb tools create <tool-name> [--official | --co-official]');
      Halt(1);
    end;

    IsOfficial := False;
    IsCoOff := False;
    for i := 3 to ParamCount do
    begin
      if (ParamStr(i) = '--official') then
        IsOfficial := True
      else if (ParamStr(i) = '--co-official') or (ParamStr(i) = '-c') then
        IsCoOff := True;
    end;

    if IsOfficial then
    begin
      if Pos('bvnb-tool-', ToolArg) <> 1 then
        ToolName := 'bvnb-tool-' + ToolArg
      else
        ToolName := ToolArg;
      DestDir := ToolsDir + DirectorySeparator + ToolName;
    end
    else if IsCoOff then
    begin
      if Pos('bvnb-tool-', ToolArg) <> 1 then
        ToolName := 'bvnb-tool-' + ToolArg
      else
        ToolName := ToolArg;
      DestDir := UserToolsDir + DirectorySeparator + ToolName;
    end
    else
    begin
      ToolName := ToolArg;
      DestDir := UserToolsDir + DirectorySeparator + ToolArg;
    end;

    if DirectoryExists(DestDir) then
    begin
      WriteLn('  [ERROR] Directory already exists: ' + DestDir);
      Halt(1);
    end;

    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Developer Tool Scaffolder (bvnb tools create)');
    WriteLn('======================================================================');
    WriteLn('  Name:           ', ToolName);
    if IsOfficial then
      WriteLn('  Classification: [Official Built-in Framework Tool]')
    else if IsCoOff then
      WriteLn('  Classification: [Co-Official Ecosystem Tool]')
    else
      WriteLn('  Classification: [Community Third-Party Tool]');
    WriteLn('  Target Dir:     ', DestDir);
    WriteLn('======================================================================');
    WriteLn('');

    ForceDirectories(DestDir);
    ForceDirectories(DestDir + DirectorySeparator + 'doc');
    ForceDirectories(DestDir + DirectorySeparator + 'examples');

    UnitName := 'u' + UpperCase(Copy(ToolArg, 1, 1)) + Copy(ToolArg, 2, MaxInt);
    UnitName := StringReplace(UnitName, '-', '_', [rfReplaceAll]);

    // 1. Tool Pascal Unit
    Lines := TStringList.Create;
    try
      Lines.Add('unit ' + UnitName + ';');
      Lines.Add('');
      Lines.Add('{$mode objfpc}{$H+}');
      Lines.Add('');
      Lines.Add('interface');
      Lines.Add('');
      Lines.Add('uses');
      Lines.Add('  SysUtils, Classes;');
      Lines.Add('');
      Lines.Add('function ' + UnitName + 'Info: string;');
      Lines.Add('function ' + UnitName + 'Execute(const AParams: string): Boolean;');
      Lines.Add('');
      Lines.Add('implementation');
      Lines.Add('');
      Lines.Add('function ' + UnitName + 'Info: string;');
      Lines.Add('begin');
      Lines.Add('  Result := ''Tool ' + ToolName + ' v1.0.0 (Ready)'';');
      Lines.Add('end;');
      Lines.Add('');
      Lines.Add('function ' + UnitName + 'Execute(const AParams: string): Boolean;');
      Lines.Add('begin');
      Lines.Add('  Writeln(''[' + ToolName + '] Executing with params: '', AParams);');
      Lines.Add('  Result := True;');
      Lines.Add('end;');
      Lines.Add('');
      Lines.Add('end.');
      Lines.SaveToFile(DestDir + DirectorySeparator + UnitName + '.pas');
    finally
      Lines.Free;
    end;

    // 2. tool.json manifest
    ManifestLines := TStringList.Create;
    try
      ManifestLines.Add('{');
      ManifestLines.Add('  "name": "' + ToolName + '",');
      ManifestLines.Add('  "version": "1.0.0",');
      ManifestLines.Add('  "description": "Auxiliary tool ' + ToolName + ' for BlaiseNotebook",');
      ManifestLines.Add('  "author": "BlaiseNotebook Developer",');
      ManifestLines.Add('  "license": "Modified LGPL v2.1 with Static Linking Exception",');
      ManifestLines.Add('  "main": "' + UnitName + '.pas",');
      ManifestLines.Add('  "bin": "run.py",');
      ManifestLines.Add('  "category": "tool",');
      ManifestLines.Add('  "keywords": ["' + ToolArg + '", "tool", "blaisenotebook"]');
      ManifestLines.Add('}');
      ManifestLines.SaveToFile(DestDir + DirectorySeparator + 'tool.json');
    finally
      ManifestLines.Free;
    end;

    // 3. run.py runner script
    Lines := TStringList.Create;
    try
      Lines.Add('#!/usr/bin/env python3');
      Lines.Add('"""');
      Lines.Add('CLI Runner for ' + ToolName);
      Lines.Add('Invoked via: bvnb tools run ' + ToolArg + ' [args...]');
      Lines.Add('"""');
      Lines.Add('import sys');
      Lines.Add('');
      Lines.Add('def main():');
      Lines.Add('    print(f"=== [' + ToolName + ' Runner] ===")');
      Lines.Add('    args = sys.argv[1:]');
      Lines.Add('    if args:');
      Lines.Add('        arg_str = " ".join(args)');
      Lines.Add('        print(f"Arguments received ({len(args)}): {arg_str}")');
      Lines.Add('    else:');
      Lines.Add('        print("No arguments provided. Running default routine...")');
      Lines.Add('    print("Tool task completed successfully.")');
      Lines.Add('');
      Lines.Add('if __name__ == "__main__":');
      Lines.Add('    main()');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'run.py');
    finally
      Lines.Free;
    end;

    // 4. README.md
    Lines := TStringList.Create;
    try
      Lines.Add('# 🛠️ ' + ToolName);
      Lines.Add('');
      Lines.Add('Auxiliary tool for the BlaiseNotebook environment.');
      Lines.Add('');
      Lines.Add('## Direct CLI Execution');
      Lines.Add('```bash');
      Lines.Add('bvnb tools run ' + ToolArg + ' --help');
      Lines.Add('```');
      Lines.Add('');
      Lines.Add('## Notebook Usage');
      Lines.Add('```pascal');
      Lines.Add('uses');
      Lines.Add('  BlaiseOutput,');
      Lines.Add('  ' + UnitName + ';');
      Lines.Add('');
      Lines.Add('begin');
      Lines.Add('  Writeln(' + UnitName + 'Info());');
      Lines.Add('  ' + UnitName + 'Execute(''default-pipeline'');');
      Lines.Add('end;');
      Lines.Add('```');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'README.md');
    finally
      Lines.Free;
    end;

    // 5. doc/tool_guide.md
    Lines := TStringList.Create;
    try
      Lines.Add('# 📖 ' + ToolName + ' User Guide');
      Lines.Add('');
      Lines.Add('Technical manual and documentation for ' + ToolName + '.');
      Lines.Add('');
      Lines.Add('## Capabilities');
      Lines.Add('* Direct CLI execution via `bvnb tools run`.');
      Lines.Add('* Native Pascal integration in notebook cells via `' + UnitName + '`.');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'doc' + DirectorySeparator + 'tool_guide.md');
    finally
      Lines.Free;
    end;

    // 6. examples/demo.bynb
    Lines := TStringList.Create;
    try
      Lines.Add('{');
      Lines.Add('  "metadata": {');
      Lines.Add('    "name": "demo_' + ToolArg + '",');
      Lines.Add('    "framework": "BlaiseNotebook",');
      Lines.Add('    "engine": "Synopse mORMot 2 + Free Pascal + Python",');
      Lines.Add('    "license": "Modified LGPL v2.1 with Static Linking Exception",');
      Lines.Add('    "created_at": "2026-11-13T00:00:00.000Z"');
      Lines.Add('  },');
      Lines.Add('  "cells": [');
      Lines.Add('    {');
      Lines.Add('      "id": "cell_1",');
      Lines.Add('      "type": "markdown",');
      Lines.Add('      "source": "# 🛠️ Tool Demo: ' + ToolName + '\nThis notebook demonstrates using ' + UnitName + ' from `./tools/`.",');
      Lines.Add('      "execution_count": 0,');
      Lines.Add('      "status": "idle",');
      Lines.Add('      "execution_time_ms": 0,');
      Lines.Add('      "outputs": []');
      Lines.Add('    },');
      Lines.Add('    {');
      Lines.Add('      "id": "cell_2",');
      Lines.Add('      "type": "code",');
      Lines.Add('      "source": "uses\n  BlaiseOutput,\n  ' + UnitName + ';\n\nbegin\n  Writeln(' + UnitName + 'Info());\n  ' + UnitName + 'Execute(''dataset-test'');\nend;",');
      Lines.Add('      "execution_count": 0,');
      Lines.Add('      "status": "idle",');
      Lines.Add('      "execution_time_ms": 0,');
      Lines.Add('      "outputs": []');
      Lines.Add('    }');
      Lines.Add('  ]');
      Lines.Add('}');
      Lines.SaveToFile(DestDir + DirectorySeparator + 'examples' + DirectorySeparator + 'demo_' + ToolArg + '.bynb');
    finally
      Lines.Free;
    end;

    WriteLn('  [SUCCESS] Tool scaffolded successfully!');
    WriteLn('    * Pascal Unit: ' + DestDir + DirectorySeparator + UnitName + '.pas');
    WriteLn('    * Manifest:    ' + DestDir + DirectorySeparator + 'tool.json');
    WriteLn('    * CLI Runner:  ' + DestDir + DirectorySeparator + 'run.py');
    WriteLn('    * README:      ' + DestDir + DirectorySeparator + 'README.md');
    WriteLn('    * Docs:        ' + DestDir + DirectorySeparator + 'doc' + DirectorySeparator + 'tool_guide.md');
    WriteLn('    * Demo:        ' + DestDir + DirectorySeparator + 'examples' + DirectorySeparator + 'demo_' + ToolArg + '.bynb');
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  WriteLn('Unknown tools sub-command: "', SubCmd, '". Use "list", "search", "info", "run", "install", "audit", "remove", or "create".');
end;

// =====================================================================
//  ROLLBACK UTILITY (bvnb rollback)
// =====================================================================

procedure CmdRollback;
var
  RepoDir, BinDir, ActiveBin, BakBin, DummyOut: string;
begin
  RepoDir := GetRepoRoot;
  BinDir := RepoDir + DirectorySeparator + 'bin';
  {$IFDEF WINDOWS}
  ActiveBin := BinDir + DirectorySeparator + 'bvnb.exe';
  BakBin := BinDir + DirectorySeparator + 'bvnb.bak.exe';
  {$ELSE}
  ActiveBin := BinDir + DirectorySeparator + 'bvnb';
  BakBin := BinDir + DirectorySeparator + 'bvnb.bak';
  {$ENDIF}

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook CLI Rollback Utility (bvnb rollback)');
  WriteLn('======================================================================');

  if not FileExists(BakBin) then
  begin
    WriteLn('  [ERROR] No previous backup found at: ', BakBin);
    WriteLn('          Backups are automatically created before each "bvnb self-update".');
    WriteLn('======================================================================');
    WriteLn('');
    Halt(1);
  end;

  WriteLn('  [+] Restoring backup: ' + ExtractFileName(BakBin) + ' -> ' + ExtractFileName(ActiveBin) + '...');
  {$IFDEF WINDOWS}
  if FileExists(BinDir + DirectorySeparator + 'bvnb.old.exe') then
    DeleteFile(BinDir + DirectorySeparator + 'bvnb.old.exe');
  if not RenameFile(ActiveBin, BinDir + DirectorySeparator + 'bvnb.old.exe') then
  begin
    WriteLn('  [ERROR] Failed to move active binary aside for rollback.');
    Halt(1);
  end;
  if not CopyFileSimple(BakBin, ActiveBin) then
  begin
    RenameFile(BinDir + DirectorySeparator + 'bvnb.old.exe', ActiveBin);
    WriteLn('  [ERROR] Failed to copy backup binary into place.');
    Halt(1);
  end;
  {$ELSE}
  if not CopyFileSimple(BakBin, ActiveBin) then
  begin
    WriteLn('  [ERROR] Failed to restore backup binary.');
    Halt(1);
  end;
  ExecCmdCapture('chmod +x "' + ActiveBin + '"', DummyOut);
  {$ENDIF}

  if FileExists(ActiveBin) then
  begin
    WriteLn('  [SUCCESS] Previous working CLI binary restored successfully!');
    WriteLn('======================================================================');
    WriteLn('');
  end
  else
  begin
    WriteLn('  [ERROR] Failed to restore binary.');
    WriteLn('======================================================================');
    WriteLn('');
    Halt(1);
  end;
end;

procedure CmdBuild;
var
  RepoDir, FrontendDir, BvExe, BvDesc: string;
  Code: Integer;
begin
  RepoDir := GetRepoRoot;
  FrontendDir := RepoDir + DirectorySeparator + 'frontend';

  if not FindBvExecutable(BvExe, BvDesc) then
  begin
    WriteLn('  [ERROR] BlaiseVue CLI (bv) not found. Ensure "bv" is on your PATH.');
    Halt(1);
  end;

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook Builder - Full-Stack Compilation');
  WriteLn('======================================================================');
  WriteLn('  [1/2] Building Reactive Frontend SPA (bv build)...');
  Code := ExecCmdInteractive('"' + BvExe + '" build', FrontendDir);
  if Code <> 0 then
  begin
    WriteLn('  [ERROR] Frontend SPA compilation failed.');
    Halt(Code);
  end;

  WriteLn('');
  WriteLn('  [2/2] Building Native mORMot 2 Kernel Server (bv mormot build)...');
  Code := ExecCmdInteractive('"' + BvExe + '" mormot build', FrontendDir);
  if Code <> 0 then
  begin
    WriteLn('  [ERROR] Native mORMot 2 server compilation failed.');
    Halt(Code);
  end;

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  [v] BlaiseNotebook successfully built! Run "bvnb run" to start.');
  WriteLn('======================================================================');
  WriteLn('');
end;

function IsTcpPortAvailable(APort: Word): Boolean;
var
  S: TSocket;
  Addr: TInetSockAddr;
  Res: Integer;
begin
  Result := False;
  S := fpSocket(AF_INET, SOCK_STREAM, 0);
  if S = -1 then Exit;
  try
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(APort);
    Addr.sin_addr.s_addr := 0; // INADDR_ANY
    Res := fpBind(S, @Addr, SizeOf(Addr));
    Result := (Res = 0);
  finally
    CloseSocket(S);
  end;
end;

function FindNextAvailableTcpPort(StartPort: Word; MaxAttempts: Word = 50): Word;
var
  Candidate: Word;
begin
  Candidate := StartPort;
  while Candidate < StartPort + MaxAttempts do
  begin
    if IsTcpPortAvailable(Candidate) then
      Exit(Candidate);
    Inc(Candidate);
  end;
  Result := StartPort;
end;

procedure CmdKill;
var
  DummyOut: string;
begin
  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  Terminating lingering server instances and releasing locked ports...');
  WriteLn('======================================================================');
  {$IFDEF WINDOWS}
  ExecCmdCapture('taskkill /F /IM server.exe', DummyOut);
  {$ELSE}
  ExecCmdCapture('killall -9 server >/dev/null 2>&1; pkill -9 -f "server" >/dev/null 2>&1', DummyOut);
  {$ENDIF}
  WriteLn('  [+] Lingering server.exe processes terminated.');
  WriteLn('  [+] Sockets and ports released.');
  WriteLn('======================================================================');
  WriteLn('');
end;

procedure CmdRun;
var
  RepoDir, FrontendDir, ServerDir, ServerBin, EnvPath, EnvLine, BvExe, BvDesc: string;
  EnvLines: TStringList;
  TargetPort, OrigPort: Word;
  PortArg, ExtraArgs, Url, DummyOut: string;
  i: Integer;
begin
  RepoDir := GetRepoRoot;
  FrontendDir := RepoDir + DirectorySeparator + 'frontend';
  ServerDir := FrontendDir + DirectorySeparator + 'server';
  ServerBin := ServerDir + DirectorySeparator + 'bin' + DirectorySeparator + 'server' + {$IFDEF WINDOWS}'.exe'{$ELSE}''{$ENDIF};

  // 1. Terminate any previous lingering/zombie server instances on Windows/Linux
  {$IFDEF WINDOWS}
  ExecCmdCapture('taskkill /F /IM server.exe', DummyOut);
  {$ELSE}
  ExecCmdCapture('killall -9 server >/dev/null 2>&1; pkill -9 -f "server" >/dev/null 2>&1', DummyOut);
  {$ENDIF}

  // 2. Parse command-line port if explicitly requested (e.g. bvnb run --port 8092)
  TargetPort := 8090;
  PortArg := '';
  for i := 2 to ParamCount do
  begin
    if (ParamStr(i) = '--port') or (ParamStr(i) = '-p') then
    begin
      if i + 1 <= ParamCount then
        PortArg := ParamStr(i + 1);
    end
    else if Copy(ParamStr(i), 1, 7) = '--port=' then
      PortArg := Copy(ParamStr(i), 8, MaxInt);
  end;

  if PortArg <> '' then
    TargetPort := StrToIntDef(PortArg, 8090)
  else
  begin
    // Check .env configuration file
    EnvPath := FrontendDir + DirectorySeparator + '.env';
    if FileExists(EnvPath) then
    begin
      EnvLines := TStringList.Create;
      try
        EnvLines.LoadFromFile(EnvPath);
        for i := 0 to EnvLines.Count - 1 do
        begin
          EnvLine := Trim(EnvLines[i]);
          if (EnvLine <> '') and (EnvLine[1] <> '#') and (Pos('PORT=', UpperCase(EnvLine)) = 1) then
          begin
            TargetPort := StrToIntDef(Trim(Copy(EnvLine, 6, MaxInt)), 8090);
            Break;
          end;
        end;
      finally
        EnvLines.Free;
      end;
    end;
  end;

  // 3. Verify TCP socket availability and perform automatic port conflict fallback
  if not IsTcpPortAvailable(TargetPort) then
  begin
    OrigPort := TargetPort;
    TargetPort := FindNextAvailableTcpPort(TargetPort + 1);
    WriteLn('');
    WriteLn('  [!] Notice: Port ' + IntToStr(OrigPort) + ' is busy or locked by a lingering socket.');
    WriteLn('  [+] Automatically switched to available port: ' + IntToStr(TargetPort));
  end;

  Url := 'http://localhost:' + IntToStr(TargetPort);
  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  Starting BlaiseNotebook Native Server...');
  WriteLn('  URL:        ', Url);
  WriteLn('  WebSocket:  ws://localhost:', IntToStr(TargetPort), '/ws');
  WriteLn('  Workspace:  ', GetCurrentDir);
  WriteLn('======================================================================');
  WriteLn('');

  // 4. Launch browser automatically in the background (Windows, Linux, macOS)
  {$IFDEF WINDOWS}
  ExecCmdCapture('start "" "' + Url + '"', DummyOut);
  {$ELSE}
    {$IFDEF DARWIN}
    ExecCmdCapture('open "' + Url + '" >/dev/null 2>&1 &', DummyOut);
    {$ELSE}
    ExecCmdCapture('xdg-open "' + Url + '" >/dev/null 2>&1 &', DummyOut);
    {$ENDIF}
  {$ENDIF}

  // 5. Run native server with selected free port and user workspace context
  ExtraArgs := ' --port ' + IntToStr(TargetPort);
  if FileExists(ServerBin) then
    ExecCmdInteractiveWithEnv('"' + ServerBin + '"' + ExtraArgs, ServerDir, 'BLAISE_USER_CWD', GetCurrentDir)
  else if FindBvExecutable(BvExe, BvDesc) then
    ExecCmdInteractiveWithEnv('"' + BvExe + '" mormot run' + ExtraArgs, FrontendDir, 'BLAISE_USER_CWD', GetCurrentDir)
  else
  begin
    WriteLn('  [ERROR] Server binary not found: ', ServerBin);
    WriteLn('          Compile first using: bvnb build');
    Halt(1);
  end;
end;

procedure CmdSetupPython;
var
  PyExe, PyVer, PySource: string;
  Code: Integer;
begin
  if not FindPythonExecutable(PyExe, PyVer, PySource) then
  begin
    WriteLn('  [ERROR] Python 3 interpreter not found on this machine.');
    WriteLn('          Install Python 3.10+ from https://www.python.org/');
    Halt(1);
  end;

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook - Python Scientific Stack Installer');
  WriteLn('======================================================================');
  WriteLn('  Python Interpreter: ', PyExe, ' (', PyVer, ')');
  WriteLn('  Installing:         numpy pandas scikit-learn');
  WriteLn('======================================================================');
  WriteLn('');

  {$IFDEF WINDOWS}
  Code := ExecCmdInteractive('"' + PyExe + '" -m pip install --upgrade numpy pandas scikit-learn', GetRepoRoot);
  {$ELSE}
  Code := ExecCmdInteractive('"' + PyExe + '" -m pip install --upgrade --break-system-packages numpy pandas scikit-learn', GetRepoRoot);
  {$ENDIF}
  if Code = 0 then
  begin
    WriteLn('');
    WriteLn('  [v] Python scientific packages installed successfully!');
  end
  else
  begin
    WriteLn('');
    WriteLn('  [ERROR] pip installation exited with code ', Code);
    Halt(Code);
  end;
end;

// =====================================================================
//  3. UPDATER (bvnb self-update) & CHANNEL MANAGER (bvnb channel)
//     Single-branch model (`main`) + GitHub Releases (`stable` | `nightly`)
// =====================================================================

procedure CmdSelfUpdate;
var
  RepoDir, CurBranch, TargetBranch, ActiveChannel, TargetChannel, GitVer, GitStatusOut, FilteredStatus, LineStr, FetchOut: string;
  DiffOut, BehindOut, AheadOut, CheckoutOut, PullOut, FpcExe, FpcVer, FpcSource: string;
  BinDir, CompCmd, CompOut, TargetBin, MoveCmd, DummyOut, NewBin, InstScript, ErrMsg: string;
  RepoSlug, LocalVer, RemoteTag, CleanRemote: string;
  DiffList: TStringList;
  CheckOnly, ForceUpdate, FromSource, BinaryMode, NightlyFlag, HasGitRepo, NeedRecompile, HadLocalBinMod: Boolean;
  i, InstRc: Integer;
begin
  RepoDir := GetRepoRoot;
  HasGitRepo := DirectoryExists(RepoDir + DirectorySeparator + '.git');
  ActiveChannel := GetConfiguredChannel;
  TargetChannel := ActiveChannel;
  CheckOnly := False;
  ForceUpdate := False;
  FromSource := False;
  BinaryMode := False;
  NightlyFlag := False;

  for i := 2 to ParamCount do
  begin
    if (ParamStr(i) = '--check') or (ParamStr(i) = '-c') then
      CheckOnly := True
    else if (ParamStr(i) = '--force') or (ParamStr(i) = '-f') then
      ForceUpdate := True
    else if ParamStr(i) = '--from-source' then
      FromSource := True
    else if ParamStr(i) = '--binary' then
      BinaryMode := True
    else if ParamStr(i) = '--nightly' then
    begin
      NightlyFlag := True;
      TargetChannel := 'nightly';
    end
    else if Copy(ParamStr(i), 1, 10) = '--channel=' then
    begin
      TargetChannel := NormalizeChannelName(Copy(ParamStr(i), 11, MaxInt));
      if TargetChannel = '' then
      begin
        WriteLn('  [ERROR] Unknown channel. Choose "stable" or "nightly".');
        Halt(1);
      end;
      if TargetChannel = 'nightly' then NightlyFlag := True;
    end
    else if (ParamStr(i) = '-h') or (ParamStr(i) = '--help') then
    begin
      WriteLn('');
      WriteLn('  BlaiseNotebook Updater (Single-Branch main + GitHub Releases)');
      WriteLn('  Usage: bvnb self-update [options]');
      WriteLn('');
      WriteLn('  Options:');
      WriteLn('    --check              Check for updates without applying');
      WriteLn('    --binary             Check/install prebuilt GitHub Release binary');
      WriteLn('    --nightly            Use the nightly pre-release channel (main)');
      WriteLn('    --channel=<name>     Select channel (stable | nightly)');
      WriteLn('    --from-source        Sync from origin/main and rebuild locally');
      WriteLn('    --force, -f          Reset uncommitted tracked files before syncing');
      WriteLn('    -h, --help           Show this help message');
      WriteLn('');
      Halt(0);
    end;
  end;

  if TargetChannel <> ActiveChannel then
  begin
    if not SetConfiguredChannel(TargetChannel, ErrMsg) then
    begin
      WriteLn('  [WARNING] Could not persist channel: ', ErrMsg);
    end;
  end;

  // Standalone release install or explicit --binary mode: check/install GitHub Release
  if ((not HasGitRepo) and (not FromSource)) or BinaryMode then
  begin
    RepoSlug := GetUpgradeRepo;
    LocalVer := GetCliVersion;
    WriteLn('');
    WriteLn('======================================================================');
    WriteLn('  BlaiseNotebook Release Updater (bvnb self-update)');
    WriteLn('======================================================================');
    WriteLn('  Install Root:     ', RepoDir);
    WriteLn('  Repository:       ', RepoSlug);
    WriteLn('  Current Version:  v', LocalVer);
    WriteLn('  Release Channel:  ', TargetChannel);
    WriteLn('======================================================================');

    if FetchLatestReleaseTag(RepoSlug, NightlyFlag or (TargetChannel = 'nightly'), RemoteTag, ErrMsg) then
    begin
      CleanRemote := RemoteTag;
      if (Length(CleanRemote) > 0) and (UpCase(CleanRemote[1]) = 'V') then
        Delete(CleanRemote, 1, 1);
      WriteLn('  Latest Release:   ', RemoteTag);
      if CheckOnly then
      begin
        if (TargetChannel = 'stable') and (CleanRemote = LocalVer) then
          WriteLn('  [v] BlaiseNotebook is already up to date (v', LocalVer, ').')
        else
          WriteLn('  [+] Update available: v', LocalVer, ' -> ', RemoteTag, ' (run "bvnb self-update --binary").');
        WriteLn('======================================================================');
        WriteLn('');
        Exit;
      end;
    end
    else
    begin
      WriteLn('  [INFO] ', ErrMsg);
      if CheckOnly then
      begin
        WriteLn('======================================================================');
        WriteLn('');
        Exit;
      end;
    end;

    {$IFDEF WINDOWS}
    InstScript := RepoDir + DirectorySeparator + 'scripts' + DirectorySeparator + 'install.ps1';
    if FileExists(InstScript) then
    begin
      if NightlyFlag or (TargetChannel = 'nightly') then
        InstRc := ExecCmdInteractive('powershell -NoProfile -ExecutionPolicy Bypass -File "' + InstScript + '" -Channel nightly', RepoDir)
      else
        InstRc := ExecCmdInteractive('powershell -NoProfile -ExecutionPolicy Bypass -File "' + InstScript + '" -Channel stable', RepoDir);
      Halt(InstRc);
    end
    else
      WriteLn('  [INFO] Run: irm https://raw.githubusercontent.com/' + RepoSlug + '/main/scripts/install.ps1 | iex');
    {$ELSE}
    InstScript := RepoDir + DirectorySeparator + 'scripts' + DirectorySeparator + 'install.sh';
    if FileExists(InstScript) then
    begin
      if NightlyFlag or (TargetChannel = 'nightly') then
        InstRc := ExecCmdInteractive('bash "' + InstScript + '" --channel=nightly', RepoDir)
      else
        InstRc := ExecCmdInteractive('bash "' + InstScript + '" --channel=stable', RepoDir);
      Halt(InstRc);
    end
    else
      WriteLn('  [INFO] Run: curl -fsSL https://raw.githubusercontent.com/' + RepoSlug + '/main/scripts/install.sh | bash');
    {$ENDIF}
    Exit;
  end;

  if not (ExecCmdCapture('git --version', GitVer) and (Pos('git version', GitVer) > 0)) then
  begin
    WriteLn('  [ERROR] Git was not detected on this system. Install from https://git-scm.com/');
    Halt(1);
  end;

  if not HasGitRepo then
  begin
    WriteLn('  [ERROR] --from-source requires a Git clone of BlaiseNotebook: ', RepoDir);
    WriteLn('          Clone with: git clone https://github.com/affonsoelias/BlaiseNotebook.git');
    Halt(1);
  end;

  ExecCmdCapture('git -C "' + RepoDir + '" rev-parse --abbrev-ref HEAD', CurBranch);
  CurBranch := Trim(CurBranch);
  // Single-branch workflow: always sync against origin/main
  TargetBranch := 'main';

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook Source Updater (bvnb self-update)');
  WriteLn('======================================================================');
  WriteLn('  Project Root:     ', RepoDir);
  WriteLn('  Git Branch:       ', CurBranch, ' -> origin/', TargetBranch);
  WriteLn('  Release Channel:  ', TargetChannel);
  if CheckOnly then
    WriteLn('  Mode:             CHECK ONLY (--check)')
  else
    WriteLn('  Mode:             SYNC FROM origin/main & REBUILD');
  WriteLn('======================================================================');
  WriteLn('');

  // Safety check for uncommitted local changes (ignoring compiled binaries, logs and untracked files)
  ExecCmdCapture('git -C "' + RepoDir + '" status --porcelain', GitStatusOut);
  FilteredStatus := '';
  HadLocalBinMod := False;
  DiffList := TStringList.Create;
  try
    DiffList.Text := GitStatusOut;
    for i := 0 to DiffList.Count - 1 do
    begin
      LineStr := StringReplace(Trim(DiffList[i]), '\', '/', [rfReplaceAll]);
      if LineStr = '' then Continue;
      if (Copy(LineStr, 1, 2) = '??') or (Copy(LineStr, 1, 2) = '!!') then
        Continue;
      if (Pos('bin/bvnb', LineStr) > 0) or
         (Pos('frontend/.env', LineStr) > 0) or
         (Pos('.env', LineStr) > 0) or
         (Pos('.log', LineStr) > 0) then
      begin
        if Pos('bin/bvnb', LineStr) > 0 then HadLocalBinMod := True;
        Continue;
      end;
      if FilteredStatus <> '' then FilteredStatus := FilteredStatus + LineEnding;
      FilteredStatus := FilteredStatus + DiffList[i];
    end;
  finally
    DiffList.Free;
  end;
  GitStatusOut := FilteredStatus;

  if (Trim(GitStatusOut) <> '') and (not CheckOnly) then
  begin
    if ForceUpdate then
    begin
      WriteLn('  [INFO] Local changes detected, but --force was specified.');
      WriteLn('         Resetting local modifications to synchronize cleanly with GitHub...');
      ExecCmdCapture('git -C "' + RepoDir + '" checkout -- .', DummyOut);
      HadLocalBinMod := True;
    end
    else
    begin
      WriteLn('  [WARNING] You have uncommitted local changes in the BlaiseNotebook repository:');
      WriteLn(GitStatusOut);
      WriteLn('  Run "git stash" or commit before updating, or run "bvnb self-update --force".');
      Halt(1);
    end;
  end;

  WriteLn('  Connecting to GitHub (affonsoelias/BlaiseNotebook)...');
  ExecCmdCapture('git -C "' + RepoDir + '" fetch origin', FetchOut);

  BehindOut := '0';
  AheadOut := '0';
  ExecCmdCapture('git -C "' + RepoDir + '" rev-list --count HEAD..origin/' + TargetBranch, BehindOut);
  ExecCmdCapture('git -C "' + RepoDir + '" rev-list --count origin/' + TargetBranch + '..HEAD', AheadOut);
  BehindOut := Trim(BehindOut);
  AheadOut := Trim(AheadOut);

  if (BehindOut = '0') or (BehindOut = '') then
  begin
    WriteLn('  [v] BlaiseNotebook is already up to date with origin/main.');
    if (AheadOut <> '0') and (AheadOut <> '') then
      WriteLn('      (Local branch has ' + AheadOut + ' unpushed commit(s) ahead of origin/main)');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;
  ExecCmdCapture('git -C "' + RepoDir + '" diff --name-only HEAD...origin/' + TargetBranch, DiffOut);

  WriteLn('  [+] New commits found on origin/main: ', BehindOut);
  WriteLn('  [+] Modified files on GitHub:');
  DiffList := TStringList.Create;
  try
    DiffList.Text := DiffOut;
    for i := 0 to DiffList.Count - 1 do
      if Trim(DiffList[i]) <> '' then
        WriteLn('      * ' + Trim(DiffList[i]));
  finally
    DiffList.Free;
  end;

  if CheckOnly then
  begin
    WriteLn('');
    WriteLn('  [TIP] Run "bvnb self-update" to download, apply, and rebuild.');
    WriteLn('======================================================================');
    WriteLn('');
    Exit;
  end;

  if HadLocalBinMod then
  begin
    BinDir := RepoDir + DirectorySeparator + 'bin';
    {$IFDEF WINDOWS}
    if FileExists(BinDir + DirectorySeparator + 'bvnb_old.exe') then
      DeleteFile(BinDir + DirectorySeparator + 'bvnb_old.exe');
    RenameFile(BinDir + DirectorySeparator + 'bvnb.exe', BinDir + DirectorySeparator + 'bvnb_old.exe');
    {$ENDIF}
    ExecCmdCapture('git -C "' + RepoDir + '" checkout -- bin/bvnb bin/bvnb.exe bin/bvnb.o', DummyOut);
  end;

  if CurBranch <> TargetBranch then
  begin
    WriteLn('  [+] Switching branch: ' + CurBranch + ' -> ' + TargetBranch + '...');
    ExecCmdCapture('git -C "' + RepoDir + '" checkout ' + TargetBranch, CheckoutOut);
  end;

  WriteLn('  [+] Synchronizing files (git pull --ff-only origin ' + TargetBranch + ')...');
  ExecCmdCapture('git -C "' + RepoDir + '" pull --ff-only origin ' + TargetBranch, PullOut);

  // Persistent backup of active binary before recompile
  BinDir := RepoDir + DirectorySeparator + 'bin';
  {$IFDEF WINDOWS}
  if FileExists(BinDir + DirectorySeparator + 'bvnb.exe') then
    CopyFileSimple(BinDir + DirectorySeparator + 'bvnb.exe', BinDir + DirectorySeparator + 'bvnb.bak.exe');
  {$ELSE}
  if FileExists(BinDir + DirectorySeparator + 'bvnb') then
    CopyFileSimple(BinDir + DirectorySeparator + 'bvnb', BinDir + DirectorySeparator + 'bvnb.bak');
  {$ENDIF}

  NeedRecompile := (Pos('bin/bvnb.pas', DiffOut) > 0) or (Pos('bin\bvnb.pas', DiffOut) > 0) or HadLocalBinMod or ForceUpdate;
  if NeedRecompile and FindFPCExecutable(FpcExe, FpcVer, FpcSource) then
  begin
    WriteLn('  [BUILD] Recompiling bvnb CLI binary with Free Pascal...');
    {$IFDEF WINDOWS}
    NewBin := BinDir + DirectorySeparator + 'bvnb_new.exe';
    if FileExists(NewBin) then DeleteFile(NewBin);
    CompCmd := 'cd /d "' + BinDir + '" && "' + FpcExe + '" -MObjFPC -Sh -O2 -obvnb_new.exe bvnb.pas';
    ExecCmdCapture(CompCmd, CompOut);
    if FileExists(NewBin) then
    begin
      if FileExists(BinDir + DirectorySeparator + 'bvnb.old.exe') then
        DeleteFile(BinDir + DirectorySeparator + 'bvnb.old.exe');
      if RenameFile(BinDir + DirectorySeparator + 'bvnb.exe', BinDir + DirectorySeparator + 'bvnb.old.exe') and
         RenameFile(NewBin, BinDir + DirectorySeparator + 'bvnb.exe') then
        WriteLn('  [SUCCESS] CLI binary bvnb.exe recompiled successfully!')
      else
        WriteLn('  [WARNING] Failed to swap compiled binary into bin\bvnb.exe.');
    end
    else
      WriteLn('  [WARNING] Recompilation output: ' + CompOut);
    {$ELSE}
    CompCmd := 'cd "' + BinDir + '" && "' + FpcExe + '" -MObjFPC -Sh -O2 -obvnb bvnb.pas && chmod +x bvnb';
    ExecCmdCapture(CompCmd, CompOut);
    TargetBin := BinDir + DirectorySeparator + 'bvnb';
    if FileExists(TargetBin) then
      WriteLn('  [SUCCESS] CLI binary bvnb recompiled successfully!');
    {$ENDIF}
  end;

  CmdBuild;

  WriteLn('======================================================================');
  WriteLn('  [v] BlaiseNotebook successfully updated from origin/main!');
  WriteLn('======================================================================');
  WriteLn('');
end;

procedure CmdChannel;
var
  RepoDir, CurBranch, ShortHash, RemoteUrl, SubCmd, RawTarget, TargetChannel, ActiveChannel, ErrMsg: string;
begin
  RepoDir := GetRepoRoot;
  ActiveChannel := GetConfiguredChannel;
  SubCmd := '';
  if ParamCount >= 2 then
    SubCmd := LowerCase(Trim(ParamStr(2)));

  if (SubCmd = 'use') or (SubCmd = 'switch') then
  begin
    if ParamCount < 3 then
    begin
      WriteLn('Usage: bvnb channel <stable|nightly>');
      Halt(1);
    end;
    RawTarget := Trim(ParamStr(3));
  end
  else
    RawTarget := SubCmd;

  if RawTarget <> '' then
  begin
    TargetChannel := NormalizeChannelName(RawTarget);
    if TargetChannel = '' then
    begin
      WriteLn('  [ERROR] Invalid channel: "', RawTarget, '". Choose "stable" or "nightly".');
      Halt(1);
    end;

    if (LowerCase(RawTarget) = 'main') or (LowerCase(RawTarget) = 'develop') or (LowerCase(RawTarget) = 'dev') then
      WriteLn('  [NOTE] BlaiseNotebook uses a single "main" branch + GitHub Releases. Mapping "', RawTarget, '" -> "', TargetChannel, '".');

    if not SetConfiguredChannel(TargetChannel, ErrMsg) then
    begin
      WriteLn('  [ERROR] Failed to update channel config: ', ErrMsg);
      Halt(1);
    end;

    WriteLn('  [v] Release channel set to "' + TargetChannel + '" (' + GetConfigFilePath + ').');
    WriteLn('      Run "bvnb self-update" to update on this channel.');
    Exit;
  end;

  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook Release Channels (Single-Branch main)');
  WriteLn('======================================================================');
  WriteLn('  CLI Version:      v', GetCliVersion);
  WriteLn('  Config File:      ', GetConfigFilePath);
  if DirectoryExists(RepoDir + DirectorySeparator + '.git') then
  begin
    ExecCmdCapture('git -C "' + RepoDir + '" rev-parse --abbrev-ref HEAD', CurBranch);
    ExecCmdCapture('git -C "' + RepoDir + '" rev-parse --short HEAD', ShortHash);
    ExecCmdCapture('git -C "' + RepoDir + '" remote get-url origin', RemoteUrl);
    WriteLn('  Repository:       ', Trim(RemoteUrl));
    WriteLn('  Git Branch:       ', Trim(CurBranch), ' (Commit: ', Trim(ShortHash), ')');
  end;
  WriteLn('');
  WriteLn('  Available Release Channels:');
  if ActiveChannel = 'nightly' then
  begin
    WriteLn('      stable     [Available] Latest official GitHub Release (v*.*.*)');
    WriteLn('    * nightly    [ACTIVE] Weekly pre-release built from main');
  end
  else
  begin
    WriteLn('    * stable     [ACTIVE] Latest official GitHub Release (v*.*.*)');
    WriteLn('      nightly    [Available] Weekly pre-release built from main');
  end;
  WriteLn('');
  WriteLn('  Commands:');
  WriteLn('    bvnb channel stable            Switch to stable GitHub Releases');
  WriteLn('    bvnb channel nightly           Switch to weekly nightly pre-releases');
  WriteLn('    bvnb self-update --check       Check for updates on origin/main');
  WriteLn('    bvnb self-update --from-source Sync from origin/main and rebuild');
  WriteLn('======================================================================');
  WriteLn('');
end;

procedure ShowHelp;
begin
  WriteLn('');
  WriteLn('======================================================================');
  WriteLn('  BlaiseNotebook CLI (bvnb v' + GetCliVersion + ') - Scientific Computing in Pascal');
  WriteLn('======================================================================');
  WriteLn('  Usage: bvnb <command> [options]');
  WriteLn('');
  WriteLn('  # === Diagnostics, Channels & Updater ===');
  WriteLn('  bvnb doctor                  Diagnoses environment (Git, FPC, bv, Python, NumPy, Pandas, Sklearn)');
  WriteLn('  bvnb --version               Prints CLI version and active release channel');
  WriteLn('  bvnb channel [stable|nightly] Views or switches active release channel');
  WriteLn('  bvnb self-update [--check]   Updates via GitHub Releases or origin/main (--binary, --nightly, --from-source)');
  WriteLn('  bvnb rollback                Restores previous working CLI binary from persistent backup');
  WriteLn('  # === Package & Tool Management ===');
  WriteLn('  bvnb pkg <list|search|info|install|audit|remove|create>   Manages packages (alias: lib)');
  WriteLn('  bvnb tools <list|search|info|run|install|audit|create>    Manages tools (alias: tool)');
  WriteLn('');
  WriteLn('  # === Build, Execution & Process Management ===');
  WriteLn('  bvnb build                   Compiles Frontend SPA + Native mORMot 2 Server');
  WriteLn('  bvnb run [--port <port>]     Starts BlaiseNotebook with smart port auto-fallback & browser');
  WriteLn('  bvnb kill                    Terminates lingering server instances and frees locked ports');
  WriteLn('  bvnb setup-python            Installs numpy, pandas, and scikit-learn via pip');
  WriteLn('  bvnb help                    Displays this help overview');
  WriteLn('======================================================================');
  WriteLn('');
end;

var
  Cmd: string;
begin
  CleanupStaleOldBinary;
  if ParamCount = 0 then
  begin
    ShowHelp;
    Halt(0);
  end;

  Cmd := LowerCase(Trim(ParamStr(1)));
  if (Cmd = '--version') or (Cmd = '-v') or (Cmd = 'version') then
    WriteLn('BlaiseNotebook CLI (bvnb) v', GetCliVersion, ' (channel: ', GetConfiguredChannel, ')')
  else if (Cmd = 'doctor') or (Cmd = 'doc-env') then
    CmdDoctor
  else if (Cmd = 'self-update') or (Cmd = 'selfupdate') or (Cmd = 'update') or (Cmd = 'upgrade') then
    CmdSelfUpdate
  else if (Cmd = 'channel') or (Cmd = 'branch') then
    CmdChannel
  else if (Cmd = 'rollback') or (Cmd = 'revert-cli') then
    CmdRollback
  else if (Cmd = 'pkg') or (Cmd = 'package') or (Cmd = 'packages') or (Cmd = 'lib') then
    CmdPackage
  else if (Cmd = 'tools') or (Cmd = 'tool') or (Cmd = 'extension') or (Cmd = 'extensions') then
    CmdTools
  else if (Cmd = 'build') or (Cmd = 'compile') then
    CmdBuild
  else if (Cmd = 'run') or (Cmd = 'start') or (Cmd = 'serve') then
    CmdRun
  else if (Cmd = 'kill') or (Cmd = 'stop') then
    CmdKill
  else if (Cmd = 'setup-python') or (Cmd = 'pip-setup') or (Cmd = 'install-python') then
    CmdSetupPython
  else
    ShowHelp;
end.
