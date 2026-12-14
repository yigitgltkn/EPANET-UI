{====================================================================
 Project:      EPANET-UI
 Module:       firedxf
 Description:  drawing geometry of the fire protection tool and its
               export to AutoCAD (DXF) as a dimensioned isometric or
               a plan
 License:      see LICENSE
=====================================================================}

unit firedxf;

{
 Geometry
   Nodes sit at their map position (in metres, see firecalc.PosScale)
   and at their elevation. A link follows its vertices; the elevation
   along it is interpolated by plan length. Vertical risers are links
   whose two ends have the same map position.

 Isometric projection (30 degrees), after turning the plan by
 Rotation x 90 degrees:
   U = (X - Y) cos 30,  V = (X + Y) sin 30 + Z.

 DXF
   The file is written as DXF R12 (AC1009), which every AutoCAD
   release reads, in millimetres, with the Turkish code page
   ANSI_1254. Layers and colours follow the standard of the design
   brief (Y-SPRINKLER HATTI, Y-YANGIN-HATTI, ...). Line types carry the
   names of the brief's template so that, once the drawing is inserted
   into it, the template's own definitions take over.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, firetables, firedata, firecalc;

type
  TPt3 = record
    X, Y, Z: Double;
  end;
  TPath3 = array of TPt3;

  TDxfOptions = record
    Iso:         Boolean;   // isometric, otherwise plan
    Rotation:    Integer;   // 0..3, quarter turns of the plan
    PipeLabels:  Boolean;   // size and length of every pipe
    NodeLabels:  Boolean;
    Results:     Boolean;   // flows and pressures, if calculated
    TextHeight:  Double;    // mm, 0 = automatic
  end;

  TLayerDef = record
    Name:     string;
    Color:    Integer;
    LineType: string;
  end;

const
  LayerCount = 16;
  lySprinkler  = 0;
  lyCabinet    = 1;
  lyHydrant    = 2;
  lyMain       = 3;
  lyTestDrain  = 4;
  lyUpright    = 5;
  lyPendent    = 6;
  lySidewall   = 7;
  lyEquipment  = 8;
  lyHydrantSym = 9;
  lyValve      = 10;
  lyColumnNo   = 11;
  lyText       = 12;
  lyDetail     = 13;
  lyTitle      = 14;
  lySeismic    = 15;

  Layers: array[0..LayerCount-1] of TLayerDef = (
    (Name: 'Y-SPRINKLER HATTI';        Color: 1;   LineType: 'SPRINKLER_HATTI'),
    (Name: 'Y-YANGIN DOLABI-HATTI';    Color: 1;   LineType: 'YANGIN_DOLABI'),
    (Name: 'Y-HİDRANT HATTI';          Color: 3;   LineType: 'HIDRANT'),
    (Name: 'Y-YANGIN-HATTI';           Color: 5;   LineType: 'YANGIN_HATTI'),
    (Name: 'Y-TEST-DRENAJ-HATTI';      Color: 2;   LineType: 'HNDR-HIDDEN'),
    (Name: 'Y-SPRINKLER UPRIGHT';      Color: 4;   LineType: 'CONTINUOUS'),
    (Name: 'Y-SPRINKLER PENDENT';      Color: 4;   LineType: 'CONTINUOUS'),
    (Name: 'Y-SPRINKLER DUVAR TİPİ';   Color: 4;   LineType: 'CONTINUOUS'),
    (Name: 'Y-EKİPMAN';                Color: 3;   LineType: 'CONTINUOUS'),
    (Name: 'Y-HİDRANT';                Color: 7;   LineType: 'CONTINUOUS'),
    (Name: 'Y-YANGIN-VANASI';          Color: 50;  LineType: 'CONTINUOUS'),
    (Name: 'Y-YAZI-KOLON NO';          Color: 12;  LineType: 'CONTINUOUS'),
    (Name: 'Y-YAZI';                   Color: 7;   LineType: 'CONTINUOUS'),
    (Name: 'Y-DETAY';                  Color: 7;   LineType: 'CONTINUOUS'),
    (Name: 'ANTET';                    Color: 252; LineType: 'CONTINUOUS'),
    (Name: 'Y-SİSMİK';                 Color: 1;   LineType: 'CONTINUOUS'));

function  Pt3(X, Y, Z: Double): TPt3;
function  LinkPath(L: Integer): TPath3;
procedure Project2D(const P: TPt3; Iso: Boolean; Rotation: Integer;
            out U, V: Double);
function  PipeLayer(L: Integer): Integer;
function  SprinklerLayer(const Style: string): Integer;
function  LinkHasValve(L: Integer): Boolean;
function  ExportDxf(const FileName: string; const Opt: TDxfOptions;
            out Msg: string): Boolean;
function  DefaultDxfOptions: TDxfOptions;

implementation

uses
  LConvEncoding, project, epanet2, firereport;

function StrIf(Cond: Boolean; const A, B: string): string;
begin
  if Cond then Result := A else Result := B;
end;

const
  Cos30 = 0.86602540378;
  Sin30 = 0.5;

function Pt3(X, Y, Z: Double): TPt3;
begin
  Result.X := X;
  Result.Y := Y;
  Result.Z := Z;
end;

function DefaultDxfOptions: TDxfOptions;
begin
  Result.Iso := true;
  Result.Rotation := 0;
  Result.PipeLabels := true;
  Result.NodeLabels := true;
  Result.Results := true;
  Result.TextHeight := 0;
end;

function LinkPath(L: Integer): TPath3;
//
//  Points of link L in metres, from its first to its second node.
//
var
  NV, J: Integer;
  X, Y, Total, Run: Double;
  Na, Nb: Integer;
begin
  Na := Links[L].N1;
  Nb := Links[L].N2;
  NV := project.GetVertexCount(Links[L].Index);
  if GeoMode then NV := 0;
  SetLength(Result, NV + 2);
  Result[0] := Pt3(Nodes[Na].X, Nodes[Na].Y, Nodes[Na].Z);
  for J := 1 to NV do
    if project.GetVertexCoord(Links[L].Index, J, X, Y) then
      Result[J] := Pt3(X * PosScale, Y * PosScale, 0)
    else
      Result[J] := Result[J - 1];
  Result[NV + 1] := Pt3(Nodes[Nb].X, Nodes[Nb].Y, Nodes[Nb].Z);
  if NV = 0 then exit;
  Total := 0;
  for J := 1 to NV + 1 do
    Total := Total + Hypot(Result[J].X - Result[J-1].X, Result[J].Y - Result[J-1].Y);
  Run := 0;
  for J := 1 to NV do
  begin
    Run := Run + Hypot(Result[J].X - Result[J-1].X, Result[J].Y - Result[J-1].Y);
    if Total > 1e-9 then
      Result[J].Z := Nodes[Na].Z + (Nodes[Nb].Z - Nodes[Na].Z) * Run / Total
    else
      Result[J].Z := Nodes[Na].Z;
  end;
end;

procedure Project2D(const P: TPt3; Iso: Boolean; Rotation: Integer;
  out U, V: Double);
var
  X, Y: Double;
begin
  case Rotation and 3 of
    1: begin X := -P.Y; Y := P.X; end;
    2: begin X := -P.X; Y := -P.Y; end;
    3: begin X := P.Y; Y := -P.X; end;
  else
    X := P.X; Y := P.Y;
  end;
  if Iso then
  begin
    U := (X - Y) * Cos30;
    V := (X + Y) * Sin30 + P.Z;
  end
  else
  begin
    U := X;
    V := Y;
  end;
end;

function PipeLayer(L: Integer): Integer;
begin
  if Pos('DRENAJ', UpperCase(Links[L].ID)) > 0 then exit(lyTestDrain);
  if Pos('TEST', UpperCase(Links[L].ID)) > 0 then exit(lyTestDrain);
  case Links[L].Service of
    svSprinkler: Result := lySprinkler;
    svCabinet:   Result := lyCabinet;
    svHydrant:   Result := lyHydrant;
  else
    Result := lyMain;
  end;
end;

function SprinklerLayer(const Style: string): Integer;
var
  S: string;
begin
  S := UpperCase(Style);
  if (Pos('UP', S) > 0) then Result := lyUpright
  else if (Pos('DUVAR', S) > 0) or (Pos('SIDE', S) > 0) or (Pos('WALL', S) > 0) then
    Result := lySidewall
  else
    Result := lyPendent;
end;

function LinkHasValve(L: Integer): Boolean;
begin
  with Links[L] do
    Result := (LinkType = ltValve) or (Manual[fkGate] > 0) or
      (Manual[fkButterfly] > 0) or (Manual[fkCheck] > 0) or
      (Manual[fkAlarm] > 0) or (Manual[fkFlowSwitch] > 0);
end;

//---------------------------------------------------------------------
//  DXF writer
//---------------------------------------------------------------------

type
  TDxf = class
    S: TStringList;
    MinU, MinV, MaxU, MaxV: Double;
    constructor Create;
    destructor Destroy; override;
    procedure Pair(Code: Integer; const Value: string);
    procedure PairF(Code: Integer; V: Double);
    procedure PairI(Code: Integer; V: Integer);
    procedure Extend(U, V: Double);
    procedure Line(Layer: Integer; U1, V1, U2, V2: Double; Color: Integer = -1);
    procedure Circle(Layer: Integer; U, V, R: Double);
    procedure Text(Layer: Integer; U, V, H, Angle: Double; const Value: string;
      Align: Integer = 0);
    procedure PolyClosed(Layer: Integer; const P: array of Double);
  end;

constructor TDxf.Create;
begin
  S := TStringList.Create;
  MinU := MaxDouble; MinV := MaxDouble;
  MaxU := -MaxDouble; MaxV := -MaxDouble;
end;

destructor TDxf.Destroy;
begin
  S.Free;
  inherited;
end;

procedure TDxf.Pair(Code: Integer; const Value: string);
begin
  S.Add(IntToStr(Code));
  S.Add(Value);
end;

procedure TDxf.PairF(Code: Integer; V: Double);
var
  F: TFormatSettings;
begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  S.Add(IntToStr(Code));
  S.Add(FloatToStrF(V, ffFixed, 15, 3, F));
end;

procedure TDxf.PairI(Code: Integer; V: Integer);
begin
  S.Add(IntToStr(Code));
  S.Add(IntToStr(V));
end;

procedure TDxf.Extend(U, V: Double);
begin
  MinU := Min(MinU, U); MaxU := Max(MaxU, U);
  MinV := Min(MinV, V); MaxV := Max(MaxV, V);
end;

procedure TDxf.Line(Layer: Integer; U1, V1, U2, V2: Double; Color: Integer);
begin
  Pair(0, 'LINE');
  Pair(8, Layers[Layer].Name);
  if Color >= 0 then PairI(62, Color);
  PairF(10, U1); PairF(20, V1); PairF(30, 0);
  PairF(11, U2); PairF(21, V2); PairF(31, 0);
  Extend(U1, V1);
  Extend(U2, V2);
end;

procedure TDxf.Circle(Layer: Integer; U, V, R: Double);
begin
  Pair(0, 'CIRCLE');
  Pair(8, Layers[Layer].Name);
  PairF(10, U); PairF(20, V); PairF(30, 0);
  PairF(40, R);
  Extend(U - R, V - R);
  Extend(U + R, V + R);
end;

procedure TDxf.Text(Layer: Integer; U, V, H, Angle: Double; const Value: string;
  Align: Integer);
//
//  Align: 0 = left, 1 = centre, 2 = right (on the base line).
//
begin
  if Value = '' then exit;
  Pair(0, 'TEXT');
  Pair(8, Layers[Layer].Name);
  PairF(10, U); PairF(20, V); PairF(30, 0);
  PairF(40, H);
  Pair(1, Value);
  if Abs(Angle) > 1e-6 then PairF(50, Angle);
  Pair(7, 'YANGIN');
  if Align <> 0 then
  begin
    PairI(72, Align);
    PairF(11, U); PairF(21, V); PairF(31, 0);
  end;
  Extend(U, V);
  Extend(U + Length(Value) * H * 0.8 * Cos(DegToRad(Angle)),
         V + Length(Value) * H * 0.8 * Sin(DegToRad(Angle)) + H);
end;

procedure TDxf.PolyClosed(Layer: Integer; const P: array of Double);
var
  I, N: Integer;
begin
  N := Length(P) div 2;
  for I := 0 to N - 1 do
    Line(Layer, P[2*I], P[2*I+1], P[2*((I+1) mod N)], P[2*((I+1) mod N)+1]);
end;

function Num(V: Double): string;
var
  F: TFormatSettings;
begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  Result := FloatToStrF(V, ffFixed, 15, 3, F);
end;

function ReadableAngle(A: Double): Double;
begin
  while A > 180 do A := A - 360;
  while A <= -180 do A := A + 360;
  if A > 90 then A := A - 180
  else if A < -90 then A := A + 180;
  Result := A;
end;

function ExportDxf(const FileName: string; const Opt: TDxfOptions;
  out Msg: string): Boolean;
var
  D: TDxf;
  Body: TStringList;
  Path: TPath3;
  L, N, J, Best, Lay, I: Integer;
  U1, V1, U2, V2, Um, Vm, Len, BestLen, Ang, H, R, Ext: Double;
  MinX, MaxX, MinY, MaxY: Double;
  Lbl, Line2: string;
  Dev: TFireDevice;
  Doc: TStringList;
  Bytes: TFileStream;
  Txt: RawByteString;

  procedure P2(const P: TPt3; out U, V: Double);
  begin
    Project2D(P, Opt.Iso, Opt.Rotation, U, V);
    U := U * 1000;
    V := V * 1000;
  end;

begin
  Result := false;
  Msg := '';
  if Length(Nodes) = 0 then
    if not LoadNetwork(Msg) then exit;

  // automatic text height: about 1/120 of the drawing size
  MinX := MaxDouble; MaxX := -MaxDouble; MinY := MaxDouble; MaxY := -MaxDouble;
  for N := 0 to High(Nodes) do
  begin
    P2(Pt3(Nodes[N].X, Nodes[N].Y, Nodes[N].Z), U1, V1);
    MinX := Min(MinX, U1); MaxX := Max(MaxX, U1);
    MinY := Min(MinY, V1); MaxY := Max(MaxY, V1);
  end;
  Ext := Max(MaxX - MinX, MaxY - MinY);
  if Opt.TextHeight > 0 then H := Opt.TextHeight
  else
  begin
    H := EnsureRange(Ext / 120, 50, 500);
    H := Round(H / 25) * 25;
  end;
  R := H * 0.6;

  D := TDxf.Create;
  try
    // Pipes and other links
    for L := 0 to High(Links) do
    begin
      Path := LinkPath(L);
      if Links[L].IsPipe then Lay := PipeLayer(L) else Lay := lyEquipment;
      Best := 1;
      BestLen := -1;
      for J := 1 to High(Path) do
      begin
        P2(Path[J - 1], U1, V1);
        P2(Path[J], U2, V2);
        D.Line(Lay, U1, V1, U2, V2);
        Len := Hypot(U2 - U1, V2 - V1);
        if Len > BestLen then
        begin
          BestLen := Len;
          Best := J;
        end;
      end;
      P2(Path[Best - 1], U1, V1);
      P2(Path[Best], U2, V2);
      Um := (U1 + U2) / 2;
      Vm := (V1 + V2) / 2;
      if BestLen > 1e-6 then
        Ang := RadToDeg(ArcTan2(V2 - V1, U2 - U1))
      else
        Ang := 0;
      Ang := ReadableAngle(Ang);

      // pumps and valves
      if Links[L].LinkType = ltPump then
      begin
        D.Circle(lyEquipment, Um, Vm, R * 1.6);
        D.Text(lyEquipment, Um, Vm - H * 2.6, H, 0, 'POMPA ' + Links[L].ID, 1);
      end
      else if LinkHasValve(L) then
      begin
        // bow tie across the pipe
        with D do
        begin
          Line(lyValve, Um - R * Cos(DegToRad(Ang)) - R * Sin(DegToRad(Ang)),
            Vm - R * Sin(DegToRad(Ang)) + R * Cos(DegToRad(Ang)),
            Um + R * Cos(DegToRad(Ang)) + R * Sin(DegToRad(Ang)),
            Vm + R * Sin(DegToRad(Ang)) - R * Cos(DegToRad(Ang)));
          Line(lyValve, Um - R * Cos(DegToRad(Ang)) + R * Sin(DegToRad(Ang)),
            Vm - R * Sin(DegToRad(Ang)) - R * Cos(DegToRad(Ang)),
            Um + R * Cos(DegToRad(Ang)) - R * Sin(DegToRad(Ang)),
            Vm + R * Sin(DegToRad(Ang)) + R * Cos(DegToRad(Ang)));
          Line(lyValve, Um - R * Cos(DegToRad(Ang)) - R * Sin(DegToRad(Ang)),
            Vm - R * Sin(DegToRad(Ang)) + R * Cos(DegToRad(Ang)),
            Um - R * Cos(DegToRad(Ang)) + R * Sin(DegToRad(Ang)),
            Vm - R * Sin(DegToRad(Ang)) - R * Cos(DegToRad(Ang)));
          Line(lyValve, Um + R * Cos(DegToRad(Ang)) + R * Sin(DegToRad(Ang)),
            Vm + R * Sin(DegToRad(Ang)) - R * Cos(DegToRad(Ang)),
            Um + R * Cos(DegToRad(Ang)) - R * Sin(DegToRad(Ang)),
            Vm + R * Sin(DegToRad(Ang)) + R * Cos(DegToRad(Ang)));
        end;
      end;

      // size and length
      if Opt.PipeLabels and Links[L].IsPipe then
      begin
        Lbl := LinkSizeLabel(Links[L]) + ' L=' + Fmt(Links[L].Length, 2);
        if Opt.Results and HasFireResults and (Abs(Links[L].Flow) > 1e-3) then
          Line2 := 'Q=' + Fmt(Abs(Links[L].Flow), 0) + ' L/dk  v=' +
            Fmt(Links[L].Velocity, 2)
        else
          Line2 := '';
        if BestLen < 1e-6 then
        begin
          // a riser seen end on in plan
          D.Text(lyText, Um + R * 1.5, Vm + R * 1.5, H * 0.8, 0, Lbl);
        end
        else
        begin
          D.Text(lyText, Um - H * 0.6 * Sin(DegToRad(Ang)),
            Vm + H * 0.6 * Cos(DegToRad(Ang)), H, Ang, Lbl, 1);
          if Line2 <> '' then
            D.Text(lyText, Um + H * 1.6 * Sin(DegToRad(Ang)),
              Vm - H * 1.6 * Cos(DegToRad(Ang)), H * 0.8, Ang, Line2, 1);
        end;
      end;
    end;

    // Nodes and devices
    for N := 0 to High(Nodes) do
    begin
      P2(Pt3(Nodes[N].X, Nodes[N].Y, Nodes[N].Z), U1, V1);
      if Nodes[N].NodeType = ntReservoir then
      begin
        D.PolyClosed(lyEquipment, [U1 - R * 2, V1 + R * 2, U1 + R * 2, V1 + R * 2,
          U1, V1 - R * 1.5]);
        Lbl := 'KAYNAK ' + Nodes[N].ID;
        if Opt.Results and HasFireResults and (N = Calc.Source) then
          Lbl := Lbl + '  ' + Fmt(Calc.SourceFlow, 1) + ' L/dk @ ' +
            Fmt(Calc.SourcePress, 2) + ' bar';
        D.Text(lyEquipment, U1 + R * 2.5, V1 + R, H, 0, Lbl);
        continue;
      end;
      if Nodes[N].NodeType = ntTank then
      begin
        D.PolyClosed(lyEquipment, [U1 - R * 2, V1, U1 + R * 2, V1, U1 + R * 2,
          V1 + R * 3, U1 - R * 2, V1 + R * 3]);
        D.Text(lyEquipment, U1 + R * 2.5, V1 + R, H, 0, 'DEPO ' + Nodes[N].ID);
        continue;
      end;
      I := Nodes[N].Device;
      if I >= 0 then
      begin
        Dev := Devices[I];
        case Dev.Kind of
          dkSprinkler:
            begin
              Lay := SprinklerLayer(Dev.Style);
              D.Circle(Lay, U1, V1, R);
              D.Line(Lay, U1 - R, V1 - R, U1 + R, V1 + R);
              D.Line(Lay, U1 - R, V1 + R, U1 + R, V1 - R);
            end;
          dkHydrant:
            begin
              D.Circle(lyHydrantSym, U1, V1, R * 1.5);
              D.Line(lyHydrantSym, U1 - R * 1.5, V1, U1 + R * 1.5, V1);
              D.Line(lyHydrantSym, U1, V1 - R * 1.5, U1, V1 + R * 1.5);
            end;
        else
          D.PolyClosed(lyEquipment, [U1 - R * 1.5, V1 - R, U1 + R * 1.5, V1 - R,
            U1 + R * 1.5, V1 + R, U1 - R * 1.5, V1 + R]);
          D.Line(lyEquipment, U1 - R * 1.5, V1 - R, U1 + R * 1.5, V1 + R);
        end;
        Lbl := DeviceShortName(Dev.Kind);
        if Dev.Kind = dkSprinkler then Lbl := 'K' + Fmt(Dev.K, 0);
        if Opt.Results and HasFireResults then
          for J := 0 to High(DevRes) do
            if (DevRes[J].Node = N) and DevRes[J].Active then
            begin
              Lbl := Lbl + ' ' + Fmt(DevRes[J].Flow, 0) + ' L/dk ' +
                Fmt(DevRes[J].Press, 2) + ' bar';
              break;
            end;
        if Dev.Kind = dkSprinkler then
          D.Text(lyText, U1 + R * 1.3, V1 - R * 2.6, H * 0.7, 0, Lbl)
        else
          D.Text(lyEquipment, U1 + R * 2, V1 - R * 2.6, H * 0.8, 0, Lbl);
      end;
      if Opt.NodeLabels then
        D.Text(lyColumnNo, U1 + R * 1.3, V1 + R * 0.8, H * 0.7, 0,
          Nodes[N].ID + ' (' + Fmt(Nodes[N].Z, 2) + ')');
    end;

    // Title block below the drawing
    if D.MinU < MaxDouble then
    begin
      U1 := D.MinU;
      V1 := D.MinV - H * 4;
      Body := TStringList.Create;
      try
        Body.Add('YANGIN TESİSATI ' + StrIf(Opt.Iso, 'İZOMETRİK ŞEMASI', 'PLAN ŞEMASI') +
          ' - ' + ProjectName + ' / ' + Settings.ZoneName);
        Body.Add(StandardName[Settings.Standard] + ' - ' + CurrentHazard.Code + ' ' +
          CurrentHazard.Name);
        if HasFireResults then
        begin
          Body.Add('Kaynak görev noktası: ' + Fmt(Calc.SourceFlow, 1) + ' L/dk @ ' +
            Fmt(Calc.SourcePress, 3) + ' bar   Toplam: ' + Fmt(Calc.TotalFlow, 1) + ' L/dk');
          Body.Add('Hesap: ' + FormatDateTime('dd.mm.yyyy hh:nn', Calc.When) +
            '  EPANET-UI Yangın Tesisatı aracı');
        end;
        Body.Add('Ölçü birimi mm; boru etiketleri: çap, uzunluk (m), debi, hız. ' +
          'Düğüm etiketleri: no (kot m).');
        for I := 0 to Body.Count - 1 do
          D.Text(lyTitle, U1, V1 - I * H * 1.8, H, 0, Body[I]);
      finally
        Body.Free;
      end;
    end;

    // Header, tables and the entities into one file
    Doc := TStringList.Create;
    try
      Doc.Add('0'); Doc.Add('SECTION');
      Doc.Add('2'); Doc.Add('HEADER');
      Doc.Add('9'); Doc.Add('$ACADVER'); Doc.Add('1'); Doc.Add('AC1009');
      Doc.Add('9'); Doc.Add('$DWGCODEPAGE'); Doc.Add('3'); Doc.Add('ANSI_1254');
      Doc.Add('9'); Doc.Add('$INSBASE');
      Doc.Add('10'); Doc.Add('0.0'); Doc.Add('20'); Doc.Add('0.0'); Doc.Add('30'); Doc.Add('0.0');
      if D.MinU < MaxDouble then
      begin
        Doc.Add('9'); Doc.Add('$EXTMIN');
        Doc.Add('10'); Doc.Add(Num(D.MinU));
        Doc.Add('20'); Doc.Add(Num(D.MinV));
        Doc.Add('30'); Doc.Add('0.0');
        Doc.Add('9'); Doc.Add('$EXTMAX');
        Doc.Add('10'); Doc.Add(Num(D.MaxU));
        Doc.Add('20'); Doc.Add(Num(D.MaxV));
        Doc.Add('30'); Doc.Add('0.0');
      end;
      Doc.Add('9'); Doc.Add('$LTSCALE'); Doc.Add('40'); Doc.Add(IntToStr(Round(H * 4)));
      Doc.Add('0'); Doc.Add('ENDSEC');

      Doc.Add('0'); Doc.Add('SECTION');
      Doc.Add('2'); Doc.Add('TABLES');
      // line types
      Doc.Add('0'); Doc.Add('TABLE'); Doc.Add('2'); Doc.Add('LTYPE'); Doc.Add('70'); Doc.Add('6');
      Doc.Add('0'); Doc.Add('LTYPE'); Doc.Add('2'); Doc.Add('CONTINUOUS'); Doc.Add('70'); Doc.Add('0');
      Doc.Add('3'); Doc.Add('Solid line'); Doc.Add('72'); Doc.Add('65'); Doc.Add('73'); Doc.Add('0');
      Doc.Add('40'); Doc.Add('0.0');
      // name, description, pattern (dash +, gap -)
      for I := 0 to 4 do
      begin
        Doc.Add('0'); Doc.Add('LTYPE');
        case I of
          0: begin Doc.Add('2'); Doc.Add('SPRINKLER_HATTI'); end;
          1: begin Doc.Add('2'); Doc.Add('YANGIN_DOLABI'); end;
          2: begin Doc.Add('2'); Doc.Add('HIDRANT'); end;
          3: begin Doc.Add('2'); Doc.Add('YANGIN_HATTI'); end;
          4: begin Doc.Add('2'); Doc.Add('HNDR-HIDDEN'); end;
        end;
        Doc.Add('70'); Doc.Add('0');
        case I of
          0: begin Doc.Add('3'); Doc.Add('Sprinkler hatti ____ __ ____'); end;
          1: begin Doc.Add('3'); Doc.Add('Yangin dolabi hatti ____ . ____'); end;
          2: begin Doc.Add('3'); Doc.Add('Hidrant hatti ____ .. ____'); end;
          3: begin Doc.Add('3'); Doc.Add('Yangin hatti ________'); end;
          4: begin Doc.Add('3'); Doc.Add('Test drenaj __ __ __'); end;
        end;
        Doc.Add('72'); Doc.Add('65');
        case I of
          0: begin
               Doc.Add('73'); Doc.Add('4'); Doc.Add('40'); Doc.Add('1.5');
               Doc.Add('49'); Doc.Add('1.0'); Doc.Add('49'); Doc.Add('-0.15');
               Doc.Add('49'); Doc.Add('0.2'); Doc.Add('49'); Doc.Add('-0.15');
             end;
          1: begin
               Doc.Add('73'); Doc.Add('4'); Doc.Add('40'); Doc.Add('1.4');
               Doc.Add('49'); Doc.Add('1.0'); Doc.Add('49'); Doc.Add('-0.2');
               Doc.Add('49'); Doc.Add('0.0'); Doc.Add('49'); Doc.Add('-0.2');
             end;
          2: begin
               Doc.Add('73'); Doc.Add('6'); Doc.Add('40'); Doc.Add('1.6');
               Doc.Add('49'); Doc.Add('1.0'); Doc.Add('49'); Doc.Add('-0.2');
               Doc.Add('49'); Doc.Add('0.0'); Doc.Add('49'); Doc.Add('-0.2');
               Doc.Add('49'); Doc.Add('0.0'); Doc.Add('49'); Doc.Add('-0.2');
             end;
          3: begin
               Doc.Add('73'); Doc.Add('0'); Doc.Add('40'); Doc.Add('0.0');
             end;
          4: begin
               Doc.Add('73'); Doc.Add('2'); Doc.Add('40'); Doc.Add('0.375');
               Doc.Add('49'); Doc.Add('0.25'); Doc.Add('49'); Doc.Add('-0.125');
             end;
        end;
      end;
      Doc.Add('0'); Doc.Add('ENDTAB');
      // layers
      Doc.Add('0'); Doc.Add('TABLE'); Doc.Add('2'); Doc.Add('LAYER');
      Doc.Add('70'); Doc.Add(IntToStr(LayerCount + 1));
      Doc.Add('0'); Doc.Add('LAYER'); Doc.Add('2'); Doc.Add('0'); Doc.Add('70'); Doc.Add('0');
      Doc.Add('62'); Doc.Add('7'); Doc.Add('6'); Doc.Add('CONTINUOUS');
      for I := 0 to LayerCount - 1 do
      begin
        Doc.Add('0'); Doc.Add('LAYER');
        Doc.Add('2'); Doc.Add(Layers[I].Name);
        Doc.Add('70'); Doc.Add('0');
        Doc.Add('62'); Doc.Add(IntToStr(Layers[I].Color));
        Doc.Add('6'); Doc.Add(Layers[I].LineType);
      end;
      Doc.Add('0'); Doc.Add('ENDTAB');
      // text style
      Doc.Add('0'); Doc.Add('TABLE'); Doc.Add('2'); Doc.Add('STYLE'); Doc.Add('70'); Doc.Add('1');
      Doc.Add('0'); Doc.Add('STYLE'); Doc.Add('2'); Doc.Add('YANGIN'); Doc.Add('70'); Doc.Add('0');
      Doc.Add('40'); Doc.Add('0.0'); Doc.Add('41'); Doc.Add('0.8'); Doc.Add('50'); Doc.Add('0.0');
      Doc.Add('71'); Doc.Add('0'); Doc.Add('42'); Doc.Add('2.5');
      Doc.Add('3'); Doc.Add('arial.ttf'); Doc.Add('4'); Doc.Add('');
      Doc.Add('0'); Doc.Add('ENDTAB');
      Doc.Add('0'); Doc.Add('ENDSEC');

      Doc.Add('0'); Doc.Add('SECTION');
      Doc.Add('2'); Doc.Add('ENTITIES');
      Doc.AddStrings(D.S);
      Doc.Add('0'); Doc.Add('ENDSEC');
      Doc.Add('0'); Doc.Add('EOF');

      // Turkish code page for AutoCAD
      Txt := UTF8ToCP1254(Doc.Text);
      try
        Bytes := TFileStream.Create(FileName, fmCreate);
        try
          if Length(Txt) > 0 then Bytes.WriteBuffer(Txt[1], Length(Txt));
        finally
          Bytes.Free;
        end;
        Result := true;
        Msg := 'DXF kaydedildi: ' + FileName;
      except
        on E: Exception do Msg := 'DXF kaydedilemedi: ' + E.Message;
      end;
    finally
      Doc.Free;
    end;
  finally
    D.Free;
  end;
end;

end.
