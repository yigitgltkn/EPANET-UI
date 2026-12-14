{====================================================================
 Project:      EPANET-UI
 Module:       fireiso
 Description:  isometric (or plan) view of the fire protection network
 License:      see LICENSE
=====================================================================}

unit fireiso;

{
 A control that draws the network of firecalc in 30 degree isometric
 projection (or in plan) with pipe sizes, lengths and, once calculated,
 flows and pressures. Drag to pan, turn the wheel to zoom, double
 click to fit the drawing, click a pipe or a node to read its values.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, Math, Types, LCLType, LCLIntf,
  firetables, firedata, firecalc, firedxf;

type
  TIsoColorMode = (icmService, icmVelocity, icmPressure);

  TIsoPt = record
    X, Y: Double;
  end;

  TIsoView = class(TCustomControl)
  private
    FRotation:   Integer;
    FIso:        Boolean;
    FColorMode:  TIsoColorMode;
    FPipeLabels: Boolean;
    FNodeLabels: Boolean;
    FScale:      Double;      // pixels per metre
    FCU, FCV:    Double;      // drawing point at the centre of the view
    FDrag:       Boolean;
    FMoved:      Boolean;
    FLast:       TPoint;
    FPaths:      array of array of TIsoPt;   // projected, metres
    FNodeUV:     array of TIsoPt;
    FMinU, FMinV, FMaxU, FMaxV: Double;
    FPMin, FPMax: Double;
    FSelLink:    Integer;
    FSelNode:    Integer;
    FInfo:       string;
    FOnPick:     TNotifyEvent;
    procedure SetRotation(Value: Integer);
    procedure SetIso(Value: Boolean);
    procedure SetColorMode(Value: TIsoColorMode);
    procedure SetPipeLabels(Value: Boolean);
    procedure SetNodeLabels(Value: Boolean);
    function  ToScreen(const P: TIsoPt; W, H: Integer): TPoint;
    function  LinkColor(L: Integer): TColor;
    function  PressColor(P: Double): TColor;
    procedure PickAt(X, Y: Integer);
    procedure UpdateInfo;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function  DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
                MousePos: TPoint): Boolean; override;
    procedure DblClick; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Rebuild;
    procedure ZoomToFit;
    procedure ZoomBy(F: Double);
    procedure DrawTo(C: TCanvas; W, H: Integer);
    function  SaveToPng(const FileName: string; W, H: Integer;
                out Msg: string): Boolean;
    property Rotation: Integer read FRotation write SetRotation;
    property Iso: Boolean read FIso write SetIso;
    property ColorMode: TIsoColorMode read FColorMode write SetColorMode;
    property PipeLabels: Boolean read FPipeLabels write SetPipeLabels;
    property NodeLabels: Boolean read FNodeLabels write SetNodeLabels;
    property Info: string read FInfo;
    property SelectedLink: Integer read FSelLink;
    property SelectedNode: Integer read FSelNode;
    property OnPick: TNotifyEvent read FOnPick write FOnPick;
  end;

implementation

uses
  project, firereport;

const
  BackColor  = $001C120D;   // dark navy (BGR)
  GridColor  = $00302620;
  TextColor  = $00E6DDD6;
  DimText    = $00A89A8E;
  SprColor   = $004646E6;   // red
  CabColor   = $00505AF0;   // orange red
  HydColor   = $0064C850;   // green
  MainColor  = $00FF8C50;   // blue
  DrainColor = $0040D8E8;   // yellow
  HeadColor  = $00E8D040;   // cyan
  EquipColor = $0064C850;
  ValveColor = $0000FFBF;   // yellow green (ACI 50)
  SelColor   = $0000D7FF;   // amber

function IsoPt(X, Y: Double): TIsoPt;
begin
  Result.X := X;
  Result.Y := Y;
end;

function Ramp(T: Double): TColor;
//
//  Blue - cyan - green - yellow - red for T in 0..1.
//
var
  R, G, B: Double;
begin
  T := EnsureRange(T, 0, 1);
  if T < 0.25 then
  begin
    R := 0; G := 4 * T; B := 1;
  end
  else if T < 0.5 then
  begin
    R := 0; G := 1; B := 1 - 4 * (T - 0.25);
  end
  else if T < 0.75 then
  begin
    R := 4 * (T - 0.5); G := 1; B := 0;
  end
  else
  begin
    R := 1; G := 1 - 4 * (T - 0.75); B := 0;
  end;
  Result := RGBToColor(Round(40 + 215 * R), Round(40 + 215 * G), Round(40 + 215 * B));
end;

constructor TIsoView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  DoubleBuffered := true;
  Color := BackColor;
  FIso := true;
  FRotation := 0;
  FColorMode := icmService;
  FPipeLabels := true;
  FNodeLabels := false;
  FScale := 20;
  FSelLink := -1;
  FSelNode := -1;
  TabStop := true;
end;

procedure TIsoView.SetRotation(Value: Integer);
begin
  FRotation := Value and 3;
  Rebuild;
  ZoomToFit;
end;

procedure TIsoView.SetIso(Value: Boolean);
begin
  FIso := Value;
  Rebuild;
  ZoomToFit;
end;

procedure TIsoView.SetColorMode(Value: TIsoColorMode);
begin
  FColorMode := Value;
  Invalidate;
end;

procedure TIsoView.SetPipeLabels(Value: Boolean);
begin
  FPipeLabels := Value;
  Invalidate;
end;

procedure TIsoView.SetNodeLabels(Value: Boolean);
begin
  FNodeLabels := Value;
  Invalidate;
end;

procedure TIsoView.Rebuild;
var
  L, J, N: Integer;
  P: TPath3;
  U, V: Double;
begin
  SetLength(FPaths, Length(Links));
  SetLength(FNodeUV, Length(Nodes));
  FMinU := MaxDouble; FMinV := MaxDouble;
  FMaxU := -MaxDouble; FMaxV := -MaxDouble;
  for N := 0 to High(Nodes) do
  begin
    Project2D(Pt3(Nodes[N].X, Nodes[N].Y, Nodes[N].Z), FIso, FRotation, U, V);
    FNodeUV[N] := IsoPt(U, V);
    FMinU := Min(FMinU, U); FMaxU := Max(FMaxU, U);
    FMinV := Min(FMinV, V); FMaxV := Max(FMaxV, V);
  end;
  for L := 0 to High(Links) do
  begin
    P := LinkPath(L);
    SetLength(FPaths[L], Length(P));
    for J := 0 to High(P) do
    begin
      Project2D(P[J], FIso, FRotation, U, V);
      FPaths[L][J] := IsoPt(U, V);
      FMinU := Min(FMinU, U); FMaxU := Max(FMaxU, U);
      FMinV := Min(FMinV, V); FMaxV := Max(FMaxV, V);
    end;
  end;
  FPMin := MaxDouble;
  FPMax := -MaxDouble;
  if HasFireResults then
    for N := 0 to High(Nodes) do
      if Nodes[N].NodeType = ntJunction then
      begin
        FPMin := Min(FPMin, Nodes[N].Press);
        FPMax := Max(FPMax, Nodes[N].Press);
      end;
  if FSelLink > High(Links) then FSelLink := -1;
  if FSelNode > High(Nodes) then FSelNode := -1;
  UpdateInfo;
  Invalidate;
end;

procedure TIsoView.ZoomToFit;
var
  W, H: Double;
begin
  if FMinU = MaxDouble then
  begin
    FCU := 0; FCV := 0; FScale := 20;
    Invalidate;
    exit;
  end;
  W := Max(FMaxU - FMinU, 1e-3);
  H := Max(FMaxV - FMinV, 1e-3);
  FCU := (FMinU + FMaxU) / 2;
  FCV := (FMinV + FMaxV) / 2;
  FScale := Min((Max(ClientWidth, 100) - 80) / W, (Max(ClientHeight, 100) - 80) / H);
  if FScale <= 0 then FScale := 1;
  Invalidate;
end;

procedure TIsoView.ZoomBy(F: Double);
begin
  FScale := EnsureRange(FScale * F, 1e-3, 1e5);
  Invalidate;
end;

function TIsoView.ToScreen(const P: TIsoPt; W, H: Integer): TPoint;
begin
  Result.X := Round(W / 2 + (P.X - FCU) * FScale);
  Result.Y := Round(H / 2 - (P.Y - FCV) * FScale);
end;

function TIsoView.PressColor(P: Double): TColor;
begin
  if (FPMax <= FPMin) then exit(Ramp(0.5));
  Result := Ramp((P - FPMin) / (FPMax - FPMin));
end;

function TIsoView.LinkColor(L: Integer): TColor;
begin
  case FColorMode of
    icmVelocity:
      if HasFireResults then
        exit(Ramp(Links[L].Velocity / Max(Settings.VelocityLimit, 0.1)));
    icmPressure:
      if HasFireResults then
        exit(PressColor((Nodes[Links[L].N1].Press + Nodes[Links[L].N2].Press) / 2));
  end;
  if not Links[L].IsPipe then exit(EquipColor);
  case PipeLayer(L) of
    lySprinkler: Result := SprColor;
    lyCabinet:   Result := CabColor;
    lyHydrant:   Result := HydColor;
    lyTestDrain: Result := DrainColor;
  else
    Result := MainColor;
  end;
end;

procedure TIsoView.DrawTo(C: TCanvas; W, H: Integer);
var
  L, J, N, Best, D, TW, I: Integer;
  A, B, M: TPoint;
  Len, BestLen, Ang: Double;
  S, S2: string;
  Dev: TFireDevice;
  Wd: Integer;
  Pts: array[0..2] of TPoint;

  procedure AxisTripod;
  var
    O, E: TPoint;
    U, V: Double;
    K: Integer;
    Names: array[0..2] of string = ('X', 'Y', 'Z');
  begin
    O := Point(36, H - 30);
    for K := 0 to 2 do
    begin
      case K of
        0: Project2D(Pt3(1, 0, 0), FIso, FRotation, U, V);
        1: Project2D(Pt3(0, 1, 0), FIso, FRotation, U, V);
      else
        Project2D(Pt3(0, 0, 1), FIso, FRotation, U, V);
      end;
      if (Abs(U) < 1e-6) and (Abs(V) < 1e-6) then continue;
      E := Point(O.X + Round(U * 22), O.Y - Round(V * 22));
      C.Pen.Color := DimText;
      C.Pen.Width := 1;
      C.Line(O, E);
      C.Font.Color := DimText;
      C.TextOut(E.X + 2, E.Y - 7, Names[K]);
    end;
  end;

begin
  C.Brush.Style := bsSolid;
  C.Brush.Color := BackColor;
  C.FillRect(0, 0, W, H);
  C.Font.Name := 'Segoe UI';
  C.Font.Size := 8;
  C.Font.Color := TextColor;
  if Length(FPaths) = 0 then
  begin
    C.TextOut(12, 12, 'Ağ yok ya da henüz okunmadı.');
    exit;
  end;

  // Links
  for L := 0 to High(Links) do
  begin
    if L > High(FPaths) then break;
    if HasFireResults and Links[L].IsPipe then
      Wd := 2 + Ord(Abs(Links[L].Flow) > 1e-3) + Ord(Links[L].SizeIdx >= 6)
    else
      Wd := 2;
    if L = FSelLink then
    begin
      C.Pen.Color := SelColor;
      Wd := Wd + 2;
    end
    else
      C.Pen.Color := LinkColor(L);
    if HasFireResults and Links[L].IsPipe and (Abs(Links[L].Flow) <= 1e-3)
    and (FColorMode = icmService) and (L <> FSelLink) then
      C.Pen.Style := psDot
    else
      C.Pen.Style := psSolid;
    if C.Pen.Style = psDot then C.Pen.Width := 1 else C.Pen.Width := Wd;
    Best := 1;
    BestLen := -1;
    for J := 1 to High(FPaths[L]) do
    begin
      A := ToScreen(FPaths[L][J - 1], W, H);
      B := ToScreen(FPaths[L][J], W, H);
      C.Line(A, B);
      Len := Hypot(B.X - A.X, B.Y - A.Y);
      if Len > BestLen then
      begin
        BestLen := Len;
        Best := J;
      end;
    end;
    C.Pen.Style := psSolid;
    if Length(FPaths[L]) < 2 then continue;
    A := ToScreen(FPaths[L][Best - 1], W, H);
    B := ToScreen(FPaths[L][Best], W, H);
    M := Point((A.X + B.X) div 2, (A.Y + B.Y) div 2);

    // valve and pump symbols
    if Links[L].LinkType = ltPump then
    begin
      C.Pen.Color := EquipColor;
      C.Pen.Width := 2;
      C.Brush.Color := BackColor;
      C.Ellipse(M.X - 7, M.Y - 7, M.X + 8, M.Y + 8);
    end
    else if LinkHasValve(L) then
    begin
      C.Pen.Color := ValveColor;
      C.Pen.Width := 1;
      C.Brush.Color := ValveColor;
      Ang := ArcTan2(B.Y - A.Y, B.X - A.X);
      D := 6;
      Pts[0] := M;
      Pts[1] := Point(M.X + Round(D * Cos(Ang) - D * Sin(Ang)), M.Y + Round(D * Sin(Ang) + D * Cos(Ang)));
      Pts[2] := Point(M.X + Round(D * Cos(Ang) + D * Sin(Ang)), M.Y + Round(D * Sin(Ang) - D * Cos(Ang)));
      C.Polygon(Pts);
      Pts[1] := Point(M.X - Round(D * Cos(Ang) - D * Sin(Ang)), M.Y - Round(D * Sin(Ang) + D * Cos(Ang)));
      Pts[2] := Point(M.X - Round(D * Cos(Ang) + D * Sin(Ang)), M.Y - Round(D * Sin(Ang) - D * Cos(Ang)));
      C.Polygon(Pts);
    end;

    // labels
    if FPipeLabels and Links[L].IsPipe then
    begin
      S := LinkSizeLabel(Links[L]) + '  ' + Fmt(Links[L].Length, 2) + ' m';
      if HasFireResults and (Abs(Links[L].Flow) > 1e-3) then
        S2 := Fmt(Abs(Links[L].Flow), 0) + ' L/dk  ' + Fmt(Links[L].Velocity, 2) + ' m/s'
      else
        S2 := '';
      TW := C.TextWidth(S);
      if (BestLen > TW * 0.6) or (FScale > 60) then
      begin
        C.Brush.Style := bsClear;
        C.Font.Color := TextColor;
        C.TextOut(M.X + 5, M.Y - 15, S);
        if S2 <> '' then
        begin
          C.Font.Color := DimText;
          C.TextOut(M.X + 5, M.Y - 2, S2);
        end;
        C.Brush.Style := bsSolid;
      end;
    end;
  end;

  // Nodes and devices
  C.Pen.Width := 1;
  for N := 0 to High(Nodes) do
  begin
    if N > High(FNodeUV) then break;
    A := ToScreen(FNodeUV[N], W, H);
    if Nodes[N].NodeType = ntReservoir then
    begin
      C.Pen.Color := EquipColor;
      C.Brush.Color := EquipColor;
      Pts[0] := Point(A.X - 9, A.Y - 10);
      Pts[1] := Point(A.X + 9, A.Y - 10);
      Pts[2] := Point(A.X, A.Y + 4);
      C.Polygon(Pts);
      C.Brush.Style := bsClear;
      C.Font.Color := TextColor;
      S := 'Kaynak ' + Nodes[N].ID;
      if HasFireResults and (N = Calc.Source) then
        S := S + '  ' + Fmt(Calc.SourceFlow, 1) + ' L/dk @ ' + Fmt(Calc.SourcePress, 3) + ' bar';
      C.TextOut(A.X + 12, A.Y - 12, S);
      C.Brush.Style := bsSolid;
      continue;
    end;
    I := Nodes[N].Device;
    if I >= 0 then
    begin
      Dev := Devices[I];
      case Dev.Kind of
        dkSprinkler:
          begin
            C.Pen.Color := HeadColor;
            if Dev.Active then C.Brush.Color := HeadColor else C.Brush.Color := BackColor;
            C.Ellipse(A.X - 4, A.Y - 4, A.X + 5, A.Y + 5);
          end;
        dkHydrant:
          begin
            C.Pen.Color := clWhite;
            if Dev.Active then C.Brush.Color := clWhite else C.Brush.Color := BackColor;
            C.Ellipse(A.X - 6, A.Y - 6, A.X + 7, A.Y + 7);
          end;
      else
        C.Pen.Color := EquipColor;
        if Dev.Active then C.Brush.Color := EquipColor else C.Brush.Color := BackColor;
        C.Rectangle(A.X - 7, A.Y - 5, A.X + 8, A.Y + 6);
      end;
      if HasFireResults and Dev.Active and (FColorMode <> icmVelocity) then
        for J := 0 to High(DevRes) do
          if (DevRes[J].Node = N) and DevRes[J].Active then
          begin
            C.Brush.Style := bsClear;
            if DevRes[J].Margin < -1e-4 then C.Font.Color := clRed
            else C.Font.Color := HeadColor;
            if (FScale > 25) or (Dev.Kind <> dkSprinkler) then
              C.TextOut(A.X + 7, A.Y + 3, Fmt(DevRes[J].Flow, 0) + ' L/dk ' +
                Fmt(DevRes[J].Press, 2) + ' bar');
            C.Brush.Style := bsSolid;
            break;
          end;
    end
    else if Length(Nodes[N].Links) <> 2 then
    begin
      C.Pen.Color := DimText;
      C.Brush.Color := DimText;
      C.Ellipse(A.X - 2, A.Y - 2, A.X + 3, A.Y + 3);
    end;
    if FNodeLabels or (N = FSelNode) then
    begin
      C.Brush.Style := bsClear;
      C.Font.Color := DimText;
      C.TextOut(A.X + 6, A.Y - 16, Nodes[N].ID + ' (' + Fmt(Nodes[N].Z, 2) + ')');
      C.Brush.Style := bsSolid;
    end;
    if N = FSelNode then
    begin
      C.Pen.Color := SelColor;
      C.Brush.Style := bsClear;
      C.Ellipse(A.X - 9, A.Y - 9, A.X + 10, A.Y + 10);
      C.Brush.Style := bsSolid;
    end;
  end;

  // Legend, axes and information
  C.Brush.Style := bsClear;
  C.Font.Color := DimText;
  case FColorMode of
    icmService:
      S := 'Renk: hat tipi  (kırmızı sprinkler, turuncu dolap, yeşil hidrant, mavi ana hat)';
    icmVelocity:
      S := 'Renk: su hızı 0 - ' + Fmt(Settings.VelocityLimit, 1) + ' m/s (kırmızı = sınırda)';
  else
    if FPMax > FPMin then
      S := 'Renk: basınç ' + Fmt(FPMin, 2) + ' - ' + Fmt(FPMax, 2) + ' bar (mavi düşük, kırmızı yüksek)'
    else
      S := 'Renk: basınç (hesap yok)';
  end;
  C.TextOut(8, 6, S);
  if not HasFireResults then
    C.TextOut(8, 22, 'Hesap yapılmadı: yalnızca geometri, çaplar ve boylar gösteriliyor.');
  if FInfo <> '' then
  begin
    C.Font.Color := SelColor;
    C.TextOut(70, H - 22, FInfo);
  end;
  AxisTripod;
  C.Brush.Style := bsSolid;
end;

procedure TIsoView.Paint;
begin
  DrawTo(Canvas, ClientWidth, ClientHeight);
end;

function TIsoView.SaveToPng(const FileName: string; W, H: Integer;
  out Msg: string): Boolean;
var
  Png: TPortableNetworkGraphic;
  SaveScale: Double;
begin
  Result := false;
  if W <= 0 then W := Max(ClientWidth, 1600);
  if H <= 0 then H := Max(ClientHeight, 1000);
  SaveScale := FScale;
  Png := TPortableNetworkGraphic.Create;
  try
    Png.SetSize(W, H);
    if (ClientWidth > 0) and (ClientHeight > 0) then
      FScale := FScale * Min(W / ClientWidth, H / ClientHeight);
    DrawTo(Png.Canvas, W, H);
    try
      Png.SaveToFile(FileName);
      Result := true;
      Msg := 'Resim kaydedildi: ' + FileName;
    except
      on E: Exception do Msg := 'Resim kaydedilemedi: ' + E.Message;
    end;
  finally
    FScale := SaveScale;
    Png.Free;
  end;
end;

procedure TIsoView.UpdateInfo;
var
  J: Integer;
begin
  FInfo := '';
  if (FSelLink >= 0) and (FSelLink <= High(Links)) then
    with Links[FSelLink] do
    begin
      FInfo := 'Boru ' + ID + ': ' + LinkSizeLabel(Links[FSelLink]) + ', ' +
        Fmt(Length, 2) + ' m, C ' + Fmt(C, 0);
      if HasFireResults then
        FInfo := FInfo + ', ' + Fmt(Abs(Flow), 1) + ' L/dk, ' + Fmt(Velocity, 2) +
          ' m/s, sürtünme ' + Fmt(Friction, 3) + ' bar';
    end
  else if (FSelNode >= 0) and (FSelNode <= High(Nodes)) then
  begin
    FInfo := 'Düğüm ' + Nodes[FSelNode].ID + ': kot ' + Fmt(Nodes[FSelNode].Z, 2) + ' m';
    if HasFireResults then
      FInfo := FInfo + ', basınç ' + Fmt(Nodes[FSelNode].Press, 3) + ' bar';
    if Nodes[FSelNode].Device >= 0 then
    begin
      FInfo := FInfo + ', ' + DeviceKindLabel(Devices[Nodes[FSelNode].Device].Kind);
      if HasFireResults then
        for J := 0 to High(DevRes) do
          if (DevRes[J].Node = FSelNode) and DevRes[J].Active then
            FInfo := FInfo + ' ' + Fmt(DevRes[J].Flow, 1) + ' L/dk (gerekli ' +
              Fmt(DevRes[J].ReqPress, 3) + ' bar)';
    end;
  end;
end;

procedure TIsoView.PickAt(X, Y: Integer);
var
  L, J, N: Integer;
  A, B: TPoint;
  D, Best, T, Px, Py, Dx, Dy: Double;
begin
  FSelLink := -1;
  FSelNode := -1;
  Best := 8;
  for N := 0 to High(FNodeUV) do
  begin
    A := ToScreen(FNodeUV[N], ClientWidth, ClientHeight);
    D := Hypot(A.X - X, A.Y - Y);
    if D < Best then
    begin
      Best := D;
      FSelNode := N;
    end;
  end;
  if FSelNode < 0 then
  begin
    Best := 6;
    for L := 0 to High(FPaths) do
      for J := 1 to High(FPaths[L]) do
      begin
        A := ToScreen(FPaths[L][J - 1], ClientWidth, ClientHeight);
        B := ToScreen(FPaths[L][J], ClientWidth, ClientHeight);
        Dx := B.X - A.X;
        Dy := B.Y - A.Y;
        if Abs(Dx) + Abs(Dy) < 1 then
          T := 0
        else
          T := EnsureRange(((X - A.X) * Dx + (Y - A.Y) * Dy) / (Dx * Dx + Dy * Dy), 0, 1);
        Px := A.X + T * Dx;
        Py := A.Y + T * Dy;
        D := Hypot(Px - X, Py - Y);
        if D < Best then
        begin
          Best := D;
          FSelLink := L;
        end;
      end;
  end;
  UpdateInfo;
  Invalidate;
  if Assigned(FOnPick) then FOnPick(Self);
end;

procedure TIsoView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  SetFocus;
  if Button = mbLeft then
  begin
    FDrag := true;
    FMoved := false;
    FLast := Point(X, Y);
  end;
end;

procedure TIsoView.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FDrag then
  begin
    if (Abs(X - FLast.X) + Abs(Y - FLast.Y) > 2) or FMoved then
    begin
      FMoved := true;
      FCU := FCU - (X - FLast.X) / FScale;
      FCV := FCV + (Y - FLast.Y) / FScale;
      FLast := Point(X, Y);
      Invalidate;
    end;
  end;
end;

procedure TIsoView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and FDrag then
  begin
    FDrag := false;
    if not FMoved then PickAt(X, Y);
  end;
end;

function TIsoView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
var
  U, V, F: Double;
begin
  Result := true;
  // keep the drawing point under the cursor in place
  U := FCU + (MousePos.X - ClientWidth / 2) / FScale;
  V := FCV - (MousePos.Y - ClientHeight / 2) / FScale;
  if WheelDelta > 0 then F := 1.2 else F := 1 / 1.2;
  FScale := EnsureRange(FScale * F, 1e-3, 1e5);
  FCU := U - (MousePos.X - ClientWidth / 2) / FScale;
  FCV := V + (MousePos.Y - ClientHeight / 2) / FScale;
  Invalidate;
end;

procedure TIsoView.DblClick;
begin
  inherited;
  ZoomToFit;
end;

end.
