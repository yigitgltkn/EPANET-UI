{====================================================================
 Project:      EPANET-UI
 Module:       firecmds
 Description:  commands of the fire protection tool for the command
               channel (see cmdhandlers.pas)
 License:      see LICENSE
=====================================================================}

unit firecmds;

(*
 Commands (parameters in brackets):
   fire_get           - settings, devices, pipe data and the last result
   fire_setup         - [standard, hazard, occupancy, settings(...)]
                        hazard and occupancy fill in the class values
                        first; keys of settings (as in .yangin.json)
                        then override them
   fire_set_devices   - [devices[(node,type,k,flow,min_pressure,area,
                        inductor_loss,style,active)], remove[ids], clear,
                        end_nodes (device type for every end node),
                        activate ("all" | "none")]
   fire_set_pipes     - [pipes[(link,dn,series,locked,fittings)]]
   fire_select_area   - [sprinklers, cabinets, hydrants] picks the
                        hydraulically most demanding operating devices
   fire_calculate     - [sizing, devices (list results), pipes (list
                        results), limit]
   fire_report        - [max_chars] the report and bill of quantities
   fire_export        - [xlsx, dxf, txt, png (paths), plan, rotation]
   fire_route         - text [path, check_only, discard_changes] builds a
                        network from a route text and opens it
   fire_apply         - what: "sizes" | "scenario" writes the result into
                        the model ("scenario" also runs the analysis)
   fire_show          - [tab: tasarim, cihazlar, borular, hat, rapor,
                        izometrik, metraj, yardim] shows the tool's window
*)

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

function ExecuteFireCommand(const CmdType: string; Params: TJSONObject): TJSONData;

implementation

uses
  Forms, Math, StrUtils, firetables, firedata, firecalc, firereport, firedxf, fireroute,
  firetool, project, main, simulator;

type
  // a float written with 15 significant digits ("2668.6428", not
  // "2.6686428000000010E+003")
  TFireFloat = class(TJSONFloatNumber)
  protected
    function GetAsJSON: TJSONStringType; override;
  end;

function TFireFloat.GetAsJSON: TJSONStringType;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := FloatToStrF(AsFloat, ffGeneral, 15, 0, FS);
end;

function F(V: Double): TJSONData;
begin
  if IsNan(V) or IsInfinite(V) then exit(TJSONNull.Create);
  Result := TFireFloat.Create(RoundTo(V, -4));
end;

function FRaw(V: Double): TJSONData;
// unrounded: convergence errors are far below 0.0001
begin
  if IsNan(V) or IsInfinite(V) then exit(TJSONNull.Create);
  Result := TFireFloat.Create(V);
end;

procedure SyncToolWindow;
begin
  if FireToolWindow <> nil then FireToolWindow.RefreshAll;
end;

procedure ReadToolWindow;
begin
  // settings typed into the window but not yet used
  if FireToolVisible then FireToolWindow.ReadSettings;
end;

function ResultSummary: TJSONObject;
var
  W: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('has_results', HasFireResults);
  if not HasFireResults then exit;
  if Calc.Mode = cmRequired then Result.Add('mode', 'required')
  else Result.Add('mode', 'available');
  Result.Add('source', Nodes[Calc.Source].ID);
  Result.Add('source_flow_lpm', F(Calc.SourceFlow));
  Result.Add('source_pressure_bar', F(Calc.SourcePress));
  Result.Add('source_elevation_m', F(Calc.SourceElev));
  Result.Add('total_flow_lpm', F(Calc.TotalFlow));
  Result.Add('operating', TJSONObject.Create(['sprinklers', Calc.NSprinkler,
    'cabinets', Calc.NCabinet, 'hydrants', Calc.NHydrant, 'other', Calc.NOther]));
  Result.Add('flows_lpm', TJSONObject.Create(['sprinklers', F(Calc.QSprinkler),
    'cabinets', F(Calc.QCabinet), 'hydrants', F(Calc.QHydrant),
    'other', F(Calc.QOther), 'foam', F(Calc.QFoam)]));
  Result.Add('density_avg', F(Calc.DensAvg));
  Result.Add('density_min', F(Calc.DensMin));
  Result.Add('deficient_devices', Calc.Deficient);
  Result.Add('max_velocity_ms', F(Calc.MaxVel));
  if Calc.MaxVelLink >= 0 then Result.Add('max_velocity_pipe', Links[Calc.MaxVelLink].ID);
  Result.Add('water_volume_m3', F(Calc.WaterVolume));
  Result.Add('convergence', TJSONObject.Create(['solves', Calc.Solves,
    'iterations', Calc.Iterations, 'node_flow_error_lpm', FRaw(Calc.NodeFlowErr),
    'head_error_bar', FRaw(Calc.HeadErrBar), 'pipe_head_error_bar', FRaw(Calc.PipeHeadErrBar),
    'balance_error_pct', FRaw(Calc.BalanceErrPct)]));
  if Calc.Mode = cmRequired then
    Result.Add('pump', TJSONObject.Create(['flow_m3h', F(Calc.Pump.Flow * 0.06),
      'pressure_bar', F(Calc.Pump.Press), 'head_m', F(Calc.Pump.Head),
      'flow150_m3h', F(Calc.Pump.Flow150 * 0.06), 'pressure150_min_bar', F(Calc.Pump.Press150),
      'churn_max_bar', F(Calc.Pump.ChurnMax), 'jockey_flow_m3h', F(Calc.Pump.JockeyFlow * 0.06),
      'jockey_pressure_bar', F(Calc.Pump.JockeyPress)]));
  Result.Add('tank_m3', F(Calc.TankVolume));
  if Calc.FoamConcentrate > 0 then
  begin
    Result.Add('foam_concentrate_l', F(Calc.FoamConcentrate));
    Result.Add('bladder_l', Calc.BladderSize);
  end;
  Result.Add('resized_pipes', Calc.Resized);
  W := TJSONArray.Create;
  for I := 0 to Warnings.Count - 1 do W.Add(Warnings[I]);
  Result.Add('warnings', W);
  W := TJSONArray.Create;
  for I := 0 to SizingLog.Count - 1 do W.Add(SizingLog[I]);
  Result.Add('sizing_log', W);
end;

function DeviceResults: TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(DevRes) do
    if DevRes[I].Active then
      Result.Add(TJSONObject.Create(['node', Nodes[DevRes[I].Node].ID,
        'type', DevicePresets[DevRes[I].Kind].Code, 'flow_lpm', F(DevRes[I].Flow),
        'pressure_bar', F(DevRes[I].Press), 'required_bar', F(DevRes[I].ReqPress),
        'margin_bar', F(DevRes[I].Margin), 'elevation_m', F(Nodes[DevRes[I].Node].Z)]));
end;

function StrIf2(const S: string): string;
begin
  if S = '' then Result := '' else Result := ' + ' + S;
end;

function PipeResults(Limit: Integer): TJSONArray;
var
  I, N: Integer;
begin
  Result := TJSONArray.Create;
  N := 0;
  for I := 0 to High(Links) do
  begin
    if N >= Limit then break;
    if HasFireResults and (Abs(Links[I].Flow) <= 1e-3) then continue;
    Inc(N);
    Result.Add(TJSONObject.Create(['pipe', Links[I].ID, 'size', LinkSizeLabel(Links[I]),
      'inside_mm', F(Links[I].Diam), 'c', F(Links[I].C), 'length_m', F(Links[I].Length),
      'eq_length_m', F(Links[I].EqLen), 'flow_lpm', F(Abs(Links[I].Flow)),
      'velocity_ms', F(Links[I].Velocity), 'friction_bar', F(Links[I].Friction),
      'fittings', FittingText(Links[I].Auto) + StrIf2(FittingText(Links[I].Manual))]));
  end;
end;

function GetState: TJSONObject;
var
  A: TJSONArray;
  I: Integer;
  O: TJSONObject;
  Msg: string;
begin
  firedata.EnsureLoaded;
  if (not HasFireResults) and (project.GetItemCount(ctNodes) > 0) then LoadNetwork(Msg);
  O := firedata.ToJSON;
  Result := TJSONObject.Create;
  Result.Add('project', project.InpFile);
  Result.Add('settings', O.Extract('settings'));
  Result.Add('devices', O.Extract('devices'));
  Result.Add('pipe_data', O.Extract('pipes'));
  O.Free;
  Result.Add('network', TJSONObject.Create(['nodes', Length(Nodes), 'links', Length(Links)]));
  A := TJSONArray.Create;
  for I := 0 to HazardCount(Settings.Standard) - 1 do
    A.Add(GetHazard(Settings.Standard, I).Code + ' - ' + GetHazard(Settings.Standard, I).Name);
  Result.Add('hazard_classes', A);
  A := TJSONArray.Create;
  for I := 0 to High(Occupancies) do A.Add(Occupancies[I].Name);
  Result.Add('occupancies', A);
  Result.Add('result', ResultSummary);
end;

function Setup(Params: TJSONObject): TJSONData;
var
  D: TJSONData;
  I: Integer;
  Code, S: string;
begin
  firedata.EnsureLoaded;
  ReadToolWindow;
  S := Params.Get('standard', '');
  if S <> '' then
  begin
    Settings.Standard := StandardFromCode(S);
    Settings.VelocityLimit := DefaultVelocity[Settings.Standard];
  end;
  S := Params.Get('occupancy', '');
  if S <> '' then
  begin
    Code := '';
    for I := 0 to High(Occupancies) do
      if SameText(Occupancies[I].Name, S) or (Pos(LowerCase(S), LowerCase(Occupancies[I].Name)) > 0) then
      begin
        Settings.Occupancy := Occupancies[I].Name;
        if Settings.Standard = stdEN then Code := Occupancies[I].HazardEN
        else Code := Occupancies[I].HazardNFPA;
        break;
      end;
    if Code = '' then raise Exception.CreateFmt('unknown occupancy "%s"', [S]);
    ApplyHazard(Code);
  end;
  S := Params.Get('hazard', '');
  if S <> '' then
  begin
    if FindHazard(Settings.Standard, S) < 0 then
      raise Exception.CreateFmt('unknown hazard class "%s" for %s', [S,
        StandardCode(Settings.Standard)]);
    ApplyHazard(S);
  end;
  D := Params.Find('settings');
  if D is TJSONObject then SettingsFromJSON(TJSONObject(D), Settings);
  firedata.MarkChanged;
  SyncToolWindow;
  Result := GetState;
end;

function SetDevices(Params: TJSONObject): TJSONData;
var
  D: TJSONData;
  A: TJSONArray;
  I, J, N: Integer;
  Dev: TFireDevice;
  Item: TJSONObject;
  ID, S, Msg: string;
  Kind: TDeviceKind;
begin
  firedata.EnsureLoaded;
  if Params.Get('clear', false) then SetLength(Devices, 0);
  D := Params.Find('remove');
  if D is TJSONArray then
    for I := 0 to TJSONArray(D).Count - 1 do RemoveDevice(TJSONArray(D)[I].AsString);
  N := 0;
  D := Params.Find('devices');
  if D is TJSONArray then
  begin
    A := TJSONArray(D);
    for I := 0 to A.Count - 1 do
    begin
      if not (A[I] is TJSONObject) then continue;
      Item := TJSONObject(A[I]);
      ID := Item.Get('node', '');
      J := project.GetItemIndex(ctNodes, ID);
      if J <= 0 then raise Exception.CreateFmt('node "%s" not found', [ID]);
      if project.GetNodeType(J) <> ntJunction then
        raise Exception.CreateFmt('node "%s" is not a junction', [ID]);
      ID := project.GetID(ctNodes, J);
      Kind := DeviceKindFromCode(Item.Get('type', ''));
      if Kind = dkNone then
      begin
        if Item.Get('type', '') <> '' then RemoveDevice(ID)
        else raise Exception.CreateFmt('device of node "%s" has no type (SPR, YD1, YD2, KYD, HID, ISAA, CIKIS)', [ID]);
        continue;
      end;
      J := FindDevice(ID);
      if (J >= 0) and (Devices[J].Kind = Kind) then Dev := Devices[J]
      else Dev := NewDevice(ID, Kind);
      Dev := DeviceFromJSON(Item, Dev);
      Dev.NodeID := ID;
      SetDevice(Dev);
      Inc(N);
    end;
  end;
  S := Params.Get('end_nodes', '');
  if S <> '' then
  begin
    Kind := DeviceKindFromCode(S);
    if Kind = dkNone then raise Exception.CreateFmt('unknown device type "%s"', [S]);
    LoadNetwork(Msg);
    for I := 0 to High(Nodes) do
      if (Nodes[I].NodeType = ntJunction) and (Length(Nodes[I].Links) = 1)
      and (FindDevice(Nodes[I].ID) < 0) then
      begin
        SetDevice(NewDevice(Nodes[I].ID, Kind));
        Inc(N);
      end;
  end;
  S := Params.Get('activate', '');
  if SameText(S, 'all') then
    for I := 0 to High(Devices) do Devices[I].Active := true
  else if SameText(S, 'none') then
    for I := 0 to High(Devices) do Devices[I].Active := false;
  firedata.MarkChanged;
  ClearResults;
  SyncToolWindow;
  Result := GetState;
  TJSONObject(Result).Add('changed', N);
end;

function SetPipes(Params: TJSONObject): TJSONData;
var
  D: TJSONData;
  A: TJSONArray;
  I, J, N: Integer;
  P: TFirePipe;
  Item: TJSONObject;
  ID, Rest: string;
  Fit: TFitCount;
begin
  firedata.EnsureLoaded;
  N := 0;
  D := Params.Find('pipes');
  if not (D is TJSONArray) then raise Exception.Create('missing "pipes" array');
  A := TJSONArray(D);
  for I := 0 to A.Count - 1 do
  begin
    if not (A[I] is TJSONObject) then continue;
    Item := TJSONObject(A[I]);
    ID := Item.Get('link', '');
    J := project.GetItemIndex(ctLinks, ID);
    if J <= 0 then raise Exception.CreateFmt('link "%s" not found', [ID]);
    ID := project.GetID(ctLinks, J);
    P := GetPipe(ID);
    if Item.Find('dn') <> nil then
    begin
      P.DN := Item.Get('dn', 0);
      if (P.DN <> 0) and (SizeIndex(P.DN) < 0) then
        raise Exception.CreateFmt('DN%d is not a nominal size', [P.DN]);
    end;
    if Item.Find('series') <> nil then
      P.Series := EnsureRange(Item.Get('series', -1), -1, SeriesCount - 1);
    if Item.Find('locked') <> nil then P.Locked := Item.Get('locked', false);
    if Item.Find('fittings') <> nil then
    begin
      P.Fittings := Item.Get('fittings', '');
      if not ParseFittings(P.Fittings, Fit, Rest) then
        raise Exception.CreateFmt('unknown fittings "%s" (E90, E45, T, GV, BV, CV, AV, FS)', [Rest]);
    end;
    SetPipe(P);
    Inc(N);
  end;
  firedata.MarkChanged;
  ClearResults;
  SyncToolWindow;
  Result := TJSONObject.Create(['changed', N]);
end;

function SelectArea(Params: TJSONObject): TJSONData;
var
  Msg: string;
  Ok: Boolean;
begin
  ReadToolWindow;
  Ok := SelectDesignArea(Params.Get('sprinklers', true), Params.Get('cabinets', true),
    Params.Get('hydrants', true), Msg);
  firedata.MarkChanged;
  SyncToolWindow;
  if not Ok then raise Exception.Create(Msg);
  Result := GetState;
  TJSONObject(Result).Add('message', Msg);
end;

function DoCalculate(Params: TJSONObject): TJSONData;
var
  Msg: string;
  O: TJSONObject;
begin
  ReadToolWindow;
  if not Calculate(Params.Get('sizing', false), Msg) then
  begin
    SyncToolWindow;
    raise Exception.Create(Msg);
  end;
  SyncToolWindow;
  O := ResultSummary;
  if Params.Get('devices', true) then O.Add('devices', DeviceResults);
  if Params.Get('pipes', false) then O.Add('pipes', PipeResults(Params.Get('limit', 200)));
  Result := O;
end;

function Report(Params: TJSONObject): TJSONData;
var
  S, B: string;
  Max_: Integer;
begin
  firedata.EnsureLoaded;
  if (Length(Nodes) = 0) and (project.GetItemCount(ctNodes) > 0) then LoadNetwork(S);
  Max_ := Params.Get('max_chars', 20000);
  S := ReportText;
  B := BoqText(BuildBoq);
  Result := TJSONObject.Create(['report', Copy(S, 1, Max_),
    'report_truncated', Length(S) > Max_, 'boq', Copy(B, 1, Max_),
    'boq_truncated', Length(B) > Max_]);
end;

function DoExport(Params: TJSONObject): TJSONData;
var
  O: TJSONObject;
  P, Msg: string;
  Opt: TDxfOptions;
begin
  firedata.EnsureLoaded;
  if (Length(Nodes) = 0) and (project.GetItemCount(ctNodes) > 0) then LoadNetwork(Msg);
  O := TJSONObject.Create;
  Result := O;
  P := Params.Get('xlsx', '');
  if P <> '' then
  begin
    if not ExportXlsx(P, Msg) then raise Exception.Create(Msg);
    O.Add('xlsx', P);
  end;
  P := Params.Get('dxf', '');
  if P <> '' then
  begin
    Opt := DefaultDxfOptions;
    Opt.Iso := not Params.Get('plan', false);
    Opt.Rotation := Params.Get('rotation', 0);
    Opt.NodeLabels := Params.Get('node_labels', true);
    if not ExportDxf(P, Opt, Msg) then raise Exception.Create(Msg);
    O.Add('dxf', P);
  end;
  P := Params.Get('txt', '');
  if P <> '' then
  begin
    if not ExportReportText(P, Msg) then raise Exception.Create(Msg);
    O.Add('txt', P);
  end;
  P := Params.Get('png', '');
  if P <> '' then
  begin
    ShowFireTool(5);
    Application.ProcessMessages;
    if not FireToolWindow.SavePng(P, Params.Get('width', 1600), Params.Get('height', 1000), Msg) then
      raise Exception.Create(Msg);
    O.Add('png', P);
  end;
  if O.Count = 0 then raise Exception.Create('give at least one of xlsx, dxf, txt, png');
end;

function Route(Params: TJSONObject): TJSONData;
var
  Text, Path, Msg: string;
  Net: TRouteNet;
  Log: TStringList;
  Ok: Boolean;
  A: TJSONArray;
  I: Integer;
begin
  Text := Params.Get('text', '');
  if Text = '' then raise Exception.Create('missing "text" parameter');
  ReadToolWindow;
  firedata.EnsureLoaded;
  Log := TStringList.Create;
  try
    Ok := ParseRoute(Text, Net, Log);
    A := TJSONArray.Create;
    for I := 0 to Log.Count - 1 do A.Add(Log[I]);
    Result := TJSONObject.Create(['valid', Ok, 'log', A]);
    if Ok then TJSONObject(Result).Add('summary', RouteSummary(Net));
    if (not Ok) or Params.Get('check_only', false) then exit;
    Path := Params.Get('path', '');
    if Path = '' then raise Exception.Create('missing "path" for the new .inp file');
    if project.HasChanged and not Params.Get('discard_changes', false) then
      raise Exception.Create('the open project has unsaved changes; save it ' +
        'in EPANET-UI or send "discard_changes": true');
    if not WriteRouteProject(Net, Text, Path, Msg) then raise Exception.Create(Msg);
    project.HasChanged := false;
    MainForm.OpenFile(Path);
    if project.InpFile = '' then raise Exception.CreateFmt('EPANET-UI could not load %s', [Path]);
    firedata.EnsureLoaded;
    SelectDesignArea(true, true, true, Msg);
    SyncToolWindow;
    TJSONObject(Result).Add('path', Path);
    TJSONObject(Result).Add('design_area', Msg);
  finally
    Log.Free;
  end;
end;

function Apply(Params: TJSONObject): TJSONData;
var
  What, Msg: string;
  N: Integer;
begin
  What := Params.Get('what', '');
  if SameText(What, 'sizes') then
  begin
    N := ApplySizesToProject(Msg);
    if not HasFireResults then raise Exception.Create(Msg);
    MainForm.ProjectFrame.RefreshPropEditor;
    MainForm.MapFrame.RedrawMap;
    Result := TJSONObject.Create(['changed', N, 'message', Msg]);
  end
  else if SameText(What, 'scenario') then
  begin
    if not ApplyScenarioToProject(Msg) then raise Exception.Create(Msg);
    MainForm.ProjectFrame.RefreshPropEditor;
    simulator.CloseWhenDone := true;
    try
      MainForm.MainMenuFrame.ProjectAnalyzeBtnClick(nil);
    finally
      simulator.CloseWhenDone := false;
    end;
    MainForm.MapFrame.RedrawMap;
    Result := TJSONObject.Create(['message', Msg, 'has_results', project.HasResults]);
  end
  else
    raise Exception.Create('"what" must be "sizes" or "scenario"');
  SyncToolWindow;
end;

function ExecuteFireCommand(const CmdType: string; Params: TJSONObject): TJSONData;
var
  Tab: Integer;
  S: string;
begin
  if SameText(CmdType, 'fire_get') then
    Result := GetState
  else if SameText(CmdType, 'fire_setup') then
    Result := Setup(Params)
  else if SameText(CmdType, 'fire_set_devices') then
    Result := SetDevices(Params)
  else if SameText(CmdType, 'fire_set_pipes') then
    Result := SetPipes(Params)
  else if SameText(CmdType, 'fire_select_area') then
    Result := SelectArea(Params)
  else if SameText(CmdType, 'fire_calculate') then
    Result := DoCalculate(Params)
  else if SameText(CmdType, 'fire_report') then
    Result := Report(Params)
  else if SameText(CmdType, 'fire_export') then
    Result := DoExport(Params)
  else if SameText(CmdType, 'fire_route') then
    Result := Route(Params)
  else if SameText(CmdType, 'fire_apply') then
    Result := Apply(Params)
  else if SameText(CmdType, 'fire_show') then
  begin
    S := LowerCase(Params.Get('tab', ''));
    Tab := StrToIntDef(S, -1);
    if Tab < 0 then
      Tab := AnsiIndexText(S, ['tasarim', 'cihazlar', 'borular', 'hat', 'rapor',
        'izometrik', 'metraj', 'yardim']);
    if (Tab < 0) and ((S = 'nasil') or (S = 'kilavuz') or (S = 'help')) then Tab := 7;
    ShowFireTool(Tab);
    Result := TJSONObject.Create(['shown', true]);
  end
  else
    raise Exception.CreateFmt('unknown command "%s"', [CmdType]);
end;

end.
