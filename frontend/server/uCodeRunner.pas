unit uCodeRunner;

{
  uCodeRunner - Dynamic Free Pascal Compilation & Execution Sandbox
  Part of BlaiseNotebook Suite (Modified LGPL v2.1 with Linking Exception)
}

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Process, DateUtils, fphttpclient, sha1, SyncObjs, Variants,
  mormot.core.base, mormot.core.json, mormot.core.variants, mormot.core.os;

type
  TOnStreamOutput = procedure(const ACellId, AStreamType, AText: RawUtf8) of object;
  TOnDisplayData = procedure(const ACellId, APayloadJson: RawUtf8) of object;
  TOnExecuteReply = procedure(const ACellId, AStatus: RawUtf8; AExecCount, ATimeMs: Integer) of object;

  { TCodeRunner - Compiles and runs Pascal scripts on the fly }
  TCodeRunner = class
  private
    FWorkspaceDir: string;
    FPackagesDir: string;
    FOnStream: TOnStreamOutput;
    FOnDisplay: TOnDisplayData;
    FOnReply: TOnExecuteReply;
    FCurrentProcess: TProcess;
    FCurrentCellId: string;
    FInterrupted: Boolean;
    FProcLock: TCriticalSection;
    FLastCompileMs: Integer;
    FLastCacheHit: Boolean;
    FDaemonProcess: TProcess;
    FDaemonPort: Integer;
    FSessionId: string;

    procedure SetCurrentProcess(AProc: TProcess; const ACellId: string);

    function FindDaemonScript: string;
    procedure EnsureSessionDaemon;
    procedure StopSessionDaemon;
    function ComputeSourceHash(const ASource: string): string;
    procedure DiscoverPackageDirs(ADirs: TStrings);
    function ExtractUserUses(var ASource: string; out AUserUnits: string): Boolean;
    function FindFPCExe: string;
    function FindDelSafeExe: string;
    function FindPythonExe: string;
    function IsPipCommand(const ASource: string; out APipArgs: string): Boolean;
    procedure ExecutePip(const ACellId: string; AExecCount: Integer; const APipArgs: string; AStartTick: Int64);
    function ExtractDelSafeImports(var ASource: string; out AUserImports: string): Boolean;
    function AdjustDelSafeErrorLines(const AErrors, ADelsPath: string; ALineOffset: Integer): string;
    function PrepareDelSafeSourceFile(const ACellId: string; const ASource: string; out ADelsPath: string; out ALineOffset: Integer): Boolean;
    function TranspileDelSafeSource(const ADelsPath, APrgPath: string; ALineOffset: Integer; out AErrors: string): Boolean;
    function PrepareSourceFile(const ACellId: string; const ASource: string; out APrgPath: string): Boolean;
    function CompileSource(const APrgPath: string; out AExePath: string; out AErrors: string): Boolean;
    function ExecuteBinary(const ACellId: string; const AExePath: string; AExecCount: Integer; AStartTick: Int64; const AParamsJson: string = ''): Boolean;
  public
    constructor Create(const AWorkspaceDir: string = ''; ADaemonPort: Integer = 9099);
    destructor Destroy; override;

    function IsDelSafeAvailable(out AExePath: string): Boolean;
    function GetKernelStatsJson: RawUtf8;
    procedure ExecuteCell(const ACellId: string; AExecCount: Integer; const ASource: string; const ALanguage: string = 'pascal'; const AParamsJson: string = '');
    procedure Interrupt(const ACellId: string = '');
    procedure RestartKernel(const ACellId: string = '');

    property DaemonPort: Integer read FDaemonPort write FDaemonPort;
    property SessionId: string read FSessionId write FSessionId;
    property WorkspaceDir: string read FWorkspaceDir;
    property OnStream: TOnStreamOutput read FOnStream write FOnStream;
    property OnDisplay: TOnDisplayData read FOnDisplay write FOnDisplay;
    property OnReply: TOnExecuteReply read FOnReply write FOnReply;
  end;

function ResolveDefaultWorkspaceDir: string;
function GetUserHomeBlaiseDir: string;

implementation

function ResolveDefaultWorkspaceDir: string;
var
  EnvWs, ExeDir, ExeNoSep: string;
begin
  EnvWs := Trim(GetEnvironmentVariable('BLAISE_WORKSPACE_DIR'));
  if EnvWs <> '' then
    Exit(ExpandFileName(EnvWs));

  ExeDir := ExtractFilePath(ExpandFileName(ParamStr(0)));
  ExeNoSep := ExcludeTrailingPathDelimiter(ExeDir);
  if SameText(ExtractFileName(ExeNoSep), 'bin') then
    Result := ExpandFileName(ExeNoSep + DirectorySeparator + '..' + DirectorySeparator + 'workspace')
  else
    Result := IncludeTrailingPathDelimiter(ExeNoSep) + 'workspace';
end;

function GetUserHomeBlaiseDir: string;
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
    Result := ''
  else
    Result := ExcludeTrailingPathDelimiter(HomeDir) + DirectorySeparator + '.blaisenotebook';
end;

{ TCodeRunner }

constructor TCodeRunner.Create(const AWorkspaceDir: string; ADaemonPort: Integer);
var
  SR: TSearchRec;
  CleanMask: string;
begin
  inherited Create;
  if AWorkspaceDir <> '' then
    FWorkspaceDir := AWorkspaceDir
  else
    FWorkspaceDir := ResolveDefaultWorkspaceDir;

  ForceDirectories(FWorkspaceDir);

  // Locate packages/ directory
  FPackagesDir := ExpandFileName(ExtractFilePath(ParamStr(0)) + 'packages');
  if not DirectoryExists(FPackagesDir) then
    FPackagesDir := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + 'packages');
  if not DirectoryExists(FPackagesDir) then
    FPackagesDir := ExpandFileName('packages');
  if not DirectoryExists(FPackagesDir) then
    FPackagesDir := ExpandFileName('frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'packages');

  // Purge any stale package unit artifacts from workspace to avoid PPU checksum mismatch
  CleanMask := FWorkspaceDir + DirectorySeparator + '*.*';
  SetCodePage(RawByteString(CleanMask), DefaultSystemCodePage, False);
  if FindFirst(CleanMask, faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (LowerCase(ExtractFileExt(SR.Name)) = '.ppu') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.o') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.obj') then
          DeleteFile(FWorkspaceDir + DirectorySeparator + SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;

  FProcLock := TCriticalSection.Create;
  FCurrentProcess := nil;
  FCurrentCellId := '';
  FInterrupted := False;
  FLastCompileMs := 0;
  FLastCacheHit := False;
  FDaemonPort := ADaemonPort;
  if FDaemonPort <= 0 then
    FDaemonPort := 9099;
  FSessionId := 'default';
  FDaemonProcess := nil;
  EnsureSessionDaemon;
end;

destructor TCodeRunner.Destroy;
begin
  StopSessionDaemon;
  FProcLock.Free;
  inherited Destroy;
end;

procedure TCodeRunner.SetCurrentProcess(AProc: TProcess; const ACellId: string);
begin
  FProcLock.Enter;
  try
    FCurrentProcess := AProc;
    if AProc <> nil then
      FCurrentCellId := ACellId
    else
      FCurrentCellId := '';
  finally
    FProcLock.Leave;
  end;
end;

function TCodeRunner.GetKernelStatsJson: RawUtf8;
var
  Client: TFPHttpClient;
  Resp: string;
  DaemonDoc, OutDoc: TDocVariantData;
  DaemonAlive, DsAvail: Boolean;
  DsExe: string;
  RamMb: Double;
  UserVars, DataFrames, UptimeS, DaemonPid: Int64;
begin
  DaemonAlive := False;
  RamMb := 0.0;
  UserVars := 0;
  DataFrames := 0;
  UptimeS := 0;
  DaemonPid := 0;

  Client := TFPHttpClient.Create(nil);
  try
    try
      Client.IOTimeout := 350;
      Resp := Client.Get('http://127.0.0.1:' + IntToStr(FDaemonPort) + '/stats');
      if (Resp <> '') then
      begin
        DaemonDoc.Init;
        try
          if DaemonDoc.InitJson(RawUtf8(Resp), JSON_FAST) then
          begin
            DaemonAlive := (DaemonDoc.GetValueOrDefault('status', '') = 'ok');
            RamMb := DaemonDoc.GetValueOrDefault('ram_mb', 0.0);
            UserVars := DaemonDoc.GetValueOrDefault('user_vars', 0);
            DataFrames := DaemonDoc.GetValueOrDefault('dataframes', 0);
            UptimeS := DaemonDoc.GetValueOrDefault('uptime_s', 0);
            DaemonPid := DaemonDoc.GetValueOrDefault('pid', 0);
          end;
        finally
          DaemonDoc.Clear;
        end;
      end;
    except
      DaemonAlive := False;
    end;
  finally
    Client.Free;
  end;

  DsAvail := IsDelSafeAvailable(DsExe);

  OutDoc.InitFast;
  OutDoc.AddValue('event', 'kernel_stats');
  OutDoc.AddValue('session_id', RawUtf8(FSessionId));
  OutDoc.AddValue('daemon_port', FDaemonPort);
  OutDoc.AddValue('daemon_alive', DaemonAlive);
  OutDoc.AddValue('ram_mb', RamMb);
  OutDoc.AddValue('user_vars', UserVars);
  OutDoc.AddValue('dataframes', DataFrames);
  OutDoc.AddValue('uptime_s', UptimeS);
  OutDoc.AddValue('pid', DaemonPid);
  OutDoc.AddValue('last_compile_ms', FLastCompileMs);
  OutDoc.AddValue('last_cache_hit', FLastCacheHit);
  OutDoc.AddValue('delsafe_available', DsAvail);
  Result := OutDoc.ToJson;
end;


function TCodeRunner.FindDaemonScript: string;
var
  Candidate: string;
begin
  Result := '';
  // 1. Check ../kernel/blaise_kernel_daemon.py
  Candidate := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py');
  if FileExists(Candidate) then Exit(Candidate);

  // 2. Check kernel/blaise_kernel_daemon.py
  Candidate := ExpandFileName(ExtractFilePath(ParamStr(0)) + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py');
  if FileExists(Candidate) then Exit(Candidate);

  // 3. Check frontend/server/kernel/blaise_kernel_daemon.py
  Candidate := ExpandFileName('frontend' + DirectorySeparator + 'server' + DirectorySeparator + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py');
  if FileExists(Candidate) then Exit(Candidate);

  // 4. Check server/kernel/blaise_kernel_daemon.py
  Candidate := ExpandFileName('server' + DirectorySeparator + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py');
  if FileExists(Candidate) then Exit(Candidate);

  // 5. Check in workspace/../kernel/blaise_kernel_daemon.py
  Candidate := ExpandFileName(FWorkspaceDir + DirectorySeparator + '..' + DirectorySeparator + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py');
  if FileExists(Candidate) then Exit(Candidate);

  // 6. Check from isolated session dir workspace/sessions/<id>/../../../kernel/blaise_kernel_daemon.py
  Candidate := ExpandFileName(FWorkspaceDir + DirectorySeparator + '..' + DirectorySeparator + '..' + DirectorySeparator + '..' + DirectorySeparator + 'kernel' + DirectorySeparator + 'blaise_kernel_daemon.py');
  if FileExists(Candidate) then Exit(Candidate);
end;

procedure TCodeRunner.EnsureSessionDaemon;
var
  Client: TFPHttpClient;
  Resp: string;
  PyExe: string;
  ScriptPath: string;
  WaitCount: Integer;
begin
  // Check if daemon is already responding
  Client := TFPHttpClient.Create(nil);
  try
    try
      Client.IOTimeout := 400;
      Resp := Client.Get('http://127.0.0.1:' + IntToStr(FDaemonPort) + '/ping');
      if Pos('"status": "ok"', Resp) > 0 then
        Exit; // already running!
    except
      // not responding, will launch below
    end;
  finally
    Client.Free;
  end;

  PyExe := FindPythonExe;
  if PyExe = '' then PyExe := 'python';

  ScriptPath := FindDaemonScript;
  if (ScriptPath = '') or not FileExists(ScriptPath) then
    Exit;

  try
    if Assigned(FDaemonProcess) then
    begin
      try
        if FDaemonProcess.Running then
          FDaemonProcess.Terminate(0);
      except
      end;
      FreeAndNil(FDaemonProcess);
    end;

    FDaemonProcess := TProcess.Create(nil);
    FDaemonProcess.Executable := PyExe;
    FDaemonProcess.Parameters.Add(ScriptPath);
    FDaemonProcess.Parameters.Add('--port');
    FDaemonProcess.Parameters.Add(IntToStr(FDaemonPort));
    FDaemonProcess.Options := [poNoConsole];
    FDaemonProcess.Execute;

    // Wait up to 2 seconds for daemon to start
    WaitCount := 0;
    while (WaitCount < 20) and FDaemonProcess.Running do
    begin
      Sleep(100);
      Inc(WaitCount);
      Client := TFPHttpClient.Create(nil);
      try
        try
          Client.IOTimeout := 200;
          Resp := Client.Get('http://127.0.0.1:' + IntToStr(FDaemonPort) + '/ping');
          if Pos('"status": "ok"', Resp) > 0 then
            Break;
        except
        end;
      finally
        Client.Free;
      end;
    end;
  except
  end;
end;

procedure TCodeRunner.StopSessionDaemon;
var
  Client: TFPHttpClient;
  Stream: TStringStream;
begin
  try
    Client := TFPHttpClient.Create(nil);
    Stream := TStringStream.Create('{}');
    try
      Client.IOTimeout := 500;
      Client.AddHeader('Content-Type', 'application/json');
      Client.RequestBody := Stream;
      Client.Post('http://127.0.0.1:' + IntToStr(FDaemonPort) + '/shutdown');
    except
    end;
    Stream.Free;
    Client.Free;
  except
  end;

  if Assigned(FDaemonProcess) then
  begin
    try
      if FDaemonProcess.Running then
      begin
        Sleep(100);
        if FDaemonProcess.Running then
          FDaemonProcess.Terminate(0);
      end;
    except
    end;
    FreeAndNil(FDaemonProcess);
  end;
end;

procedure TCodeRunner.RestartKernel(const ACellId: string);
var
  Client: TFPHttpClient;
  Stream: TStringStream;
  SR: TSearchRec;
  CleanMask: string;
begin
  // 1. Reset Python daemon state
  try
    Client := TFPHttpClient.Create(nil);
    Stream := TStringStream.Create('{}');
    try
      Client.IOTimeout := 1500;
      Client.AddHeader('Content-Type', 'application/json');
      Client.RequestBody := Stream;
      Client.Post('http://127.0.0.1:' + IntToStr(FDaemonPort) + '/reset');
    except
    end;
    Stream.Free;
    Client.Free;
  except
  end;

  // 2. Ensure daemon is running
  EnsureSessionDaemon;

  // 3. Purge workspace binaries and temp files
  CleanMask := FWorkspaceDir + DirectorySeparator + '*.*';
  SetCodePage(RawByteString(CleanMask), DefaultSystemCodePage, False);
  if FindFirst(CleanMask, faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (LowerCase(ExtractFileExt(SR.Name)) = '.ppu') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.o') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.obj') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.exe') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.hash') or
           (LowerCase(ExtractFileExt(SR.Name)) = '.dels') or
           (Pos('cell_', LowerCase(SR.Name)) = 1) then
          DeleteFile(FWorkspaceDir + DirectorySeparator + SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;

  if Assigned(FOnStream) then
  begin
    FOnStream(RawUtf8(ACellId), 'stdout', '[Kernel] Workspace memory cleared and session restarted successfully.'#10);
  end;
end;

function TCodeRunner.ComputeSourceHash(const ASource: string): string;
begin
  Result := SHA1Print(SHA1String(Trim(ASource)));
end;

procedure TCodeRunner.DiscoverPackageDirs(ADirs: TStrings);
var
  CoreDir, ExtDir, ToolsDir, UserPkgDir, RootUserPkgDir, UserToolsDir, RootUserToolsDir: string;
  UserCwd, GlobalBlaiseDir, SharedWsDir: string;

  procedure AddDirAndSubdirs(const ABaseDir: string);
  var
    SubSR: TSearchRec;
    Mask: string;
    SubDir: string;
  begin
    if (ABaseDir = '') or (not DirectoryExists(ABaseDir)) then Exit;
    if ADirs.IndexOf(ABaseDir) < 0 then
      ADirs.Add(ABaseDir);

    Mask := ABaseDir + DirectorySeparator + '*';
    SetCodePage(RawByteString(Mask), DefaultSystemCodePage, False);

    if FindFirst(Mask, faAnyFile, SubSR) = 0 then
    begin
      try
        repeat
          if (SubSR.Name <> '.') and (SubSR.Name <> '..') and (SubSR.Name[1] <> '.') then
          begin
            SubDir := ABaseDir + DirectorySeparator + SubSR.Name;
            if DirectoryExists(SubDir) and (ADirs.IndexOf(SubDir) < 0) then
              ADirs.Add(SubDir);
          end;
        until FindNext(SubSR) <> 0;
      finally
        FindClose(SubSR);
      end;
    end;
  end;

begin
  if ADirs = nil then Exit;

  // 1. User project packages/tools from BLAISE_USER_CWD (highest precedence)
  UserCwd := Trim(GetEnvironmentVariable('BLAISE_USER_CWD'));
  if UserCwd <> '' then
  begin
    AddDirAndSubdirs(ExcludeTrailingPathDelimiter(UserCwd) + DirectorySeparator + 'packages');
    AddDirAndSubdirs(ExcludeTrailingPathDelimiter(UserCwd) + DirectorySeparator + 'tools');
  end;

  // 2. Global user packages/tools (~/.blaisenotebook/packages, ~/.blaisenotebook/tools)
  GlobalBlaiseDir := GetUserHomeBlaiseDir;
  if GlobalBlaiseDir <> '' then
  begin
    AddDirAndSubdirs(GlobalBlaiseDir + DirectorySeparator + 'packages');
    AddDirAndSubdirs(GlobalBlaiseDir + DirectorySeparator + 'tools');
  end;

  // 3. Active workspace / CWD / shared server workspace packages
  UserPkgDir := FWorkspaceDir + DirectorySeparator + 'packages';
  AddDirAndSubdirs(UserPkgDir);

  RootUserPkgDir := ExpandFileName('packages');
  if (RootUserPkgDir <> '') and (RootUserPkgDir <> UserPkgDir) and (RootUserPkgDir <> FPackagesDir) then
    AddDirAndSubdirs(RootUserPkgDir);

  SharedWsDir := ResolveDefaultWorkspaceDir;
  RootUserPkgDir := SharedWsDir + DirectorySeparator + 'packages';
  if (RootUserPkgDir <> '') and (RootUserPkgDir <> UserPkgDir) then
    AddDirAndSubdirs(RootUserPkgDir);

  RootUserPkgDir := ExpandFileName(FPackagesDir + DirectorySeparator + '..' + DirectorySeparator + 'workspace' + DirectorySeparator + 'packages');
  if (RootUserPkgDir <> '') and (RootUserPkgDir <> UserPkgDir) then
    AddDirAndSubdirs(RootUserPkgDir);

  // 4. User / Co-Official / Third-party tools in active workspace (./tools/)
  UserToolsDir := FWorkspaceDir + DirectorySeparator + 'tools';
  AddDirAndSubdirs(UserToolsDir);

  RootUserToolsDir := ExpandFileName('tools');
  if (RootUserToolsDir <> '') and (RootUserToolsDir <> UserToolsDir) and (RootUserToolsDir <> (FPackagesDir + DirectorySeparator + 'tools')) then
    AddDirAndSubdirs(RootUserToolsDir);

  RootUserToolsDir := SharedWsDir + DirectorySeparator + 'tools';
  if (RootUserToolsDir <> '') and (RootUserToolsDir <> UserToolsDir) then
    AddDirAndSubdirs(RootUserToolsDir);

  // 5. Official built-in auxiliary tools (frontend/server/packages/tools)
  ToolsDir := FPackagesDir + DirectorySeparator + 'tools';
  AddDirAndSubdirs(ToolsDir);

  // 3. Official scientific packages (frontend/server/packages/external)
  ExtDir := FPackagesDir + DirectorySeparator + 'external';
  AddDirAndSubdirs(ExtDir);

  // 4. Official core package dir (frontend/server/packages/core)
  CoreDir := FPackagesDir + DirectorySeparator + 'core';
  if DirectoryExists(CoreDir) and (ADirs.IndexOf(CoreDir) < 0) then
    ADirs.Add(CoreDir);

  // 5. Current workspace dir
  if (FWorkspaceDir <> '') and DirectoryExists(FWorkspaceDir) and (ADirs.IndexOf(FWorkspaceDir) < 0) then
    ADirs.Add(FWorkspaceDir);
end;

function TCodeRunner.ExtractUserUses(var ASource: string; out AUserUnits: string): Boolean;
var
  i, Len, UsesPos, SemiPos: Integer;
  InComment, InLineComment: Boolean;
  Token: string;
begin
  Result := False;
  AUserUnits := '';
  Len := Length(ASource);
  i := 1;
  InComment := False;
  InLineComment := False;
  UsesPos := 0;

  while (i <= Len) do
  begin
    // Check line comment //
    if not InComment and not InLineComment and (i < Len) and (ASource[i] = '/') and (ASource[i+1] = '/') then
    begin
      InLineComment := True;
      Inc(i, 2);
      Continue;
    end;

    if InLineComment then
    begin
      if ASource[i] in [#10, #13] then
        InLineComment := False;
      Inc(i);
      Continue;
    end;

    // Check block comment { ... }
    if not InComment and (ASource[i] = '{') then
    begin
      InComment := True;
      Inc(i);
      Continue;
    end;

    if InComment then
    begin
      if ASource[i] = '}' then
        InComment := False;
      Inc(i);
      Continue;
    end;

    // Skip whitespace
    if ASource[i] in [' ', #9, #10, #13] then
    begin
      Inc(i);
      Continue;
    end;

    // Check identifier token
    if (UpCase(ASource[i]) in ['A'..'Z', '_']) then
    begin
      Token := '';
      UsesPos := i;
      while (i <= Len) and (UpCase(ASource[i]) in ['A'..'Z', '0'..'9', '_']) do
      begin
        Token := Token + UpCase(ASource[i]);
        Inc(i);
      end;

      if Token = 'USES' then
      begin
        // Found uses! Find terminating semicolon
        SemiPos := 0;
        while (i <= Len) do
        begin
          if ASource[i] = ';' then
          begin
            SemiPos := i;
            Break;
          end;
          Inc(i);
        end;

        if SemiPos > UsesPos then
        begin
          // Extract units
          AUserUnits := Trim(Copy(ASource, UsesPos + 4, SemiPos - (UsesPos + 4)));
          // Remove uses clause from source
          Delete(ASource, UsesPos, SemiPos - UsesPos + 1);
          ASource := Trim(ASource);
          Result := True;
          Exit;
        end;
      end
      else
      begin
        // First token is NOT 'uses' (e.g. 'var', 'begin', 'const', etc.)
        Exit;
      end;
    end
    else
      Inc(i);
  end;
end;

function TCodeRunner.PrepareSourceFile(const ACellId: string; const ASource: string; out APrgPath: string): Boolean;
var
  CleanSource: string;
  CodeLines: TStringList;
  HasProgramTag: Boolean;
  FinalCode: TStringList;
  SafeId: string;
  FullText: string;
  UserUnits: string;
  HasUserUses: Boolean;
begin
  Result := False;
  CleanSource := Trim(ASource);
  if CleanSource = '' then Exit;

  SafeId := ACellId;
  SafeId := StringReplace(SafeId, '-', '_', [rfReplaceAll]);
  SafeId := StringReplace(SafeId, ' ', '_', [rfReplaceAll]);

  APrgPath := FWorkspaceDir + DirectorySeparator + 'cell_' + SafeId + '.lpr';

  CodeLines := TStringList.Create;
  FinalCode := TStringList.Create;
  try
    CodeLines.Text := CleanSource;
    HasProgramTag := (Pos('program ', LowerCase(CleanSource)) = 1) or
                     (Pos('program'#10, LowerCase(CleanSource)) = 1) or
                     (Pos('program'#13, LowerCase(CleanSource)) = 1);

    if HasProgramTag then
    begin
      // User provided a full program
      FinalCode.Assign(CodeLines);
    end
    else
    begin
      // Check if user provided custom uses clause
      HasUserUses := ExtractUserUses(CleanSource, UserUnits);

      // Normalize snippet end:
      FullText := Trim(CleanSource);
      if Pos('begin', LowerCase(FullText)) = 0 then
      begin
        CleanSource := 'begin' + sLineBreak + '  ' + CleanSource + sLineBreak + 'end.';
      end
      else
      begin
        if (Length(FullText) >= 4) and (Copy(FullText, Length(FullText) - 3, 4) = 'end;') then
          CleanSource := Copy(FullText, 1, Length(FullText) - 1) + '.'
        else if (Length(FullText) >= 4) and (Copy(FullText, Length(FullText) - 3, 4) <> 'end.') then
          CleanSource := FullText + sLineBreak + 'end.';
      end;

      // Wrap snippet into a valid Object Pascal console program
      FinalCode.Add('program CellRunner_' + SafeId + ';');
      FinalCode.Add('{$mode objfpc}{$H+}');
      FinalCode.Add('{$modeswitch advancedrecords}');
      FinalCode.Add('uses');
      {$IFDEF UNIX}
      FinalCode.Add('  cthreads,');
      {$ENDIF}
      if HasUserUses then
      begin
        FinalCode.Add('  SysUtils, Math, Classes, BlaiseOutput,');
        FinalCode.Add('  ' + UserUnits + ';');
      end
      else
      begin
        FinalCode.Add('  SysUtils, Math, Classes, BlaiseOutput, BlaiseMathKernel,');
        FinalCode.Add('  BlaisePyKernel, BlaiseDataScience, BlaisePandas, BlaiseSklearn;');
      end;
      FinalCode.Add('');
      FinalCode.Add(CleanSource);
    end;

    FinalCode.SaveToFile(APrgPath);
    Result := True;
  finally
    CodeLines.Free;
    FinalCode.Free;
  end;
end;

function TCodeRunner.CompileSource(const APrgPath: string; out AExePath: string; out AErrors: string): Boolean;
var
  Proc: TProcess;
  OutStream: TMemoryStream;
  BytesRead: LongInt;
  Buffer: array[0..2047] of Byte;
  PackageDirs: TStringList;
  i: Integer;
  OutputStr: string;
begin
  Result := False;
  AExePath := ChangeFileExt(APrgPath, {$ifdef WINDOWS}'.exe'{$else}''{$endif});
  AErrors := '';

  Proc := TProcess.Create(nil);
  OutStream := TMemoryStream.Create;
  PackageDirs := TStringList.Create;
  try
    Proc.Executable := FindFPCExe;
    Proc.Parameters.Add('-Mobjfpc');
    Proc.Parameters.Add('-Sh');
    Proc.Parameters.Add('-O2');
    Proc.Parameters.Add('-FE' + FWorkspaceDir);
    Proc.Parameters.Add('-FU' + FWorkspaceDir);
    // Dynamically discover and register all package directories
    DiscoverPackageDirs(PackageDirs);
    for i := 0 to PackageDirs.Count - 1 do
      Proc.Parameters.Add('-Fu' + PackageDirs[i]);

    Proc.Parameters.Add(APrgPath);

    Proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    Proc.Execute;
    SetCurrentProcess(Proc, FCurrentCellId);

    while Proc.Running do
    begin
      while Proc.Output.NumBytesAvailable > 0 do
      begin
        BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
        if BytesRead > 0 then
          OutStream.Write(Buffer, BytesRead);
      end;
      Sleep(10);
    end;

    // Read remaining bytes
    while Proc.Output.NumBytesAvailable > 0 do
    begin
      BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
      if BytesRead > 0 then
        OutStream.Write(Buffer, BytesRead);
    end;

    if OutStream.Size > 0 then
    begin
      SetLength(OutputStr, OutStream.Size);
      OutStream.Position := 0;
      OutStream.Read(OutputStr[1], OutStream.Size);
      AErrors := OutputStr;
    end;

    Result := (Proc.ExitStatus = 0) and FileExists(AExePath);
  finally
    SetCurrentProcess(nil, '');
    Proc.Free;
    OutStream.Free;
    PackageDirs.Free;
  end;
end;

procedure TCodeRunner.Interrupt(const ACellId: string);
begin
  FProcLock.Enter;
  try
    if (ACellId = '') or (FCurrentCellId = ACellId) then
    begin
      FInterrupted := True;
      if (FCurrentProcess <> nil) and FCurrentProcess.Running then
      begin
        try
          FCurrentProcess.Terminate(1);
        except
        end;
      end;
    end;
  finally
    FProcLock.Leave;
  end;
end;

function TCodeRunner.ExecuteBinary(const ACellId: string; const AExePath: string; AExecCount: Integer; AStartTick: Int64; const AParamsJson: string): Boolean;
var
  Proc: TProcess;
  BytesRead: LongInt;
  Buffer: array[0..2047] of Byte;
  Chunk, Accum: string;
  ElapsedMs: Integer;
  ParamsDoc: TDocVariantData;
  i, j, EnvCount: Integer;
  RawKey, NormKey, EnvEntry, EnvPrefix, ValStr: string;
  Ch: Char;
  Replaced: Boolean;
  FS: TFormatSettings;

  procedure FlushAccum(AllLines: Boolean);
  var
    PosN: Integer;
    CurLine, CurPayload: string;
  begin
    while True do
    begin
      PosN := Pos(#10, Accum);
      if PosN > 0 then
      begin
        CurLine := Copy(Accum, 1, PosN - 1);
        Delete(Accum, 1, PosN);
        if (Length(CurLine) > 0) and (CurLine[Length(CurLine)] = #13) then
          SetLength(CurLine, Length(CurLine) - 1);

        if Pos('@@BLAISE_PAYLOAD@@:', CurLine) = 1 then
        begin
          CurPayload := Copy(CurLine, Length('@@BLAISE_PAYLOAD@@:') + 1, MaxInt);
          if Assigned(FOnDisplay) then
            FOnDisplay(RawUtf8(ACellId), RawUtf8(CurPayload));
        end
        else
        begin
          if Assigned(FOnStream) then
            FOnStream(RawUtf8(ACellId), 'stdout', RawUtf8(CurLine + #10));
        end;
      end
      else
      begin
        if AllLines and (Accum <> '') then
        begin
          CurLine := Accum;
          Accum := '';
          if (Length(CurLine) > 0) and (CurLine[Length(CurLine)] = #13) then
            SetLength(CurLine, Length(CurLine) - 1);

          if Pos('@@BLAISE_PAYLOAD@@:', CurLine) = 1 then
          begin
            CurPayload := Copy(CurLine, Length('@@BLAISE_PAYLOAD@@:') + 1, MaxInt);
            if Assigned(FOnDisplay) then
              FOnDisplay(RawUtf8(ACellId), RawUtf8(CurPayload));
          end
          else
          begin
            if Assigned(FOnStream) then
              FOnStream(RawUtf8(ACellId), 'stdout', RawUtf8(CurLine));
          end;
        end;
        Break;
      end;
    end;
  end;

begin
  Result := False;
  FInterrupted := False;
  Proc := TProcess.Create(nil);
  try
    Proc.Executable := AExePath;
    Proc.CurrentDirectory := FWorkspaceDir;
    Proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];

    // Always pass isolated Python daemon URL so every session talks to its dedicated daemon
    EnvCount := GetEnvironmentVariableCount;
    for i := 1 to EnvCount do
      Proc.Environment.Add(GetEnvironmentString(i));

    EnvPrefix := 'BLAISE_PY_DAEMON_URL=';
    EnvEntry := EnvPrefix + 'http://127.0.0.1:' + IntToStr(FDaemonPort);
    Replaced := False;
    for j := 0 to Proc.Environment.Count - 1 do
    begin
      if Pos(EnvPrefix, UpperCase(Proc.Environment[j])) = 1 then
      begin
        Proc.Environment[j] := EnvEntry;
        Replaced := True;
        Break;
      end;
    end;
    if not Replaced then
      Proc.Environment.Add(EnvEntry);

    EnvPrefix := 'BLAISE_DAEMON_PORT=';
    EnvEntry := EnvPrefix + IntToStr(FDaemonPort);
    Replaced := False;
    for j := 0 to Proc.Environment.Count - 1 do
    begin
      if Pos(EnvPrefix, UpperCase(Proc.Environment[j])) = 1 then
      begin
        Proc.Environment[j] := EnvEntry;
        Replaced := True;
        Break;
      end;
    end;
    if not Replaced then
      Proc.Environment.Add(EnvEntry);

    // Inject runtime widget parameters without invalidating the SHA-1 compilation cache
    if Trim(AParamsJson) <> '' then
    begin
      ParamsDoc.Init;
      try
        if ParamsDoc.InitJson(RawUtf8(AParamsJson), JSON_FAST) and (ParamsDoc.Kind = dvObject) then
        begin
          for i := 0 to ParamsDoc.Count - 1 do
          begin
            RawKey := string(ParamsDoc.Names[i]);
            NormKey := '';
            for j := 1 to Length(RawKey) do
            begin
              Ch := UpCase(RawKey[j]);
              if Ch in ['A'..'Z', '0'..'9', '_'] then
                NormKey := NormKey + Ch
              else
                NormKey := NormKey + '_';
            end;
            if NormKey = '' then Continue;

            EnvPrefix := 'BLAISE_PARAM_' + NormKey + '=';
            if VarIsNull(ParamsDoc.Values[i]) or VarIsEmpty(ParamsDoc.Values[i]) then
              ValStr := ''
            else if VarType(ParamsDoc.Values[i]) = varBoolean then
            begin
              if Boolean(ParamsDoc.Values[i]) then ValStr := 'true' else ValStr := 'false';
            end
            else if VarType(ParamsDoc.Values[i]) in [varSingle, varDouble, varCurrency] then
            begin
              FS := DefaultFormatSettings;
              FS.DecimalSeparator := '.';
              ValStr := FloatToStr(Double(ParamsDoc.Values[i]), FS);
            end
            else
              ValStr := VariantToString(ParamsDoc.Values[i]);
            EnvEntry := EnvPrefix + ValStr;
            Replaced := False;
            for j := 0 to Proc.Environment.Count - 1 do
            begin
              if Pos(UpperCase(EnvPrefix), UpperCase(Proc.Environment[j])) = 1 then
              begin
                Proc.Environment[j] := EnvEntry;
                Replaced := True;
                Break;
              end;
            end;
            if not Replaced then
              Proc.Environment.Add(EnvEntry);
          end;

          EnvPrefix := 'BLAISE_PARAMS_JSON=';
          EnvEntry := EnvPrefix + AParamsJson;
          Replaced := False;
          for j := 0 to Proc.Environment.Count - 1 do
          begin
            if Pos(EnvPrefix, UpperCase(Proc.Environment[j])) = 1 then
            begin
              Proc.Environment[j] := EnvEntry;
              Replaced := True;
              Break;
            end;
          end;
          if not Replaced then
            Proc.Environment.Add(EnvEntry);
        end;
      finally
        ParamsDoc.Clear;
      end;
    end;

    Proc.Execute;
    SetCurrentProcess(Proc, ACellId);

    Accum := '';

    while Proc.Running do
    begin
      while Proc.Output.NumBytesAvailable > 0 do
      begin
        BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
        if BytesRead > 0 then
        begin
          SetString(Chunk, PAnsiChar(@Buffer[0]), BytesRead);
          Accum := Accum + Chunk;
          FlushAccum(False);
        end;
      end;
      Sleep(10);
    end;

    // Read all remaining bytes after process exits
    while Proc.Output.NumBytesAvailable > 0 do
    begin
      BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
      if BytesRead > 0 then
      begin
        SetString(Chunk, PAnsiChar(@Buffer[0]), BytesRead);
        Accum := Accum + Chunk;
      end;
    end;

    // Flush any remaining lines, including the last one without newline
    FlushAccum(True);

    ElapsedMs := GetTickCount64() - AStartTick;

    if Assigned(FOnReply) then
    begin
      if FInterrupted then
        FOnReply(RawUtf8(ACellId), 'aborted', AExecCount, ElapsedMs)
      else if Proc.ExitStatus = 0 then
        FOnReply(RawUtf8(ACellId), 'success', AExecCount, ElapsedMs)
      else
        FOnReply(RawUtf8(ACellId), 'error', AExecCount, ElapsedMs);
    end;

    Result := (not FInterrupted) and (Proc.ExitStatus = 0);
  finally
    SetCurrentProcess(nil, '');
    Proc.Free;
  end;
end;

function TCodeRunner.FindFPCExe: string;
var
  EnvFpc, FoundPath: string;
begin
  EnvFpc := Trim(GetEnvironmentVariable('BLAISE_FPC_EXE'));
  if (EnvFpc <> '') and FileExists(EnvFpc) then
    Exit(EnvFpc);

  FoundPath := ExeSearch({$IFDEF WINDOWS}'fpc.exe'{$ELSE}'fpc'{$ENDIF}, GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
    Exit(FoundPath);

  {$IFDEF WINDOWS}
  if FileExists('C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe') then
    Exit('C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe');
  if FileExists('C:\lazarus\fpc\3.2.0\bin\x86_64-win64\fpc.exe') then
    Exit('C:\lazarus\fpc\3.2.0\bin\x86_64-win64\fpc.exe');
  if FileExists('D:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe') then
    Exit('D:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe');
  if FileExists('C:\FPC\3.2.2\bin\i386-win32\fpc.exe') then
    Exit('C:\FPC\3.2.2\bin\i386-win32\fpc.exe');
  {$ELSE}
  if FileExists('/usr/bin/fpc') then
    Exit('/usr/bin/fpc');
  if FileExists('/usr/local/bin/fpc') then
    Exit('/usr/local/bin/fpc');
  if FileExists('/opt/homebrew/bin/fpc') then
    Exit('/opt/homebrew/bin/fpc');
  {$ENDIF}

  Result := 'fpc';
end;

function TCodeRunner.FindDelSafeExe: string;
var
  EnvDs, ExeName, FoundPath, BaseDir, Cand: string;
  i: Integer;
begin
  Result := '';

  // 1. Explicit environment variable override
  EnvDs := Trim(GetEnvironmentVariable('BLAISE_DELSAFE_EXE'));
  if (EnvDs <> '') and FileExists(EnvDs) then
    Exit(EnvDs);

  // 2. System PATH
  ExeName := {$IFDEF WINDOWS}'delsafec.exe'{$ELSE}'delsafec'{$ENDIF};
  FoundPath := ExeSearch(ExeName, GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
    Exit(FoundPath);

  // 3. Sibling DelSafe/bin/delsafec relative to executable directory (up to 4 levels up)
  BaseDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(ParamStr(0))));
  for i := 1 to 4 do
  begin
    BaseDir := ExcludeTrailingPathDelimiter(ExpandFileName(BaseDir + DirectorySeparator + '..'));
    Cand := BaseDir + DirectorySeparator + 'DelSafe' + DirectorySeparator + 'bin' + DirectorySeparator + ExeName;
    if FileExists(Cand) then
      Exit(Cand);
  end;

  // 4. Sibling DelSafe/bin/delsafec relative to current working directory (up to 2 levels up)
  BaseDir := ExcludeTrailingPathDelimiter(GetCurrentDir);
  for i := 1 to 2 do
  begin
    BaseDir := ExcludeTrailingPathDelimiter(ExpandFileName(BaseDir + DirectorySeparator + '..'));
    Cand := BaseDir + DirectorySeparator + 'DelSafe' + DirectorySeparator + 'bin' + DirectorySeparator + ExeName;
    if FileExists(Cand) then
      Exit(Cand);
  end;
end;

function TCodeRunner.IsDelSafeAvailable(out AExePath: string): Boolean;
begin
  AExePath := FindDelSafeExe;
  Result := (AExePath <> '') and FileExists(AExePath);
end;

function TCodeRunner.ExtractDelSafeImports(var ASource: string; out AUserImports: string): Boolean;
var
  Lines, ImportLines, BodyLines: TStringList;
  i: Integer;
  TrimLine, LowLine: string;
  InHeader: Boolean;
  PendingCfg: string;
begin
  Result := False;
  AUserImports := '';
  Lines := TStringList.Create;
  ImportLines := TStringList.Create;
  BodyLines := TStringList.Create;
  try
    Lines.Text := ASource;
    InHeader := True;
    PendingCfg := '';
    for i := 0 to Lines.Count - 1 do
    begin
      TrimLine := Trim(Lines[i]);
      LowLine := LowerCase(TrimLine);

      if InHeader then
      begin
        if (TrimLine = '') or (Pos('//', TrimLine) = 1) then
        begin
          if PendingCfg <> '' then
          begin
            BodyLines.Add(PendingCfg);
            PendingCfg := '';
            InHeader := False;
          end;
          BodyLines.Add(Lines[i]);
          Continue;
        end;

        if Pos('@cfg(', LowLine) = 1 then
        begin
          if PendingCfg <> '' then
            BodyLines.Add(PendingCfg);
          PendingCfg := Lines[i];
          Continue;
        end;

        if (Pos('import ', LowLine) = 1) then
        begin
          if PendingCfg <> '' then
          begin
            ImportLines.Add(PendingCfg);
            PendingCfg := '';
          end;
          ImportLines.Add(Lines[i]);
          Result := True;
          Continue;
        end;

        if PendingCfg <> '' then
        begin
          BodyLines.Add(PendingCfg);
          PendingCfg := '';
        end;
        InHeader := False;
      end;

      BodyLines.Add(Lines[i]);
    end;

    if PendingCfg <> '' then
      BodyLines.Add(PendingCfg);

    if Result then
    begin
      AUserImports := Trim(ImportLines.Text);
      ASource := Trim(BodyLines.Text);
    end;
  finally
    Lines.Free;
    ImportLines.Free;
    BodyLines.Free;
  end;
end;

function TCodeRunner.AdjustDelSafeErrorLines(const AErrors, ADelsPath: string; ALineOffset: Integer): string;
var
  Lines: TStringList;
  i, p, ColPos, LineNum, NumStart, NumEnd, PipePos, LeadPos, PrefixWidth, ScanStart: Integer;
  Line, PlainLine, TrimPlain, TargetKey, NumStr, AdjStr: string;
  InTargetDiag: Boolean;

  function StripAnsi(const S: string): string;
  var
    k: Integer;
  begin
    Result := '';
    k := 1;
    while k <= Length(S) do
    begin
      if (S[k] = #27) and (k < Length(S)) and (S[k + 1] = '[') then
      begin
        Inc(k, 2);
        while (k <= Length(S)) and not (S[k] in ['A'..'Z', 'a'..'z']) do
          Inc(k);
        if k <= Length(S) then Inc(k);
      end
      else
      begin
        Result := Result + S[k];
        Inc(k);
      end;
    end;
  end;

  function SkipLeadingAnsi(const S: string): Integer;
  begin
    Result := 1;
    while (Result <= Length(S)) and (S[Result] = #27) and (Result < Length(S)) and (S[Result + 1] = '[') do
    begin
      Inc(Result, 2);
      while (Result <= Length(S)) and not (S[Result] in ['A'..'Z', 'a'..'z']) do
        Inc(Result);
      if Result <= Length(S) then Inc(Result);
    end;
  end;

begin
  Result := AErrors;
  if (ALineOffset <= 0) or (AErrors = '') then Exit;

  TargetKey := ADelsPath + ':';
  InTargetDiag := False;
  Lines := TStringList.Create;
  try
    Lines.Text := AErrors;
    for i := 0 to Lines.Count - 1 do
    begin
      Line := Lines[i];
      PlainLine := StripAnsi(Line);
      TrimPlain := Trim(PlainLine);

      if (Pos('error[', TrimPlain) = 1) or (Pos('warning[', TrimPlain) = 1) then
      begin
        InTargetDiag := False;
        Continue;
      end;

      if Pos('--> ', TrimPlain) = 1 then
      begin
        p := Pos(TargetKey, Line);
        if p > 0 then
        begin
          InTargetDiag := True;
          NumEnd := p + Length(TargetKey);
          ColPos := NumEnd;
          while (ColPos <= Length(Line)) and (Line[ColPos] in ['0'..'9']) do
            Inc(ColPos);
          if ColPos > NumEnd then
          begin
            NumStr := Copy(Line, NumEnd, ColPos - NumEnd);
            LineNum := StrToIntDef(NumStr, 0);
            if LineNum > ALineOffset then
            begin
              LineNum := LineNum - ALineOffset;
              Lines[i] := Copy(Line, 1, NumEnd - 1) + IntToStr(LineNum) + Copy(Line, ColPos, MaxInt);
            end;
          end;
        end
        else
          InTargetDiag := False;
        Continue;
      end;

      if InTargetDiag then
      begin
        // Rewrite Rust-style numbered snippet gutter lines (allowing leading ANSI escapes)
        ScanStart := SkipLeadingAnsi(Line);
        LeadPos := ScanStart;
        while (LeadPos <= Length(Line)) and (Line[LeadPos] = ' ') do
          Inc(LeadPos);

        NumStart := LeadPos;
        NumEnd := NumStart;
        while (NumEnd <= Length(Line)) and (Line[NumEnd] in ['0'..'9']) do
          Inc(NumEnd);

        if (NumEnd > NumStart) and (NumEnd <= Length(Line)) and (Line[NumEnd] = ' ') then
        begin
          PipePos := NumEnd;
          while (PipePos <= Length(Line)) and (Line[PipePos] = ' ') do
            Inc(PipePos);
          if (PipePos <= Length(Line)) and (Line[PipePos] = '|') then
          begin
            NumStr := Copy(Line, NumStart, NumEnd - NumStart);
            LineNum := StrToIntDef(NumStr, 0);
            if LineNum > ALineOffset then
            begin
              AdjStr := IntToStr(LineNum - ALineOffset);
              PrefixWidth := NumEnd - ScanStart;
              if Length(AdjStr) < PrefixWidth then
                Lines[i] := Copy(Line, 1, ScanStart - 1) + StringOfChar(' ', PrefixWidth - Length(AdjStr)) + AdjStr + Copy(Line, NumEnd, MaxInt)
              else
                Lines[i] := Copy(Line, 1, ScanStart - 1) + AdjStr + Copy(Line, NumEnd, MaxInt);
            end;
          end;
        end;
      end;
    end;
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

function TCodeRunner.PrepareDelSafeSourceFile(const ACellId: string; const ASource: string; out ADelsPath: string; out ALineOffset: Integer): Boolean;
var
  CleanSource, SafeId, ModName, UserImports, FirstCode, LowBody: string;
  CodeLines, FinalCode: TStringList;
  i, SemiPos, LastNonEmpty: Integer;
  LastTrim, LastLow: string;
  HasModule, HasProgram, HasBegin: Boolean;
begin
  Result := False;
  ADelsPath := '';
  ALineOffset := 0;
  CleanSource := Trim(ASource);
  if CleanSource = '' then Exit;

  SafeId := '';
  for i := 1 to Length(ACellId) do
  begin
    if ACellId[i] in ['A'..'Z', 'a'..'z', '0'..'9', '_'] then
      SafeId := SafeId + ACellId[i]
    else
      SafeId := SafeId + '_';
  end;
  if SafeId = '' then SafeId := '0';
  ModName := 'cell_' + SafeId;

  CodeLines := TStringList.Create;
  FinalCode := TStringList.Create;
  try
    CodeLines.Text := CleanSource;

    // Find first non-empty, non-comment line to detect explicit module declaration
    FirstCode := '';
    for i := 0 to CodeLines.Count - 1 do
    begin
      LastTrim := Trim(CodeLines[i]);
      if (LastTrim <> '') and (Pos('//', LastTrim) <> 1) then
      begin
        FirstCode := LastTrim;
        Break;
      end;
    end;

    HasModule := (Pos('module ', LowerCase(FirstCode)) = 1);
    if HasModule then
    begin
      ModName := Trim(Copy(FirstCode, 8, MaxInt));
      SemiPos := Pos(';', ModName);
      if SemiPos > 0 then
        ModName := Trim(Copy(ModName, 1, SemiPos - 1));
      if ModName = '' then
        ModName := 'cell_' + SafeId;
      ADelsPath := FWorkspaceDir + DirectorySeparator + ModName + '.dels';
      ALineOffset := 0;
      CodeLines.SaveToFile(ADelsPath);
      Result := True;
      Exit;
    end;

    ADelsPath := FWorkspaceDir + DirectorySeparator + ModName + '.dels';
    ExtractDelSafeImports(CleanSource, UserImports);

    FinalCode.Add('module ' + ModName + ';');
    if Pos('blaise_nb', LowerCase(UserImports)) = 0 then
      FinalCode.Add('import blaise_nb;');
    if UserImports <> '' then
      FinalCode.Add(UserImports);

    LowBody := LowerCase(CleanSource);
    HasProgram := (Pos('program main;', LowBody) > 0) or (Pos('program main ', LowBody) > 0);

    if HasProgram then
    begin
      ALineOffset := FinalCode.Count;
      CodeLines.Text := CleanSource;
      LastNonEmpty := CodeLines.Count - 1;
      while (LastNonEmpty >= 0) and (Trim(CodeLines[LastNonEmpty]) = '') do
        Dec(LastNonEmpty);
      if (LastNonEmpty >= 0) and (LowerCase(Trim(CodeLines[LastNonEmpty])) = 'end.') then
        CodeLines[LastNonEmpty] := 'end ' + ModName + '.';
      FinalCode.AddStrings(CodeLines);
    end
    else
    begin
      FinalCode.Add('program Main;');
      CodeLines.Text := CleanSource;

      // Detect whether snippet already has a top-level begin block
      HasBegin := False;
      for i := 0 to CodeLines.Count - 1 do
      begin
        LastLow := LowerCase(Trim(CodeLines[i]));
        if (LastLow = 'begin') or (Pos('begin ', LastLow) = 1) then
        begin
          HasBegin := True;
          Break;
        end;
      end;

      if HasBegin then
      begin
        ALineOffset := FinalCode.Count;
        LastNonEmpty := CodeLines.Count - 1;
        while (LastNonEmpty >= 0) and (Trim(CodeLines[LastNonEmpty]) = '') do
          Dec(LastNonEmpty);
        if LastNonEmpty >= 0 then
        begin
          LastLow := LowerCase(Trim(CodeLines[LastNonEmpty]));
          if (LastLow = 'end;') or (LastLow = 'end.') then
            CodeLines[LastNonEmpty] := 'end ' + ModName + '.'
          else if Pos('end ' + LowerCase(ModName) + '.', LastLow) <> 1 then
            CodeLines.Add('end ' + ModName + '.');
        end;
        FinalCode.AddStrings(CodeLines);
      end
      else
      begin
        FinalCode.Add('begin');
        ALineOffset := FinalCode.Count;
        FinalCode.AddStrings(CodeLines);
        FinalCode.Add('end ' + ModName + '.');
      end;
    end;

    FinalCode.SaveToFile(ADelsPath);
    Result := True;
  finally
    CodeLines.Free;
    FinalCode.Free;
  end;
end;

function TCodeRunner.TranspileDelSafeSource(const ADelsPath, APrgPath: string; ALineOffset: Integer; out AErrors: string): Boolean;
var
  DelSafeExe: string;
  Proc: TProcess;
  OutStream: TMemoryStream;
  BytesRead: LongInt;
  Buffer: array[0..2047] of Byte;
  PackageDirs: TStringList;
  i: Integer;
  OutputStr: string;
begin
  Result := False;
  AErrors := '';

  DelSafeExe := FindDelSafeExe;
  if DelSafeExe = '' then
  begin
    AErrors := '[DelSafe Error] DelSafe compiler (delsafec) was not found.' + sLineBreak +
               'Install DelSafe or set the BLAISE_DELSAFE_EXE environment variable (or place DelSafe in a sibling ../DelSafe folder).' + sLineBreak;
    Exit;
  end;

  if FileExists(APrgPath) then
    DeleteFile(APrgPath);

  Proc := TProcess.Create(nil);
  OutStream := TMemoryStream.Create;
  PackageDirs := TStringList.Create;
  try
    Proc.Executable := DelSafeExe;
    Proc.Parameters.Add('emit');
    Proc.Parameters.Add('pascal');
    Proc.Parameters.Add(ADelsPath);
    Proc.Parameters.Add('-o');
    Proc.Parameters.Add(APrgPath);
    Proc.Parameters.Add('--silent');

    DiscoverPackageDirs(PackageDirs);
    for i := 0 to PackageDirs.Count - 1 do
    begin
      Proc.Parameters.Add('-I');
      Proc.Parameters.Add(PackageDirs[i]);
    end;

    Proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    Proc.Execute;
    SetCurrentProcess(Proc, FCurrentCellId);

    while Proc.Running do
    begin
      while Proc.Output.NumBytesAvailable > 0 do
      begin
        BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
        if BytesRead > 0 then
          OutStream.Write(Buffer, BytesRead);
      end;
      Sleep(10);
    end;

    while Proc.Output.NumBytesAvailable > 0 do
    begin
      BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
      if BytesRead > 0 then
        OutStream.Write(Buffer, BytesRead);
    end;

    if OutStream.Size > 0 then
    begin
      SetLength(OutputStr, OutStream.Size);
      OutStream.Position := 0;
      OutStream.Read(OutputStr[1], OutStream.Size);
      AErrors := AdjustDelSafeErrorLines(OutputStr, ADelsPath, ALineOffset);
    end;

    Result := (Proc.ExitStatus = 0) and FileExists(APrgPath);
  finally
    SetCurrentProcess(nil, '');
    Proc.Free;
    OutStream.Free;
    PackageDirs.Free;
  end;
end;

function TCodeRunner.FindPythonExe: string;
const
  PY_VERSIONS: array[1..5] of string = ('Python313', 'Python312', 'Python311', 'Python310', 'Python39');
var
  EnvPy, LocalAppData, ProgFiles, Cand, FoundPath: string;
  i: Integer;
begin
  Result := '';

  // 1. Explicit environment variable override
  EnvPy := Trim(GetEnvironmentVariable('BLAISE_PYTHON_EXE'));
  if (EnvPy <> '') and FileExists(EnvPy) then
    Exit(EnvPy);

  {$IFDEF WINDOWS}
  // 2. Dynamic user LocalAppData & ProgramFiles discovery on Windows (no hardcoded username!)
  LocalAppData := ExcludeTrailingPathDelimiter(GetEnvironmentVariable('LOCALAPPDATA'));
  ProgFiles := ExcludeTrailingPathDelimiter(GetEnvironmentVariable('ProgramFiles'));
  for i := Low(PY_VERSIONS) to High(PY_VERSIONS) do
  begin
    if LocalAppData <> '' then
    begin
      Cand := LocalAppData + '\Programs\Python\' + PY_VERSIONS[i] + '\python.exe';
      if FileExists(Cand) then Exit(Cand);
    end;
    if ProgFiles <> '' then
    begin
      Cand := ProgFiles + '\' + PY_VERSIONS[i] + '\python.exe';
      if FileExists(Cand) then Exit(Cand);
    end;
    Cand := 'C:\' + PY_VERSIONS[i] + '\python.exe';
    if FileExists(Cand) then Exit(Cand);
  end;

  FoundPath := ExeSearch('python.exe', GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) and (Pos('WindowsApps', FoundPath) = 0) then
    Exit(FoundPath);

  Result := 'python';
  {$ELSE}
  // 2. Standard Linux / macOS PATH discovery
  FoundPath := ExeSearch('python3', GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
    Exit(FoundPath);

  FoundPath := ExeSearch('python', GetEnvironmentVariable('PATH'));
  if (FoundPath <> '') and FileExists(FoundPath) then
    Exit(FoundPath);

  if FileExists('/usr/bin/python3') then Exit('/usr/bin/python3');
  if FileExists('/usr/local/bin/python3') then Exit('/usr/local/bin/python3');
  if FileExists('/opt/homebrew/bin/python3') then Exit('/opt/homebrew/bin/python3');

  Result := 'python3';
  {$ENDIF}
end;

function TCodeRunner.IsPipCommand(const ASource: string; out APipArgs: string): Boolean;
var
  Trimmed: string;
begin
  Result := False;
  APipArgs := '';
  Trimmed := Trim(ASource);
  if Trimmed = '' then Exit;

  if (Copy(Trimmed, 1, 5) = '%pip ') or (Copy(Trimmed, 1, 5) = '!pip ') then
  begin
    APipArgs := Trim(Copy(Trimmed, 6, Length(Trimmed) - 5));
    Result := True;
  end
  else if (LowerCase(Trimmed) = '%pip') or (LowerCase(Trimmed) = '!pip') then
  begin
    APipArgs := 'help';
    Result := True;
  end;
end;

procedure TCodeRunner.ExecutePip(const ACellId: string; AExecCount: Integer; const APipArgs: string; AStartTick: Int64);
var
  Proc: TProcess;
  PyExe: string;
  BytesRead: LongInt;
  Buffer: array[0..2047] of Byte;
  Chunk: string;
  ElapsedMs: Integer;
  i: Integer;
  CurArg: string;
  InQuote: Boolean;
  QuoteChar: Char;
  ArgsList: TStringList;
begin
  PyExe := FindPythonExe;
  if PyExe = '' then
  begin
    if Assigned(FOnStream) then
      FOnStream(RawUtf8(ACellId), 'stderr', '[Pip Error] Python interpreter not found.'#10);
    if Assigned(FOnReply) then
      FOnReply(RawUtf8(ACellId), 'error', AExecCount, 0);
    Exit;
  end;

  if Assigned(FOnStream) then
    FOnStream(RawUtf8(ACellId), 'stdout', RawUtf8('[Pip] Executing: python -m pip ' + APipArgs + sLineBreak));

  Proc := TProcess.Create(nil);
  ArgsList := TStringList.Create;
  try
    Proc.Executable := PyExe;
    Proc.Parameters.Add('-m');
    Proc.Parameters.Add('pip');

    // Parse command line arguments preserving quotes
    CurArg := '';
    InQuote := False;
    QuoteChar := #0;
    for i := 1 to Length(APipArgs) do
    begin
      if not InQuote and (APipArgs[i] in ['"', #39]) then
      begin
        InQuote := True;
        QuoteChar := APipArgs[i];
      end
      else if InQuote and (APipArgs[i] = QuoteChar) then
      begin
        InQuote := False;
        QuoteChar := #0;
      end
      else if not InQuote and (APipArgs[i] in [' ', #9, #10, #13]) then
      begin
        if CurArg <> '' then
        begin
          ArgsList.Add(CurArg);
          CurArg := '';
        end;
      end
      else
        CurArg := CurArg + APipArgs[i];
    end;
    if CurArg <> '' then
      ArgsList.Add(CurArg);

    for i := 0 to ArgsList.Count - 1 do
      Proc.Parameters.Add(ArgsList[i]);

    Proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    Proc.Execute;

    FInterrupted := False;
    SetCurrentProcess(Proc, ACellId);

    while Proc.Running do
    begin
      while Proc.Output.NumBytesAvailable > 0 do
      begin
        BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
        if BytesRead > 0 then
        begin
          SetString(Chunk, PAnsiChar(@Buffer[0]), BytesRead);
          if Assigned(FOnStream) then
            FOnStream(RawUtf8(ACellId), 'stdout', RawUtf8(Chunk));
        end;
      end;
      Sleep(10);
    end;

    // Read remaining bytes after exit
    while Proc.Output.NumBytesAvailable > 0 do
    begin
      BytesRead := Proc.Output.Read(Buffer, SizeOf(Buffer));
      if BytesRead > 0 then
      begin
        SetString(Chunk, PAnsiChar(@Buffer[0]), BytesRead);
        if Assigned(FOnStream) then
          FOnStream(RawUtf8(ACellId), 'stdout', RawUtf8(Chunk));
      end;
    end;

    ElapsedMs := GetTickCount64() - AStartTick;

    if Assigned(FOnReply) then
    begin
      if FInterrupted then
        FOnReply(RawUtf8(ACellId), 'aborted', AExecCount, ElapsedMs)
      else if Proc.ExitStatus = 0 then
        FOnReply(RawUtf8(ACellId), 'success', AExecCount, ElapsedMs)
      else
        FOnReply(RawUtf8(ACellId), 'error', AExecCount, ElapsedMs);
    end;
  finally
    SetCurrentProcess(nil, '');
    ArgsList.Free;
    Proc.Free;
  end;
end;

procedure TCodeRunner.ExecuteCell(const ACellId: string; AExecCount: Integer; const ASource: string; const ALanguage: string; const AParamsJson: string);
var
  DelsPath, PrgPath, ExePath, Errors: string;
  HashPath, CurrentHash, CachedHash: string;
  StartTick, CompileStart: Int64;
  ElapsedMs: Integer;
  PipArgs: string;
  SafeId, Lang: string;
  LineOffset: Integer;
  CacheHit: Boolean;
  SL: TStringList;
begin
  FProcLock.Enter;
  try
    FInterrupted := False;
    FCurrentCellId := ACellId;
  finally
    FProcLock.Leave;
  end;

  EnsureSessionDaemon;
  StartTick := GetTickCount64();

  // Intercept %pip or !pip magic commands
  if IsPipCommand(ASource, PipArgs) then
  begin
    ExecutePip(ACellId, AExecCount, PipArgs, StartTick);
    Exit;
  end;

  Lang := LowerCase(Trim(ALanguage));
  if Lang = '' then Lang := 'pascal';

  SafeId := ACellId;
  SafeId := StringReplace(SafeId, '-', '_', [rfReplaceAll]);
  SafeId := StringReplace(SafeId, ' ', '_', [rfReplaceAll]);

  ExePath := FWorkspaceDir + DirectorySeparator + 'cell_' + SafeId + {$ifdef WINDOWS}'.exe'{$else}''{$endif};
  HashPath := FWorkspaceDir + DirectorySeparator + 'cell_' + SafeId + '.hash';
  CurrentHash := ComputeSourceHash(Lang + #0 + Trim(ASource));

  // Check compilation cache
  CacheHit := False;
  if FileExists(ExePath) and FileExists(HashPath) then
  begin
    SL := TStringList.Create;
    try
      try
        SL.LoadFromFile(HashPath);
        CachedHash := Trim(SL.Text);
        if (CachedHash <> '') and (CachedHash = CurrentHash) then
          CacheHit := True;
      except
        CacheHit := False;
      end;
    finally
      SL.Free;
    end;
  end;

  if CacheHit then
  begin
    FLastCompileMs := 0;
    FLastCacheHit := True;
    if Assigned(FOnStream) then
      FOnStream(RawUtf8(ACellId), 'stdout', '[Kernel] Code unchanged. Executing cached binary (0ms compilation)...'#10);

    ExecuteBinary(ACellId, ExePath, AExecCount, StartTick, AParamsJson);
    Exit;
  end;

  // Cache miss: Prepare source and compile
  CompileStart := GetTickCount64();
  FLastCacheHit := False;
  if Lang = 'delsafe' then
  begin
    LineOffset := 0;
    if not PrepareDelSafeSourceFile(ACellId, ASource, DelsPath, LineOffset) then
    begin
      if Assigned(FOnReply) then
        FOnReply(RawUtf8(ACellId), 'error', AExecCount, 0);
      Exit;
    end;

    PrgPath := FWorkspaceDir + DirectorySeparator + 'cell_' + SafeId + '.lpr';
    if Assigned(FOnStream) then
      FOnStream(RawUtf8(ACellId), 'stdout', '[Kernel] Transpiling DelSafe -> Free Pascal (delsafec)...'#10);

    if not TranspileDelSafeSource(DelsPath, PrgPath, LineOffset, Errors) then
    begin
      if FileExists(HashPath) then
        DeleteFile(HashPath);
      ElapsedMs := GetTickCount64() - StartTick;
      if FInterrupted then
      begin
        if Assigned(FOnReply) then
          FOnReply(RawUtf8(ACellId), 'aborted', AExecCount, ElapsedMs);
      end
      else
      begin
        if Assigned(FOnStream) then
          FOnStream(RawUtf8(ACellId), 'stderr', RawUtf8(Errors));
        if Assigned(FOnReply) then
          FOnReply(RawUtf8(ACellId), 'error', AExecCount, ElapsedMs);
      end;
      Exit;
    end;

    if Assigned(FOnStream) then
      FOnStream(RawUtf8(ACellId), 'stdout', '[Kernel] Compiling generated Pascal with Free Pascal (FPC 3.2.2)...'#10);
  end
  else
  begin
    if not PrepareSourceFile(ACellId, ASource, PrgPath) then
    begin
      if Assigned(FOnReply) then
        FOnReply(RawUtf8(ACellId), 'error', AExecCount, 0);
      Exit;
    end;

    // Stream notification: Compiling
    if Assigned(FOnStream) then
      FOnStream(RawUtf8(ACellId), 'stdout', '[Kernel] Compiling with Free Pascal (FPC 3.2.2)...'#10);
  end;

  if not CompileSource(PrgPath, ExePath, Errors) then
  begin
    if FileExists(HashPath) then
      DeleteFile(HashPath);
    ElapsedMs := GetTickCount64() - StartTick;
    if FInterrupted then
    begin
      if Assigned(FOnReply) then
        FOnReply(RawUtf8(ACellId), 'aborted', AExecCount, ElapsedMs);
    end
    else
    begin
      if Assigned(FOnStream) then
        FOnStream(RawUtf8(ACellId), 'stderr', RawUtf8(Errors));
      if Assigned(FOnReply) then
        FOnReply(RawUtf8(ACellId), 'error', AExecCount, ElapsedMs);
    end;
    Exit;
  end;

  FLastCompileMs := Integer(GetTickCount64() - CompileStart);

  // Save successful hash to cache file
  SL := TStringList.Create;
  try
    try
      SL.Text := CurrentHash;
      SL.SaveToFile(HashPath);
    except
    end;
  finally
    SL.Free;
  end;

  // Execute the compiled program
  ExecuteBinary(ACellId, ExePath, AExecCount, StartTick, AParamsJson);
end;

end.
