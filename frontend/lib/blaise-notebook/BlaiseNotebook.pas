unit BlaiseNotebook;

{
  BlaiseNotebook - High-Performance Interactive Scientific Notebook for BlaiseVue
  -------------------------------------------------------------------------------
  Part of BlaiseNotebook Suite (Universal Pascal Platform)
  100% Pure Object Pascal (Pas2JS JS + Web RTL, zero inline asm).
  Encapsulates data models, cell operations, scroll-preserving manipulations,
  and reactive event/menu bridging.
}

{$mode objfpc}
{$modeswitch anonymousfunctions}

interface

uses
  JS, Web, SysUtils;

const
  BLAISE_NOTEBOOK_VERSION = '1.0.0';
  CELL_CODE               = 'code';
  CELL_MARKDOWN           = 'markdown';
  STATUS_IDLE             = 'idle';
  STATUS_RUNNING          = 'running';
  STATUS_SUCCESS          = 'success';
  STATUS_ERROR            = 'error';
  STATUS_ABORTED          = 'aborted';

type
  { TBVNotebookBridge - Centralized pure Object Pascal bridge for notebook interactions }
  TBVNotebookBridge = class
  private
    class var FMenuInstance: JSValue;
    class var FMenuMethod: string;
  public
    { Type and status inspection }
    class function IsCellCode(ACell: JSValue): Boolean;
    class function IsCellMarkdown(ACell: JSValue): Boolean;
    class function BuildCellClasses(ACell: JSValue): JSValue;
    class procedure UpdateCellSource(ACell: JSValue; const ANewVal: string);

    { Vue / BlaiseVue event dispatching }
    class procedure Emit(AComponent: JSValue; const AEventName: string); overload;
    class procedure Emit(AComponent: JSValue; const AEventName: string; const AParam1: JSValue); overload;
    class procedure Emit(AComponent: JSValue; const AEventName: string; const AParam1: JSValue; const AParam2: JSValue); overload;

    { Application command & project menu bridge }
    class procedure DispatchCommand(const ACommand: string);
    class procedure RegisterMenuHandler(AInstance: JSValue; const AMethodName: string);
    class procedure UnregisterMenuHandler(AInstance: JSValue);
    class procedure ToggleProjectMenu;

    { Viewport Scroll Management }
    class function GetScrollY: Double;
    class procedure RestoreScrollY(const AY: Double);

    { Cell Array Manipulations with automatic scroll preservation }
    class function FindCellIndex(ACells: JSValue; ACellOrIdx: JSValue): Integer;
    class function CreateCellObject(const AType: string; const ASource: string): JSValue;
    class procedure InsertCellBelow(ACells: JSValue; ACellOrIdx: JSValue; const AType, ADefaultSource: string; AForceUpdate: JSValue = nil);
    class procedure InsertCellAt(ACells: JSValue; const AIdx: Integer; const AType, ADefaultSource: string; AForceUpdate: JSValue = nil);
    class procedure MoveCell(ACells: JSValue; const AFromIdx, AToIdx: Integer; AForceUpdate: JSValue = nil);
    class procedure DeleteCellAt(ACells: JSValue; const AIdx: Integer; AForceUpdate: JSValue = nil);
  end;

implementation

function ReadStrProp(AObj: JSValue; const APropName: string): string;
var
  V: JSValue;
begin
  Result := '';
  if not isObject(AObj) then Exit;
  V := TJSObject(AObj)[APropName];
  if (not isUndefined(V)) and (not isNull(V)) then
    Result := string(V);
end;

{ TBVNotebookBridge }

class function TBVNotebookBridge.IsCellCode(ACell: JSValue): Boolean;
begin
  Result := ReadStrProp(ACell, 'type') = CELL_CODE;
end;

class function TBVNotebookBridge.IsCellMarkdown(ACell: JSValue): Boolean;
begin
  Result := ReadStrProp(ACell, 'type') = CELL_MARKDOWN;
end;

class function TBVNotebookBridge.BuildCellClasses(ACell: JSValue): JSValue;
var
  Res: TJSObject;
  CellType, CellStatus: string;
begin
  CellType := ReadStrProp(ACell, 'type');
  CellStatus := ReadStrProp(ACell, 'status');
  Res := TJSObject.new;
  Res['cell-is-code'] := (CellType = CELL_CODE);
  Res['cell-is-md'] := (CellType = CELL_MARKDOWN);
  Res['cell-status-running'] := (CellStatus = STATUS_RUNNING);
  Res['cell-status-error'] := (CellStatus = STATUS_ERROR);
  Res['cell-status-success'] := (CellStatus = STATUS_SUCCESS);
  Res['cell-status-aborted'] := (CellStatus = STATUS_ABORTED);
  Result := Res;
end;

class procedure TBVNotebookBridge.UpdateCellSource(ACell: JSValue; const ANewVal: string);
begin
  if isObject(ACell) then
    TJSObject(ACell)['source'] := ANewVal;
end;

class procedure TBVNotebookBridge.Emit(AComponent: JSValue; const AEventName: string);
var
  Fn: JSValue;
begin
  if not isObject(AComponent) then Exit;
  Fn := TJSObject(AComponent)['$emit'];
  if isFunction(Fn) then
    TJSFunction(Fn).call(TJSObject(AComponent), AEventName);
end;

class procedure TBVNotebookBridge.Emit(AComponent: JSValue; const AEventName: string; const AParam1: JSValue);
var
  Fn: JSValue;
begin
  if not isObject(AComponent) then Exit;
  Fn := TJSObject(AComponent)['$emit'];
  if isFunction(Fn) then
    TJSFunction(Fn).call(TJSObject(AComponent), AEventName, AParam1);
end;

class procedure TBVNotebookBridge.Emit(AComponent: JSValue; const AEventName: string; const AParam1: JSValue; const AParam2: JSValue);
var
  Fn: JSValue;
begin
  if not isObject(AComponent) then Exit;
  Fn := TJSObject(AComponent)['$emit'];
  if isFunction(Fn) then
    TJSFunction(Fn).call(TJSObject(AComponent), AEventName, AParam1, AParam2);
end;

class procedure TBVNotebookBridge.DispatchCommand(const ACommand: string);
begin
  if ACommand <> '' then
    window.dispatchEvent(TJSEvent.new('blaise:' + ACommand));
end;

class procedure TBVNotebookBridge.RegisterMenuHandler(AInstance: JSValue; const AMethodName: string);
begin
  FMenuInstance := AInstance;
  FMenuMethod := AMethodName;
end;

class procedure TBVNotebookBridge.UnregisterMenuHandler(AInstance: JSValue);
begin
  if FMenuInstance = AInstance then
  begin
    FMenuInstance := nil;
    FMenuMethod := '';
  end;
end;

class procedure TBVNotebookBridge.ToggleProjectMenu;
var
  Fn: JSValue;
begin
  if isObject(FMenuInstance) and (FMenuMethod <> '') then
  begin
    Fn := TJSObject(FMenuInstance)[FMenuMethod];
    if isFunction(Fn) then
      TJSFunction(Fn).call(TJSObject(FMenuInstance));
  end;
end;

class function TBVNotebookBridge.GetScrollY: Double;
begin
  Result := window.scrollY;
  if (Result = 0) and Assigned(document.documentElement) then
    Result := document.documentElement.scrollTop;
end;

class procedure TBVNotebookBridge.RestoreScrollY(const AY: Double);
begin
  window.requestAnimationFrame(
    procedure(aTime: TJSDOMHighResTimeStamp)
    begin
      window.scrollTo(0, Round(AY));
    end
  );
end;

class function TBVNotebookBridge.FindCellIndex(ACells: JSValue; ACellOrIdx: JSValue): Integer;
var
  Arr: TJSArray;
  TargetId: string;
  i: Integer;
begin
  Result := -1;
  if not isArray(ACells) then Exit;

  if isObject(ACellOrIdx) then
  begin
    TargetId := ReadStrProp(ACellOrIdx, 'id');
    if TargetId = '' then Exit;
    Arr := TJSArray(ACells);
    for i := 0 to Arr.length - 1 do
      if ReadStrProp(Arr[i], 'id') = TargetId then
        Exit(i);
    Exit;
  end;

  if isNumber(ACellOrIdx) then
    Result := Integer(ACellOrIdx);
end;

class function TBVNotebookBridge.CreateCellObject(const AType: string; const ASource: string): JSValue;
var
  Factory: JSValue;
  Obj: TJSObject;
begin
  Factory := TJSObject(window)['bvCreateCell'];
  if isFunction(Factory) then
    Exit(TJSFunction(Factory).call(TJSObject(window), AType, ASource));

  Obj := TJSObject.new;
  Obj['id'] := 'cell_' + IntToStr(Trunc(TJSDate.now)) + '_' + IntToStr(Random(1000000));
  Obj['type'] := AType;
  Obj['source'] := ASource;
  Obj['output'] := '';
  Obj['status'] := STATUS_IDLE;
  Obj['execCount'] := nil;
  Obj['hasError'] := False;
  Obj['renderMath'] := True;
  Obj['lastRunTime'] := nil;
  Result := Obj;
end;

class procedure TBVNotebookBridge.InsertCellBelow(ACells: JSValue; ACellOrIdx: JSValue; const AType, ADefaultSource: string; AForceUpdate: JSValue = nil);
var
  SavedY: Double;
  Arr: TJSArray;
  TargetIdx: Integer;
  NewCell: JSValue;
begin
  if not isArray(ACells) then Exit;
  SavedY := GetScrollY;
  Arr := TJSArray(ACells);
  TargetIdx := FindCellIndex(Arr, ACellOrIdx);
  if (TargetIdx < 0) or (TargetIdx >= Arr.length) then
    TargetIdx := Arr.length - 1;
  NewCell := CreateCellObject(AType, ADefaultSource);
  Arr.splice(TargetIdx + 1, 0, NewCell);
  RestoreScrollY(SavedY);
end;

class procedure TBVNotebookBridge.InsertCellAt(ACells: JSValue; const AIdx: Integer; const AType, ADefaultSource: string; AForceUpdate: JSValue = nil);
var
  SavedY: Double;
  Arr: TJSArray;
  NewCell: JSValue;
begin
  if not isArray(ACells) then Exit;
  SavedY := GetScrollY;
  Arr := TJSArray(ACells);
  NewCell := CreateCellObject(AType, ADefaultSource);
  Arr.splice(AIdx, 0, NewCell);
  RestoreScrollY(SavedY);
end;

class procedure TBVNotebookBridge.MoveCell(ACells: JSValue; const AFromIdx, AToIdx: Integer; AForceUpdate: JSValue = nil);
var
  SavedY: Double;
  Arr, Removed: TJSArray;
begin
  if not isArray(ACells) then Exit;
  SavedY := GetScrollY;
  Arr := TJSArray(ACells);
  if (AFromIdx >= 0) and (AFromIdx < Arr.length) and (AToIdx >= 0) and (AToIdx < Arr.length) then
  begin
    Removed := Arr.splice(AFromIdx, 1);
    if Removed.length > 0 then
      Arr.splice(AToIdx, 0, Removed[0]);
  end;
  RestoreScrollY(SavedY);
end;

class procedure TBVNotebookBridge.DeleteCellAt(ACells: JSValue; const AIdx: Integer; AForceUpdate: JSValue = nil);
var
  SavedY: Double;
  Arr: TJSArray;
begin
  if not isArray(ACells) then Exit;
  Arr := TJSArray(ACells);
  if Arr.length <= 1 then
  begin
    window.alert('The notebook must contain at least one cell.');
    Exit;
  end;
  SavedY := GetScrollY;
  Arr.splice(AIdx, 1);
  RestoreScrollY(SavedY);
end;

end.
