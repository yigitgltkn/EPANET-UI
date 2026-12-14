{====================================================================
 Project:      EPANET-UI
 Module:       firedata
 Description:  design settings, fire devices and pipe data of the
               fire protection tool, kept next to the project's .inp file
 License:      see LICENSE
=====================================================================}

unit firedata;

{
 EPANET's input file has no place for sprinkler K factors, hazard
 classes, nominal pipe sizes or fittings, so the tool keeps them in a
 JSON file next to the project: <name>.yangin.json. Objects are matched
 by their EPANET ID. The file is read the first time the tool or one
 of its commands is used on a project and written whenever the project
 is saved.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson, firetables;

type
  TCalcMode = (cmRequired, cmAvailable);
  TSizingMode = (szNone, szVelocity, szVelocityPressure);

  TFireDevice = record
    NodeID:   string;
    Kind:     TDeviceKind;
    K:        Double;    // nozzle K factor, L/min/bar^0.5 (0 = fixed flow)
    Flow:     Double;    // nominal or fixed flow, L/min
    MinPress: Double;    // minimum pressure at the nozzle or outlet, bar
    Area:     Double;    // area covered by a sprinkler, m2 (0 = hazard value)
    Loss:     Double;    // share of inlet pressure lost in a foam inductor
    Style:    string;    // sprinkler: pendent, upright, sidewall or inrack
    Active:   Boolean;   // operates in the design scenario
  end;

  TFirePipe = record
    LinkID:   string;
    DN:       Integer;   // nominal size, 0 = taken from the model diameter
    Series:   Integer;   // pipe series, -1 = the design default
    Locked:   Boolean;   // pipe sizing leaves it as it is
    Fittings: string;    // fittings and valves added by hand, e.g. "GV,CV,2xE90"
  end;

  TFireSettings = record
    ZoneName:        string;
    Standard:        TStandard;
    HazardCode:      string;
    Occupancy:       string;
    Density:         Double;   // mm/min
    DesignArea:      Double;   // m2
    HeadArea:        Double;   // m2 per sprinkler
    HeadCount:       Integer;  // fixed number of operating heads, 0 = area based
    MinHeadPress:    Double;   // bar
    K:               Double;   // default sprinkler K factor
    Duration:        Integer;  // sprinkler operation, min
    CabinetDuration: Integer;  // min
    HydrantDuration: Integer;  // min
    CabinetCount:    Integer;  // cabinets operating together
    HydrantCount:    Integer;  // hydrants operating together
    HydrantFlow:     Double;   // L/min for new hydrants
    HoseAllowance:   Double;   // L/min added at the source
    Series:          Integer;  // default pipe series
    VelocityLimit:   Double;   // m/s
    SourceID:        string;   // reservoir used as the source ('' = first one)
    UseSourceElev:   Boolean;  // SourceElev given by the user
    SourceElev:      Double;   // m
    Mode:            TCalcMode;
    AvailPressure:   Double;   // bar available at the source, 0 = not given
    Sizing:          TSizingMode;
    MinDN:           Integer;
    StartFromMin:    Boolean;  // sizing starts every unlocked pipe at MinDN
    Telescopic:      Boolean;  // sizes do not grow in the flow direction
    AutoFittings:    Boolean;  // elbows and tees found from the geometry
    FhcFormula:      Boolean;  // friction by p = 6.05e5 Q^1.85/(C^1.85 d^4.87)
    MaxTrials:       Integer;
    WastePct:        Double;   // pipe waste allowance in the bill of quantities
    FoamConc:        Double;   // foam concentrate, %
    FoamTime:        Integer;  // foam discharge time, min
    JockeyPct:       Double;   // jockey pump flow, % of the main pump
  end;

  TNodePos = record
    NodeID: string;
    X, Y:   Double;      // true plan position, m
  end;

var
  Settings: TFireSettings;
  Devices:  array of TFireDevice;
  Pipes:    array of TFirePipe;
  NodePos:  array of TNodePos;  // networks built from a route text
  RouteText: string;            // the route text they were built from
  LoadedFor: string;          // project file the data belong to
  IsLoaded:  Boolean;

procedure Reset;
procedure DefaultSettings(var S: TFireSettings);
procedure ApplyHazard(const Code: string);
function  CurrentHazard: THazard;
function  SidecarName(const InpFile: string): string;
procedure EnsureLoaded;
function  LoadFrom(const FileName: string): Boolean;
function  SaveFor(const InpFile: string): Boolean;
function  HasData: Boolean;
procedure MarkChanged;

function  ToJSON: TJSONObject;
procedure FromJSON(O: TJSONObject);
function  SettingsToJSON(const S: TFireSettings): TJSONObject;
procedure SettingsFromJSON(O: TJSONObject; var S: TFireSettings);
function  DeviceToJSON(const D: TFireDevice): TJSONObject;
function  DeviceFromJSON(O: TJSONObject; const Base: TFireDevice): TFireDevice;

function  FindDevice(const NodeID: string): Integer;
function  FindPipe(const LinkID: string): Integer;
function  NewDevice(const NodeID: string; Kind: TDeviceKind): TFireDevice;
procedure SetDevice(const D: TFireDevice);
procedure RemoveDevice(const NodeID: string);
procedure SetPipe(const P: TFirePipe);
function  GetPipe(const LinkID: string): TFirePipe;
function  DeviceAreaOf(const D: TFireDevice): Double;
function  StandardCode(Std: TStandard): string;
function  StandardFromCode(const Code: string): TStandard;
function  DeviceKindLabel(Kind: TDeviceKind): string;
function  GetNodePos(const NodeID: string; out X, Y: Double): Boolean;

implementation

uses
  Math, jsonparser, project;

const
  FileVersion = 1;
  ModeCode: array[TCalcMode] of string = ('required', 'available');
  SizingCode: array[TSizingMode] of string =
    ('none', 'velocity', 'velocity_pressure');

function StandardCode(Std: TStandard): string;
begin
  if Std = stdNFPA then Result := 'NFPA' else Result := 'EN';
end;

function StandardFromCode(const Code: string): TStandard;
begin
  if SameText(Code, 'NFPA') then Result := stdNFPA else Result := stdEN;
end;

function DeviceKindLabel(Kind: TDeviceKind): string;
begin
  Result := DevicePresets[Kind].Name;
end;

procedure DefaultSettings(var S: TFireSettings);
begin
  S.ZoneName := 'ZON 1';
  S.Standard := stdEN;
  S.HazardCode := 'OT2';
  S.Occupancy := '';
  S.Series := 0;
  S.VelocityLimit := DefaultVelocity[stdEN];
  S.SourceID := '';
  S.UseSourceElev := false;
  S.SourceElev := 0;
  S.Mode := cmRequired;
  S.AvailPressure := 0;
  S.Sizing := szVelocity;
  S.MinDN := 25;
  S.StartFromMin := false;
  S.Telescopic := true;
  S.AutoFittings := true;
  S.FhcFormula := true;
  S.MaxTrials := 1000;
  S.WastePct := 10;
  S.FoamConc := 3;
  S.FoamTime := 15;
  S.JockeyPct := 1;
  S.CabinetCount := 2;
  S.HydrantCount := 2;
  S.HoseAllowance := 0;
  // Hazard dependent values
  S.Density := 5.0;
  S.DesignArea := 144;
  S.HeadArea := 12;
  S.HeadCount := 0;
  S.MinHeadPress := 0.35;
  S.K := 80;
  S.Duration := 60;
  S.CabinetDuration := 60;
  S.HydrantDuration := 60;
  S.HydrantFlow := 1000;
end;

procedure Reset;
begin
  DefaultSettings(Settings);
  SetLength(Devices, 0);
  SetLength(Pipes, 0);
  SetLength(NodePos, 0);
  RouteText := '';
  LoadedFor := '';
  IsLoaded := false;
end;

function CurrentHazard: THazard;
var
  I: Integer;
begin
  I := FindHazard(Settings.Standard, Settings.HazardCode);
  if I < 0 then I := 0;
  Result := GetHazard(Settings.Standard, I);
end;

procedure ApplyHazard(const Code: string);
//
//  Copy the values of a hazard class into the design settings.
//
var
  I: Integer;
  H: THazard;
begin
  I := FindHazard(Settings.Standard, Code);
  if I < 0 then exit;
  H := GetHazard(Settings.Standard, I);
  Settings.HazardCode := H.Code;
  Settings.Density := H.Density;
  Settings.DesignArea := H.Area;
  Settings.HeadArea := H.HeadArea;
  Settings.HeadCount := H.HeadCount;
  Settings.MinHeadPress := H.MinPress;
  Settings.K := H.K;
  Settings.Duration := H.Duration;
  Settings.CabinetDuration := H.Duration;
  Settings.HydrantDuration := H.Duration;
  Settings.HoseAllowance := H.HoseAllowance;
  Settings.HydrantFlow := H.HydrantFlow;
end;

function SidecarName(const InpFile: string): string;
begin
  Result := ChangeFileExt(InpFile, '.yangin.json');
end;

function HasData: Boolean;
begin
  Result := (Length(Devices) > 0) or (Length(Pipes) > 0) or
    (Length(NodePos) > 0) or IsLoaded;
end;

procedure MarkChanged;
begin
  project.HasChanged := true;
end;

//---------------------------------------------------------------------
//  JSON
//---------------------------------------------------------------------

function GetNum(O: TJSONObject; const Key: string; Def: Double): Double;
var
  D: TJSONData;
begin
  Result := Def;
  D := O.Find(Key);
  if (D <> nil) and (D.JSONType = jtNumber) then Result := D.AsFloat;
end;

function GetInt(O: TJSONObject; const Key: string; Def: Integer): Integer;
var
  D: TJSONData;
begin
  Result := Def;
  D := O.Find(Key);
  if (D <> nil) and (D.JSONType = jtNumber) then Result := Round(D.AsFloat);
end;

function GetStr(O: TJSONObject; const Key: string; const Def: string): string;
var
  D: TJSONData;
begin
  Result := Def;
  D := O.Find(Key);
  if (D <> nil) and (D.JSONType = jtString) then Result := D.AsString;
end;

function GetBool(O: TJSONObject; const Key: string; Def: Boolean): Boolean;
var
  D: TJSONData;
begin
  Result := Def;
  D := O.Find(Key);
  if (D <> nil) and (D.JSONType = jtBoolean) then Result := D.AsBoolean;
end;

function SettingsToJSON(const S: TFireSettings): TJSONObject;
begin
  Result := TJSONObject.Create;
  with Result do
  begin
    Add('zone', S.ZoneName);
    Add('standard', StandardCode(S.Standard));
    Add('hazard', S.HazardCode);
    Add('occupancy', S.Occupancy);
    Add('density', S.Density);
    Add('design_area', S.DesignArea);
    Add('head_area', S.HeadArea);
    Add('head_count', S.HeadCount);
    Add('min_head_pressure', S.MinHeadPress);
    Add('k_factor', S.K);
    Add('duration', S.Duration);
    Add('cabinet_duration', S.CabinetDuration);
    Add('hydrant_duration', S.HydrantDuration);
    Add('cabinet_count', S.CabinetCount);
    Add('hydrant_count', S.HydrantCount);
    Add('hydrant_flow', S.HydrantFlow);
    Add('hose_allowance', S.HoseAllowance);
    Add('pipe_series', S.Series);
    Add('velocity_limit', S.VelocityLimit);
    Add('source', S.SourceID);
    if S.UseSourceElev then
      Add('source_elevation', S.SourceElev)
    else
      Add('source_elevation', TJSONNull.Create);
    Add('mode', ModeCode[S.Mode]);
    Add('available_pressure', S.AvailPressure);
    Add('sizing', SizingCode[S.Sizing]);
    Add('min_dn', S.MinDN);
    Add('start_from_min', S.StartFromMin);
    Add('telescopic', S.Telescopic);
    Add('auto_fittings', S.AutoFittings);
    Add('fhc_formula', S.FhcFormula);
    Add('max_trials', S.MaxTrials);
    Add('waste_pct', S.WastePct);
    Add('foam_concentrate', S.FoamConc);
    Add('foam_time', S.FoamTime);
    Add('jockey_pct', S.JockeyPct);
  end;
end;

procedure SettingsFromJSON(O: TJSONObject; var S: TFireSettings);
var
  T: string;
  M: TCalcMode;
  Z: TSizingMode;
  D: TJSONData;
begin
  S.ZoneName := GetStr(O, 'zone', S.ZoneName);
  if O.Find('standard') <> nil then
    S.Standard := StandardFromCode(GetStr(O, 'standard', 'EN'));
  S.HazardCode := GetStr(O, 'hazard', S.HazardCode);
  S.Occupancy := GetStr(O, 'occupancy', S.Occupancy);
  S.Density := GetNum(O, 'density', S.Density);
  S.DesignArea := GetNum(O, 'design_area', S.DesignArea);
  S.HeadArea := GetNum(O, 'head_area', S.HeadArea);
  S.HeadCount := GetInt(O, 'head_count', S.HeadCount);
  S.MinHeadPress := GetNum(O, 'min_head_pressure', S.MinHeadPress);
  S.K := GetNum(O, 'k_factor', S.K);
  S.Duration := GetInt(O, 'duration', S.Duration);
  S.CabinetDuration := GetInt(O, 'cabinet_duration', S.CabinetDuration);
  S.HydrantDuration := GetInt(O, 'hydrant_duration', S.HydrantDuration);
  S.CabinetCount := GetInt(O, 'cabinet_count', S.CabinetCount);
  S.HydrantCount := GetInt(O, 'hydrant_count', S.HydrantCount);
  S.HydrantFlow := GetNum(O, 'hydrant_flow', S.HydrantFlow);
  S.HoseAllowance := GetNum(O, 'hose_allowance', S.HoseAllowance);
  S.Series := EnsureRange(GetInt(O, 'pipe_series', S.Series), 0, SeriesCount - 1);
  S.VelocityLimit := GetNum(O, 'velocity_limit', S.VelocityLimit);
  S.SourceID := GetStr(O, 'source', S.SourceID);
  D := O.Find('source_elevation');
  if D <> nil then
  begin
    if D.JSONType = jtNumber then
    begin
      S.UseSourceElev := true;
      S.SourceElev := D.AsFloat;
    end
    else if D.JSONType = jtNull then
      S.UseSourceElev := false;
  end;
  T := GetStr(O, 'mode', '');
  for M := Low(TCalcMode) to High(TCalcMode) do
    if SameText(T, ModeCode[M]) then S.Mode := M;
  S.AvailPressure := GetNum(O, 'available_pressure', S.AvailPressure);
  T := GetStr(O, 'sizing', '');
  for Z := Low(TSizingMode) to High(TSizingMode) do
    if SameText(T, SizingCode[Z]) then S.Sizing := Z;
  S.MinDN := GetInt(O, 'min_dn', S.MinDN);
  if SizeIndex(S.MinDN) < 0 then S.MinDN := 25;
  S.StartFromMin := GetBool(O, 'start_from_min', S.StartFromMin);
  S.Telescopic := GetBool(O, 'telescopic', S.Telescopic);
  S.AutoFittings := GetBool(O, 'auto_fittings', S.AutoFittings);
  S.FhcFormula := GetBool(O, 'fhc_formula', S.FhcFormula);
  S.MaxTrials := EnsureRange(GetInt(O, 'max_trials', S.MaxTrials), 50, 10000);
  S.WastePct := GetNum(O, 'waste_pct', S.WastePct);
  S.FoamConc := GetNum(O, 'foam_concentrate', S.FoamConc);
  S.FoamTime := GetInt(O, 'foam_time', S.FoamTime);
  S.JockeyPct := GetNum(O, 'jockey_pct', S.JockeyPct);
end;

function DeviceToJSON(const D: TFireDevice): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('node', D.NodeID);
  Result.Add('type', DevicePresets[D.Kind].Code);
  Result.Add('k', D.K);
  Result.Add('flow', D.Flow);
  Result.Add('min_pressure', D.MinPress);
  Result.Add('area', D.Area);
  Result.Add('inductor_loss', D.Loss);
  if D.Style <> '' then Result.Add('style', D.Style);
  Result.Add('active', D.Active);
end;

function DeviceFromJSON(O: TJSONObject; const Base: TFireDevice): TFireDevice;
var
  T: string;
  Kind: TDeviceKind;
begin
  Result := Base;
  Result.NodeID := GetStr(O, 'node', Base.NodeID);
  T := GetStr(O, 'type', '');
  if T <> '' then
  begin
    Kind := DeviceKindFromCode(T);
    if Kind <> Base.Kind then
    begin
      Result := NewDevice(Result.NodeID, Kind);
      Result.Active := Base.Active;
    end;
  end;
  Result.K := GetNum(O, 'k', Result.K);
  Result.Flow := GetNum(O, 'flow', Result.Flow);
  Result.MinPress := GetNum(O, 'min_pressure', Result.MinPress);
  Result.Area := GetNum(O, 'area', Result.Area);
  Result.Loss := GetNum(O, 'inductor_loss', Result.Loss);
  Result.Style := GetStr(O, 'style', Result.Style);
  Result.Active := GetBool(O, 'active', Result.Active);
end;

function PipeToJSON(const P: TFirePipe): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('link', P.LinkID);
  Result.Add('dn', P.DN);
  Result.Add('series', P.Series);
  Result.Add('locked', P.Locked);
  Result.Add('fittings', P.Fittings);
end;

function ToJSON: TJSONObject;
var
  A: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'epanet-ui-fire');
  Result.Add('version', FileVersion);
  Result.Add('settings', SettingsToJSON(Settings));
  A := TJSONArray.Create;
  for I := 0 to High(Devices) do A.Add(DeviceToJSON(Devices[I]));
  Result.Add('devices', A);
  A := TJSONArray.Create;
  for I := 0 to High(Pipes) do A.Add(PipeToJSON(Pipes[I]));
  Result.Add('pipes', A);
  if Length(NodePos) > 0 then
  begin
    A := TJSONArray.Create;
    for I := 0 to High(NodePos) do
      A.Add(TJSONObject.Create(['node', NodePos[I].NodeID,
        'x', NodePos[I].X, 'y', NodePos[I].Y]));
    Result.Add('geometry', A);
  end;
  if RouteText <> '' then Result.Add('route', RouteText);
end;

procedure FromJSON(O: TJSONObject);
var
  A: TJSONArray;
  I, N: Integer;
  D: TFireDevice;
  P: TFirePipe;
  Item: TJSONObject;
begin
  DefaultSettings(Settings);
  SetLength(Devices, 0);
  SetLength(Pipes, 0);
  SetLength(NodePos, 0);
  RouteText := GetStr(O, 'route', '');
  if O.Find('settings') is TJSONObject then
    SettingsFromJSON(TJSONObject(O.Find('settings')), Settings);

  if O.Find('devices') is TJSONArray then
  begin
    A := TJSONArray(O.Find('devices'));
    N := 0;
    SetLength(Devices, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A[I] is TJSONObject) then continue;
      Item := TJSONObject(A[I]);
      D := NewDevice(GetStr(Item, 'node', ''),
        DeviceKindFromCode(GetStr(Item, 'type', '')));
      D := DeviceFromJSON(Item, D);
      if (D.NodeID = '') or (D.Kind = dkNone) then continue;
      Devices[N] := D;
      Inc(N);
    end;
    SetLength(Devices, N);
  end;

  if O.Find('pipes') is TJSONArray then
  begin
    A := TJSONArray(O.Find('pipes'));
    N := 0;
    SetLength(Pipes, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A[I] is TJSONObject) then continue;
      Item := TJSONObject(A[I]);
      P.LinkID := GetStr(Item, 'link', '');
      if P.LinkID = '' then continue;
      P.DN := GetInt(Item, 'dn', 0);
      if (P.DN <> 0) and (SizeIndex(P.DN) < 0) then P.DN := 0;
      P.Series := EnsureRange(GetInt(Item, 'series', -1), -1, SeriesCount - 1);
      P.Locked := GetBool(Item, 'locked', false);
      P.Fittings := GetStr(Item, 'fittings', '');
      Pipes[N] := P;
      Inc(N);
    end;
    SetLength(Pipes, N);
  end;

  if O.Find('geometry') is TJSONArray then
  begin
    A := TJSONArray(O.Find('geometry'));
    N := 0;
    SetLength(NodePos, A.Count);
    for I := 0 to A.Count - 1 do
    begin
      if not (A[I] is TJSONObject) then continue;
      Item := TJSONObject(A[I]);
      NodePos[N].NodeID := GetStr(Item, 'node', '');
      if NodePos[N].NodeID = '' then continue;
      NodePos[N].X := GetNum(Item, 'x', 0);
      NodePos[N].Y := GetNum(Item, 'y', 0);
      Inc(N);
    end;
    SetLength(NodePos, N);
  end;
end;

function LoadFrom(const FileName: string): Boolean;
var
  S: TStringList;
  Data: TJSONData;
begin
  Result := false;
  if not FileExists(FileName) then exit;
  S := TStringList.Create;
  try
    S.LoadFromFile(FileName);
    Data := GetJSON(S.Text);
    try
      if Data is TJSONObject then
      begin
        FromJSON(TJSONObject(Data));
        Result := true;
      end;
    finally
      Data.Free;
    end;
  finally
    S.Free;
  end;
end;

procedure EnsureLoaded;
//
//  Read the fire data of the project that is open, once.
//
begin
  if IsLoaded and (LoadedFor = project.InpFile) then exit;
  if IsLoaded and (LoadedFor = '') then
  begin
    // Data entered before the project was first saved stay with it
    LoadedFor := project.InpFile;
    exit;
  end;
  Reset;
  if project.InpFile <> '' then
  begin
    try
      LoadFrom(SidecarName(project.InpFile));
    except
      Reset;
    end;
  end;
  LoadedFor := project.InpFile;
  IsLoaded := true;
end;

function SaveFor(const InpFile: string): Boolean;
var
  O: TJSONObject;
  S: TStringList;
begin
  Result := false;
  if InpFile = '' then exit;
  if not IsLoaded then exit(true);   // the tool was not used: nothing to write
  if (Length(Devices) = 0) and (Length(Pipes) = 0) and (Length(NodePos) = 0)
  and not FileExists(SidecarName(InpFile)) then exit(true);
  O := ToJSON;
  S := TStringList.Create;
  try
    S.Text := O.FormatJSON([], 2);
    try
      S.SaveToFile(SidecarName(InpFile));
      Result := true;
      LoadedFor := InpFile;
    except
      Result := false;
    end;
  finally
    S.Free;
    O.Free;
  end;
end;

//---------------------------------------------------------------------
//  Devices and pipes
//---------------------------------------------------------------------

function FindDevice(const NodeID: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(Devices) do
    if SameText(Devices[I].NodeID, NodeID) then exit(I);
end;

function FindPipe(const LinkID: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(Pipes) do
    if SameText(Pipes[I].LinkID, LinkID) then exit(I);
end;

function NewDevice(const NodeID: string; Kind: TDeviceKind): TFireDevice;
//
//  A device with the preset values of its kind and the design settings.
//
begin
  Result.NodeID := NodeID;
  Result.Kind := Kind;
  Result.K := DevicePresets[Kind].K;
  Result.Flow := DevicePresets[Kind].Flow;
  Result.MinPress := DevicePresets[Kind].MinPress;
  Result.Loss := DevicePresets[Kind].Loss;
  Result.Area := 0;
  Result.Style := '';
  Result.Active := false;
  case Kind of
    dkSprinkler:
      begin
        Result.K := Settings.K;
        Result.MinPress := Settings.MinHeadPress;
        Result.Style := 'pendent';
      end;
    dkHydrant:
      Result.Flow := Settings.HydrantFlow;
  end;
end;

procedure SetDevice(const D: TFireDevice);
var
  I: Integer;
begin
  if D.Kind = dkNone then
  begin
    RemoveDevice(D.NodeID);
    exit;
  end;
  I := FindDevice(D.NodeID);
  if I < 0 then
  begin
    I := Length(Devices);
    SetLength(Devices, I + 1);
  end;
  Devices[I] := D;
end;

procedure RemoveDevice(const NodeID: string);
var
  I, J: Integer;
begin
  I := FindDevice(NodeID);
  if I < 0 then exit;
  for J := I to High(Devices) - 1 do Devices[J] := Devices[J + 1];
  SetLength(Devices, Length(Devices) - 1);
end;

procedure SetPipe(const P: TFirePipe);
var
  I: Integer;
begin
  I := FindPipe(P.LinkID);
  if I < 0 then
  begin
    I := Length(Pipes);
    SetLength(Pipes, I + 1);
  end;
  Pipes[I] := P;
end;

function GetPipe(const LinkID: string): TFirePipe;
var
  I: Integer;
begin
  I := FindPipe(LinkID);
  if I >= 0 then exit(Pipes[I]);
  Result.LinkID := LinkID;
  Result.DN := 0;
  Result.Series := -1;
  Result.Locked := false;
  Result.Fittings := '';
end;

function GetNodePos(const NodeID: string; out X, Y: Double): Boolean;
var
  I: Integer;
begin
  X := 0;
  Y := 0;
  for I := 0 to High(NodePos) do
    if SameText(NodePos[I].NodeID, NodeID) then
    begin
      X := NodePos[I].X;
      Y := NodePos[I].Y;
      exit(true);
    end;
  Result := false;
end;

function DeviceAreaOf(const D: TFireDevice): Double;
begin
  if D.Area > 0 then Result := D.Area
  else Result := Settings.HeadArea;
end;

initialization
  Reset;

end.
