{====================================================================
 Project:      EPANET-UI
 Module:       firecalc
 Description:  hydraulic calculation, pipe sizing and design area
               selection of the fire protection tool
 License:      see LICENSE
=====================================================================}

unit firecalc;

{
 The network open in EPANET-UI is copied into a project of its own
 (see fireapi.pas) in which:
   - flow is in L/min, lengths in m, diameters in mm,
   - every consumer demand and emitter of the model is removed,
   - operating sprinklers and hose cabinets become emitters
     q = K' sqrt(p) and hydrants or other outlets fixed demands,
   - each pipe gets the inside diameter of its nominal size and
     series, the C factor of its series, and its length plus the
     equivalent length of its fittings (EN 12845 / NFPA 13 practice),
   - EPANET's gradient (Todini-Pilati) solver balances the network,
     trees, loops and grids alike.

 In "required" mode the head of the source reservoir is searched for
 until the hydraulically most remote operating device sits exactly at
 its required pressure: this gives the source duty point (flow at
 pressure) the way FHC reports it. In "available" mode the source is
 left as modelled and the margins of the devices are reported.

 With the FHC formula option the C factor handed to EPANET is corrected
 pipe by pipe until EPANET's Hazen-Williams form (exponents 1.852 and
 4.871) gives the same friction loss as the form used by FHC and the
 design brief, p = 6.05e5 Q^1.85 / (C^1.85 d^4.87) bar/m.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, firetables, firedata;

const
  svSprinkler = 0;
  svCabinet   = 1;
  svHydrant   = 2;
  svMain      = 3;
  svNone      = 4;

type
  TFitCount = array[TFittingKind] of Integer;

  TFNode = record
    Index:     Integer;   // index in the EPANET-UI project
    ID:        string;
    NodeType:  Integer;   // ntJunction, ntReservoir or ntTank
    MapX, MapY: Double;
    HasCoord:  Boolean;
    X, Y, Z:   Double;    // m; Z is the elevation
    ModelHead: Double;    // m, fixed head of a reservoir or tank
    Head:      Double;    // m
    Press:     Double;    // bar
    Outflow:   Double;    // L/min leaving the network at the node
    Device:    Integer;   // index in firedata.Devices, -1 = none
    Links:     array of Integer;
    Parent:    Integer;   // link towards the source in a spanning tree
    Depth:     Integer;
  end;

  TFLink = record
    Index:     Integer;
    ID:        string;
    LinkType:  Integer;
    IsPipe:    Boolean;
    N1, N2:    Integer;   // indices into Nodes
    Length:    Double;    // m
    Series:    Integer;
    SizeIdx:   Integer;
    StartSize: Integer;
    Locked:    Boolean;
    Diam:      Double;    // inside diameter, mm
    C:         Double;
    CEff:      Double;
    Manual:    TFitCount;
    Auto:      TFitCount;
    ExtraText: string;
    EqLen:     Double;    // m
    Flow:      Double;    // L/min, positive from N1 to N2
    Velocity:  Double;    // m/s
    Friction:  Double;    // bar along the flow
    Static:    Double;    // bar gained along the flow
    Service:   Integer;
    TreeDir:   Integer;   // +1 if the spanning tree runs N1 -> N2
    Vx1, Vy1, Vz1: Double;  // unit direction leaving N1
    Vx2, Vy2, Vz2: Double;  // unit direction arriving at N2
    Bends:     array of Double;  // plan deflections at vertices, degrees
  end;

  TFDevRes = record
    Dev:      Integer;
    Node:     Integer;
    Kind:     TDeviceKind;
    Active:   Boolean;
    KEff:     Double;    // K factor seen at the inlet (0 = fixed flow)
    Flow:     Double;
    Press:    Double;
    ReqPress: Double;
    ReqFlow:  Double;
    Area:     Double;
    DensReq:  Double;
    DensAct:  Double;
    Margin:   Double;
    FeedLink: Integer;
  end;

  TPumpSel = record
    Flow, Press, Head: Double;
    Flow150, Press150, ChurnMax: Double;
    JockeyFlow, JockeyPress: Double;
  end;

  TFireResult = record
    OK:             Boolean;
    Message:        string;
    Mode:           TCalcMode;
    Source:         Integer;
    SourceElev:     Double;
    SourceHead:     Double;
    SourceFlow:     Double;
    SourcePress:    Double;
    TotalFlow:      Double;
    Solves:         Integer;
    Iterations:     Integer;
    RelError:       Double;
    HeadErrBar:     Double;
    FlowChange:     Double;
    NodeFlowErr:    Double;
    PipeHeadErrBar: Double;
    BalanceErrPct:  Double;
    EngineWarning:  Integer;
    MaxVel:         Double;
    MaxVelLink:     Integer;
    WaterVolume:    Double;
    NSprinkler, NCabinet, NHydrant, NOther: Integer;
    QSprinkler, QCabinet, QHydrant, QOther, QFoam: Double;
    DensAvg, DensMin: Double;
    Deficient:      Integer;
    Critical:       Integer;  // index in DevRes
    Pump:           TPumpSel;
    TankVolume:     Double;
    FoamConcentrate: Double;
    BladderSize:    Integer;
    SizingRounds:   Integer;
    Resized:        Integer;
    When:           TDateTime;
  end;

var
  Nodes:     array of TFNode;
  Links:     array of TFLink;
  DevRes:    array of TFDevRes;
  Calc:      TFireResult;
  Warnings:  TStringList;
  SizingLog: TStringList;
  HasFireResults: Boolean;
  PosScale:  Double;        // metres per map unit
  GeoMode:   Boolean;       // true positions from firedata.NodePos are used

function  LoadNetwork(out Msg: string): Boolean;
function  Calculate(DoSizing: Boolean; out Msg: string): Boolean;
function  SelectDesignArea(DoSprinklers, DoCabinets, DoHydrants: Boolean;
            out Msg: string): Boolean;
procedure ClearResults;
function  FindNode(const ID: string): Integer;
function  FindLink(const ID: string): Integer;
function  FittingText(const F: TFitCount): string;
function  ParseFittings(const S: string; out F: TFitCount; out Rest: string): Boolean;
function  LinkSizeLabel(const L: TFLink): string;
function  AngleText(const L: TFLink): string;
function  DeviceShortName(Kind: TDeviceKind): string;
function  ApplySizesToProject(out Msg: string): Integer;
function  ApplyScenarioToProject(out Msg: string): Boolean;
function  FhcFriction(Q, D, C: Double): Double;
function  EpanetFriction(Q, D, C: Double): Double;
function  CountFittings(Kind: TFittingKind; const F: TFitCount): Integer;

implementation

uses
  Math, Types, epanet2, fireapi, project;

const
  MinFlow = 1e-6;          // L/min treated as no flow
  LpmPerCfs = 1699.0;      // as in the EPANET engine
  MmPerFt = 304.8;

var
  PH:        TENProject = nil;
  TNode:     array of Integer;   // node index in the calculation project
  TLink:     array of Integer;
  SourceT:   Integer;
  NodeList:  TStringList = nil;
  LinkList:  TStringList = nil;
  CritDev:   Integer;
  Std:       TStandard;
  EngineOpen: Boolean = false;
  TmpInp, TmpRpt: string;

//---------------------------------------------------------------------
//  Small helpers
//---------------------------------------------------------------------

function FhcFriction(Q, D, C: Double): Double;
//
//  Friction loss in bar/m by the form used by FHC and the design brief.
//
begin
  if (Q <= 0) or (D <= 0) or (C <= 0) then exit(0);
  Result := 6.05e5 * Power(Q, 1.85) / (Power(C, 1.85) * Power(D, 4.87));
end;

function EpanetFriction(Q, D, C: Double): Double;
//
//  Friction loss in bar/m by EPANET's Hazen-Williams form.
//
var
  Qcfs, Dft: Double;
begin
  if (Q <= 0) or (D <= 0) or (C <= 0) then exit(0);
  Qcfs := Q / LpmPerCfs;
  Dft := D / MmPerFt;
  Result := 4.727 * Power(Qcfs, 1.852) / (Power(C, 1.852) * Power(Dft, 4.871))
            * BarPerM;
end;

function CountFittings(Kind: TFittingKind; const F: TFitCount): Integer;
begin
  Result := F[Kind];
end;

procedure ClearFit(var F: TFitCount);
var
  K: TFittingKind;
begin
  for K := Low(TFittingKind) to High(TFittingKind) do F[K] := 0;
end;

function FittingText(const F: TFitCount): string;
var
  K: TFittingKind;
begin
  Result := '';
  for K := Low(TFittingKind) to High(TFittingKind) do
    if F[K] > 0 then
    begin
      if Result <> '' then Result := Result + ',';
      if F[K] > 1 then Result := Result + IntToStr(F[K]);
      Result := Result + FittingCode[K];
    end;
end;

function ParseFittings(const S: string; out F: TFitCount; out Rest: string): Boolean;
//
//  Read fittings written as "GV, CV, 2xE90, 3E45, T" into counts.
//  Unknown items are returned in Rest.
//
var
  Items: TStringList;
  I, P, N: Integer;
  Item, Num, Code: string;
  Kind: TFittingKind;
begin
  ClearFit(F);
  Rest := '';
  Result := true;
  Items := TStringList.Create;
  try
    Items.Delimiter := ',';
    Items.StrictDelimiter := true;
    Items.DelimitedText := StringReplace(S, ';', ',', [rfReplaceAll]);
    for I := 0 to Items.Count - 1 do
    begin
      Item := UpperCase(Trim(Items[I]));
      if Item = '' then continue;
      P := 1;
      while (P <= Length(Item)) and (Item[P] in ['0'..'9']) do Inc(P);
      Num := Copy(Item, 1, P - 1);
      Code := Copy(Item, P, MaxInt);
      if (Code <> '') and (Code[1] in ['X', '*']) and (Num <> '') then
        Delete(Code, 1, 1);
      Code := Trim(Code);
      N := StrToIntDef(Num, 1);
      if FittingKindFromCode(Code, Kind) then
        Inc(F[Kind], N)
      else
      begin
        Result := false;
        if Rest <> '' then Rest := Rest + ',';
        Rest := Rest + Trim(Items[I]);
      end;
    end;
  finally
    Items.Free;
  end;
end;

function LinkSizeLabel(const L: TFLink): string;
begin
  if L.IsPipe then
    Result := SizeLabel(L.Series, L.SizeIdx)
  else
    Result := '-';
end;

function DeviceShortName(Kind: TDeviceKind): string;
begin
  case Kind of
    dkSprinkler:   Result := 'Sprinkler';
    dkCabinet1:    Result := 'YD 671-1';
    dkCabinet2:    Result := 'YD 671-2';
    dkFoamCabinet: Result := 'Köpüklü YD';
    dkHydrant:     Result := 'Hidrant';
    dkLanding:     Result := 'İSAA';
    dkOutlet:      Result := 'Çıkış';
  else
    Result := '';
  end;
end;

function KindService(Kind: TDeviceKind): Integer;
begin
  case Kind of
    dkSprinkler: Result := svSprinkler;
    dkCabinet1, dkCabinet2, dkFoamCabinet, dkLanding: Result := svCabinet;
    dkHydrant: Result := svHydrant;
  else
    Result := svMain;
  end;
end;

function FindNode(const ID: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  if NodeList = nil then exit;
  I := NodeList.IndexOf(ID);
  if I >= 0 then Result := PtrInt(NodeList.Objects[I]);
end;

function FindLink(const ID: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  if LinkList = nil then exit;
  I := LinkList.IndexOf(ID);
  if I >= 0 then Result := PtrInt(LinkList.Objects[I]);
end;

function OtherEnd(L, N: Integer): Integer;
begin
  if Links[L].N1 = N then Result := Links[L].N2 else Result := Links[L].N1;
end;

procedure Normalize(var X, Y, Z: Double);
var
  R: Double;
begin
  R := Sqrt(X*X + Y*Y + Z*Z);
  if R > 1e-12 then
  begin
    X := X / R; Y := Y / R; Z := Z / R;
  end
  else
  begin
    X := 0; Y := 0; Z := 0;
  end;
end;

function AngleBetween(Ax, Ay, Az, Bx, By, Bz: Double): Double;
//
//  Angle in degrees between two unit vectors; -1 if either is unknown.
//
var
  D: Double;
begin
  if (Ax*Ax + Ay*Ay + Az*Az < 0.5) or (Bx*Bx + By*By + Bz*Bz < 0.5) then
    exit(-1);
  D := EnsureRange(Ax*Bx + Ay*By + Az*Bz, -1.0, 1.0);
  Result := RadToDeg(ArcCos(D));
end;

procedure LeavingDir(L, N: Integer; out X, Y, Z: Double);
//
//  Direction of travel when leaving node N along link L.
//
begin
  if Links[L].N1 = N then
  begin
    X := Links[L].Vx1; Y := Links[L].Vy1; Z := Links[L].Vz1;
  end
  else
  begin
    X := -Links[L].Vx2; Y := -Links[L].Vy2; Z := -Links[L].Vz2;
  end;
end;

procedure ArrivingDir(L, N: Integer; out X, Y, Z: Double);
//
//  Direction of travel when arriving at node N along link L.
//
begin
  if Links[L].N2 = N then
  begin
    X := Links[L].Vx2; Y := Links[L].Vy2; Z := Links[L].Vz2;
  end
  else
  begin
    X := -Links[L].Vx1; Y := -Links[L].Vy1; Z := -Links[L].Vz1;
  end;
end;

function AngleText(const L: TFLink): string;
//
//  FHC style direction of a pipe: Up, Dn or its plan bearing
//  (0 = +X, counter-clockwise).
//
var
  H, Dz, A: Double;
begin
  Dz := Nodes[L.N2].Z - Nodes[L.N1].Z;
  H := Sqrt(Sqr(L.Vx1) + Sqr(L.Vy1));
  if (H < 1e-6) and (Abs(L.Vz1) < 1e-6) then exit('-');
  if H < 0.2 then
  begin
    if Dz > 0 then exit('Up') else exit('Dn');
  end;
  A := RadToDeg(ArcTan2(L.Vy1, L.Vx1));
  if A < 0 then A := A + 360;
  Result := IntToStr(Round(A) mod 360) + '°';
  if Abs(L.Vz1) > 0.2 then
  begin
    if Dz > 0 then Result := Result + '/Up' else Result := Result + '/Dn';
  end;
end;

//---------------------------------------------------------------------
//  Reading the network
//---------------------------------------------------------------------

procedure ClearResults;
begin
  HasFireResults := false;
  SetLength(DevRes, 0);
  if Warnings <> nil then Warnings.Clear;
  if SizingLog <> nil then SizingLog.Clear;
end;

function FindSource: Integer;
var
  I: Integer;
begin
  Result := -1;
  if Settings.SourceID <> '' then
  begin
    I := FindNode(Settings.SourceID);
    if (I >= 0) and (Nodes[I].NodeType = ntReservoir) then exit(I);
  end;
  for I := 0 to High(Nodes) do
    if Nodes[I].NodeType = ntReservoir then exit(I);
end;

procedure BuildTree(Source: Integer);
//
//  Breadth first spanning tree from the source: gives a flow direction
//  before any calculation and the pipe service classes.
//
var
  Queue: array of Integer;
  Head, Tail, N, J, L, M: Integer;
begin
  for N := 0 to High(Nodes) do
  begin
    Nodes[N].Parent := -1;
    Nodes[N].Depth := -1;
  end;
  for L := 0 to High(Links) do Links[L].TreeDir := 0;
  if Source < 0 then exit;
  SetLength(Queue, Length(Nodes));
  Head := 0;
  Tail := 0;
  Queue[Tail] := Source;
  Inc(Tail);
  Nodes[Source].Depth := 0;
  while Head < Tail do
  begin
    N := Queue[Head];
    Inc(Head);
    for J := 0 to High(Nodes[N].Links) do
    begin
      L := Nodes[N].Links[J];
      M := OtherEnd(L, N);
      if Nodes[M].Depth >= 0 then continue;
      Nodes[M].Depth := Nodes[N].Depth + 1;
      Nodes[M].Parent := L;
      if Links[L].N1 = N then Links[L].TreeDir := 1 else Links[L].TreeDir := -1;
      Queue[Tail] := M;
      Inc(Tail);
    end;
  end;
end;

procedure ClassifyService;
//
//  A pipe that only leads to sprinklers is a sprinkler line, one that
//  only leads to cabinets a cabinet line, and so on; pipes leading to
//  several kinds are main lines.
//
var
  Bits: array of Integer;
  I, N, L, B, Guard, Pass: Integer;

  function NeighborBits(Node, Skip: Integer): Integer;
  var
    J: Integer;
  begin
    Result := 0;
    if Node < 0 then exit;
    for J := 0 to High(Nodes[Node].Links) do
      if Nodes[Node].Links[J] <> Skip then
        Result := Result or Bits[Nodes[Node].Links[J]];
  end;

begin
  SetLength(Bits, Length(Links));
  for L := 0 to High(Links) do Bits[L] := 0;
  for I := 0 to High(Nodes) do
  begin
    if Nodes[I].Device < 0 then continue;
    B := 1 shl KindService(Devices[Nodes[I].Device].Kind);
    N := I;
    Guard := 0;
    while (N >= 0) and (Nodes[N].Parent >= 0) and (Guard <= Length(Links)) do
    begin
      L := Nodes[N].Parent;
      Bits[L] := Bits[L] or B;
      N := OtherEnd(L, N);
      Inc(Guard);
    end;
  end;

  // A pipe no device path runs through (the pipe that closes a ring, a
  // dead stub) takes the service of the pipes it joins: a ring of
  // hydrant lines stays a hydrant line all round.
  for Pass := 1 to 3 do
    for L := 0 to High(Links) do
      if Bits[L] = 0 then
        Bits[L] := NeighborBits(Links[L].N1, L) or NeighborBits(Links[L].N2, L);
  for L := 0 to High(Links) do
    case Bits[L] of
      0: Links[L].Service := svNone;
      1: Links[L].Service := svSprinkler;
      2: Links[L].Service := svCabinet;
      4: Links[L].Service := svHydrant;
    else
      Links[L].Service := svMain;
    end;

  // the feed main, up to and including an alarm valve
  for L := 0 to High(Links) do
    if Links[L].Manual[fkAlarm] > 0 then
    begin
      Links[L].Service := svMain;
      if Links[L].TreeDir >= 0 then N := Links[L].N1 else N := Links[L].N2;
      Guard := 0;
      while (N >= 0) and (Nodes[N].Parent >= 0) and (Guard <= Length(Links)) do
      begin
        Links[Nodes[N].Parent].Service := svMain;
        N := OtherEnd(Nodes[N].Parent, N);
        Inc(Guard);
      end;
    end;
end;

function LoadNetwork(out Msg: string): Boolean;
//
//  Copy the network of the EPANET-UI project into Nodes and Links,
//  joined with the fire data of firedata.
//
var
  Nn, Nl, I, J, Na, Nb, NV, Src: Integer;
  X, Y, X0, Y0, X1, Y1: Double;
  LenUcf, DiamUcf: Double;
  P: TFirePipe;
  Ratios: array of Double;
  NR: Integer;
  Dz, H, MapLen, Seg, Ux, Uy: Double;
  Px, Py: array of Double;
  Rest: string;
  Neighbor: Integer;
begin
  Result := false;
  Msg := '';
  firedata.EnsureLoaded;
  Std := Settings.Standard;
  Nn := project.GetItemCount(ctNodes);
  Nl := project.GetItemCount(ctLinks);
  if Nn = 0 then
  begin
    Msg := 'Açık bir ağ yok.';
    exit;
  end;

  if project.GetUnitsSystem = usUS then
  begin
    LenUcf := 0.3048;
    DiamUcf := 25.4;
  end
  else
  begin
    LenUcf := 1.0;
    DiamUcf := 1.0;
  end;

  if NodeList = nil then
  begin
    NodeList := TStringList.Create;
    NodeList.Sorted := true;
    NodeList.CaseSensitive := false;
    NodeList.Duplicates := dupIgnore;
    LinkList := TStringList.Create;
    LinkList.Sorted := true;
    LinkList.CaseSensitive := false;
    LinkList.Duplicates := dupIgnore;
  end;
  NodeList.Clear;
  LinkList.Clear;

  SetLength(Nodes, Nn);
  for I := 0 to Nn - 1 do
  begin
    with Nodes[I] do
    begin
      Index := I + 1;
      ID := project.GetID(ctNodes, I + 1);
      NodeType := project.GetNodeType(I + 1);
      HasCoord := project.GetNodeCoord(I + 1, X, Y);
      MapX := X;
      MapY := Y;
      Z := project.GetNodeParam(I + 1, EN_ELEVATION) * LenUcf;
      ModelHead := Z;
      if NodeType = ntTank then
        ModelHead := Z + project.GetNodeParam(I + 1, EN_TANKLEVEL) * LenUcf;
      Head := 0;
      Press := 0;
      Outflow := 0;
      Device := -1;
      if NodeType = ntJunction then
      begin
        Device := firedata.FindDevice(ID);
        if (Device >= 0) and (Devices[Device].Kind = dkNone) then Device := -1;
      end;
      SetLength(Links, 0);
    end;
    NodeList.AddObject(Nodes[I].ID, TObject(PtrInt(I)));
  end;

  // A network built from a route text keeps its true plan positions in
  // the fire data (its map shows the isometric view)
  GeoMode := Length(firedata.NodePos) > 0;
  if GeoMode then
    for I := 0 to Nn - 1 do
      if not firedata.GetNodePos(Nodes[I].ID, X, Y) then
      begin
        GeoMode := false;
        break;
      end;
  if GeoMode then
    for I := 0 to Nn - 1 do
    begin
      firedata.GetNodePos(Nodes[I].ID, X, Y);
      Nodes[I].MapX := X;
      Nodes[I].MapY := Y;
      Nodes[I].HasCoord := true;
    end;

  SetLength(Links, Nl);
  SetLength(Ratios, Nl);
  NR := 0;
  for I := 0 to Nl - 1 do
  begin
    project.GetLinkNodes(I + 1, Na, Nb);
    with Links[I] do
    begin
      Index := I + 1;
      ID := project.GetID(ctLinks, I + 1);
      LinkType := project.GetLinkType(I + 1);
      IsPipe := LinkType in [ltCVPipe, ltPipe];
      Links[I].N1 := Na - 1;
      Links[I].N2 := Nb - 1;
      Links[I].Length := project.GetLinkParam(I + 1, EN_LENGTH) * LenUcf;
      if not IsPipe then Links[I].Length := 0;
      Flow := 0;
      Velocity := 0;
      Friction := 0;
      Static := 0;
      EqLen := 0;
      ClearFit(Auto);
      ClearFit(Manual);
      ExtraText := '';
      Service := svNone;
      Locked := not IsPipe;
      Series := Settings.Series;
      SizeIdx := 0;
      Diam := project.GetLinkParam(I + 1, EN_DIAMETER) * DiamUcf;
      if IsPipe then
      begin
        P := firedata.GetPipe(ID);
        if P.Series >= 0 then Series := P.Series;
        if (P.DN > 0) and (SizeIndex(P.DN) >= 0) then
          SizeIdx := SizeIndex(P.DN)
        else
          SizeIdx := NearestSizeIndex(Series, Diam);
        Locked := P.Locked;
        ParseFittings(P.Fittings, Manual, Rest);
        ExtraText := Rest;
        Diam := PipeSeries[Series].ID[SizeIdx];
        C := PipeSeries[Series].C;
      end
      else
        C := 0;
      CEff := C;
      StartSize := SizeIdx;
      SetLength(Bends, 0);
    end;
    // Incident link lists
    with Nodes[Na - 1] do
    begin
      SetLength(Links, System.Length(Links) + 1);
      Links[High(Links)] := I;
    end;
    with Nodes[Nb - 1] do
    begin
      SetLength(Links, System.Length(Links) + 1);
      Links[High(Links)] := I;
    end;
    LinkList.AddObject(Links[I].ID, TObject(PtrInt(I)));
  end;

  // Source and its physical elevation
  Src := FindSource;
  if Src >= 0 then
  begin
    if Settings.UseSourceElev then
      Nodes[Src].Z := Settings.SourceElev
    else
    begin
      Neighbor := -1;
      for J := 0 to High(Nodes[Src].Links) do
      begin
        Na := OtherEnd(Nodes[Src].Links[J], Src);
        if Nodes[Na].NodeType = ntJunction then
        begin
          Neighbor := Na;
          break;
        end;
      end;
      if Neighbor >= 0 then Nodes[Src].Z := Nodes[Neighbor].Z
      else Nodes[Src].Z := 0;
    end;
  end;
  // Other reservoirs are drawn at the level of a neighbour
  for I := 0 to High(Nodes) do
    if (Nodes[I].NodeType = ntReservoir) and (I <> Src)
    and (System.Length(Nodes[I].Links) > 0) then
      Nodes[I].Z := Nodes[OtherEnd(Nodes[I].Links[0], I)].Z;

  // Metres per map unit, from pipe lengths and map distances
  for I := 0 to Nl - 1 do
  begin
    if not Links[I].IsPipe then continue;
    Na := Links[I].N1;
    Nb := Links[I].N2;
    if not (Nodes[Na].HasCoord and Nodes[Nb].HasCoord) then continue;
    MapLen := Hypot(Nodes[Nb].MapX - Nodes[Na].MapX, Nodes[Nb].MapY - Nodes[Na].MapY);
    if (project.GetVertexCount(I + 1) > 0) and not GeoMode then continue;
    Dz := Nodes[Nb].Z - Nodes[Na].Z;
    H := Sqr(Links[I].Length) - Sqr(Dz);
    if (MapLen > 1e-9) and (H > 1e-6) then
    begin
      Ratios[NR] := Sqrt(H) / MapLen;
      Inc(NR);
    end;
  end;
  PosScale := 1.0;
  if NR > 0 then
  begin
    SetLength(Ratios, NR);
    // median
    for I := 1 to NR - 1 do
    begin
      X := Ratios[I];
      J := I - 1;
      while (J >= 0) and (Ratios[J] > X) do
      begin
        Ratios[J + 1] := Ratios[J];
        Dec(J);
      end;
      Ratios[J + 1] := X;
    end;
    PosScale := Ratios[NR div 2];
    if (PosScale <= 0) or IsNan(PosScale) then PosScale := 1.0;
  end;
  if GeoMode then PosScale := 1.0;
  for I := 0 to Nn - 1 do
  begin
    Nodes[I].X := Nodes[I].MapX * PosScale;
    Nodes[I].Y := Nodes[I].MapY * PosScale;
  end;

  // Directions at each end of a link, with bends at its vertices
  for I := 0 to Nl - 1 do
  begin
    Na := Links[I].N1;
    Nb := Links[I].N2;
    NV := project.GetVertexCount(I + 1);
    if GeoMode then NV := 0;
    SetLength(Px, NV + 2);
    SetLength(Py, NV + 2);
    Px[0] := Nodes[Na].MapX;
    Py[0] := Nodes[Na].MapY;
    for J := 1 to NV do
      if not project.GetVertexCoord(I + 1, J, Px[J], Py[J]) then
      begin
        Px[J] := Px[J - 1];
        Py[J] := Py[J - 1];
      end;
    Px[NV + 1] := Nodes[Nb].MapX;
    Py[NV + 1] := Nodes[Nb].MapY;
    MapLen := 0;
    for J := 1 to NV + 1 do
      MapLen := MapLen + Hypot(Px[J] - Px[J - 1], Py[J] - Py[J - 1]);
    Dz := Nodes[Nb].Z - Nodes[Na].Z;
    if Links[I].IsPipe then
    begin
      H := Sqr(Links[I].Length) - Sqr(Dz);
      if H > 0 then H := Sqrt(H) else H := 0;
      if (H < 1e-6) and (MapLen > 1e-9) then H := MapLen * PosScale;
    end
    else
      H := MapLen * PosScale;
    if MapLen < 1e-9 then H := 0;

    // first and last segments of non-zero length
    X0 := 0; Y0 := 0; X1 := 0; Y1 := 0;
    for J := 1 to NV + 1 do
    begin
      Seg := Hypot(Px[J] - Px[J - 1], Py[J] - Py[J - 1]);
      if Seg > 1e-9 then
      begin
        X0 := (Px[J] - Px[J - 1]) / Seg;
        Y0 := (Py[J] - Py[J - 1]) / Seg;
        break;
      end;
    end;
    for J := NV + 1 downto 1 do
    begin
      Seg := Hypot(Px[J] - Px[J - 1], Py[J] - Py[J - 1]);
      if Seg > 1e-9 then
      begin
        X1 := (Px[J] - Px[J - 1]) / Seg;
        Y1 := (Py[J] - Py[J - 1]) / Seg;
        break;
      end;
    end;
    with Links[I] do
    begin
      Vx1 := H * X0; Vy1 := H * Y0; Vz1 := Dz;
      Vx2 := H * X1; Vy2 := H * Y1; Vz2 := Dz;
      Normalize(Vx1, Vy1, Vz1);
      Normalize(Vx2, Vy2, Vz2);
    end;

    // plan deflections at the vertices
    SetLength(Links[I].Bends, 0);
    if NV > 0 then
    begin
      Ux := 0; Uy := 0;
      for J := 1 to NV + 1 do
      begin
        Seg := Hypot(Px[J] - Px[J - 1], Py[J] - Py[J - 1]);
        if Seg < 1e-9 then continue;
        X := (Px[J] - Px[J - 1]) / Seg;
        Y := (Py[J] - Py[J - 1]) / Seg;
        if (Ux <> 0) or (Uy <> 0) then
        begin
          SetLength(Links[I].Bends, System.Length(Links[I].Bends) + 1);
          Links[I].Bends[High(Links[I].Bends)] :=
            RadToDeg(ArcCos(EnsureRange(Ux * X + Uy * Y, -1.0, 1.0)));
        end;
        Ux := X;
        Uy := Y;
      end;
    end;
  end;

  BuildTree(Src);
  ClassifyService;
  Calc.Source := Src;
  Result := true;
end;

//---------------------------------------------------------------------
//  Devices
//---------------------------------------------------------------------

procedure PrepareDevices;
//
//  Required pressure and flow of every device in the network.
//
var
  I, N: Integer;
  D: TFireDevice;
  Loss, Dens: Double;
begin
  SetLength(DevRes, 0);
  N := 0;
  for I := 0 to High(Nodes) do
  begin
    if Nodes[I].Device < 0 then continue;
    D := Devices[Nodes[I].Device];
    SetLength(DevRes, N + 1);
    with DevRes[N] do
    begin
      Dev := Nodes[I].Device;
      Node := I;
      Kind := D.Kind;
      Active := D.Active;
      Area := 0;
      DensReq := 0;
      DensAct := 0;
      Flow := 0;
      Press := 0;
      Margin := 0;
      FeedLink := -1;
      Loss := EnsureRange(D.Loss, 0, 0.9);
      if Kind = dkSprinkler then
      begin
        KEff := Max(D.K, 1);
        Area := DeviceAreaOf(D);
        Dens := Settings.Density;
        if (Settings.HeadCount > 0) and (Dens <= 0) then Dens := 0;
        DensReq := Dens;
        ReqFlow := Max(Dens * Area, KEff * Sqrt(Max(D.MinPress, 0)));
        ReqPress := Sqr(ReqFlow / KEff);
      end
      else if D.K > 0 then
      begin
        KEff := D.K * Sqrt(1 - Loss);
        ReqPress := D.MinPress / (1 - Loss);
        ReqFlow := KEff * Sqrt(ReqPress);
      end
      else
      begin
        KEff := 0;
        ReqFlow := D.Flow;
        ReqPress := D.MinPress / (1 - Loss);
      end;
    end;
    Inc(N);
  end;
end;

//---------------------------------------------------------------------
//  The calculation project
//---------------------------------------------------------------------

procedure CloseEngine;
begin
  if PH <> nil then
  begin
    EN_close(PH);
    EN_deleteproject(PH);
    PH := nil;
  end;
  EngineOpen := false;
  if TmpInp <> '' then DeleteFile(TmpInp);
  if TmpRpt <> '' then DeleteFile(TmpRpt);
  TmpInp := '';
  TmpRpt := '';
end;

function OpenEngine(out Msg: string): Boolean;
var
  Err, I, J, Nd, Idx: Integer;
  Value: Double;
begin
  Result := false;
  Msg := '';
  CloseEngine;
  TmpInp := GetTempFileName(GetTempDir(false), 'EYG');
  TmpRpt := GetTempFileName(GetTempDir(false), 'EYR');
  Err := epanet2.ENsaveinpfile(PAnsiChar(AnsiString(TmpInp)));
  if Err > 100 then
  begin
    Msg := 'Ağ geçici dosyaya yazılamadı (EPANET ' + EngineErrorText(Err) + ').';
    exit;
  end;
  EN_createproject(PH);
  Err := EN_open(PH, PAnsiChar(AnsiString(TmpInp)), PAnsiChar(AnsiString(TmpRpt)), '');
  if Err > 100 then
  begin
    Msg := 'Ağ hesap için açılamadı (EPANET ' + EngineErrorText(Err) + ').';
    CloseEngine;
    exit;
  end;
  EngineOpen := true;

  SetLength(TNode, Length(Nodes));
  for I := 0 to High(Nodes) do
  begin
    Idx := 0;
    EN_getnodeindex(PH, PAnsiChar(AnsiString(Nodes[I].ID)), Idx);
    TNode[I] := Idx;
  end;
  SetLength(TLink, Length(Links));
  for I := 0 to High(Links) do
  begin
    Idx := 0;
    EN_getlinkindex(PH, PAnsiChar(AnsiString(Links[I].ID)), Idx);
    TLink[I] := Idx;
  end;

  EN_setflowunits(PH, EN_LPM);
  EN_setoption(PH, EN_HEADLOSSFORM, EN_HW);
  EN_setoption(PH, EN_SP_GRAVITY, 1.0);
  EN_setoption(PH, EN_SP_VISCOS, 1.0);
  EN_setoption(PH, EN_EMITEXPON, 0.5);
  EN_setoption(PH, EN_EMITBACKFLOW, 0);
  EN_setoption(PH, EN_TRIALS, Settings.MaxTrials);
  // Precision comes from the absolute limits below (0.0005 bar head
  // error, 0.01 L/min flow change). The relative flow change is kept at
  // 1e-4: dead-end branches to closed devices carry a numerical noise of
  // a few thousandths of a L/min, which kept a 1e-6 limit from ever
  // being met and ran every solve to the trial limit.
  EN_setoption(PH, EN_ACCURACY, 1e-4);
  EN_setoption(PH, EN_HEADERROR, 0.0005 / BarPerM);
  EN_setoption(PH, EN_FLOWCHANGE, 0.01);
  EN_setoption(PH, EN_DEMANDMULT, 1.0);
  EN_setoption(PH, EN_DEMANDPATTERN, 0);
  EN_setdemandmodel(PH, EN_DDA, 0, 0.1, 0.5);
  EN_settimeparam(PH, EN_DURATION, 0);
  EN_setstatusreport(PH, EN_NO_REPORT);

  // Remove the model's own demands and emitters
  for I := 0 to High(Nodes) do
  begin
    if (Nodes[I].NodeType <> ntJunction) or (TNode[I] = 0) then continue;
    Nd := 0;
    EN_getnumdemands(PH, TNode[I], Nd);
    for J := 1 to Nd do
    begin
      EN_setbasedemand(PH, TNode[I], J, 0);
      EN_setdemandpattern(PH, TNode[I], J, 0);
    end;
    EN_setnodevalue(PH, TNode[I], EN_EMITTER, 0);
  end;
  for I := 0 to High(Links) do
    if Links[I].IsPipe and (TLink[I] > 0) then
    begin
      EN_setlinkvalue(PH, TLink[I], EN_MINORLOSS, 0);
      EN_setlinkvalue(PH, TLink[I], EN_LEAK_AREA, 0);
    end;

  SourceT := 0;
  if Calc.Source >= 0 then SourceT := TNode[Calc.Source];
  if SourceT > 0 then
  begin
    EN_getnodevalue(PH, SourceT, EN_ELEVATION, Value);
    Nodes[Calc.Source].ModelHead := Value;
  end;
  Result := true;
end;

procedure SetDemand(T: Integer; Q: Double);
var
  Nd: Integer;
begin
  Nd := 0;
  EN_getnumdemands(PH, T, Nd);
  if Nd = 0 then
    EN_adddemand(PH, T, Q, '', '')
  else
    EN_setbasedemand(PH, T, 1, Q);
end;

procedure ApplyDevices;
//
//  Operating devices become emitters or fixed demands.
//
var
  I, T: Integer;
begin
  for I := 0 to High(DevRes) do
  begin
    T := TNode[DevRes[I].Node];
    if T = 0 then continue;
    if DevRes[I].Active then
    begin
      if DevRes[I].KEff > 0 then
      begin
        EN_setnodevalue(PH, T, EN_EMITTER, DevRes[I].KEff * Sqrt(BarPerM));
        SetDemand(T, 0);
      end
      else
      begin
        EN_setnodevalue(PH, T, EN_EMITTER, 0);
        SetDemand(T, DevRes[I].ReqFlow);
      end;
    end
    else
    begin
      EN_setnodevalue(PH, T, EN_EMITTER, 0);
      SetDemand(T, 0);
    end;
  end;
end;

procedure ComputeEqLengths;
var
  I: Integer;
  K: TFittingKind;
begin
  for I := 0 to High(Links) do
    with Links[I] do
    begin
      EqLen := 0;
      if not IsPipe then continue;
      for K := Low(TFittingKind) to High(TFittingKind) do
        EqLen := EqLen + (Auto[K] + Manual[K]) *
          EquivalentLength(Std, K, SizeIdx, C);
    end;
end;

procedure ApplyPipes;
var
  I: Integer;
begin
  for I := 0 to High(Links) do
    with Links[I] do
    begin
      if (not IsPipe) or (TLink[I] = 0) then continue;
      Diam := PipeSeries[Series].ID[SizeIdx];
      EN_setlinkvalue(PH, TLink[I], EN_DIAMETER, Diam);
      EN_setlinkvalue(PH, TLink[I], EN_LENGTH, Max(Length + EqLen, 0.01));
      EN_setlinkvalue(PH, TLink[I], EN_ROUGHNESS, CEff);
    end;
end;

function LinkDir(L: Integer; UseFlows: Boolean): Integer;
//
//  +1 if water moves from N1 to N2, -1 the other way, 0 if unknown.
//
begin
  Result := 0;
  if UseFlows and (Abs(Links[L].Flow) > MinFlow) then
  begin
    if Links[L].Flow > 0 then Result := 1 else Result := -1;
  end
  else
    Result := Links[L].TreeDir;
end;

function IsInflow(L, N: Integer; UseFlows: Boolean): Boolean;
var
  D: Integer;
begin
  D := LinkDir(L, UseFlows);
  Result := ((Links[L].N2 = N) and (D = 1)) or ((Links[L].N1 = N) and (D = -1));
end;

function IsOutflow(L, N: Integer; UseFlows: Boolean): Boolean;
var
  D: Integer;
begin
  D := LinkDir(L, UseFlows);
  Result := ((Links[L].N1 = N) and (D = 1)) or ((Links[L].N2 = N) and (D = -1));
end;

function AssignFittings(UseFlows: Boolean): Boolean;
//
//  Elbows and tees charged to the pipe downstream of each turn, from the
//  directions of the pipes and of the flow. Returns true if anything
//  changed.
//
var
  N, J, L, MainIn, MainOut, Deg: Integer;
  Old: array of TFitCount;
  Ax, Ay, Az, Bx, By, Bz, A, Qmax: Double;
  I: Integer;
  K: TFittingKind;
begin
  SetLength(Old, Length(Links));
  for L := 0 to High(Links) do
  begin
    Old[L] := Links[L].Auto;
    ClearFit(Links[L].Auto);
  end;
  Result := false;

  if Settings.AutoFittings then
  begin
    for N := 0 to High(Nodes) do
    begin
      if Nodes[N].NodeType <> ntJunction then continue;
      Deg := Length(Nodes[N].Links);
      if Deg < 2 then continue;

      // main inflow and main outflow
      MainIn := -1;
      Qmax := -1;
      for J := 0 to Deg - 1 do
      begin
        L := Nodes[N].Links[J];
        if IsInflow(L, N, UseFlows) and (Abs(Links[L].Flow) > Qmax) then
        begin
          Qmax := Abs(Links[L].Flow);
          MainIn := L;
        end;
      end;
      if MainIn < 0 then continue;
      MainOut := -1;
      Qmax := -1;
      for J := 0 to Deg - 1 do
      begin
        L := Nodes[N].Links[J];
        if IsOutflow(L, N, UseFlows) and (Abs(Links[L].Flow) > Qmax) then
        begin
          Qmax := Abs(Links[L].Flow);
          MainOut := L;
        end;
      end;

      ArrivingDir(MainIn, N, Ax, Ay, Az);
      for J := 0 to Deg - 1 do
      begin
        L := Nodes[N].Links[J];
        if not Links[L].IsPipe then continue;
        if IsOutflow(L, N, UseFlows) then
        begin
          LeavingDir(L, N, Bx, By, Bz);
          A := AngleBetween(Ax, Ay, Az, Bx, By, Bz);
          if A < 0 then continue;
          if A > 60 then
          begin
            if Deg = 2 then Inc(Links[L].Auto[fkElbow90])
            else Inc(Links[L].Auto[fkTee]);
          end
          else if A > 20 then
            Inc(Links[L].Auto[fkElbow45]);
        end
        else if (L <> MainIn) and (Deg >= 3) and (MainOut >= 0)
        and IsInflow(L, N, UseFlows) then
        begin
          // a second inflow turning into the main outflow (loops, grids)
          ArrivingDir(L, N, Bx, By, Bz);
          LeavingDir(MainOut, N, Ax, Ay, Az);
          A := AngleBetween(Bx, By, Bz, Ax, Ay, Az);
          if A > 60 then Inc(Links[L].Auto[fkTee]);
          ArrivingDir(MainIn, N, Ax, Ay, Az);
        end;
      end;
    end;

    // bends drawn inside a pipe
    for L := 0 to High(Links) do
      if Links[L].IsPipe then
        for I := 0 to High(Links[L].Bends) do
          if Links[L].Bends[I] > 60 then Inc(Links[L].Auto[fkElbow90])
          else if Links[L].Bends[I] > 20 then Inc(Links[L].Auto[fkElbow45]);
  end;

  for L := 0 to High(Links) do
    for K := Low(TFittingKind) to High(TFittingKind) do
      if Old[L][K] <> Links[L].Auto[K] then Result := true;
end;

function SolveAt(H: Double; SetHead: Boolean): Integer;
//
//  Solve the network with the source at head H (m) and read the results.
//
var
  I, T: Integer;
  V, E, D: Double;
begin
  if SetHead and (SourceT > 0) then
    EN_setnodevalue(PH, SourceT, EN_ELEVATION, H);
  Result := EN_solveH(PH);
  Inc(Calc.Solves);
  if Result > 100 then exit;

  for I := 0 to High(Nodes) do
  begin
    T := TNode[I];
    if T = 0 then continue;
    EN_getnodevalue(PH, T, EN_HEAD, V);
    Nodes[I].Head := V;
    Nodes[I].Press := (V - Nodes[I].Z) * BarPerM;
    if Nodes[I].NodeType = ntJunction then
    begin
      EN_getnodevalue(PH, T, EN_DEMANDFLOW, D);
      EN_getnodevalue(PH, T, EN_EMITTERFLOW, E);
      Nodes[I].Outflow := D + E;
    end
    else
    begin
      EN_getnodevalue(PH, T, EN_DEMAND, D);
      Nodes[I].Outflow := D;
    end;
  end;

  for I := 0 to High(Links) do
  begin
    T := TLink[I];
    if T = 0 then continue;
    with Links[I] do
    begin
      EN_getlinkvalue(PH, T, EN_FLOW, V);
      Flow := V;
      if IsPipe and (Diam > 0) then
        Velocity := Abs(Flow) / 60000.0 / (Pi / 4 * Sqr(Diam / 1000))
      else
      begin
        EN_getlinkvalue(PH, T, EN_VELOCITY, V);
        Velocity := Abs(V);
      end;
      if Flow >= 0 then
      begin
        Friction := (Nodes[N1].Head - Nodes[N2].Head) * BarPerM;
        Static := (Nodes[N1].Z - Nodes[N2].Z) * BarPerM;
      end
      else
      begin
        Friction := (Nodes[N2].Head - Nodes[N1].Head) * BarPerM;
        Static := (Nodes[N2].Z - Nodes[N1].Z) * BarPerM;
      end;
      if Abs(Flow) <= MinFlow then Friction := 0;
    end;
  end;

  for I := 0 to High(DevRes) do
    with DevRes[I] do
    begin
      Press := Nodes[Node].Press;
      if Active then Flow := Nodes[Node].Outflow else Flow := 0;
      Margin := Press - ReqPress;
      if (Kind = dkSprinkler) and (Area > 0) then DensAct := Flow / Area
      else DensAct := 0;
    end;
end;

function MinMargin: Double;
var
  I: Integer;
begin
  Result := MaxDouble;
  CritDev := -1;
  for I := 0 to High(DevRes) do
    if DevRes[I].Active and (DevRes[I].Margin < Result) then
    begin
      Result := DevRes[I].Margin;
      CritDev := I;
    end;
end;

function SolveRequired(out Msg: string): Integer;
//
//  Find the source head at which the most demanding operating device
//  is exactly at its required pressure.
//
var
  I, It: Integer;
  H, Hn, Hlo, Hhi, Flo, Fhi, F, Hprev, Fprev: Double;
  HaveLo, HaveHi: Boolean;
begin
  Msg := '';
  H := -MaxDouble;
  for I := 0 to High(DevRes) do
    if DevRes[I].Active then
      H := Max(H, Nodes[DevRes[I].Node].Z + DevRes[I].ReqPress / BarPerM);
  if H = -MaxDouble then
  begin
    Msg := 'Çalışan (aktif) cihaz yok.';
    exit(-1);
  end;
  H := H + 2.0;
  HaveLo := false;
  HaveHi := false;
  Hlo := 0; Hhi := 0; Flo := 0; Fhi := 0;
  Hprev := 0; Fprev := 0;
  F := 0;
  for It := 1 to 80 do
  begin
    Result := SolveAt(H, true);
    if Result > 100 then
    begin
      Msg := 'EPANET çözümü başarısız (' + EngineErrorText(Result) + ').';
      exit;
    end;
    F := MinMargin;
    if Abs(F) < 1e-6 then exit;
    if F > 0 then
    begin
      Hhi := H; Fhi := F; HaveHi := true;
    end
    else
    begin
      Hlo := H; Flo := F; HaveLo := true;
    end;

    if (It > 1) and (Abs(F - Fprev) > 1e-12) then
      Hn := H - F * (H - Hprev) / (F - Fprev)
    else if F > 0 then
      Hn := H - F / BarPerM
    else
      Hn := H - 1.5 * F / BarPerM + 1.0;

    if HaveLo and HaveHi then
    begin
      if (Hn <= Min(Hlo, Hhi)) or (Hn >= Max(Hlo, Hhi)) or IsNan(Hn) then
        Hn := Hlo + (Hhi - Hlo) * Flo / (Flo - Fhi);   // false position
      if (Hn <= Min(Hlo, Hhi)) or (Hn >= Max(Hlo, Hhi)) or IsNan(Hn) then
        Hn := 0.5 * (Hlo + Hhi);
    end
    else if not HaveLo and (Hn > H) then
      Hn := H - F / BarPerM        // still above: keep coming down
    else if not HaveHi and (Hn < H) then
      Hn := H - 1.5 * F / BarPerM + 1.0;

    Hprev := H;
    Fprev := F;
    H := Hn;
    if H > 5000 then
    begin
      Msg := 'Gerekli kaynak basıncı bulunamadı: aktif cihazlardan biri ' +
             'kaynağa bağlı değil ya da bir vana/pompa akışı engelliyor.';
      exit(-2);
    end;
  end;
  if Abs(F) > 1e-4 then
    Msg := Format('Kaynak basıncı araması yakınsamadı (kalan fark %.5f bar).', [F]);
end;

function UpdateCEff: Double;
//
//  Correct each pipe's C so that EPANET's friction loss equals the FHC
//  form at the pipe's flow. Returns the largest relative change.
//
var
  I: Integer;
  Ratio, NewC: Double;
begin
  Result := 0;
  for I := 0 to High(Links) do
    with Links[I] do
    begin
      if not IsPipe then continue;
      if Abs(Flow) <= MinFlow then continue;
      Ratio := EpanetFriction(Abs(Flow), Diam, C) / FhcFriction(Abs(Flow), Diam, C);
      if (Ratio <= 0) or IsNan(Ratio) then continue;
      NewC := C * Power(Ratio, 1 / 1.852);
      Result := Max(Result, Abs(NewC - CEff) / CEff);
      CEff := NewC;
    end;
end;

function Evaluate(out Msg: string): Boolean;
//
//  One complete hydraulic evaluation at the current pipe sizes.
//
var
  Pass, Iter, Err: Integer;
  Changed: Boolean;
begin
  Result := false;
  Msg := '';
  for Pass := 1 to 5 do
  begin
    ComputeEqLengths;
    for Iter := 1 to 8 do
    begin
      ApplyPipes;
      if Settings.Mode = cmRequired then
      begin
        Err := SolveRequired(Msg);
        if (Err > 100) or (Err < 0) then exit;
      end
      else
      begin
        Err := SolveAt(0, false);
        if Err > 100 then
        begin
          Msg := 'EPANET çözümü başarısız (' + EngineErrorText(Err) + ').';
          exit;
        end;
        MinMargin;
      end;
      Calc.EngineWarning := Err;
      if not Settings.FhcFormula then break;
      if UpdateCEff < 1e-6 then break;
    end;
    if not Settings.AutoFittings then break;
    Changed := AssignFittings(true);
    if not Changed then break;
  end;
  Result := true;
end;

//---------------------------------------------------------------------
//  Pipe sizing
//---------------------------------------------------------------------

function CanGrow(L: Integer): Boolean;
begin
  with Links[L] do
    Result := IsPipe and not Locked and (SizeIdx < SizeCount - 1)
      and (PipeSeries[Series].ID[SizeIdx + 1] > 0);
end;

procedure Grow(L: Integer; const Reason: string);
begin
  with Links[L] do
  begin
    SizingLog.Add(Format('%s: %s -> %s (%s)', [ID, SizeLabel(Series, SizeIdx),
      SizeLabel(Series, SizeIdx + 1), Reason]));
    Inc(SizeIdx);
  end;
end;

function FixVelocities: Boolean;
var
  L: Integer;
begin
  Result := false;
  for L := 0 to High(Links) do
    if Links[L].IsPipe and (Links[L].Velocity > Settings.VelocityLimit + 1e-9)
    and CanGrow(L) then
    begin
      Grow(L, Format('hız %.2f m/s', [Links[L].Velocity]));
      Result := true;
    end;
end;

function FixTelescopic: Boolean;
//
//  A pipe feeding a node is made at least as large as the pipes leaving it.
//
var
  N, J, L, MainIn, Need: Integer;
  Qmax: Double;
begin
  Result := false;
  for N := 0 to High(Nodes) do
  begin
    if Nodes[N].NodeType <> ntJunction then continue;
    MainIn := -1;
    Qmax := -1;
    for J := 0 to High(Nodes[N].Links) do
    begin
      L := Nodes[N].Links[J];
      if IsInflow(L, N, true) and (Abs(Links[L].Flow) > Qmax) then
      begin
        Qmax := Abs(Links[L].Flow);
        MainIn := L;
      end;
    end;
    if (MainIn < 0) or not Links[MainIn].IsPipe or Links[MainIn].Locked then
      continue;
    Need := -1;
    for J := 0 to High(Nodes[N].Links) do
    begin
      L := Nodes[N].Links[J];
      if (L <> MainIn) and Links[L].IsPipe and IsOutflow(L, N, true)
      and (Links[L].Series = Links[MainIn].Series) then
        Need := Max(Need, Links[L].SizeIdx);
    end;
    while (Need > Links[MainIn].SizeIdx) and CanGrow(MainIn) do
    begin
      Grow(MainIn, 'akış yönünde çap büyümez');
      Result := true;
    end;
  end;
end;

function CriticalPath(DevIdx: Integer): TIntegerDynArray;
//
//  Links from the source to a device, following the largest inflow.
//
var
  N, J, L, Best, Guard: Integer;
  Qmax: Double;
  Seen: array of Boolean;
begin
  SetLength(Result, 0);
  if DevIdx < 0 then exit;
  SetLength(Seen, Length(Nodes));
  N := DevRes[DevIdx].Node;
  Guard := 0;
  while (N >= 0) and (Nodes[N].NodeType = ntJunction) and (Guard < Length(Links)) do
  begin
    Seen[N] := true;
    Best := -1;
    Qmax := MinFlow;
    for J := 0 to High(Nodes[N].Links) do
    begin
      L := Nodes[N].Links[J];
      if IsInflow(L, N, true) and (Abs(Links[L].Flow) > Qmax)
      and not Seen[OtherEnd(L, N)] then
      begin
        Qmax := Abs(Links[L].Flow);
        Best := L;
      end;
    end;
    if Best < 0 then break;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Best;
    N := OtherEnd(Best, N);
    Inc(Guard);
  end;
end;

function GrowOnCriticalPath: Boolean;
//
//  Enlarge the pipe on the critical path that saves the most friction
//  per metre of pipe changed.
//
var
  Path: TIntegerDynArray;
  I, L, Best: Integer;
  Gain, BestGain, R: Double;
begin
  Result := false;
  Path := CriticalPath(CritDev);
  Best := -1;
  BestGain := 0;
  for I := 0 to High(Path) do
  begin
    L := Path[I];
    if not CanGrow(L) then continue;
    with Links[L] do
    begin
      R := PipeSeries[Series].ID[SizeIdx] / PipeSeries[Series].ID[SizeIdx + 1];
      Gain := Friction * (1 - Power(R, 4.87)) / Max(Length, 1.0);
    end;
    if Gain > BestGain then
    begin
      BestGain := Gain;
      Best := L;
    end;
  end;
  if Best >= 0 then
  begin
    Grow(Best, 'kaynak basıncı yetersiz');
    Result := true;
  end;
end;

function PressureShort: Boolean;
begin
  if Settings.Sizing <> szVelocityPressure then exit(false);
  if Settings.Mode = cmRequired then
    Result := (Settings.AvailPressure > 0) and
      (Calc.SourcePress > Settings.AvailPressure + 1e-4)
  else
    Result := MinMargin < -1e-4;
end;

procedure UpdateSource;
begin
  with Calc do
  begin
    if Source < 0 then exit;
    SourceHead := Nodes[Source].Head;
    SourceElev := Nodes[Source].Z;
    SourcePress := (SourceHead - SourceElev) * BarPerM;
    SourceFlow := -Nodes[Source].Outflow;
  end;
end;

//---------------------------------------------------------------------
//  Results
//---------------------------------------------------------------------

procedure Summarize;
var
  I, J, L, N, Best: Integer;
  V, Qin, Err, Supply, Demand, Hm, Qmax: Double;
  H: THazard;
  Dens: Double;
  NDens: Integer;
  Size: Integer;
begin
  H := CurrentHazard;
  with Calc do
  begin
    UpdateSource;
    TotalFlow := SourceFlow + Settings.HoseAllowance;

    V := 0;
    EN_getstatistic(PH, EN_ITERATIONS, V);
    Iterations := Round(V);
    EN_getstatistic(PH, EN_RELATIVEERROR, RelError);
    EN_getstatistic(PH, EN_MAXHEADERROR, V);
    HeadErrBar := V * BarPerM;
    EN_getstatistic(PH, EN_MAXFLOWCHANGE, FlowChange);

    // continuity at junctions
    NodeFlowErr := 0;
    Supply := 0;
    Demand := 0;
    for N := 0 to High(Nodes) do
    begin
      if Nodes[N].NodeType = ntJunction then
      begin
        Qin := 0;
        for J := 0 to High(Nodes[N].Links) do
        begin
          L := Nodes[N].Links[J];
          if Links[L].N2 = N then Qin := Qin + Links[L].Flow
          else Qin := Qin - Links[L].Flow;
        end;
        NodeFlowErr := Max(NodeFlowErr, Abs(Qin - Nodes[N].Outflow));
        Demand := Demand + Nodes[N].Outflow;
      end
      else
        Supply := Supply - Nodes[N].Outflow;
    end;
    if Supply > MinFlow then BalanceErrPct := (Supply - Demand) / Supply * 100
    else BalanceErrPct := 0;

    // pipe head balance
    PipeHeadErrBar := 0;
    MaxVel := 0;
    MaxVelLink := -1;
    WaterVolume := 0;
    for L := 0 to High(Links) do
      with Links[L] do
      begin
        if not IsPipe then continue;
        WaterVolume := WaterVolume + Pi / 4 * Sqr(Diam / 1000) * Length;
        if Velocity > MaxVel then
        begin
          MaxVel := Velocity;
          MaxVelLink := L;
        end;
        if Abs(Flow) > MinFlow then
        begin
          Hm := EpanetFriction(Abs(Flow), Diam, CEff) * Max(Length + EqLen, 0.01);
          PipeHeadErrBar := Max(PipeHeadErrBar, Abs(Hm - Friction));
        end;
      end;

    NSprinkler := 0; NCabinet := 0; NHydrant := 0; NOther := 0;
    QSprinkler := 0; QCabinet := 0; QHydrant := 0; QOther := 0; QFoam := 0;
    Dens := 0; NDens := 0; DensMin := MaxDouble;
    Deficient := 0;
    for I := 0 to High(DevRes) do
      with DevRes[I] do
      begin
        // feeding link
        Best := -1;
        Qmax := -1;
        for J := 0 to High(Nodes[Node].Links) do
        begin
          L := Nodes[Node].Links[J];
          if IsInflow(L, Node, true) and (Abs(Links[L].Flow) > Qmax) then
          begin
            Qmax := Abs(Links[L].Flow);
            Best := L;
          end;
        end;
        if (Best < 0) and (System.Length(Nodes[Node].Links) > 0) then
          Best := Nodes[Node].Links[0];
        FeedLink := Best;
        if not Active then continue;
        if Margin < -1e-4 then Inc(Deficient);
        case Kind of
          dkSprinkler:
            begin
              Inc(NSprinkler);
              QSprinkler := QSprinkler + Flow;
              if Area > 0 then
              begin
                Dens := Dens + DensAct;
                Inc(NDens);
                DensMin := Min(DensMin, DensAct);
              end;
            end;
          dkCabinet1, dkCabinet2, dkFoamCabinet, dkLanding:
            begin
              Inc(NCabinet);
              QCabinet := QCabinet + Flow;
              if Kind = dkFoamCabinet then QFoam := QFoam + Flow;
            end;
          dkHydrant:
            begin
              Inc(NHydrant);
              QHydrant := QHydrant + Flow;
            end;
        else
          begin
            Inc(NOther);
            QOther := QOther + Flow;
          end;
        end;
      end;
    if NDens > 0 then DensAvg := Dens / NDens else DensAvg := 0;
    if NDens = 0 then DensMin := 0;
    if H.Foam then QFoam := QFoam + QSprinkler;

    MinMargin;
    Critical := CritDev;

    // pumps
    Pump.Flow := TotalFlow;
    Pump.Press := Max(SourcePress, 0);
    Pump.Head := Pump.Press / BarPerM;
    Pump.Flow150 := 1.5 * Pump.Flow;
    Pump.Press150 := 0.65 * Pump.Press;
    Pump.ChurnMax := 1.40 * Pump.Press;
    Pump.JockeyFlow := Pump.Flow * Settings.JockeyPct / 100;
    Pump.JockeyPress := Pump.Press + 1.0;

    // water and foam
    TankVolume := (QSprinkler * Settings.Duration
      + QCabinet * Settings.CabinetDuration
      + QHydrant * Settings.HydrantDuration
      + QOther * Settings.Duration
      + Settings.HoseAllowance * Settings.Duration) / 1000;
    FoamConcentrate := QFoam * Settings.FoamConc / 100 * Settings.FoamTime;
    BladderSize := 0;
    if FoamConcentrate > 0 then
    begin
      BladderSize := BladderSizes[High(BladderSizes)];
      for Size in BladderSizes do
        if Size >= FoamConcentrate then
        begin
          BladderSize := Size;
          break;
        end;
    end;
  end;
end;

procedure CollectWarnings;
var
  I, L: Integer;
  O: Integer;
  H: THazard;
begin
  H := CurrentHazard;
  with Calc do
  begin
    case EngineWarning of
      1: Warnings.Add('EPANET: ağ dengelenemedi (iterasyon sınırına ulaşıldı); sonuçlar kesin değil.');
      2: Warnings.Add('EPANET: ağ hidrolik olarak kararsız olabilir.');
      3: Warnings.Add('EPANET: ağın bir kısmı kaynağa bağlı değil.');
      4: Warnings.Add('EPANET: bir pompa istenen yükü veya debiyi veremiyor.');
      5: Warnings.Add('EPANET: bir vana istenen debiyi veremiyor.');
      6: Warnings.Add('EPANET: bazı düğümlerde negatif basınç var.');
    end;
    if Deficient > 0 then
      Warnings.Add(Format('%d cihaz gerekli basınç/debinin altında kalıyor.', [Deficient]));
    for I := 0 to High(DevRes) do
      with DevRes[I] do
      begin
        if not Active then continue;
        if (Kind in [dkCabinet1, dkCabinet2, dkFoamCabinet]) and (Press > 7.0) then
          Warnings.Add(Format('%s (%s): giriş basıncı %.2f bar > 7 bar; basınç düşürücü (PRV) önerilir.',
            [Nodes[Node].ID, DeviceShortName(Kind), Press]));
        if (Kind = dkSprinkler) and (Press > 12.0) then
          Warnings.Add(Format('%s: sprinkler basıncı %.2f bar, 12 bar çalışma basıncını aşıyor.',
            [Nodes[Node].ID, Press]));
      end;
    for L := 0 to High(Links) do
      with Links[L] do
        if IsPipe and (Velocity > Settings.VelocityLimit + 1e-6) then
        begin
          if Locked then
            Warnings.Add(Format('Boru %s: hız %.2f m/s > %.1f m/s (çap kilitli).',
              [ID, Velocity, Settings.VelocityLimit]))
          else
            Warnings.Add(Format('Boru %s: hız %.2f m/s > %.1f m/s.',
              [ID, Velocity, Settings.VelocityLimit]));
        end;
    for L := 0 to High(Links) do
      if Links[L].LinkType = ltPump then
      begin
        if Settings.Mode = cmRequired then
          Warnings.Add('Modelde pompa var: "gerekli kaynak" sonucu pompanın emiş tarafındaki rezervuar içindir.');
        break;
      end;
    if (Settings.Mode = cmRequired) and (Settings.AvailPressure > 0)
    and (SourcePress > Settings.AvailPressure + 1e-4) then
      Warnings.Add(Format('Gerekli kaynak basıncı %.3f bar, mevcut %.3f bar''ı aşıyor.',
        [SourcePress, Settings.AvailPressure]));
    if H.Foam and (QFoam > 0) then
      Warnings.Add('Köpüklü sistem: oranlayıcı tipi ve konsantre oranı üretici verisiyle doğrulanmalı.');
    for O := 0 to OccupancyCount - 1 do
      if SameText(Occupancies[O].Name, Settings.Occupancy)
      and (Occupancies[O].Warning <> '') then
        Warnings.Add(Occupancies[O].Warning);
    if (H.HeadCount > 0) and (H.Density = 0) then
      Warnings.Add('Bu sınıfta minimum başlık basıncı ürün listesinden girilmelidir.');
    for L := 0 to High(Links) do
      if Links[L].ExtraText <> '' then
        Warnings.Add(Format('Boru %s: tanınmayan ek(ler) "%s" hesaba katılmadı.',
          [Links[L].ID, Links[L].ExtraText]));
  end;
end;

function Calculate(DoSizing: Boolean; out Msg: string): Boolean;
var
  Round_, I, MinIdx, Active: Integer;
  Changed: Boolean;
begin
  Result := false;
  Msg := '';
  if Warnings = nil then Warnings := TStringList.Create;
  if SizingLog = nil then SizingLog := TStringList.Create;
  ClearResults;
  Calc := Default(TFireResult);
  Calc.MaxVelLink := -1;
  Calc.Critical := -1;
  if not LoadNetwork(Msg) then exit;
  if Calc.Source < 0 then
  begin
    Msg := 'Ağda kaynak (rezervuar) yok. Pompa çıkışını veya şehir bağlantısını ' +
           'bir rezervuarla gösterin.';
    exit;
  end;
  PrepareDevices;
  Active := 0;
  for I := 0 to High(DevRes) do
    if DevRes[I].Active then Inc(Active);
  if Active = 0 then
  begin
    Msg := 'Çalışan (aktif) cihaz yok. Cihazlar sekmesinde ya da "Kritik alanı seç" ' +
           'ile aynı anda çalışacak başlık/dolap/hidrantları işaretleyin.';
    exit;
  end;
  Calc.Mode := Settings.Mode;

  try
    if not OpenEngine(Msg) then exit;
    ApplyDevices;

    // Starting sizes
    MinIdx := Max(SizeIndex(Settings.MinDN), 0);
    if DoSizing and (Settings.Sizing <> szNone) then
      for I := 0 to High(Links) do
        with Links[I] do
          if IsPipe and not Locked then
          begin
            if Settings.StartFromMin then SizeIdx := MinIdx
            else SizeIdx := Max(SizeIdx, MinIdx);
            StartSize := SizeIdx;
          end;

    AssignFittings(false);
    if not Evaluate(Msg) then exit;

    if DoSizing and (Settings.Sizing <> szNone) then
    begin
      for Round_ := 1 to 600 do
      begin
        UpdateSource;
        Changed := FixVelocities;
        if not Changed and Settings.Telescopic then Changed := FixTelescopic;
        if not Changed and PressureShort then Changed := GrowOnCriticalPath;
        if not Changed then break;
        Calc.SizingRounds := Round_;
        if not Evaluate(Msg) then exit;
      end;
      for I := 0 to High(Links) do
        if Links[I].SizeIdx <> Links[I].StartSize then Inc(Calc.Resized);
    end;

    Summarize;
    CollectWarnings;
    Calc.OK := true;
    Calc.When := Now;
    HasFireResults := true;
    Result := true;
  finally
    CloseEngine;
  end;
end;

//---------------------------------------------------------------------
//  Design area selection
//---------------------------------------------------------------------

procedure SetActiveKinds(Sprinklers, Cabinets, Hydrants: Boolean; Value: Boolean);
var
  I: Integer;
begin
  for I := 0 to High(DevRes) do
    case DevRes[I].Kind of
      dkSprinkler:
        if Sprinklers then DevRes[I].Active := Value;
      dkCabinet1, dkCabinet2, dkFoamCabinet, dkLanding:
        if Cabinets then DevRes[I].Active := Value;
      dkHydrant:
        if Hydrants then DevRes[I].Active := Value;
    end;
end;

function RankByMargin(Kinds: TDeviceKind; IsCabinet: Boolean;
  out Order: TIntegerDynArray): Boolean;
//
//  Open every device of one family, with plenty of head at the source,
//  and list them from the lowest pressure margin up.
//
var
  I, J, N: Integer;
  M: array of Double;
  Hmax: Double;
  Sel: Boolean;
begin
  Result := false;
  SetLength(Order, 0);
  N := 0;
  for I := 0 to High(DevRes) do
  begin
    if IsCabinet then
      Sel := DevRes[I].Kind in [dkCabinet1, dkCabinet2, dkFoamCabinet, dkLanding]
    else
      Sel := DevRes[I].Kind = Kinds;
    DevRes[I].Active := Sel;
    if Sel then Inc(N);
  end;
  if N = 0 then exit;
  ApplyDevices;
  Hmax := -MaxDouble;
  for I := 0 to High(Nodes) do Hmax := Max(Hmax, Nodes[I].Z);
  ComputeEqLengths;
  ApplyPipes;
  if SolveAt(Hmax + 300, true) > 100 then exit;
  SetLength(Order, N);
  SetLength(M, N);
  N := 0;
  for I := 0 to High(DevRes) do
    if DevRes[I].Active then
    begin
      // insertion sort by margin
      J := N - 1;
      while (J >= 0) and (M[J] > DevRes[I].Margin) do
      begin
        M[J + 1] := M[J];
        Order[J + 1] := Order[J];
        Dec(J);
      end;
      M[J + 1] := DevRes[I].Margin;
      Order[J + 1] := I;
      Inc(N);
    end;
  Result := true;
end;

function AreaAround(Seed, Count: Integer): TIntegerDynArray;
//
//  The Count sprinklers closest to the seed head, those on its level first.
//
var
  I, J, N: Integer;
  D: array of Double;
  Dist, Dz: Double;
  Sn, Nn: Integer;
begin
  SetLength(Result, 0);
  SetLength(D, 0);
  Sn := DevRes[Seed].Node;
  N := 0;
  for I := 0 to High(DevRes) do
  begin
    if DevRes[I].Kind <> dkSprinkler then continue;
    Nn := DevRes[I].Node;
    Dz := Abs(Nodes[Nn].Z - Nodes[Sn].Z);
    Dist := Hypot(Nodes[Nn].X - Nodes[Sn].X, Nodes[Nn].Y - Nodes[Sn].Y);
    if Dz > 0.5 then Dist := Dist + 1e6 + Dz;
    SetLength(Result, N + 1);
    SetLength(D, N + 1);
    J := N - 1;
    while (J >= 0) and (D[J] > Dist) do
    begin
      D[J + 1] := D[J];
      Result[J + 1] := Result[J];
      Dec(J);
    end;
    D[J + 1] := Dist;
    Result[J + 1] := I;
    Inc(N);
  end;
  if Length(Result) > Count then SetLength(Result, Count);
end;

function SelectDesignArea(DoSprinklers, DoCabinets, DoHydrants: Boolean;
  out Msg: string): Boolean;
var
  Order, Area, BestArea: TIntegerDynArray;
  I, J, NHeads, Seeds, Tried, Count: Integer;
  H: THazard;
  Press, BestPress: Double;
  Parts: TStringList;
  Err: string;
  S: string;
begin
  Result := false;
  Msg := '';
  if Warnings = nil then Warnings := TStringList.Create;
  if SizingLog = nil then SizingLog := TStringList.Create;
  if not LoadNetwork(Msg) then exit;
  if Calc.Source < 0 then
  begin
    Msg := 'Ağda kaynak (rezervuar) yok.';
    exit;
  end;
  PrepareDevices;
  if Length(DevRes) = 0 then
  begin
    Msg := 'Ağda cihaz tanımlı değil.';
    exit;
  end;
  H := CurrentHazard;
  Parts := TStringList.Create;
  try
    if not OpenEngine(Msg) then exit;
    AssignFittings(false);
    ComputeEqLengths;

    if DoSprinklers then
    begin
      if Settings.HeadCount > 0 then NHeads := Settings.HeadCount
      else if Settings.HeadArea > 0 then
        NHeads := Ceil(Settings.DesignArea / Settings.HeadArea - 1e-9)
      else
        NHeads := 1;
      NHeads := Max(NHeads, 1);
      if RankByMargin(dkSprinkler, false, Order) then
      begin
        // try the most remote heads as seeds of an area, keep the area
        // that needs the highest source pressure
        BestPress := -MaxDouble;
        SetLength(BestArea, 0);
        Seeds := Min(Length(Order), 6);
        Tried := 0;
        for J := 0 to High(Order) do
        begin
          if Tried >= Seeds then break;
          // skip seeds already inside the best area found
          Count := 0;
          for I := 0 to High(BestArea) do
            if BestArea[I] = Order[J] then Inc(Count);
          if Count > 0 then continue;
          Area := AreaAround(Order[J], NHeads);
          SetActiveKinds(true, true, true, false);
          for I := 0 to High(Area) do DevRes[Area[I]].Active := true;
          ApplyDevices;
          ApplyPipes;
          if SolveRequired(Err) > 100 then break;
          UpdateSource;
          Press := Calc.SourcePress;
          Inc(Tried);
          if Press > BestPress then
          begin
            BestPress := Press;
            BestArea := Copy(Area, 0, Length(Area));
          end;
        end;
        for I := 0 to High(DevRes) do
          if DevRes[I].Kind = dkSprinkler then
            Devices[DevRes[I].Dev].Active := false;
        for I := 0 to High(BestArea) do
          Devices[DevRes[BestArea[I]].Dev].Active := true;
        if Length(BestArea) > 0 then
          Parts.Add(Format('%d sprinkler (en elverişsiz alan, tohum başlık %s, kaynakta %.2f bar)',
            [Length(BestArea), Nodes[DevRes[BestArea[0]].Node].ID, BestPress]));
        if Length(BestArea) < NHeads then
          Parts.Add(Format('uyarı: alan için %d başlık gerekiyordu, %d bulundu',
            [NHeads, Length(BestArea)]));
      end;
    end;

    if DoCabinets then
    begin
      if RankByMargin(dkNone, true, Order) then
      begin
        for I := 0 to High(DevRes) do
          if DevRes[I].Kind in [dkCabinet1, dkCabinet2, dkFoamCabinet, dkLanding] then
            Devices[DevRes[I].Dev].Active := false;
        Count := Min(Settings.CabinetCount, Length(Order));
        S := '';
        for I := 0 to Count - 1 do
        begin
          Devices[DevRes[Order[I]].Dev].Active := true;
          if S <> '' then S := S + ', ';
          S := S + Nodes[DevRes[Order[I]].Node].ID;
        end;
        Parts.Add(Format('%d dolap (%s)', [Count, S]));
      end;
    end;

    if DoHydrants then
    begin
      if RankByMargin(dkHydrant, false, Order) then
      begin
        for I := 0 to High(DevRes) do
          if DevRes[I].Kind = dkHydrant then
            Devices[DevRes[I].Dev].Active := false;
        Count := Min(Settings.HydrantCount, Length(Order));
        S := '';
        for I := 0 to Count - 1 do
        begin
          Devices[DevRes[Order[I]].Dev].Active := true;
          if S <> '' then S := S + ', ';
          S := S + Nodes[DevRes[Order[I]].Node].ID;
        end;
        Parts.Add(Format('%d hidrant (%s)', [Count, S]));
      end;
    end;

    firedata.MarkChanged;
    if Parts.Count = 0 then
      Msg := 'Seçilecek cihaz bulunamadı.'
    else
    begin
      Msg := 'Seçildi: ' + StringReplace(Trim(Parts.Text), LineEnding, '; ',
        [rfReplaceAll]) + '.';
      Result := true;
    end;
  finally
    Parts.Free;
    CloseEngine;
    ClearResults;
  end;
end;

//---------------------------------------------------------------------
//  Writing back to the EPANET-UI project
//---------------------------------------------------------------------

function ApplySizesToProject(out Msg: string): Integer;
//
//  Write the sized inside diameters (and C factors under Hazen-Williams)
//  into the project and remember each pipe's nominal size.
//
var
  I: Integer;
  P: TFirePipe;
  DiamUcf, D: Double;
  X: Single;
  IsHW: Boolean;
begin
  Result := 0;
  Msg := '';
  if not HasFireResults then
  begin
    Msg := 'Önce hesap yapın.';
    exit;
  end;
  if project.GetUnitsSystem = usUS then DiamUcf := 1 / 25.4 else DiamUcf := 1;
  X := 0;
  epanet2.ENgetoption(EN_HEADLOSSFORM, X);
  IsHW := Round(X) = EN_HW;
  for I := 0 to High(Links) do
    with Links[I] do
    begin
      if not IsPipe then continue;
      if (Index < 1) or (Index > project.GetItemCount(ctLinks)) then continue;
      if project.GetID(ctLinks, Index) <> ID then continue;
      D := PipeSeries[Series].ID[SizeIdx] * DiamUcf;
      if Abs(project.GetLinkParam(Index, EN_DIAMETER) - D) > 1e-4 * Max(D, 1) then
        Inc(Result);
      epanet2.ENsetlinkvalue(Index, EN_DIAMETER, D);
      if IsHW then epanet2.ENsetlinkvalue(Index, EN_ROUGHNESS, C);
      P := firedata.GetPipe(ID);
      P.DN := NominalDN[SizeIdx];
      if P.Series < 0 then P.Series := -1;
      firedata.SetPipe(P);
    end;
  project.HasChanged := true;
  project.UpdateResultsStatus;
  Msg := Format('%d borunun çapı projeye yazıldı.', [Result]);
end;

function ApplyScenarioToProject(out Msg: string): Boolean;
//
//  Make the project reproduce the design scenario so that EPANET-UI's
//  own analysis, map themes and 3D view show it: operating devices as
//  emitters or demands, the source at the duty head, and each pipe's
//  fittings as an equivalent minor loss coefficient at the design flow.
//
var
  I, T: Integer;
  QUcf, PUcf, HUcf, Coef, V, Km: Double;
  Found: Boolean;
begin
  Result := false;
  Msg := '';
  if not HasFireResults then
  begin
    Msg := 'Önce hesap yapın.';
    exit;
  end;
  ApplySizesToProject(Msg);
  QUcf := project.FlowUcf[project.FlowUnits] / project.FlowUcf[EN_LPM];
  if project.GetUnitsSystem = usUS then
  begin
    PUcf := 14.5038;        // psi per bar: emitters use psi in US units
    HUcf := 1 / 0.3048;
  end
  else
  begin
    PUcf := 1 / BarPerM;    // m per bar
    HUcf := 1;
  end;
  epanet2.ENsetoption(EN_EMITEXPON, 0.5);

  for I := 0 to High(DevRes) do
    with DevRes[I] do
    begin
      T := Nodes[Node].Index;
      if DevRes[I].Active and (KEff > 0) then
      begin
        // q = KEff sqrt(p_bar) = KEff/sqrt(PUcf) sqrt(p_project)
        Coef := KEff / Sqrt(PUcf) * QUcf;
        epanet2.ENsetnodevalue(T, EN_EMITTER, Coef);
        epanet2.ENsetnodevalue(T, EN_BASEDEMAND, 0);
      end
      else if DevRes[I].Active then
      begin
        epanet2.ENsetnodevalue(T, EN_EMITTER, 0);
        epanet2.ENsetnodevalue(T, EN_BASEDEMAND, ReqFlow * QUcf);
      end
      else
      begin
        epanet2.ENsetnodevalue(T, EN_EMITTER, 0);
        epanet2.ENsetnodevalue(T, EN_BASEDEMAND, 0);
      end;
    end;

  // source head
  Found := false;
  if (Calc.Source >= 0) and (Calc.Mode = cmRequired) then
  begin
    epanet2.ENsetnodevalue(Nodes[Calc.Source].Index, EN_ELEVATION,
      Calc.SourceHead * HUcf);
    Found := true;
  end;

  // fittings as minor losses: K = h_fittings / (v^2 / 2g)
  for I := 0 to High(Links) do
    with Links[I] do
    begin
      if not IsPipe then continue;
      Km := 0;
      if (EqLen > 0) and (Velocity > 1e-4) then
      begin
        V := FhcFriction(Abs(Flow), Diam, C) / BarPerM * EqLen;
        if not Settings.FhcFormula then
          V := EpanetFriction(Abs(Flow), Diam, C) / BarPerM * EqLen;
        Km := V / (Sqr(Velocity) / (2 * 9.80665));
      end;
      epanet2.ENsetlinkvalue(Index, EN_MINORLOSS, Km);
    end;

  project.HasChanged := true;
  project.UpdateResultsStatus;
  if Found then
    Msg := 'Senaryo projeye yazıldı: aktif cihazlar emitter/talep, kaynak yükü ' +
           Format('%.2f m, fitingler yerel kayıp katsayısı olarak.', [Calc.SourceHead])
  else
    Msg := 'Senaryo projeye yazıldı (kaynak modeldeki gibi bırakıldı).';
  Result := true;
end;

finalization
  CloseEngine;
  NodeList.Free;
  LinkList.Free;
  Warnings.Free;
  SizingLog.Free;

end.
