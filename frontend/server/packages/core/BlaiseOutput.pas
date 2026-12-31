unit BlaiseOutput;

{
  BlaiseOutput - Interactive Output Protocol for BlaiseNotebook
  Part of BlaiseNotebook Suite (Modified LGPL v2.1 with Linking Exception)
  
  Allows Object Pascal scripts executing in a cell to emit structured outputs
  (rich data tables, Chart.js visual configurations) directly to
  the BlaiseVue frontend via JSON magic stream delimiters.
}

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes;

const
  BLAISE_PAYLOAD_TAG = '@@BLAISE_PAYLOAD@@:';

type
  TBlaiseOutput = class
  public
    class procedure Print(const S: string);
    class procedure ShowTable(const ATitle: string; const AColumns: array of string; const ARowsJson: string);
    class procedure ShowChart(const ATitle, AChartType, ADataJson: string; const AOptionsJson: string = '{}');
  end;

// Global helper procedures for intuitive cell scripts
procedure ShowTable(const ATitle: string; const AColumns: array of string; const ARowsJson: string);
procedure ShowChart(const ATitle, AChartType, ADataJson: string; const AOptionsJson: string = '{}');
procedure ShowText(const S: string);

// Inline Interactive Widgets (Milestone 7.1 — runtime BLAISE_PARAM_* env vars, 0ms cache re-run)
function WidgetSlider(const AName, ALabel: string; AMin, AMax, AStep, ADefault: Double): Double;
function WidgetIntSlider(const AName, ALabel: string; AMin, AMax, AStep, ADefault: Integer): Integer;
function WidgetCheckbox(const AName, ALabel: string; ADefault: Boolean): Boolean;
function WidgetSelect(const AName, ALabel: string; const AOptions: array of string; const ADefault: string = ''): string;
function WidgetText(const AName, ALabel: string; const ADefault: string = ''): string;

implementation

procedure ShowText(const S: string);
begin
  WriteLn(S);
  Flush(Output);
end;

procedure ShowTable(const ATitle: string; const AColumns: array of string; const ARowsJson: string);
begin
  TBlaiseOutput.ShowTable(ATitle, AColumns, ARowsJson);
end;

procedure ShowChart(const ATitle, AChartType, ADataJson: string; const AOptionsJson: string);
begin
  TBlaiseOutput.ShowChart(ATitle, AChartType, ADataJson, AOptionsJson);
end;

{ TBlaiseOutput }

class procedure TBlaiseOutput.Print(const S: string);
begin
  WriteLn(S);
  Flush(Output);
end;

class procedure TBlaiseOutput.ShowTable(const ATitle: string; const AColumns: array of string; const ARowsJson: string);
var
  ColsJson: string;
  i: Integer;
  Payload: string;
begin
  ColsJson := '[';
  for i := 0 to High(AColumns) do
  begin
    if i > 0 then ColsJson := ColsJson + ',';
    ColsJson := ColsJson + '"' + AColumns[i] + '"';
  end;
  ColsJson := ColsJson + ']';

  Payload := Format('{"type":"table","title":"%s","columns":%s,"rows":%s}',
    [ATitle, ColsJson, ARowsJson]);

  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
end;

class procedure TBlaiseOutput.ShowChart(const ATitle, AChartType, ADataJson: string; const AOptionsJson: string);
var
  Opt: string;
  Payload: string;
begin
  Opt := AOptionsJson;
  if Trim(Opt) = '' then Opt := '{}';

  Payload := Format('{"type":"chart","title":"%s","chartType":"%s","data":%s,"options":%s}',
    [ATitle, AChartType, ADataJson, Opt]);

  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
end;

{ Inline Interactive Widgets helpers }

function NormalizeWidgetKey(const AName: string): string;
var
  i: Integer;
  Ch: Char;
begin
  Result := '';
  for i := 1 to Length(AName) do
  begin
    Ch := UpCase(AName[i]);
    if Ch in ['A'..'Z', '0'..'9', '_'] then
      Result := Result + Ch
    else
      Result := Result + '_';
  end;
end;

function EscapeWidgetJson(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    case S[i] of
      '\': Result := Result + '\\';
      '"': Result := Result + '\"';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
      #9:  Result := Result + '\t';
    else
      Result := Result + S[i];
    end;
  end;
end;

function FloatToJsonDot(V: Double): string;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := FloatToStr(V, FS);
end;

function ParseWidgetFloat(const Raw: string; ADefault: Double): Double;
var
  FS: TFormatSettings;
  Cleaned: string;
begin
  Cleaned := StringReplace(Trim(Raw), ',', '.', [rfReplaceAll]);
  if Cleaned = '' then Exit(ADefault);
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := StrToFloatDef(Cleaned, ADefault, FS);
end;

function WidgetSlider(const AName, ALabel: string; AMin, AMax, AStep, ADefault: Double): Double;
var
  Raw, Payload: string;
  Val: Double;
begin
  Raw := GetEnvironmentVariable('BLAISE_PARAM_' + NormalizeWidgetKey(AName));
  if Trim(Raw) <> '' then
    Val := ParseWidgetFloat(Raw, ADefault)
  else
    Val := ADefault;

  if Val < AMin then Val := AMin;
  if Val > AMax then Val := AMax;

  Payload := '{"type":"widget","kind":"slider"' +
    ',"name":"' + EscapeWidgetJson(AName) + '"' +
    ',"label":"' + EscapeWidgetJson(ALabel) + '"' +
    ',"min":' + FloatToJsonDot(AMin) +
    ',"max":' + FloatToJsonDot(AMax) +
    ',"step":' + FloatToJsonDot(AStep) +
    ',"default":' + FloatToJsonDot(ADefault) +
    ',"value":' + FloatToJsonDot(Val) + '}';
  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
  Result := Val;
end;

function WidgetIntSlider(const AName, ALabel: string; AMin, AMax, AStep, ADefault: Integer): Integer;
var
  Raw, Payload: string;
  Val: Integer;
begin
  Raw := Trim(GetEnvironmentVariable('BLAISE_PARAM_' + NormalizeWidgetKey(AName)));
  if Raw <> '' then
    Val := StrToIntDef(Raw, Round(ParseWidgetFloat(Raw, ADefault)))
  else
    Val := ADefault;

  if Val < AMin then Val := AMin;
  if Val > AMax then Val := AMax;

  Payload := '{"type":"widget","kind":"slider"' +
    ',"name":"' + EscapeWidgetJson(AName) + '"' +
    ',"label":"' + EscapeWidgetJson(ALabel) + '"' +
    ',"min":' + IntToStr(AMin) +
    ',"max":' + IntToStr(AMax) +
    ',"step":' + IntToStr(AStep) +
    ',"default":' + IntToStr(ADefault) +
    ',"value":' + IntToStr(Val) + '}';
  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
  Result := Val;
end;

function WidgetCheckbox(const AName, ALabel: string; ADefault: Boolean): Boolean;
var
  Raw, Payload, DefStr, ValStr: string;
  Val: Boolean;
begin
  Raw := LowerCase(Trim(GetEnvironmentVariable('BLAISE_PARAM_' + NormalizeWidgetKey(AName))));
  if Raw = '' then
    Val := ADefault
  else
    Val := (Raw = 'true') or (Raw = '1') or (Raw = 'yes') or (Raw = 'on');

  if ADefault then DefStr := 'true' else DefStr := 'false';
  if Val then ValStr := 'true' else ValStr := 'false';

  Payload := '{"type":"widget","kind":"checkbox"' +
    ',"name":"' + EscapeWidgetJson(AName) + '"' +
    ',"label":"' + EscapeWidgetJson(ALabel) + '"' +
    ',"default":' + DefStr +
    ',"value":' + ValStr + '}';
  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
  Result := Val;
end;

function WidgetSelect(const AName, ALabel: string; const AOptions: array of string; const ADefault: string): string;
var
  Raw, DefVal, Val, OptsJson, Payload: string;
  i: Integer;
begin
  DefVal := ADefault;
  if (DefVal = '') and (Length(AOptions) > 0) then
    DefVal := AOptions[0];

  Raw := GetEnvironmentVariable('BLAISE_PARAM_' + NormalizeWidgetKey(AName));
  if Raw <> '' then
    Val := Raw
  else
    Val := DefVal;

  OptsJson := '[';
  for i := 0 to High(AOptions) do
  begin
    if i > 0 then OptsJson := OptsJson + ',';
    OptsJson := OptsJson + '"' + EscapeWidgetJson(AOptions[i]) + '"';
  end;
  OptsJson := OptsJson + ']';

  Payload := '{"type":"widget","kind":"select"' +
    ',"name":"' + EscapeWidgetJson(AName) + '"' +
    ',"label":"' + EscapeWidgetJson(ALabel) + '"' +
    ',"options":' + OptsJson +
    ',"default":"' + EscapeWidgetJson(DefVal) + '"' +
    ',"value":"' + EscapeWidgetJson(Val) + '"}';
  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
  Result := Val;
end;

function WidgetText(const AName, ALabel: string; const ADefault: string): string;
var
  EnvName, Raw, Val, Payload: string;
begin
  EnvName := 'BLAISE_PARAM_' + NormalizeWidgetKey(AName);
  Raw := GetEnvironmentVariable(EnvName);
  if (Raw <> '') or (Pos(EnvName + '=', GetEnvironmentVariable('BLAISE_PARAMS_JSON')) > 0) then
    Val := Raw
  else
    Val := ADefault;

  Payload := '{"type":"widget","kind":"text"' +
    ',"name":"' + EscapeWidgetJson(AName) + '"' +
    ',"label":"' + EscapeWidgetJson(ALabel) + '"' +
    ',"default":"' + EscapeWidgetJson(ADefault) + '"' +
    ',"value":"' + EscapeWidgetJson(Val) + '"}';
  WriteLn(BLAISE_PAYLOAD_TAG + Payload);
  Flush(Output);
  Result := Val;
end;

end.
