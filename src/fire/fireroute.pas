{====================================================================
 Project:      EPANET-UI
 Module:       fireroute
 Description:  builds a fire protection network from a route written
               the way it is walked on site ("50 cm çık, T at, sola 3 m")
 License:      see LICENSE
=====================================================================}

unit fireroute;

{
 The route starts at the source (reservoir KAYNAK) heading east (+X).
 Statements are separated by commas, semicolons, full stops, new lines
 or the words "ve", "sonra", "ardından". Each one may hold:

   a move      "3 m ileri", "50 cm çık", "sola 2,5 m", "2 m in",
               "kuzeye 4 m", "geri 1 m", "+x 3"; left and right turn
               the heading, up and down keep it
   a turn      "sola dön", "sağa dön", "güneye dön" (no distance)
   a branch    "T at", "te", "istavroz": remember this point;
               "T'ye dön" / "dön" goes back to the last one,
               "önceki T'ye dön" to the one before; "(" and ")"
               do the same as a pair
   a size      "DN50", "Ø65", "2\"", "çapsız" (sizing decides);
               the size stays until it is changed
   a material  "HDPE", "çelik", "galvaniz", "Sch40", "Sch10"
   a device    "sprinkler", "K115 upright", "duvar tipi", "dolap",
               "yassı dolap", "köpüklü dolap", "hidrant", "İSAA",
               "çıkış"; "4 adet sprinkler 3 m arayla" places a row
   a valve     "vana", "kelebek vana", "çek valf", "alarm vanası",
               "akış anahtarı" on the pipe just drawn
   a level     "kot 3,5": the start level, or a riser up/down to it
   a pressure  "kaynak 6 bar": check with the available pressure
   a joint     "12'ye bağla": straight pipe to node 12

 A move that ends on an existing node joins it, which closes a loop.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, firetables, firedata;

type
  TRouteNode = record
    ID:      string;
    X, Y, Z: Double;
    Kind:    TDeviceKind;
    K:       Double;
    Style:   string;
  end;

  TRoutePipe = record
    ID:       string;
    N1, N2:   Integer;
    Length:   Double;
    DN:       Integer;     // 0 = left to sizing
    Series:   Integer;
    Fittings: string;
  end;

  TRouteNet = record
    Nodes:      array of TRouteNode;
    Pipes:      array of TRoutePipe;
    StartZ:     Double;
    HasPress:   Boolean;
    Pressure:   Double;    // bar at the source
  end;

function ParseRoute(const Text: string; out Net: TRouteNet; Log: TStrings): Boolean;
function WriteRouteProject(const Net: TRouteNet; const Text, FileName: string;
           out Msg: string): Boolean;
function RouteSummary(const Net: TRouteNet): string;
function RouteHelpText: string;

implementation

uses
  firecalc;

const
  SourceID = 'KAYNAK';
  JoinTol  = 0.005;   // m

type
  TTok = record
    IsNum: Boolean;
    Num:   Double;
    Word:  string;
  end;
  TToks = array of TTok;

  TBranch = record
    Node:   Integer;
    Hx, Hy: Double;
  end;

  TDir = (drNone, drUp, drDown, drFwd, drBack, drLeft, drRight,
          drNorth, drSouth, drEast, drWest);

var
  P: record
    Net:     TRouteNet;
    Cur:     Integer;
    Hx, Hy:  Double;
    DN:      Integer;
    Series:  Integer;
    Stack:   array of TBranch;
    Pending: string;
    LastPipe: Integer;
    Errors:  Integer;
    Log:     TStrings;
  end;

//---------------------------------------------------------------------
//  Text
//---------------------------------------------------------------------

function Fold(const S: string): string;
//
//  Lower case ASCII form of Turkish text.
//
const
  Pairs: array[0..29] of array[0..1] of string = (
    ('ç', 'c'), ('Ç', 'c'), ('ğ', 'g'), ('Ğ', 'g'), ('ı', 'i'), ('İ', 'i'),
    ('ö', 'o'), ('Ö', 'o'), ('ş', 's'), ('Ş', 's'), ('ü', 'u'), ('Ü', 'u'),
    ('â', 'a'), ('Â', 'a'), ('î', 'i'), ('û', 'u'), ('’', ' '), ('‘', ' '),
    ('´', ' '), ('`', ' '), ('''', ' '), ('″', '"'), ('“', '"'), ('”', '"'),
    ('×', 'x'), ('Ø', ' dn '), ('ø', ' dn '), ('⌀', ' dn '), ('°', ' derece '),
    (#9, ' '));
var
  I: Integer;
begin
  Result := S;
  for I := 0 to High(Pairs) do
    Result := StringReplace(Result, Pairs[I][0], Pairs[I][1], [rfReplaceAll]);
  Result := LowerCase(Result);
end;

function IsDigit(C: Char): Boolean; inline;
begin
  Result := C in ['0'..'9'];
end;

function SplitStatements(const Folded: string): TStringList;
var
  I: Integer;
  C: Char;
  Cur, S: string;
  J, K: Integer;

  procedure Flush;
  begin
    if Trim(Cur) <> '' then Result.Add(Trim(Cur));
    Cur := '';
  end;

begin
  Result := TStringList.Create;
  Cur := '';
  for I := 1 to Length(Folded) do
  begin
    C := Folded[I];
    case C of
      ',', '.':
        if (I > 1) and (I < Length(Folded)) and IsDigit(Folded[I - 1])
        and IsDigit(Folded[I + 1]) then
          Cur := Cur + '.'
        else
          Flush;
      ';', #10, #13:
        Flush;
      '(', ')':
        begin
          Flush;
          Result.Add(C);
        end;
    else
      Cur := Cur + C;
    end;
  end;
  Flush;

  // joining words
  I := 0;
  while I < Result.Count do
  begin
    S := ' ' + Result[I] + ' ';
    S := StringReplace(S, ' daha sonra ', ' | ', [rfReplaceAll]);
    S := StringReplace(S, ' ardindan ', ' | ', [rfReplaceAll]);
    S := StringReplace(S, ' sonra ', ' | ', [rfReplaceAll]);
    S := StringReplace(S, ' ve ', ' | ', [rfReplaceAll]);
    if Pos('|', S) = 0 then
    begin
      Inc(I);
      continue;
    end;
    Result.Delete(I);
    J := I;
    while S <> '' do
    begin
      K := Pos('|', S);
      if K = 0 then K := Length(S) + 1;
      if Trim(Copy(S, 1, K - 1)) <> '' then
      begin
        Result.Insert(J, Trim(Copy(S, 1, K - 1)));
        Inc(J);
      end;
      Delete(S, 1, K);
    end;
    I := J;
  end;
end;

function Tokenize(const Statement: string): TToks;
var
  S, W: string;
  I, N: Integer;
  F: TFormatSettings;
const
  Axes: string = 'xyz';

  procedure AddWord(const X: string);
  begin
    if X = '' then exit;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].IsNum := false;
    Result[High(Result)].Word := X;
  end;

  procedure AddNum(const X: string);
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].IsNum := true;
    Result[High(Result)].Num := StrToFloatDef(X, 0, F);
    Result[High(Result)].Word := X;
  end;

begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  SetLength(Result, 0);
  S := ' ' + Statement + ' ';
  S := StringReplace(S, '671-1', ' enbir ', [rfReplaceAll]);
  S := StringReplace(S, '671/1', ' enbir ', [rfReplaceAll]);
  S := StringReplace(S, '671-2', ' eniki ', [rfReplaceAll]);
  S := StringReplace(S, '671/2', ' eniki ', [rfReplaceAll]);
  for I := 0 to 2 do
  begin
    W := Axes[I + 1];
    S := StringReplace(S, ' +' + W + ' ', ' ' + W + 'pos ', [rfReplaceAll]);
    S := StringReplace(S, ' -' + W + ' ', ' ' + W + 'neg ', [rfReplaceAll]);
    S := StringReplace(S, ' ' + W + '+ ', ' ' + W + 'pos ', [rfReplaceAll]);
    S := StringReplace(S, ' ' + W + '- ', ' ' + W + 'neg ', [rfReplaceAll]);
    S := StringReplace(S, ' ' + W + '+', ' ' + W + 'pos ', [rfReplaceAll]);
    S := StringReplace(S, ' ' + W + '-', ' ' + W + 'neg ', [rfReplaceAll]);
  end;
  S := StringReplace(S, '"', ' inc ', [rfReplaceAll]);
  S := StringReplace(S, '/', ' / ', [rfReplaceAll]);
  N := Length(S);
  I := 1;
  while I <= N do
  begin
    if S[I] in ['a'..'z', '_'] then
    begin
      // a word ends where its digits start: dn50, k80
      W := '';
      while (I <= N) and (S[I] in ['a'..'z', '_']) do
      begin
        W := W + S[I];
        Inc(I);
      end;
      AddWord(W);
    end
    else if IsDigit(S[I]) or ((S[I] in ['+', '-']) and (I < N) and IsDigit(S[I + 1])
      and ((I = 1) or (S[I - 1] = ' '))) then
    begin
      W := S[I];
      Inc(I);
      while (I <= N) and (IsDigit(S[I]) or (S[I] = '.')) do
      begin
        W := W + S[I];
        Inc(I);
      end;
      AddNum(W);
    end
    else
    begin
      if not (S[I] in [' ', '-', '+', ':', '=']) then AddWord(S[I]);
      Inc(I);
    end;
  end;
end;

function Starts(const W, Prefix: string): Boolean; inline;
begin
  Result := Copy(W, 1, Length(Prefix)) = Prefix;
end;

function UnitFactor(const W: string; out F: Double): Boolean;
begin
  Result := true;
  if (W = 'm') or (W = 'mt') or Starts(W, 'metre') or (W = 'meter') then F := 1
  else if (W = 'cm') or Starts(W, 'santim') then F := 0.01
  else if (W = 'mm') or Starts(W, 'milim') then F := 0.001
  else Result := false;
end;

function DirOf(const W: string): TDir;
begin
  Result := drNone;
  if Starts(W, 'yukari') or (W = 'cik') or Starts(W, 'cika') or Starts(W, 'cikil')
  or Starts(W, 'cikin') or Starts(W, 'cikip') or Starts(W, 'cikt')
  or Starts(W, 'yuksel') or (W = 'zpos') then
    Result := drUp
  else if Starts(W, 'asagi') or (W = 'in') or (W = 'inin') or Starts(W, 'inil')
  or (W = 'inip') or Starts(W, 'indir') or Starts(W, 'dus') or (W = 'zneg') then
    Result := drDown
  else if Starts(W, 'ileri') or Starts(W, 'duz') or Starts(W, 'devam')
  or Starts(W, 'dumduz') then
    Result := drFwd
  else if W = 'geri' then
    Result := drBack
  else if (W = 'sol') or Starts(W, 'sola') or Starts(W, 'soldan') or Starts(W, 'solda') then
    Result := drLeft
  else if (W = 'sag') or Starts(W, 'saga') or Starts(W, 'sagdan') or Starts(W, 'sagda') then
    Result := drRight
  else if Starts(W, 'kuzey') or (W = 'ypos') then
    Result := drNorth
  else if Starts(W, 'guney') or (W = 'yneg') then
    Result := drSouth
  else if Starts(W, 'dogu') or (W = 'xpos') then
    Result := drEast
  else if Starts(W, 'bati') or (W = 'xneg') then
    Result := drWest;
end;

function InchToDN(V: Double): Integer;
const
  Inch: array[0..12] of Double = (0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10, 12);
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Inch) do
    if Abs(V - Inch[I]) < 0.01 then exit(NominalDN[I]);
end;

function DNFromOD(Series: Integer; OD: Double): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to SizeCount - 1 do
    if Abs(PipeSeries[Series].OD[I] - OD) < 0.6 then exit(NominalDN[I]);
end;

//---------------------------------------------------------------------
//  Building
//---------------------------------------------------------------------

procedure Say(const S: string);
begin
  if P.Log <> nil then P.Log.Add(S);
end;

procedure Fail(N: Integer; const Statement, Why: string);
begin
  Inc(P.Errors);
  Say(Format('HATA %d. ifade "%s": %s', [N, Statement, Why]));
end;

function AddNode(X, Y, Z: Double): Integer;
//
//  A node at the point, or the node already there.
//
var
  I: Integer;
begin
  for I := 0 to High(P.Net.Nodes) do
    if (Abs(P.Net.Nodes[I].X - X) < JoinTol) and (Abs(P.Net.Nodes[I].Y - Y) < JoinTol)
    and (Abs(P.Net.Nodes[I].Z - Z) < JoinTol) then
      exit(I);
  Result := Length(P.Net.Nodes);
  SetLength(P.Net.Nodes, Result + 1);
  P.Net.Nodes[Result].ID := IntToStr(Result);
  P.Net.Nodes[Result].Kind := dkNone;
  P.Net.Nodes[Result].K := 0;
  P.Net.Nodes[Result].Style := '';
  P.Net.Nodes[Result].X := X;
  P.Net.Nodes[Result].Y := Y;
  P.Net.Nodes[Result].Z := Z;
end;

function AddPipe(A, B: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  if A = B then exit;
  for I := 0 to High(P.Net.Pipes) do
    if ((P.Net.Pipes[I].N1 = A) and (P.Net.Pipes[I].N2 = B))
    or ((P.Net.Pipes[I].N1 = B) and (P.Net.Pipes[I].N2 = A)) then
      exit(-2);
  Result := Length(P.Net.Pipes);
  SetLength(P.Net.Pipes, Result + 1);
  with P.Net.Pipes[Result] do
  begin
    ID := IntToStr(Result + 1);
    N1 := A;
    N2 := B;
    Length := Sqrt(Sqr(P.Net.Nodes[B].X - P.Net.Nodes[A].X) +
      Sqr(P.Net.Nodes[B].Y - P.Net.Nodes[A].Y) +
      Sqr(P.Net.Nodes[B].Z - P.Net.Nodes[A].Z));
    DN := P.DN;
    Series := P.Series;
    Fittings := P.Pending;
  end;
  P.Pending := '';
  P.LastPipe := Result;
end;

function OverlapWith(Pp: Integer): Integer;
//
//  Another pipe lying along the same line as pipe Pp and sharing a
//  stretch of it (more than a point), or -1.
//
var
  I: Integer;
  Ax, Ay, Az, Ux, Uy, Uz, Len, T1, T2, Cx, Cy, Cz, Dist: Double;

  procedure Along(Node: Integer; out T, D: Double);
  var
    Wx, Wy, Wz: Double;
  begin
    Wx := P.Net.Nodes[Node].X - Ax;
    Wy := P.Net.Nodes[Node].Y - Ay;
    Wz := P.Net.Nodes[Node].Z - Az;
    T := Wx * Ux + Wy * Uy + Wz * Uz;
    Cx := Wx - T * Ux;
    Cy := Wy - T * Uy;
    Cz := Wz - T * Uz;
    D := Sqrt(Cx * Cx + Cy * Cy + Cz * Cz);
  end;

begin
  Result := -1;
  with P.Net.Pipes[Pp] do
  begin
    Ax := P.Net.Nodes[N1].X; Ay := P.Net.Nodes[N1].Y; Az := P.Net.Nodes[N1].Z;
    Ux := P.Net.Nodes[N2].X - Ax;
    Uy := P.Net.Nodes[N2].Y - Ay;
    Uz := P.Net.Nodes[N2].Z - Az;
  end;
  Len := Sqrt(Ux * Ux + Uy * Uy + Uz * Uz);
  if Len < 1e-9 then exit;
  Ux := Ux / Len; Uy := Uy / Len; Uz := Uz / Len;
  for I := 0 to High(P.Net.Pipes) do
  begin
    if I = Pp then continue;
    Along(P.Net.Pipes[I].N1, T1, Dist);
    if Dist > JoinTol then continue;
    Along(P.Net.Pipes[I].N2, T2, Dist);
    if Dist > JoinTol then continue;
    // both ends on the line: do the stretches share more than a point?
    if Min(Len, Max(T1, T2)) - Max(0.0, Min(T1, T2)) > JoinTol then
      exit(I);
  end;
end;

function StepTo(N: Integer; const St: string; Dx, Dy, Dz: Double): Integer;
//
//  Walk from the current node; returns the new pipe (or -1).
//
var
  Nd, Pp, Ov: Integer;
  Joined: Boolean;
  Count: Integer;
begin
  Result := -1;
  if Abs(Dx) + Abs(Dy) + Abs(Dz) < 1e-6 then
  begin
    Fail(N, St, 'sıfır uzunlukta hareket');
    exit;
  end;
  Count := Length(P.Net.Nodes);
  Nd := AddNode(P.Net.Nodes[P.Cur].X + Dx, P.Net.Nodes[P.Cur].Y + Dy,
    P.Net.Nodes[P.Cur].Z + Dz);
  Joined := Nd < Count;
  Pp := AddPipe(P.Cur, Nd);
  if Pp = -2 then
  begin
    Fail(N, St, 'bu iki nokta arasında zaten boru var');
    exit;
  end;
  if Joined then
    Say(Format('  %d. ifade: hat %s düğümüne ulaştı, döngü kapandı.',
      [N, P.Net.Nodes[Nd].ID]));
  Ov := OverlapWith(Pp);
  if Ov >= 0 then
    Say(Format('  UYARI %d. ifade: boru %s, boru %s ile aynı doğru üzerinde üst üste ' +
      'biniyor; hat iki kez çizilmiş olabilir.', [N, P.Net.Pipes[Pp].ID,
      P.Net.Pipes[Ov].ID]));
  P.Cur := Nd;
  Result := Pp;
end;

procedure Turn(D: TDir);
var
  T: Double;
begin
  case D of
    drLeft:  begin T := P.Hx; P.Hx := -P.Hy; P.Hy := T; end;
    drRight: begin T := P.Hx; P.Hx := P.Hy; P.Hy := -T; end;
    drBack:  begin P.Hx := -P.Hx; P.Hy := -P.Hy; end;
    drNorth: begin P.Hx := 0; P.Hy := 1; end;
    drSouth: begin P.Hx := 0; P.Hy := -1; end;
    drEast:  begin P.Hx := 1; P.Hy := 0; end;
    drWest:  begin P.Hx := -1; P.Hy := 0; end;
  end;
end;

procedure Walk(N: Integer; const St: string; D: TDir; Dist: Double; var FirstPipe: Integer);
var
  Pp: Integer;
begin
  case D of
    drUp:   Pp := StepTo(N, St, 0, 0, Dist);
    drDown: Pp := StepTo(N, St, 0, 0, -Dist);
  else
    if D <> drFwd then Turn(D);
    Pp := StepTo(N, St, P.Hx * Dist, P.Hy * Dist, 0);
  end;
  if (FirstPipe < 0) and (Pp >= 0) then FirstPipe := Pp;
end;

procedure PlaceDevice(N: Integer; const St: string; Kind: TDeviceKind;
  K: Double; const Style: string);
begin
  if P.Cur = 0 then
  begin
    Fail(N, St, 'kaynağa cihaz konamaz; önce bir boru çizin');
    exit;
  end;
  P.Net.Nodes[P.Cur].Kind := Kind;
  P.Net.Nodes[P.Cur].K := K;
  P.Net.Nodes[P.Cur].Style := Style;
end;

procedure AddFitting(var F: string; const Code: string);
begin
  if F <> '' then F := F + ',';
  F := F + Code;
end;

procedure DoStatement(N: Integer; const St: string);
var
  T: TToks;
  I, J, Count, NewDN, Target, FirstPipe: Integer;
  W, Prev, Next, Style, Fits, Connect: string;
  F, V, Dist, Spacing, Kot, Press, K, Angle: Double;
  HasDist, HasKot, HasPress, HasDN, IsReturn, IsPrev, IsBranch, Foam,
    Cabinet, Understood, HasSpacingWord, HasConnect: Boolean;
  Dir, WalkDir: TDir;
  Kind: TDeviceKind;
  NewSeries: Integer;
begin
  if St = '(' then
  begin
    SetLength(P.Stack, Length(P.Stack) + 1);
    P.Stack[High(P.Stack)].Node := P.Cur;
    P.Stack[High(P.Stack)].Hx := P.Hx;
    P.Stack[High(P.Stack)].Hy := P.Hy;
    exit;
  end;
  if St = ')' then
  begin
    if Length(P.Stack) = 0 then
    begin
      Fail(N, St, 'kapanan parantezin açılanı yok');
      exit;
    end;
    P.Cur := P.Stack[High(P.Stack)].Node;
    P.Hx := P.Stack[High(P.Stack)].Hx;
    P.Hy := P.Stack[High(P.Stack)].Hy;
    SetLength(P.Stack, Length(P.Stack) - 1);
    exit;
  end;

  T := Tokenize(St);
  Dist := 0; Spacing := 0; Kot := 0; Press := 0; K := 0; Angle := 0;
  Count := 0; NewDN := -1; NewSeries := -1; Target := -1;
  HasDist := false; HasKot := false; HasPress := false; HasDN := false;
  IsReturn := false; IsPrev := false; IsBranch := false; Foam := false;
  Cabinet := false; Understood := false; HasSpacingWord := false;
  HasConnect := false;
  Dir := drNone;
  Kind := dkNone;
  Style := '';
  Fits := '';
  Connect := '';

  for I := 0 to High(T) do
    if not T[I].IsNum then
    begin
      W := T[I].Word;
      if Starts(W, 'ara') or (W = 'her') or (W = 'bir') and (I > 0)
        and (T[I - 1].Word = 'de') then
        HasSpacingWord := true;
      if Starts(W, 'bagla') or Starts(W, 'baglan') then HasConnect := true;
    end;

  I := 0;
  while I <= High(T) do
  begin
    if I > 0 then Prev := T[I - 1].Word else Prev := '';
    if I < High(T) then Next := T[I + 1].Word else Next := '';
    if T[I].IsNum then
    begin
      V := T[I].Num;
      Understood := true;
      if (Prev = 'dn') or (Prev = 'cap') or (Prev = 'capi') then
      begin
        NewDN := Round(V);
        if SizeIndex(NewDN) < 0 then
        begin
          if InchToDN(V) > 0 then NewDN := InchToDN(V)
          else Fail(N, St, Format('DN%s listede yok', [T[I].Word]));
        end;
        HasDN := true;
      end
      else if (Prev = 'od') or (Prev = 'd') then
      begin
        NewSeries := SeriesCount - 1;
        NewDN := DNFromOD(NewSeries, V);
        if NewDN = 0 then Fail(N, St, Format('dış çap %s listede yok', [T[I].Word]));
        HasDN := true;
      end
      else if (Prev = 'pe') or (Prev = 'sch') or (Prev = 'sdr') or (Prev = 'pn') then
      begin
        if (Prev = 'sch') and (Round(V) = 40) then NewSeries := 1
        else if (Prev = 'sch') and (Round(V) = 10) then NewSeries := 2
        else if Prev = 'pe' then NewSeries := SeriesCount - 1;
      end
      else if Prev = 'k' then
        K := V
      else if Starts(Prev, 'kot') then
      begin
        Kot := V;
        HasKot := true;
        if UnitFactor(Next, F) then
        begin
          Kot := V * F;
          Inc(I);
        end;
      end
      else if (Next = 'inc') or Starts(Next, 'inch') or (Next = 'pus')
      or Starts(Next, 'parmak') then
      begin
        NewDN := InchToDN(V);
        if NewDN = 0 then Fail(N, St, Format('%s inç listede yok', [T[I].Word]));
        HasDN := true;
        Inc(I);
      end
      else if Next = 'bar' then
      begin
        Press := V;
        HasPress := true;
        Inc(I);
      end
      else if (Next = 'adet') or (Next = 'tane') or (Next = 'x') or (Next = 'ad') then
      begin
        Count := Round(V);
        Inc(I);
      end
      else if Starts(Next, 'derece') then
      begin
        Angle := V;
        Inc(I);
      end
      else if HasConnect and not UnitFactor(Next, F) then
        Connect := T[I].Word
      else
      begin
        F := 1;
        if UnitFactor(Next, F) then Inc(I);
        V := V * F;
        // "3 m arayla", "her 3 m'de"
        if (Prev = 'her') or ((I < High(T)) and (Starts(T[I + 1].Word, 'ara')
          or ((T[I + 1].Word = 'de') or (T[I + 1].Word = 'da')))) then
          Spacing := V
        else if HasDist and HasSpacingWord and (Spacing = 0) then
          Spacing := V
        else
        begin
          if HasDist then Fail(N, St, 'bir ifadede iki uzunluk var; ayırın');
          Dist := V;
          HasDist := true;
        end;
      end;
    end
    else
    begin
      W := T[I].Word;
      if DirOf(W) <> drNone then
      begin
        Dir := DirOf(W);
        Understood := true;
      end
      else if Starts(W, 'don') then
      begin
        IsReturn := true;
        Understood := true;
      end
      else if Starts(W, 'onceki') then
      begin
        IsPrev := true;
        Understood := true;
      end
      else if (W = 't') or (W = 'te') or (W = 'tee') or (W = 'tes') or Starts(W, 'brans')
      or (W = 'dal') or Starts(W, 'istavroz') or (W = 'hac') or Starts(W, 'capraz') then
      begin
        IsBranch := true;
        Understood := true;
      end
      else if Starts(W, 'sprink') or (W = 'spr') or Starts(W, 'yagmurla')
      or Starts(W, 'baslik') then
      begin
        Kind := dkSprinkler;
        Understood := true;
      end
      else if (W = 'pendent') or Starts(W, 'sarkik') then
      begin
        Style := 'pendent'; Understood := true;
        if Kind = dkNone then Kind := dkSprinkler;
      end
      else if (W = 'upright') or (W = 'dik') then
      begin
        Style := 'upright'; Understood := true;
        if Kind = dkNone then Kind := dkSprinkler;
      end
      else if Starts(W, 'duvar') or (W = 'sidewall') or Starts(W, 'yatay') then
      begin
        Style := 'sidewall'; Understood := true;
        if Kind = dkNone then Kind := dkSprinkler;
      end
      else if (W = 'raf') or Starts(W, 'rafarasi') or (W = 'inrack') then
      begin
        Style := 'inrack'; Understood := true;
        if Kind = dkNone then Kind := dkSprinkler;
      end
      else if Starts(W, 'kopuk') then
      begin
        Foam := true; Understood := true;
      end
      else if Starts(W, 'dolab') or Starts(W, 'dolap') or (W = 'yd') then
      begin
        Cabinet := true; Understood := true;
      end
      else if Starts(W, 'yassi') or (W = 'eniki') then
      begin
        Kind := dkCabinet2; Understood := true;
      end
      else if (W = 'enbir') or Starts(W, 'makara') or Starts(W, 'kangal') then
      begin
        Kind := dkCabinet1; Understood := true;
      end
      else if Starts(W, 'hidrant') then
      begin
        Kind := dkHydrant; Understood := true;
      end
      else if (W = 'isaa') or Starts(W, 'itfaiye') then
      begin
        Kind := dkLanding; Understood := true;
      end
      else if Starts(W, 'cikis') or (W = 'outlet') then
      begin
        Kind := dkOutlet; Understood := true;
      end
      else if Starts(W, 'kelebek') then
      begin
        AddFitting(Fits, 'BV'); Understood := true;
      end
      else if Starts(W, 'cekvalf') or ((W = 'cek') and Starts(Next, 'valf')) then
      begin
        AddFitting(Fits, 'CV'); Understood := true;
      end
      else if Starts(W, 'alarm') then
      begin
        AddFitting(Fits, 'AV'); Understood := true;
      end
      else if (Starts(W, 'akis') and (Starts(Next, 'anahtar') or Starts(Next, 'salter')))
      or (W = 'flow') then
      begin
        AddFitting(Fits, 'FS'); Understood := true;
      end
      else if Starts(W, 'vana') or Starts(W, 'surgulu') then
      begin
        // "kelebek vana", "alarm vanası" are already counted
        if (Pos('BV', Fits) = 0) and (Pos('AV', Fits) = 0) then AddFitting(Fits, 'GV');
        Understood := true;
      end
      else if (W = 'hdpe') or (W = 'pe') or Starts(W, 'polietilen') then
      begin
        NewSeries := SeriesCount - 1; Understood := true;
      end
      else if Starts(W, 'celik') or (W = 'siyah') then
      begin
        NewSeries := Settings.Series;
        if PipeSeries[NewSeries].Plastic then NewSeries := 0;
        Understood := true;
      end
      else if Starts(W, 'galvaniz') then
      begin
        NewSeries := 3; Understood := true;
      end
      else if W = 'sch' then
        Understood := true
      else if Starts(W, 'capsiz') or Starts(W, 'otomatik') then
      begin
        NewDN := 0; HasDN := true; Understood := true;
      end
      else if Starts(W, 'dirsek') then
      begin
        Say(Format('  %d. ifade: dirsekler yön değişiminden kendiliğinden bulunur.', [N]));
        Understood := true;
      end
      else if Starts(W, 'kaynak') or Starts(W, 'pompa') or Starts(W, 'basla') then
        Understood := true;
    end;
    Inc(I);
  end;

  if Foam then Kind := dkFoamCabinet
  else if Cabinet and not (Kind in [dkCabinet1, dkCabinet2]) then Kind := dkCabinet1;
  if (Kind = dkSprinkler) and (K = 0) then K := Settings.K;
  if (Kind = dkSprinkler) and (Style = '') then Style := 'pendent';

  if not Understood then
  begin
    Fail(N, St, 'anlaşılamadı');
    exit;
  end;
  if Angle <> 0 then
    Say(Format('  %d. ifade: açılı dönüşler (%s°) desteklenmiyor; 90° kullanıldı.',
      [N, FloatToStr(Angle)]));

  // 1 "sola dön" is a turn, "T'ye dön" / "geri dön" a return
  if IsReturn and (Dir in [drLeft, drRight, drNorth, drSouth, drEast, drWest])
  and not IsBranch and not IsPrev then
  begin
    IsReturn := false;
    if not HasDist then
    begin
      Turn(Dir);
      Dir := drNone;
    end;
  end;
  if IsReturn or IsPrev or ((Dir = drBack) and not HasDist) then
  begin
    if IsPrev and (Length(P.Stack) > 0) then SetLength(P.Stack, Length(P.Stack) - 1);
    if Length(P.Stack) = 0 then
    begin
      Fail(N, St, 'dönülecek bir T (dal noktası) yok');
      exit;
    end;
    P.Cur := P.Stack[High(P.Stack)].Node;
    P.Hx := P.Stack[High(P.Stack)].Hx;
    P.Hy := P.Stack[High(P.Stack)].Hy;
    IsBranch := false;
    if (Dir = drBack) and not HasDist then Dir := drNone;
  end;

  // 2 sticky size and material
  if HasDN then P.DN := Max(NewDN, 0);
  if NewSeries >= 0 then P.Series := NewSeries;

  // 3 source pressure
  if HasPress then
  begin
    P.Net.HasPress := true;
    P.Net.Pressure := Press;
  end;

  // 4 level
  FirstPipe := -1;
  if HasKot then
  begin
    if Length(P.Net.Pipes) = 0 then
    begin
      P.Net.StartZ := Kot;
      P.Net.Nodes[P.Cur].Z := Kot;
    end
    else if Abs(Kot - P.Net.Nodes[P.Cur].Z) > 1e-6 then
    begin
      J := StepTo(N, St, 0, 0, Kot - P.Net.Nodes[P.Cur].Z);
      if FirstPipe < 0 then FirstPipe := J;
    end;
  end;

  // 5 moves, a row of devices
  if (Dir <> drNone) and not HasDist and (Count = 0) then
  begin
    if Dir in [drUp, drDown] then
    begin
      if not HasKot then
      begin
        Fail(N, St, 'yukarı/aşağı için bir uzunluk gerekli');
        exit;
      end;
    end
    else
      Turn(Dir);
  end
  else if HasDist then
  begin
    if Dir = drNone then Dir := drFwd;
    Walk(N, St, Dir, Dist, FirstPipe);
  end;
  if (Count > 0) and (Kind <> dkNone) then
  begin
    if Spacing <= 0 then
    begin
      Fail(N, St, Format('%d cihaz için aralık gerekli ("3 m arayla")', [Count]));
      exit;
    end;
    PlaceDevice(N, St, Kind, K, Style);
    // a move of this statement has turned the heading already
    if HasDist or (Dir = drNone) then WalkDir := drFwd
    else if Dir in [drUp, drDown] then WalkDir := Dir
    else
    begin
      Turn(Dir);
      WalkDir := drFwd;
    end;
    for J := 2 to Count do
    begin
      Walk(N, St, WalkDir, Spacing, FirstPipe);
      PlaceDevice(N, St, Kind, K, Style);
    end;
    Kind := dkNone;
  end
  else if (Count > 0) and (Kind = dkNone) then
    Fail(N, St, 'adet verildi ama cihaz yok');

  // 6 valves on the pipe of this statement, or the last one
  if Fits <> '' then
  begin
    if FirstPipe >= 0 then AddFitting(P.Net.Pipes[FirstPipe].Fittings, Fits)
    else if P.LastPipe >= 0 then AddFitting(P.Net.Pipes[P.LastPipe].Fittings, Fits)
    else AddFitting(P.Pending, Fits);
  end;

  // 7 a single device
  if Kind <> dkNone then PlaceDevice(N, St, Kind, K, Style);

  // 8 branch point
  if IsBranch then
  begin
    SetLength(P.Stack, Length(P.Stack) + 1);
    P.Stack[High(P.Stack)].Node := P.Cur;
    P.Stack[High(P.Stack)].Hx := P.Hx;
    P.Stack[High(P.Stack)].Hy := P.Hy;
  end;

  // 9 straight joint to a node
  if Connect <> '' then
  begin
    Target := -1;
    for J := 0 to High(P.Net.Nodes) do
      if SameText(P.Net.Nodes[J].ID, Connect) then Target := J;
    if Target < 0 then
      Fail(N, St, 'bağlanacak düğüm ' + Connect + ' yok')
    else if AddPipe(P.Cur, Target) = -2 then
      Fail(N, St, 'bu iki düğüm zaten bağlı')
    else
    begin
      Say(Format('  %d. ifade: %s düğümüne bağlandı (döngü).', [N, Connect]));
      P.Cur := Target;
    end;
  end;
end;

function ParseRoute(const Text: string; out Net: TRouteNet; Log: TStrings): Boolean;
var
  List: TStringList;
  I: Integer;
begin
  P.Net := Default(TRouteNet);
  SetLength(P.Net.Nodes, 1);
  with P.Net.Nodes[0] do
  begin
    ID := SourceID;
    X := 0; Y := 0; Z := 0;
    Kind := dkNone;
    K := 0;
    Style := '';
  end;
  P.Cur := 0;
  P.Hx := 1;
  P.Hy := 0;
  P.DN := 0;
  P.Series := Settings.Series;
  SetLength(P.Stack, 0);
  P.Pending := '';
  P.LastPipe := -1;
  P.Errors := 0;
  P.Log := Log;
  List := SplitStatements(Fold(Text));
  try
    for I := 0 to List.Count - 1 do
      DoStatement(I + 1, List[I]);
    if List.Count = 0 then
    begin
      Inc(P.Errors);
      Say('HATA: hat tarifi boş.');
    end;
  finally
    List.Free;
  end;
  if (P.Errors = 0) and (Length(P.Net.Pipes) = 0) then
  begin
    Inc(P.Errors);
    Say('HATA: tarifte hiç boru yok.');
  end;
  if P.Pending <> '' then
    Say('  Uyarı: son vana/armatür bir boruya bağlanmadı: ' + P.Pending);
  Net := P.Net;
  Result := P.Errors = 0;
end;

function RouteSummary(const Net: TRouteNet): string;
var
  I, NS, NC, NH, NO: Integer;
  L, ZMin, ZMax: Double;
begin
  L := 0;
  for I := 0 to High(Net.Pipes) do L := L + Net.Pipes[I].Length;
  NS := 0; NC := 0; NH := 0; NO := 0;
  ZMin := MaxDouble; ZMax := -MaxDouble;
  for I := 0 to High(Net.Nodes) do
  begin
    case Net.Nodes[I].Kind of
      dkSprinkler: Inc(NS);
      dkCabinet1, dkCabinet2, dkFoamCabinet, dkLanding: Inc(NC);
      dkHydrant: Inc(NH);
      dkOutlet: Inc(NO);
    end;
    ZMin := Min(ZMin, Net.Nodes[I].Z);
    ZMax := Max(ZMax, Net.Nodes[I].Z);
  end;
  Result := Format('%d düğüm, %d boru, toplam %.2f m boru; %d sprinkler, %d dolap/İSAA, ' +
    '%d hidrant, %d çıkış; kot %.2f … %.2f m', [Length(Net.Nodes), Length(Net.Pipes), L,
    NS, NC, NH, NO, ZMin, ZMax]);
  if Net.HasPress then
    Result := Result + Format('; kaynakta %.2f bar', [Net.Pressure]);
end;

//---------------------------------------------------------------------
//  Writing the project
//---------------------------------------------------------------------

function Num(V: Double; Dec: Integer = 3): string;
var
  F: TFormatSettings;
begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  Result := FloatToStrF(V, ffFixed, 15, Dec, F);
end;

function WriteRouteProject(const Net: TRouteNet; const Text, FileName: string;
  out Msg: string): Boolean;
const
  Cos30 = 0.86602540378;
var
  S: TStringList;
  I, Ser, Idx, DN: Integer;
  U, V, Head: Double;
  D: TFireDevice;
  Pp: TFirePipe;
  Keep: TFireSettings;
begin
  Result := false;
  Msg := '';
  if Length(Net.Pipes) = 0 then
  begin
    Msg := 'Tarifte boru yok.';
    exit;
  end;
  S := TStringList.Create;
  try
    S.Add('[TITLE]');
    S.Add('Yangin tesisati - hat tarifinden olusturuldu ' +
      FormatDateTime('dd.mm.yyyy hh:nn', Now));
    S.Add('');
    S.Add('[JUNCTIONS]');
    S.Add(';ID              Elev        Demand');
    for I := 1 to High(Net.Nodes) do
      S.Add(Format(' %-16s %-11s 0', [Net.Nodes[I].ID, Num(Net.Nodes[I].Z)]));
    S.Add('');
    S.Add('[RESERVOIRS]');
    S.Add(';ID              Head');
    if Net.HasPress then Head := Net.StartZ + Net.Pressure / BarPerM
    else Head := Net.StartZ + 50;
    S.Add(Format(' %-16s %s', [SourceID, Num(Head)]));
    S.Add('');
    S.Add('[PIPES]');
    S.Add(';ID              Node1            Node2            Length      Diameter    Roughness   MinorLoss   Status');
    for I := 0 to High(Net.Pipes) do
    begin
      Ser := Net.Pipes[I].Series;
      DN := Net.Pipes[I].DN;
      if DN <= 0 then DN := Settings.MinDN;
      Idx := SizeIndex(DN);
      if Idx < 0 then Idx := 1;
      S.Add(Format(' %-16s %-16s %-16s %-11s %-11s %-11s 0           Open',
        [Net.Pipes[I].ID, Net.Nodes[Net.Pipes[I].N1].ID, Net.Nodes[Net.Pipes[I].N2].ID,
         Num(Net.Pipes[I].Length), Num(PipeSeries[Ser].ID[Idx], 2),
         Num(PipeSeries[Ser].C, 0)]));
    end;
    S.Add('');
    S.Add('[TIMES]');
    S.Add(' Duration           0');
    S.Add('');
    S.Add('[REPORT]');
    S.Add(' Status             No');
    S.Add(' Summary            No');
    S.Add('');
    S.Add('[OPTIONS]');
    S.Add(' Units              LPM');
    S.Add(' Pressure           BAR');
    S.Add(' Headloss           H-W');
    S.Add(' Specific Gravity   1.0');
    S.Add(' Viscosity          1.0');
    S.Add(' Trials             1000');
    S.Add(' Accuracy           0.000001');
    S.Add(' Unbalanced         Continue 10');
    S.Add(' Demand Model       DDA');
    S.Add('');
    S.Add('[COORDINATES]');
    S.Add(';Node             X-Coord           Y-Coord');
    S.Add(';(isometric view of the route; true positions are in the .yangin.json file)');
    for I := 0 to High(Net.Nodes) do
    begin
      U := (Net.Nodes[I].X - Net.Nodes[I].Y) * Cos30;
      V := (Net.Nodes[I].X + Net.Nodes[I].Y) * 0.5 + Net.Nodes[I].Z;
      S.Add(Format(' %-16s %-17s %s', [Net.Nodes[I].ID, Num(U), Num(V)]));
    end;
    S.Add('');
    S.Add('[END]');
    try
      S.SaveToFile(FileName);
    except
      on E: Exception do
      begin
        Msg := 'Dosya yazılamadı: ' + E.Message;
        exit;
      end;
    end;
  finally
    S.Free;
  end;

  // The fire data of the new project
  Keep := Settings;
  firedata.Reset;
  Settings := Keep;
  Settings.SourceID := SourceID;
  Settings.UseSourceElev := true;
  Settings.SourceElev := Net.StartZ;
  if Net.HasPress then
  begin
    Settings.Mode := cmAvailable;
    Settings.AvailPressure := Net.Pressure;
  end
  else
    Settings.Mode := cmRequired;
  for I := 1 to High(Net.Nodes) do
    if Net.Nodes[I].Kind <> dkNone then
    begin
      D := NewDevice(Net.Nodes[I].ID, Net.Nodes[I].Kind);
      if (Net.Nodes[I].Kind = dkSprinkler) and (Net.Nodes[I].K > 0) then
        D.K := Net.Nodes[I].K;
      if Net.Nodes[I].Style <> '' then D.Style := Net.Nodes[I].Style;
      SetDevice(D);
    end;
  for I := 0 to High(Net.Pipes) do
  begin
    Pp.LinkID := Net.Pipes[I].ID;
    if Net.Pipes[I].DN > 0 then
    begin
      Pp.DN := Net.Pipes[I].DN;
      Pp.Locked := true;
    end
    else
    begin
      Pp.DN := Settings.MinDN;
      Pp.Locked := false;
    end;
    if Net.Pipes[I].Series <> Settings.Series then Pp.Series := Net.Pipes[I].Series
    else Pp.Series := -1;
    Pp.Fittings := Net.Pipes[I].Fittings;
    SetPipe(Pp);
  end;
  SetLength(NodePos, Length(Net.Nodes));
  for I := 0 to High(Net.Nodes) do
  begin
    NodePos[I].NodeID := Net.Nodes[I].ID;
    NodePos[I].X := Net.Nodes[I].X;
    NodePos[I].Y := Net.Nodes[I].Y;
  end;
  RouteText := Text;
  IsLoaded := true;
  if not SaveFor(FileName) then
  begin
    Msg := 'Yangın verisi yazılamadı: ' + SidecarName(FileName);
    exit;
  end;
  firecalc.ClearResults;
  Result := true;
  Msg := 'Ağ oluşturuldu: ' + FileName;
end;

function RouteHelpText: string;
begin
  Result :=
    'Hat tarifi kaynaktan (KAYNAK) başlar, ilk yön doğu (+X). İfadeleri virgül, ' +
    'noktalı virgül, nokta, yeni satır ya da "ve / sonra" ile ayırın.' + LineEnding +
    '  Hareket : 3 m ileri | 50 cm çık | 2 m in | sola 2,5 m | sağa 4 m | geri 1 m | ' +
    'kuzeye 6 m | +x 3' + LineEnding +
    '  Dönüş   : sola dön | sağa dön | güneye dön  (uzunluk yoksa yalnız yön değişir)' + LineEnding +
    '  Dal     : T at  ->  ...  ->  T''ye dön (son T) | önceki T''ye dön | ( ... ) parantez' + LineEnding +
    '  Çap     : DN50 | Ø65 | 2" | çapsız (çap tayini belirler); malzeme: HDPE, çelik, ' +
    'galvaniz, Sch40, Sch10' + LineEnding +
    '  Cihaz   : sprinkler | K115 upright | duvar tipi | dolap | yassı dolap | ' +
    'köpüklü dolap | hidrant | İSAA | çıkış' + LineEnding +
    '  Sıra    : 4 adet sprinkler 3 m arayla  (ilki bulunduğunuz noktada)' + LineEnding +
    '  Armatür : vana | kelebek vana | çek valf | alarm vanası | akış anahtarı ' +
    '(son çizilen boruya)' + LineEnding +
    '  Kot     : kot 3,5 (başta: başlangıç kotu; sonra: o kota düşey boru)' + LineEnding +
    '  Kaynak  : kaynak 6 bar (mevcut basınçla kontrol; yoksa gerekli basınç aranır)' + LineEnding +
    '  Döngü   : bir noktaya yeniden varan hat o düğüme bağlanır; "12''ye bağla" düz boru çeker' + LineEnding +
    LineEnding +
    'Örnek: DN100, 2 m ileri, alarm vanası, 3 m çık, T at, DN50 sola 1,5 m, ' +
    '4 adet sprinkler 3 m arayla, T''ye dön, sağa 1,5 m, 4 adet sprinkler 3 m arayla';
end;

end.
