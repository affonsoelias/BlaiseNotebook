unit ServerApp;

{
  ServerApp - BlaiseNotebook HTTP & WebSocket Server (Synopse mORMot 2)
  ---------------------------------------------------------------------
  Streamlined native server providing:
  - Health/status REST endpoint (GET /api/status)
  - Real-time notebook kernel WebSocket (/ws)
  - Safe local ecosystem package assets (GET /pkg-assets/<pkg>/<file>)
  - Automatic CORS headers for local development
  - Static file hosting for dist/ with SPA History API fallback
}

{$I mormot.defines.inc}

interface

uses
  sysutils,
  classes,
  dateutils,
  mormot.core.base,
  mormot.core.os,
  mormot.core.text,
  mormot.net.http,
  mormot.net.server,
  mormot.net.ws.core,
  mormot.net.ws.server,
  NotebookKernel,
  uCodeRunner;

type
  { Main mORMot 2 Native Server Application for BlaiseNotebook }
  TBlaiseServerApp = class
  private
    FPort: RawUtf8;
    FDistPath: string;
    FServer: TWebSocketServer;
    FNotebookProtocol: TNotebookWebSocketProtocol;
    FStartTime: TDateTime;
    FRequestCount: Int64;
    function ResolvePackageAsset(const APkgName, ARelPath: string): string;
    function DoRequest(Ctxt: THttpServerRequestAbstract): cardinal;
  public
    constructor Create(const APort: RawUtf8 = '8090'; const ADistPath: string = '../dist');
    destructor Destroy; override;
    procedure BroadcastEvent(const EventName, DataJson: RawUtf8);
    property Port: RawUtf8 read FPort;
    property RequestCount: Int64 read FRequestCount;
  end;

implementation

{ TBlaiseServerApp }

constructor TBlaiseServerApp.Create(const APort: RawUtf8; const ADistPath: string);
begin
  inherited Create;
  FPort := APort;
  FDistPath := ADistPath;
  FStartTime := Now;
  FRequestCount := 0;

  FServer := TWebSocketServer.Create(FPort, nil, nil, 'blaisenotebook', 4);
  FNotebookProtocol := TNotebookWebSocketProtocol.CreateProtocol('ws');
  FServer.WebSocketProtocols.Add(FNotebookProtocol);
  FServer.OnRequest := DoRequest;
end;

destructor TBlaiseServerApp.Destroy;
begin
  FServer.Free;
  inherited Destroy;
end;

procedure TBlaiseServerApp.BroadcastEvent(const EventName, DataJson: RawUtf8);
var
  Frame: TWebSocketFrame;
  Payload: RawUtf8;
begin
  Payload := '{"event":"' + EventName + '","data":' + DataJson + '}';
  Frame.opcode := focText;
  Frame.payload := Payload;
  FServer.WebSocketBroadcast(Frame);
end;

function TBlaiseServerApp.ResolvePackageAsset(const APkgName, ARelPath: string): string;
var
  RelNative, UserCwd, GlobalDir, Candidate: string;
begin
  Result := '';
  RelNative := StringReplace(ARelPath, '/', DirectorySeparator, [rfReplaceAll]);

  // 1. User project packages from BLAISE_USER_CWD
  UserCwd := Trim(GetEnvironmentVariable('BLAISE_USER_CWD'));
  if UserCwd <> '' then
  begin
    Candidate := ExpandFileName(ExcludeTrailingPathDelimiter(UserCwd) + DirectorySeparator + 'packages' + DirectorySeparator + APkgName + DirectorySeparator + 'assets' + DirectorySeparator + RelNative);
    if FileExists(Candidate) and not DirectoryExists(Candidate) then
      Exit(Candidate);
  end;

  // 2. Global user packages (~/.blaisenotebook/packages)
  GlobalDir := GetUserHomeBlaiseDir;
  if GlobalDir <> '' then
  begin
    Candidate := ExpandFileName(GlobalDir + DirectorySeparator + 'packages' + DirectorySeparator + APkgName + DirectorySeparator + 'assets' + DirectorySeparator + RelNative);
    if FileExists(Candidate) and not DirectoryExists(Candidate) then
      Exit(Candidate);
  end;

  // 3. Current working directory ./packages
  Candidate := ExpandFileName('packages' + DirectorySeparator + APkgName + DirectorySeparator + 'assets' + DirectorySeparator + RelNative);
  if FileExists(Candidate) and not DirectoryExists(Candidate) then
    Exit(Candidate);

  // 4. Unified server workspace packages
  Candidate := ExpandFileName(ResolveDefaultWorkspaceDir + DirectorySeparator + 'packages' + DirectorySeparator + APkgName + DirectorySeparator + 'assets' + DirectorySeparator + RelNative);
  if FileExists(Candidate) and not DirectoryExists(Candidate) then
    Exit(Candidate);

  // 5. Built-in external packages
  Candidate := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + DirectorySeparator + 'packages' + DirectorySeparator + 'external' + DirectorySeparator + APkgName + DirectorySeparator + 'assets' + DirectorySeparator + RelNative);
  if FileExists(Candidate) and not DirectoryExists(Candidate) then
    Exit(Candidate);
end;

function TBlaiseServerApp.DoRequest(Ctxt: THttpServerRequestAbstract): cardinal;
var
  LocalFile, DistIndex, Ext, PkgName, AssetRel, AssetPath: string;
  CleanUrl: RawUtf8;
  qPos: Integer;
begin
  Inc(FRequestCount);

  // 0. Extract CleanUrl without query parameters (?v=... or #anchor)
  CleanUrl := Ctxt.Url;
  qPos := Pos('?', CleanUrl);
  if qPos > 0 then
    CleanUrl := Copy(CleanUrl, 1, qPos - 1);
  qPos := Pos('#', CleanUrl);
  if qPos > 0 then
    CleanUrl := Copy(CleanUrl, 1, qPos - 1);

  // 1. CORS Pre-flight and Headers
  Ctxt.OutCustomHeaders := 'Access-Control-Allow-Origin: *'#13#10 +
                           'Access-Control-Allow-Headers: Content-Type, Authorization, X-Requested-With'#13#10 +
                           'Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS';
  if Ctxt.Method = 'OPTIONS' then
  begin
    Ctxt.OutContent := '';
    Result := HTTP_SUCCESS;
    Exit;
  end;

  // 2. REST API: GET /api/status
  if (Ctxt.Method = 'GET') and (CleanUrl = '/api/status') then
  begin
    Ctxt.OutContentType := JSON_CONTENT_TYPE;
    Ctxt.OutContent :=
      '{"status":"online"' +
      ',"service":"BlaiseNotebook"' +
      ',"engine":"Synopse mORMot 2"' +
      ',"port":' + FPort +
      ',"uptimeSeconds":' + IntToStr(SecondsBetween(Now, FStartTime)) +
      ',"requestsServed":' + IntToStr(FRequestCount) +
      ',"activeWebSockets":' + IntToStr(FServer.WebSocketConnections) + '}';
    Result := HTTP_SUCCESS;
    Exit;
  end;

  // 3. Safe local ecosystem package assets: GET /pkg-assets/<pkg>/<file>
  if (Ctxt.Method = 'GET') and (Pos('/pkg-assets/', string(CleanUrl)) = 1) then
  begin
    LocalFile := Copy(string(CleanUrl), Length('/pkg-assets/') + 1, MaxInt);
    if (LocalFile <> '') and (Pos('..', LocalFile) = 0) and (Pos('\', LocalFile) = 0) then
    begin
      qPos := Pos('/', LocalFile);
      if qPos > 1 then
      begin
        PkgName := Copy(LocalFile, 1, qPos - 1);
        AssetRel := Copy(LocalFile, qPos + 1, MaxInt);
        if (PkgName <> '') and (AssetRel <> '') then
        begin
          AssetPath := ResolvePackageAsset(PkgName, AssetRel);
          if AssetPath <> '' then
            Exit(Ctxt.SetOutFile(AssetPath, False));
        end;
      end;
    end;
    Ctxt.OutContentType := TEXT_CONTENT_TYPE;
    Ctxt.OutContent := '404 Package Asset Not Found: ' + CleanUrl;
    Result := HTTP_NOTFOUND;
    Exit;
  end;

  // 4. Static File Server & SPA History Fallback
  if (FDistPath <> '') and DirectoryExists(FDistPath) then
  begin
    if (CleanUrl <> '') and (CleanUrl <> '/') then
    begin
      LocalFile := FDistPath + DirectorySeparator + StringReplace(Copy(CleanUrl, 2, MaxInt), '/', DirectorySeparator, [rfReplaceAll]);
      if FileExists(LocalFile) and not DirectoryExists(LocalFile) then
        Exit(Ctxt.SetOutFile(LocalFile, False));

      // If a specific file asset (.js, .css, .png, etc.) was requested but not found on disk,
      // return 404 instead of returning index.html (which would cause JavaScript syntax errors).
      Ext := LowerCase(ExtractFileExt(LocalFile));
      if (Ext = '.js') or (Ext = '.css') or (Ext = '.png') or (Ext = '.jpg') or (Ext = '.jpeg') or
         (Ext = '.svg') or (Ext = '.ico') or (Ext = '.woff') or (Ext = '.woff2') or (Ext = '.ttf') or
         (Ext = '.eot') or (Ext = '.map') or (Ext = '.json') or (Ext = '.wasm') then
      begin
        // Outdated bundle fallback: if an older main.<hash>.js was requested, gracefully fallback to main.js!
        if (Ext = '.js') and (Pos('main.', LowerCase(ExtractFileName(LocalFile))) = 1) and
           FileExists(FDistPath + DirectorySeparator + 'js' + DirectorySeparator + 'main.js') then
          Exit(Ctxt.SetOutFile(FDistPath + DirectorySeparator + 'js' + DirectorySeparator + 'main.js', False));

        Ctxt.OutContentType := TEXT_CONTENT_TYPE;
        Ctxt.OutContent := '404 File Not Found: ' + CleanUrl;
        Result := HTTP_NOTFOUND;
        Exit;
      end;
    end;

    // SPA History API fallback: returns index.html for client-side routes
    DistIndex := FDistPath + DirectorySeparator + 'index.html';
    if FileExists(DistIndex) then
      Exit(Ctxt.SetOutFile(DistIndex, False));
  end;

  // 5. Root Fallback
  Ctxt.OutContentType := TEXT_CONTENT_TYPE;
  Ctxt.OutContent := 'BlaiseNotebook Native Server (mORMot 2) Online (port ' + FPort + ')';
  Result := HTTP_SUCCESS;
end;

end.
