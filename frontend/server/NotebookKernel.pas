unit NotebookKernel;

{
  NotebookKernel - High-Throughput mORMot 2 WebSocket Kernel Engine
  Part of BlaiseNotebook Suite (Modified LGPL v2.1 with Linking Exception)

  Supports:
  - Non-blocking worker thread cell execution with instant interrupt
  - Multi-Kernel / Per-Workspace isolation (TKernelSessionManager)
  - Dedicated Python session daemon port per browser tab / session
}

{$I mormot.defines.inc}

interface

uses
  SysUtils, Classes, Variants, SyncObjs, Sockets,
  mormot.core.base,
  mormot.core.json,
  mormot.core.variants,
  mormot.core.data,
  mormot.net.ws.core,
  mormot.net.ws.server,
  uCodeRunner;

type
  { TKernelSessionManager - Manages isolated TCodeRunner + Python daemon per session ID }
  TKernelSessionManager = class
  private
    FLock: TCriticalSection;
    FSessionIds: TStringList;
    FBaseWorkspace: string;
    function SanitizeSessionId(const ASessionId: string): string;
    function IsPortFree(APort: Word): Boolean;
    function AllocateDaemonPort: Integer;
  public
    constructor Create(const ABaseWorkspace: string = '');
    destructor Destroy; override;

    function GetOrCreateSession(const ASessionId: string): TCodeRunner;
    function CloseSession(const ASessionId: string): Boolean;
    function GetSessionCount: Integer;
    function ListSessionsJson: RawUtf8;
  end;

  { TNotebookWebSocketProtocol - Handles Jupyter-compatible WebSocket messages }
  TNotebookWebSocketProtocol = class(TWebSocketProtocolChat)
  private
    FSessionMgr: TKernelSessionManager;
    FOwnsSessionMgr: Boolean;
    FSessionId: string;
    FRunner: TCodeRunner;
    FCurrentSender: TWebSocketProcess;
    FSendLock: TCriticalSection;
    FIsExecuting: Boolean;
    procedure BindRunner(const ASessionId: string);
    procedure SafeSendJson(ASender: TWebSocketProcess; const AJson: RawUtf8);
    procedure HandleStreamOutput(const ACellId, AStreamType, AText: RawUtf8);
    procedure HandleDisplayData(const ACellId, APayloadJson: RawUtf8);
    procedure HandleExecuteReply(const ACellId, AStatus: RawUtf8; AExecCount, ATimeMs: Integer);
  protected
    procedure OnIncoming(Sender: TWebSocketProcess; const Frame: TWebSocketFrame);
  public
    constructor CreateProtocol(const AUri: RawUtf8 = 'ws'; ASessionMgr: TKernelSessionManager = nil);
    destructor Destroy; override;
    function Clone(const aClientUri: RawUtf8): TWebSocketProtocol; override;

    property Runner: TCodeRunner read FRunner;
    property SessionId: string read FSessionId;
  end;

  { TExecuteCellThread - Runs cell compile/execute off the WS receive thread so interrupts arrive immediately }
  TExecuteCellThread = class(TThread)
  private
    FOwner: TNotebookWebSocketProtocol;
    FSender: TWebSocketProcess;
    FRunner: TCodeRunner;
    FCellId: string;
    FSource: string;
    FLanguage: string;
    FParamsJson: string;
    FExecCount: Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TNotebookWebSocketProtocol; ASender: TWebSocketProcess;
      ARunner: TCodeRunner; const ACellId: string; AExecCount: Integer;
      const ASource, ALanguage: string; const AParamsJson: string = '');
  end;

implementation

{ TKernelSessionManager }

constructor TKernelSessionManager.Create(const ABaseWorkspace: string);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSessionIds := TStringList.Create;
  FSessionIds.CaseSensitive := False;
  if ABaseWorkspace <> '' then
    FBaseWorkspace := ABaseWorkspace
  else
    FBaseWorkspace := ResolveDefaultWorkspaceDir;
  ForceDirectories(FBaseWorkspace);
end;

destructor TKernelSessionManager.Destroy;
var
  i: Integer;
  R: TCodeRunner;
begin
  FLock.Enter;
  try
    for i := 0 to FSessionIds.Count - 1 do
    begin
      R := TCodeRunner(FSessionIds.Objects[i]);
      if R <> nil then
      begin
        try
          R.Interrupt('');
          R.Free;
        except
        end;
      end;
    end;
    FSessionIds.Clear;
  finally
    FLock.Leave;
  end;
  FSessionIds.Free;
  FLock.Free;
  inherited Destroy;
end;

function TKernelSessionManager.SanitizeSessionId(const ASessionId: string): string;
var
  i: Integer;
  Ch: Char;
begin
  Result := '';
  for i := 1 to Length(ASessionId) do
  begin
    Ch := ASessionId[i];
    if Ch in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-'] then
      Result := Result + Ch;
    if Length(Result) >= 48 then
      Break;
  end;
  if Result = '' then
    Result := 'default';
end;

function TKernelSessionManager.IsPortFree(APort: Word): Boolean;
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
    Addr.sin_addr.s_addr := htonl($7F000001); // 127.0.0.1
    Res := fpBind(S, @Addr, SizeOf(Addr));
    Result := (Res = 0);
  finally
    CloseSocket(S);
  end;
end;

function TKernelSessionManager.AllocateDaemonPort: Integer;
var
  Cand, i: Integer;
  Used: Boolean;
  R: TCodeRunner;
begin
  for Cand := 9100 to 9199 do
  begin
    Used := False;
    for i := 0 to FSessionIds.Count - 1 do
    begin
      R := TCodeRunner(FSessionIds.Objects[i]);
      if (R <> nil) and (R.DaemonPort = Cand) then
      begin
        Used := True;
        Break;
      end;
    end;
    if (not Used) and IsPortFree(Word(Cand)) then
      Exit(Cand);
  end;
  Result := 9199;
end;

function TKernelSessionManager.GetOrCreateSession(const ASessionId: string): TCodeRunner;
var
  SafeId, SessWs: string;
  Idx, Port: Integer;
begin
  SafeId := SanitizeSessionId(ASessionId);
  FLock.Enter;
  try
    Idx := FSessionIds.IndexOf(SafeId);
    if Idx >= 0 then
      Exit(TCodeRunner(FSessionIds.Objects[Idx]));

    if SameText(SafeId, 'default') then
    begin
      SessWs := FBaseWorkspace;
      Port := 9099;
    end
    else
    begin
      SessWs := FBaseWorkspace + DirectorySeparator + 'sessions' + DirectorySeparator + SafeId;
      ForceDirectories(SessWs);
      Port := AllocateDaemonPort;
    end;

    Result := TCodeRunner.Create(SessWs, Port);
    Result.SessionId := SafeId;
    FSessionIds.AddObject(SafeId, Result);
  finally
    FLock.Leave;
  end;
end;

function TKernelSessionManager.CloseSession(const ASessionId: string): Boolean;
var
  SafeId: string;
  Idx: Integer;
  R: TCodeRunner;
begin
  Result := False;
  SafeId := SanitizeSessionId(ASessionId);
  FLock.Enter;
  try
    Idx := FSessionIds.IndexOf(SafeId);
    if Idx < 0 then Exit;
    R := TCodeRunner(FSessionIds.Objects[Idx]);
    if SameText(SafeId, 'default') then
    begin
      if R <> nil then
      begin
        R.Interrupt('');
        R.RestartKernel('');
      end;
      Exit(True);
    end;

    FSessionIds.Delete(Idx);
    if R <> nil then
    begin
      try
        R.Interrupt('');
        R.Free;
      except
      end;
    end;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TKernelSessionManager.GetSessionCount: Integer;
begin
  FLock.Enter;
  try
    Result := FSessionIds.Count;
  finally
    FLock.Leave;
  end;
end;

function TKernelSessionManager.ListSessionsJson: RawUtf8;
var
  i: Integer;
  R: TCodeRunner;
  OutDoc: TDocVariantData;
  ItemDoc: TDocVariantData;
  Arr: Variant;
begin
  FLock.Enter;
  try
    Arr := _ArrFast([]);
    for i := 0 to FSessionIds.Count - 1 do
    begin
      R := TCodeRunner(FSessionIds.Objects[i]);
      if R <> nil then
      begin
        ItemDoc.InitFast;
        ItemDoc.AddValue('session_id', RawUtf8(R.SessionId));
        ItemDoc.AddValue('daemon_port', R.DaemonPort);
        TDocVariantData(Arr).AddItem(Variant(ItemDoc));
        ItemDoc.Clear;
      end;
    end;
    OutDoc.InitFast;
    OutDoc.AddValue('event', 'sessions_list');
    OutDoc.AddValue('count', FSessionIds.Count);
    OutDoc.AddValue('sessions', Arr);
    Result := OutDoc.ToJson;
  finally
    FLock.Leave;
  end;
end;

{ TExecuteCellThread }

constructor TExecuteCellThread.Create(AOwner: TNotebookWebSocketProtocol; ASender: TWebSocketProcess;
  ARunner: TCodeRunner; const ACellId: string; AExecCount: Integer;
  const ASource, ALanguage: string; const AParamsJson: string);
begin
  inherited Create(True);
  FreeOnTerminate := True;
  FOwner := AOwner;
  FSender := ASender;
  FRunner := ARunner;
  FCellId := ACellId;
  FExecCount := AExecCount;
  FSource := ASource;
  FLanguage := ALanguage;
  FParamsJson := AParamsJson;
  Start;
end;

procedure TExecuteCellThread.Execute;
begin
  FOwner.FSendLock.Enter;
  try
    FOwner.FCurrentSender := FSender;
  finally
    FOwner.FSendLock.Leave;
  end;

  try
    if FRunner <> nil then
      FRunner.ExecuteCell(FCellId, FExecCount, FSource, FLanguage, FParamsJson);
  finally
    FOwner.FSendLock.Enter;
    try
      FOwner.FCurrentSender := nil;
      FOwner.FIsExecuting := False;
    finally
      FOwner.FSendLock.Leave;
    end;
  end;
end;

{ TNotebookWebSocketProtocol }

constructor TNotebookWebSocketProtocol.CreateProtocol(const AUri: RawUtf8; ASessionMgr: TKernelSessionManager);
begin
  inherited Create('blaise-kernel', AUri);
  if ASessionMgr <> nil then
  begin
    FSessionMgr := ASessionMgr;
    FOwnsSessionMgr := False;
  end
  else
  begin
    FSessionMgr := TKernelSessionManager.Create('');
    FOwnsSessionMgr := True;
  end;
  FSessionId := '';
  FRunner := nil;
  FSendLock := TCriticalSection.Create;
  FIsExecuting := False;
  OnIncomingFrame := OnIncoming;
end;

destructor TNotebookWebSocketProtocol.Destroy;
begin
  if FOwnsSessionMgr then
    FSessionMgr.Free;
  FSendLock.Free;
  inherited Destroy;
end;

procedure TNotebookWebSocketProtocol.BindRunner(const ASessionId: string);
begin
  FRunner := FSessionMgr.GetOrCreateSession(ASessionId);
  FSessionId := FRunner.SessionId;
  FRunner.OnStream := HandleStreamOutput;
  FRunner.OnDisplay := HandleDisplayData;
  FRunner.OnReply := HandleExecuteReply;
end;

function TNotebookWebSocketProtocol.Clone(const aClientUri: RawUtf8): TWebSocketProtocol;
begin
  Result := TNotebookWebSocketProtocol.CreateProtocol(fUri, FSessionMgr);
end;

procedure TNotebookWebSocketProtocol.SafeSendJson(ASender: TWebSocketProcess; const AJson: RawUtf8);
begin
  if ASender = nil then Exit;
  FSendLock.Enter;
  try
    SendFrameJson(ASender, AJson);
  finally
    FSendLock.Leave;
  end;
end;

procedure TNotebookWebSocketProtocol.HandleStreamOutput(const ACellId, AStreamType, AText: RawUtf8);
var
  Doc: TDocVariantData;
  PayloadJson: RawUtf8;
begin
  Doc.InitFast;
  Doc.AddValue('event', 'stream');
  Doc.AddValue('cell_id', ACellId);
  Doc.AddValue('stream_type', AStreamType);
  Doc.AddValue('text', AText);
  PayloadJson := Doc.ToJson;

  SafeSendJson(FCurrentSender, PayloadJson);
end;

procedure TNotebookWebSocketProtocol.HandleDisplayData(const ACellId, APayloadJson: RawUtf8);
var
  Doc: TDocVariantData;
  ParsedPayload: Variant;
  OutJson: RawUtf8;
begin
  Doc.InitFast;
  Doc.AddValue('event', 'display_data');
  Doc.AddValue('cell_id', ACellId);

  ParsedPayload := Null;
  TDocVariantData(ParsedPayload).InitJson(APayloadJson, JSON_FAST);
  Doc.AddValue('payload', ParsedPayload);
  OutJson := Doc.ToJson;

  SafeSendJson(FCurrentSender, OutJson);
end;

procedure TNotebookWebSocketProtocol.HandleExecuteReply(const ACellId, AStatus: RawUtf8; AExecCount, ATimeMs: Integer);
var
  Doc: TDocVariantData;
  OutJson: RawUtf8;
begin
  Doc.InitFast;
  Doc.AddValue('event', 'execute_reply');
  Doc.AddValue('cell_id', ACellId);
  Doc.AddValue('status', AStatus);
  Doc.AddValue('execution_count', AExecCount);
  Doc.AddValue('execution_time_ms', ATimeMs);
  OutJson := Doc.ToJson;

  SafeSendJson(FCurrentSender, OutJson);
end;

procedure TNotebookWebSocketProtocol.OnIncoming(Sender: TWebSocketProcess; const Frame: TWebSocketFrame);
var
  Doc, StatsDoc: TDocVariantData;
  Action, CellId, Language, Source, SessReq, StatsRaw: RawUtf8;
  ParamsJson: string;
  ParamsVar: Variant;
  ExecCount: Integer;
  DsExe: string;
  AlreadyBusy: Boolean;
begin
  case Frame.opcode of
    focText:
      begin
        Doc.Init;
        try
          if not Doc.InitJson(Frame.payload, JSON_FAST) then Exit;

          Action := Doc.GetValueOrDefault('action', '');

          if Action = 'attach_session' then
          begin
            SessReq := Doc.GetValueOrDefault('session_id', 'default');
            BindRunner(string(SessReq));
            SafeSendJson(Sender, '{"event":"session_attached","session_id":"' + RawUtf8(FSessionId) +
              '","daemon_port":' + RawUtf8(IntToStr(FRunner.DaemonPort)) +
              ',"active_sessions":' + RawUtf8(IntToStr(FSessionMgr.GetSessionCount)) + '}');
            Exit;
          end
          else if Action = 'close_session' then
          begin
            SessReq := Doc.GetValueOrDefault('session_id', RawUtf8(FSessionId));
            if SameText(string(SessReq), FSessionId) then
            begin
              FRunner := nil;
            end;
            FSessionMgr.CloseSession(string(SessReq));
            SafeSendJson(Sender, '{"event":"session_closed","session_id":"' + SessReq +
              '","active_sessions":' + RawUtf8(IntToStr(FSessionMgr.GetSessionCount)) + '}');
            Exit;
          end
          else if Action = 'list_sessions' then
          begin
            SafeSendJson(Sender, FSessionMgr.ListSessionsJson);
            Exit;
          end;

          // Lazily attach to 'default' session if client didn't call attach_session first
          if FRunner = nil then
            BindRunner('default');

          if Action = 'execute_cell' then
          begin
            CellId := Doc.GetValueOrDefault('cell_id', '');
            ExecCount := Doc.GetValueOrDefault('execution_count', 1);
            Language := Doc.GetValueOrDefault('language', 'pascal');
            Source := Doc.GetValueOrDefault('source', '');
            ParamsVar := Doc.GetValueOrDefault('params', Null);
            if (not VarIsNull(ParamsVar)) and (not VarIsEmpty(ParamsVar)) and
               (VarType(ParamsVar) = DocVariantType.VarType) then
              ParamsJson := string(TDocVariantData(ParamsVar).ToJson)
            else
              ParamsJson := '';

            FSendLock.Enter;
            try
              AlreadyBusy := FIsExecuting;
              if not AlreadyBusy then
                FIsExecuting := True;
            finally
              FSendLock.Leave;
            end;

            if AlreadyBusy then
            begin
              SafeSendJson(Sender, '{"event":"stream","cell_id":"' + CellId +
                '","stream_type":"stderr","text":"[Kernel] Busy executing another cell. Wait or click Interrupt.\n"}');
              SafeSendJson(Sender, '{"event":"execute_reply","cell_id":"' + CellId +
                '","status":"error","execution_count":' + RawUtf8(IntToStr(ExecCount)) +
                ',"execution_time_ms":0}');
            end
            else
              TExecuteCellThread.Create(Self, Sender, FRunner, string(CellId), ExecCount, string(Source), string(Language), ParamsJson);
          end
          else if Action = 'kernel_info' then
          begin
            if FRunner.IsDelSafeAvailable(DsExe) then
              SafeSendJson(Sender, '{"event":"kernel_info","delsafe_available":true,"session_id":"' + RawUtf8(FSessionId) + '","daemon_port":' + RawUtf8(IntToStr(FRunner.DaemonPort)) + '}')
            else
              SafeSendJson(Sender, '{"event":"kernel_info","delsafe_available":false,"session_id":"' + RawUtf8(FSessionId) + '","daemon_port":' + RawUtf8(IntToStr(FRunner.DaemonPort)) + '}');
          end
          else if Action = 'kernel_stats' then
          begin
            StatsRaw := FRunner.GetKernelStatsJson;
            StatsDoc.Init;
            try
              if StatsDoc.InitJson(StatsRaw, JSON_FAST) then
              begin
                StatsDoc.AddValue('active_sessions', FSessionMgr.GetSessionCount);
                SafeSendJson(Sender, StatsDoc.ToJson);
              end
              else
                SafeSendJson(Sender, StatsRaw);
            finally
              StatsDoc.Clear;
            end;
          end
          else if (Action = 'interrupt_cell') or (Action = 'interrupt') then
          begin
            CellId := Doc.GetValueOrDefault('cell_id', '');
            FRunner.Interrupt(string(CellId));
            SafeSendJson(Sender, '{"event":"interrupt_reply","status":"interrupted"}');
          end
          else if Action = 'interrupt_all' then
          begin
            FRunner.Interrupt('');
            SafeSendJson(Sender, '{"event":"interrupt_reply","status":"interrupted"}');
          end
          else if (Action = 'restart_kernel') or (Action = 'restart') then
          begin
            CellId := Doc.GetValueOrDefault('cell_id', '');
            FRunner.Interrupt('');
            FSendLock.Enter;
            try
              FCurrentSender := Sender;
            finally
              FSendLock.Leave;
            end;
            try
              FRunner.RestartKernel(string(CellId));
            finally
              FSendLock.Enter;
              try
                FCurrentSender := nil;
                FIsExecuting := False;
              finally
                FSendLock.Leave;
              end;
            end;
            SafeSendJson(Sender, '{"event":"kernel_restarted","status":"success"}');
          end;
        finally
          Doc.Clear;
        end;
      end;
  end;
end;

end.
