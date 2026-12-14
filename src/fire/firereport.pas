{====================================================================
 Project:      EPANET-UI
 Module:       firereport
 Description:  hydraulic report (FHC style blocks), bill of quantities
               and Excel export of the fire protection tool
 License:      see LICENSE
=====================================================================}

unit firereport;

{
 The report follows the four blocks of the design brief:
   1  project data and the source duty point,
   2  operating sprinklers, cabinets and hydrants,
   3  hydraulically significant pipes,
   4  cabinet / hydrant table, pump, tank and foam summary,
 and is written with decimal commas, as Turkish drawings are.

 The bill of quantities is taken from the network itself: pipe
 lengths by series and size (plus a waste allowance), elbows, tees,
 crosses, reducers and caps found from the pipe directions at each
 node, the devices, the valves, and the pump set, tank and foam
 quantities of the last calculation.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, firetables, firedata, firecalc;

type
  TBoqRow = record
    Group:    string;
    Item:     string;
    Size:     string;
    Unit_:    string;
    Qty:      Double;
    Decimals: Integer;
    Note:     string;
  end;
  TBoqRows = array of TBoqRow;

function ReportText: string;
function BuildBoq: TBoqRows;
function BoqText(const Rows: TBoqRows): string;
function ExportXlsx(const FileName: string; out Msg: string): Boolean;
function ExportReportText(const FileName: string; out Msg: string): Boolean;
function Fmt(V: Double; Dec: Integer): string;
function ProjectName: string;

implementation

uses
  Math, LazUTF8, firexlsx, project, epanet2;

function StrIf(Cond: Boolean; const A, B: string): string;
begin
  if Cond then Result := A else Result := B;
end;

var
  TR: TFormatSettings;

function Fmt(V: Double; Dec: Integer): string;
begin
  if IsNan(V) or IsInfinite(V) then exit('-');
  Result := FloatToStrF(V, ffFixed, 15, Dec, TR);
end;

function Signed(V: Double; Dec: Integer): string;
begin
  Result := Fmt(V, Dec);
  if V >= 0 then Result := '+' + Result;
end;

function PadL(const S: string; W: Integer): string;
var
  N: Integer;
begin
  N := UTF8Length(S);
  if N >= W then Result := S else Result := StringOfChar(' ', W - N) + S;
end;

function PadR(const S: string; W: Integer): string;
var
  N: Integer;
begin
  N := UTF8Length(S);
  if N >= W then Result := S else Result := S + StringOfChar(' ', W - N);
end;

function Line(const Cells: array of string; const W: array of Integer;
  const Left: array of Boolean): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Cells) do
  begin
    if Left[I] then Result := Result + ' ' + PadR(Cells[I], W[I])
    else Result := Result + ' ' + PadL(Cells[I], W[I]);
  end;
  Result := TrimRight(Result);
end;

function Field(const Name, Value: string): string;
const
  Width = 38;
var
  N: Integer;
begin
  N := UTF8Length(Name);
  if N < Width then
    Result := '  ' + Name + ' ' + StringOfChar('.', Width - N - 1) + ': ' + Value
  else
    Result := '  ' + Name + ': ' + Value;
end;

function ProjectName: string;
begin
  if project.InpFile <> '' then
    Result := ChangeFileExt(ExtractFileName(project.InpFile), '')
  else
    Result := '(kaydedilmemiş proje)';
end;

function ModeText: string;
begin
  if Calc.Mode = cmRequired then
    Result := 'Gerekli kaynak basıncı (en kritik cihaz tam sınırında)'
  else
    Result := 'Mevcut kaynakla kontrol (kaynak modeldeki gibi)';
end;

function FittingSourceText: string;
begin
  if Settings.Standard = stdEN then
    Result := 'TS EN 12845 Tablo 22'
  else
    Result := 'NFPA 13 eşdeğer boru boyu tablosu';
  Result := Result + ', (C/120)^1,85 ile düzeltilmiş';
  if Settings.AutoFittings then
    Result := Result + '; dirsek/te geometriden + elle girilenler'
  else
    Result := Result + '; yalnız elle girilenler';
end;

function FrictionText: string;
begin
  if Settings.FhcFormula then
    Result := 'Hazen-Williams, p = 6,05·10⁵·Q^1,85 / (C^1,85·d^4,87) bar/m (FHC formülü)'
  else
    Result := 'Hazen-Williams, EPANET formu (üsler 1,852 ve 4,871)';
end;

function CombinedFittings(const L: TFLink): string;
var
  F: TFitCount;
  K: TFittingKind;
begin
  for K := Low(TFittingKind) to High(TFittingKind) do
    F[K] := L.Auto[K] + L.Manual[K];
  Result := FittingText(F);
  if Result = '' then Result := '-';
end;

function LinkTypeText(const L: TFLink): string;
begin
  case L.LinkType of
    ltPump:  Result := 'Pompa';
    ltValve: Result := 'Vana';
  else
    Result := PipeSeries[L.Series].Short;
  end;
end;

function CriticalNodesText: string;
var
  Order: array of Integer;
  M: array of Double;
  I, J, N, K: Integer;
begin
  Result := '';
  N := 0;
  SetLength(Order, Length(DevRes));
  SetLength(M, Length(DevRes));
  for I := 0 to High(DevRes) do
    if DevRes[I].Active then
    begin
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
  for K := 0 to Min(N, 4) - 1 do
  begin
    if Result <> '' then Result := Result + ', ';
    Result := Result + Nodes[DevRes[Order[K]].Node].ID + ' (' +
      Signed(DevRes[Order[K]].Margin, 3) + ' bar)';
  end;
  if Result = '' then Result := '-';
end;

function DeviceKLabel(const R: TFDevRes): string;
begin
  if R.KEff > 0 then
    Result := Fmt(Devices[R.Dev].K, 1)
  else
    Result := 'sabit';
end;

//---------------------------------------------------------------------
//  Report
//---------------------------------------------------------------------

function ReportText: string;
const
  Rule = '====================================================================================================';
  Thin = '----------------------------------------------------------------------------------------------------';
var
  S: TStringList;
  H: THazard;
  I, N, L, Up, Dn, Cnt: Integer;
  R: TFDevRes;
  Lk: TFLink;
  W2: array[0..11] of Integer = (4, 9, 11, 7, 9, 7, 8, 8, 7, 7, 7, 8);
  L2: array[0..11] of Boolean = (false, true, true, false, false, false,
    false, false, false, false, false, true);
  W3: array[0..18] of Integer = (7, 7, 7, 6, 7, 10, 5, 8, 6, 7, 7, 12, 6,
    6, 6, 7, 7, 7, 7);
  L3: array[0..18] of Boolean = (true, true, true, true, false, true, false,
    false, false, false, true, true, false, false, false, false, false,
    false, false);
  W4: array[0..10] of Integer = (9, 11, 8, 7, 6, 7, 6, 9, 8, 8, 8);
  L4: array[0..10] of Boolean = (true, true, true, false, true, false,
    false, false, false, false, false);
  Total: Double;
  Label_: string;
begin
  S := TStringList.Create;
  try
    if not HasFireResults then
    begin
      S.Add('Henüz hesap yapılmadı.');
      S.Add('');
      S.Add('"Hesapla" düğmesi seçili ağı yangın senaryosu için çözer; ' +
        '"Hesapla + çap tayini" boru çaplarını da belirler.');
      Result := S.Text;
      exit;
    end;
    H := CurrentHazard;

    S.Add(Rule);
    S.Add(' YANGIN TESİSATI HİDROLİK HESAP RAPORU  -  EPANET-UI Yangın Tesisatı aracı');
    S.Add(' Proje: ' + ProjectName + '     Zon: ' + Settings.ZoneName +
      '     Tarih: ' + FormatDateTime('dd.mm.yyyy hh:nn', Calc.When));
    S.Add(Rule);
    S.Add('');

    //----------------------------------------------------------- Block 1
    S.Add('BLOK 1 - PROJE VERİLERİ VE KAYNAK GÖREV NOKTASI');
    S.Add(Thin);
    S.Add(Field('Proje / zon adı', ProjectName + ' / ' + Settings.ZoneName));
    S.Add(Field('Standart', StandardName[Settings.Standard]));
    S.Add(Field('Tehlike sınıfı', H.Code + ' - ' + H.Name));
    if Settings.Occupancy <> '' then
      S.Add(Field('Mahal / faaliyet', Settings.Occupancy));
    if Settings.Density > 0 then
      S.Add(Field('Tasarım yoğunluğu', Fmt(Settings.Density, 2) + ' mm/dk'))
    else
      S.Add(Field('Tasarım yoğunluğu', 'yok (başlıklar minimum basınçta)'));
    if Settings.HeadCount > 0 then
      S.Add(Field('Operasyon alanı', IntToStr(Settings.HeadCount) + ' başlık'))
    else
      S.Add(Field('Operasyon alanı', Fmt(Settings.DesignArea, 1) +
        ' m²  (başlık başına en çok ' + Fmt(Settings.HeadArea, 2) + ' m²)'));
    S.Add(Field('Açılan başlık / dolap / hidrant', Format('%d / %d / %d', [Calc.NSprinkler,
      Calc.NCabinet, Calc.NHydrant]) + StrIf(Calc.NOther > 0,
      Format('  (diğer çıkış: %d)', [Calc.NOther]), '')));
    if Calc.MaxVelLink >= 0 then
      S.Add(Field('Maks. su hızı', Fmt(Calc.MaxVel, 2) + ' m/s  (boru ' +
        Links[Calc.MaxVelLink].ID + ', sınır ' + Fmt(Settings.VelocityLimit, 1) + ' m/s)'));
    S.Add(Field('Borulardaki toplam su hacmi', Fmt(Calc.WaterVolume, 3) + ' m³'));
    if Calc.NSprinkler > 0 then
      S.Add(Field('Gerçekleşen yoğunluk', 'ortalama ' + Fmt(Calc.DensAvg, 2) +
        ' mm/dk, en düşük ' + Fmt(Calc.DensMin, 2) + ' mm/dk'));
    S.Add(Field('En kritik 4 düğüm (basınç payı)', CriticalNodesText));
    S.Add(Field('Kaynak görev noktası', Fmt(Calc.SourceFlow, 1) + ' L/dk @ ' +
      Fmt(Calc.SourcePress, 3) + ' bar - düğüm ' + Nodes[Calc.Source].ID +
      ' (kot ' + Fmt(Calc.SourceElev, 2) + ' m)'));
    if Settings.HoseAllowance > 0 then
      S.Add(Field('Hortum payı (kaynakta eklenen)', Fmt(Settings.HoseAllowance, 1) + ' L/dk'));
    S.Add(Field('Toplam görev debisi', Fmt(Calc.TotalFlow, 1) + ' L/dk (' +
      Fmt(Calc.TotalFlow * 0.06, 1) + ' m³/h)'));
    S.Add(Field('Hesap modu', ModeText));
    S.Add(Field('Çözücü', Format('EPANET gradyan yöntemi (Todini-Pilati), %d çözüm, ' +
      'son çözümde %d iterasyon (sınır %d)', [Calc.Solves, Calc.Iterations, Settings.MaxTrials])));
    S.Add(Field('Sürtünme formülü', FrictionText));
    S.Add(Field('Fiting eşdeğer uzunlukları', FittingSourceText));
    S.Add('');

    //----------------------------------------------------------- Block 2
    S.Add('BLOK 2 - AKTİF BAŞLIKLAR / DOLAPLAR / HİDRANTLAR');
    S.Add(Thin);
    S.Add(Line(['No', 'Düğüm', 'Tip', 'K', 'Debi', 'Alan', 'Yoğ.ist', 'Yoğ.ger',
      'Min P', 'Ger. P', 'Kot', 'Boru'], W2, L2));
    S.Add(Line(['', '', '', '', 'L/dk', 'm²', 'mm/dk', 'mm/dk', 'bar', 'bar',
      'm', ''], W2, L2));
    N := 0;
    Cnt := 0;
    for I := 0 to High(DevRes) do
    begin
      R := DevRes[I];
      if not R.Active then continue;
      Inc(N);
      if R.Margin < -1e-4 then Inc(Cnt);
      if R.FeedLink >= 0 then Label_ := Links[R.FeedLink].ID else Label_ := '-';
      if R.Kind = dkSprinkler then
        S.Add(Line([IntToStr(N), Nodes[R.Node].ID, DeviceShortName(R.Kind),
          DeviceKLabel(R), Fmt(R.Flow, 1), Fmt(R.Area, 2), Fmt(R.DensReq, 2),
          Fmt(R.DensAct, 2), Fmt(R.ReqPress, 3), Fmt(R.Press, 3),
          Fmt(Nodes[R.Node].Z, 2), Label_], W2, L2))
      else
        S.Add(Line([IntToStr(N), Nodes[R.Node].ID, DeviceShortName(R.Kind),
          DeviceKLabel(R), Fmt(R.Flow, 1), '-', '-', '-', Fmt(R.ReqPress, 3),
          Fmt(R.Press, 3), Fmt(Nodes[R.Node].Z, 2), Label_], W2, L2));
    end;
    S.Add(Format(' Doğrulama: %d cihaz minimum basınç/yoğunluk altında.', [Cnt]));
    S.Add('');

    //----------------------------------------------------------- Block 3
    S.Add('BLOK 3 - HİDROLİK ANLAMLI BORULAR');
    S.Add(Thin);
    S.Add(Line(['Boru', 'Baş', 'Son', 'Çap', 'İç çap', 'Tip', 'C', 'Debi', 'Hız',
      'Uzunluk', 'Açı', 'Ekler', 'Eş.uz', 'Kot1', 'Kot2', 'P1', 'P2', 'Sürt.',
      'Statik'], W3, L3));
    S.Add(Line(['', '', '', '', 'mm', '', '', 'L/dk', 'm/s', 'm', '', '', 'm',
      'm', 'm', 'bar', 'bar', 'bar', 'bar'], W3, L3));
    for L := 0 to High(Links) do
    begin
      Lk := Links[L];
      if Abs(Lk.Flow) <= 1e-3 then continue;
      if Lk.Flow >= 0 then
      begin
        Up := Lk.N1; Dn := Lk.N2;
      end
      else
      begin
        Up := Lk.N2; Dn := Lk.N1;
      end;
      if Lk.IsPipe then
        S.Add(Line([Lk.ID, Nodes[Up].ID, Nodes[Dn].ID, LinkSizeLabel(Lk),
          Fmt(Lk.Diam, 1), LinkTypeText(Lk), Fmt(Lk.C, 0), Fmt(Abs(Lk.Flow), 1),
          Fmt(Lk.Velocity, 2), Fmt(Lk.Length, 2), AngleText(Lk),
          CombinedFittings(Lk), Fmt(Lk.EqLen, 2), Fmt(Nodes[Up].Z, 2),
          Fmt(Nodes[Dn].Z, 2), Fmt(Nodes[Up].Press, 3), Fmt(Nodes[Dn].Press, 3),
          Fmt(Lk.Friction, 3), Fmt(Lk.Static, 3)], W3, L3))
      else
        S.Add(Line([Lk.ID, Nodes[Up].ID, Nodes[Dn].ID, '-', '-', LinkTypeText(Lk),
          '-', Fmt(Abs(Lk.Flow), 1), Fmt(Lk.Velocity, 2), '-', '-', '-', '-',
          Fmt(Nodes[Up].Z, 2), Fmt(Nodes[Dn].Z, 2), Fmt(Nodes[Up].Press, 3),
          Fmt(Nodes[Dn].Press, 3), Fmt(Lk.Friction, 3), Fmt(Lk.Static, 3)], W3, L3));
    end;
    S.Add(' Ekler: E90 = 90° dirsek, E45 = 45° dirsek, T = te/istavroz (akış 90° döner), ' +
      'GV = sürgülü vana,');
    S.Add('        BV = kelebek vana, CV = çekvalf, AV = alarm vanası, FS = akış anahtarı. ' +
      'Açı: 0° = +X, saatin tersine; Up/Dn = düşey.');
    S.Add(' Yakınsama özeti: düğüm debi hatası ' + Fmt(Calc.NodeFlowErr, 4) +
      ' L/dk (hedef < 0,01) | yük hatası ' + Fmt(Calc.HeadErrBar, 5) +
      ' bar (hedef < 0,0005)');
    S.Add('                  boru/çevrim basınç hatası ' + Fmt(Calc.PipeHeadErrBar, 5) +
      ' bar (hedef < 0,0001) | toplam debi dengesi %' + Fmt(Calc.BalanceErrPct, 4) +
      ' (hedef < %0,005)');
    S.Add('');

    //----------------------------------------------------------- Block 4
    S.Add('BLOK 4 - DOLAP / İSAA / HİDRANT, POMPA, DEPO VE KÖPÜK ÖZETİ');
    S.Add(Thin);
    S.Add(' 4.1 Dolap / İSAA / hidrant tablosu');
    S.Add(Line(['Cihaz', 'Düğüm', 'Hat', 'Debi', 'Çap', 'İç çap', 'Hız',
      'Sürtünme', 'Statik', 'Basınç', 'Gerekli'], W4, L4));
    S.Add(Line(['', '', '(boru)', 'L/dk', '', 'mm', 'm/s', 'bar', 'bar', 'bar',
      'bar'], W4, L4));
    Cnt := 0;
    for I := 0 to High(DevRes) do
    begin
      R := DevRes[I];
      if (not R.Active) or (R.Kind = dkSprinkler) then continue;
      Inc(Cnt);
      if R.FeedLink >= 0 then
      begin
        Lk := Links[R.FeedLink];
        S.Add(Line([DeviceShortName(R.Kind), Nodes[R.Node].ID, Lk.ID,
          Fmt(R.Flow, 1), LinkSizeLabel(Lk), Fmt(Lk.Diam, 1), Fmt(Lk.Velocity, 2),
          Fmt((Calc.SourceHead - Nodes[R.Node].Head) * BarPerM, 3),
          Fmt((Calc.SourceElev - Nodes[R.Node].Z) * BarPerM, 3),
          Fmt(R.Press, 3), Fmt(R.ReqPress, 3)], W4, L4));
      end;
    end;
    if Cnt = 0 then S.Add('  (aktif dolap, İSAA veya hidrant yok)');
    S.Add('  Sürtünme: kaynaktan cihaza toplam sürtünme kaybı; Statik: kaynak ile cihaz arasındaki kot farkı.');
    S.Add('');

    S.Add(' 4.2 Zon özeti');
    S.Add(Field('Sprinkler debisi', Format('%s L/dk (%d başlık, %d dk)',
      [Fmt(Calc.QSprinkler, 1), Calc.NSprinkler, Settings.Duration])));
    S.Add(Field('Dolap / İSAA debisi', Format('%s L/dk (%d adet, %d dk)',
      [Fmt(Calc.QCabinet, 1), Calc.NCabinet, Settings.CabinetDuration])));
    S.Add(Field('Hidrant debisi', Format('%s L/dk (%d adet, %d dk)',
      [Fmt(Calc.QHydrant, 1), Calc.NHydrant, Settings.HydrantDuration])));
    if Calc.NOther > 0 then
      S.Add(Field('Diğer çıkışlar', Fmt(Calc.QOther, 1) + ' L/dk'));
    if Settings.HoseAllowance > 0 then
      S.Add(Field('Hortum payı', Fmt(Settings.HoseAllowance, 1) + ' L/dk'));
    S.Add(Field('Eşzamanlı toplam', Fmt(Calc.TotalFlow, 1) + ' L/dk @ ' +
      Fmt(Calc.SourcePress, 3) + ' bar'));
    S.Add('');

    S.Add(' 4.3 Pompa seçimi (asıl + yedek + jokey)');
    if Calc.Mode = cmRequired then
    begin
      S.Add(Field('Asıl pompa anma noktası', Fmt(Calc.Pump.Flow * 0.06, 1) + ' m³/h (' +
        Fmt(Calc.Pump.Flow, 0) + ' L/dk) @ ' + Fmt(Calc.Pump.Press, 2) + ' bar (' +
        Fmt(Calc.Pump.Head, 1) + ' mSS)'));
      S.Add(Field('Yedek pompa', 'asıl pompa ile aynı'));
      S.Add(Field('NFPA 20 kontrol noktaları', '%150 debide (' +
        Fmt(Calc.Pump.Flow150 * 0.06, 1) + ' m³/h) en az ' + Fmt(Calc.Pump.Press150, 2) +
        ' bar; kapalı vanada en çok ' + Fmt(Calc.Pump.ChurnMax, 2) + ' bar'));
      S.Add(Field('Jokey pompa (öneri)', Fmt(Calc.Pump.JockeyFlow * 0.06, 2) + ' m³/h (' +
        Fmt(Settings.JockeyPct, 1) + ' %) @ ' + Fmt(Calc.Pump.JockeyPress, 2) +
        ' bar (asıl + 1 bar)'));
      S.Add('  Not: basınçlar kaynak düğümündedir; emiş hattı kayıpları ve depo-pompa kot farkı eklenmelidir.');
    end
    else
      S.Add('  Mevcut kaynakla kontrol modunda pompa seçimi yapılmaz; görev noktası yukarıdadır.');
    S.Add('');

    S.Add(' 4.4 Yangın suyu deposu');
    Total := Calc.TankVolume;
    S.Add(Field('Gerekli net hacim', Fmt(Total, 1) + ' m³'));
    S.Add(Format('  (sprinkler %s m³ + dolap %s m³ + hidrant %s m³ + hortum payı %s m³)',
      [Fmt(Calc.QSprinkler * Settings.Duration / 1000, 1),
       Fmt(Calc.QCabinet * Settings.CabinetDuration / 1000, 1),
       Fmt(Calc.QHydrant * Settings.HydrantDuration / 1000, 1),
       Fmt(Settings.HoseAllowance * Settings.Duration / 1000, 1)]));
    S.Add('');

    S.Add(' 4.5 Köpük');
    if Calc.QFoam > 0 then
    begin
      S.Add(Field('Köpük çözeltisi debisi', Fmt(Calc.QFoam, 1) + ' L/dk'));
      S.Add(Field('Konsantre', Format('%s %% x %d dk = %s L', [Fmt(Settings.FoamConc, 1),
        Settings.FoamTime, Fmt(Calc.FoamConcentrate, 0)])));
      S.Add(Field('Bladder tank (standart boy)', IntToStr(Calc.BladderSize) + ' L'));
    end
    else
      S.Add('  Köpüklü cihaz yok.');
    S.Add('');

    S.Add(' 4.6 Çap tayini');
    if SizingLog.Count = 0 then
      S.Add('  Çap değişikliği yapılmadı.')
    else
    begin
      S.Add(Format('  %d boru büyütüldü (%d tur):', [Calc.Resized, Calc.SizingRounds]));
      for I := 0 to SizingLog.Count - 1 do S.Add('   ' + SizingLog[I]);
    end;
    S.Add('');

    S.Add(' 4.7 Uyarılar');
    if Warnings.Count = 0 then
      S.Add('  Uyarı yok.')
    else
      for I := 0 to Warnings.Count - 1 do S.Add('  - ' + Warnings[I]);
    S.Add('');
    S.Add(' Bu rapordaki varsayılan tablo değerleri (tehlike sınıfları, eşdeğer uzunluklar, ' +
      'cihaz ön ayarları)');
    S.Add(' tasarımcı tarafından ilgili standardın güncel baskısıyla doğrulanmalıdır.');
    Result := S.Text;
  finally
    S.Free;
  end;
end;

//---------------------------------------------------------------------
//  Bill of quantities
//---------------------------------------------------------------------

procedure AddBoq(var Rows: TBoqRows; Keys: TStringList; const Group, Item,
  Size, Unit_: string; Qty: Double; Decimals: Integer; const Note: string);
var
  Key: string;
  I: Integer;
begin
  Key := Group + '|' + Item + '|' + Size;
  I := Keys.IndexOf(Key);
  if I >= 0 then
  begin
    I := PtrInt(Keys.Objects[I]);
    Rows[I].Qty := Rows[I].Qty + Qty;
    exit;
  end;
  I := Length(Rows);
  SetLength(Rows, I + 1);
  Rows[I].Group := Group;
  Rows[I].Item := Item;
  Rows[I].Size := Size;
  Rows[I].Unit_ := Unit_;
  Rows[I].Qty := Qty;
  Rows[I].Decimals := Decimals;
  Rows[I].Note := Note;
  Keys.AddObject(Key, TObject(PtrInt(I)));
end;

function SizeOfLink(L: Integer): Integer;
begin
  Result := Links[L].SizeIdx;
end;

function LinkPair(A, B: Integer): string;
//
//  "big x small" for two links, each in its own series.
//
begin
  if SizeOfLink(A) < SizeOfLink(B) then
  begin
    Result := LinkPair(B, A);
    exit;
  end;
  if (SizeOfLink(A) = SizeOfLink(B)) and (Links[A].Series = Links[B].Series) then
    Result := LinkSizeLabel(Links[A])
  else
    Result := LinkSizeLabel(Links[A]) + ' x ' + LinkSizeLabel(Links[B]);
end;

function OutletSize(const D: TFireDevice): string;
//
//  Thread of the device outlet taken from the pipe.
//
begin
  case D.Kind of
    dkSprinkler:
      if D.K <= 81 then Result := '1/2"'
      else if D.K <= 202 then Result := '3/4"'
      else Result := '1"';
    dkCabinet1, dkOutlet: Result := '1"';
    dkCabinet2, dkFoamCabinet: Result := '2"';
    dkLanding: Result := '2 1/2"';
    dkHydrant: Result := 'DN80';
  else
    Result := '';
  end;
end;

function BuildBoq: TBoqRows;
var
  Keys: TStringList;
  I, J, K, N, Deg, A, B, C3, Lmax, Lmin: Integer;
  Mixed: Boolean;
  Ax, Ay, Az, Bx, By, Bz, Ang, Best: Double;
  Net: Double;
  Lens: array of array of Double;   // [series, size]
  D: TFireDevice;
  Kind: TFittingKind;
  F: TFitCount;
  Msg, Name: string;
  Pipe: array of Integer;
  Run1, Run2: Integer;
  X: Single;
  VSize: Integer;
const
  FitGroup = 'Fitingler';
begin
  SetLength(Result, 0);
  if Length(Nodes) = 0 then
    if not LoadNetwork(Msg) then exit;
  Keys := TStringList.Create;
  try
    Keys.Sorted := false;

    // Pipes
    SetLength(Lens, SeriesCount, SizeCount);
    for I := 0 to SeriesCount - 1 do
      for J := 0 to SizeCount - 1 do Lens[I][J] := 0;
    for I := 0 to High(Links) do
      if Links[I].IsPipe then
        Lens[Links[I].Series][Links[I].SizeIdx] :=
          Lens[Links[I].Series][Links[I].SizeIdx] + Links[I].Length;
    for I := 0 to SeriesCount - 1 do
      for J := 0 to SizeCount - 1 do
      begin
        Net := Lens[I][J];
        if Net <= 0 then continue;
        AddBoq(Result, Keys, 'Borular', PipeSeries[I].Name, SizeLabel(I, J), 'm',
          Net * (1 + Settings.WastePct / 100), 1,
          Format('net %s m + %%%s fire; %d boy (6 m)', [Fmt(Net, 1),
            Fmt(Settings.WastePct, 0), Ceil(Net * (1 + Settings.WastePct / 100) / 6 - 1e-9)]));
      end;

    // Fittings at the nodes. Every size is labelled with its own pipe's
    // series, so a steel branch on a plastic ring reads "Ø110 x DN65".
    for N := 0 to High(Nodes) do
    begin
      if Nodes[N].NodeType <> ntJunction then continue;
      SetLength(Pipe, 0);
      for J := 0 to High(Nodes[N].Links) do
        if Links[Nodes[N].Links[J]].IsPipe then
        begin
          SetLength(Pipe, Length(Pipe) + 1);
          Pipe[High(Pipe)] := Nodes[N].Links[J];
        end;
      Deg := Length(Pipe);
      if Deg = 0 then continue;
      Lmax := Pipe[0]; Lmin := Pipe[0];
      Mixed := false;
      for J := 1 to Deg - 1 do
      begin
        if SizeOfLink(Pipe[J]) > SizeOfLink(Lmax) then Lmax := Pipe[J];
        if SizeOfLink(Pipe[J]) < SizeOfLink(Lmin) then Lmin := Pipe[J];
        if Links[Pipe[J]].Series <> Links[Pipe[0]].Series then Mixed := true;
      end;
      if Mixed then
        AddBoq(Result, Keys, FitGroup, 'Geçiş parçası (malzeme değişimi)',
          LinkPair(Lmax, Lmin), 'adet', 1, 0,
          'farklı boru serileri birleşiyor: flanş adaptörü / geçiş parçası');
      // a device on a node where the pipes branch needs an outlet of its own
      if (Nodes[N].Device >= 0) and (Deg >= 3) then
        AddBoq(Result, Keys, FitGroup, 'Te (' + DeviceShortName(
          Devices[Nodes[N].Device].Kind) + ' çıkışlı)', LinkSizeLabel(Links[Lmax]) +
          ' x ' + OutletSize(Devices[Nodes[N].Device]), 'adet', 1, 0,
          'dal düğümündeki cihaz için ek çıkış');
      case Deg of
        1:
          if Nodes[N].Device < 0 then
            AddBoq(Result, Keys, FitGroup, 'Kör tapa / kep', LinkSizeLabel(Links[Lmax]),
              'adet', 1, 0, '')
          else if Devices[Nodes[N].Device].Kind = dkSprinkler then
            AddBoq(Result, Keys, FitGroup, 'Redüksiyonlu dirsek (uç başlık)',
              LinkSizeLabel(Links[Lmax]) + ' x ' + OutletSize(Devices[Nodes[N].Device]),
              'adet', 1, 0, '')
          else
            AddBoq(Result, Keys, FitGroup, 'Cihaz bağlantısı (redüksiyon / flanş)',
              LinkSizeLabel(Links[Lmax]) + ' x ' + OutletSize(Devices[Nodes[N].Device]),
              'adet', 1, 0, 'hat sonundaki cihazın girişi');
        2:
          begin
            A := Pipe[0];
            B := Pipe[1];
            // direction arriving along A and leaving along B
            if Links[A].N2 = N then
            begin Ax := Links[A].Vx2; Ay := Links[A].Vy2; Az := Links[A].Vz2; end
            else
            begin Ax := -Links[A].Vx1; Ay := -Links[A].Vy1; Az := -Links[A].Vz1; end;
            if Links[B].N1 = N then
            begin Bx := Links[B].Vx1; By := Links[B].Vy1; Bz := Links[B].Vz1; end
            else
            begin Bx := -Links[B].Vx2; By := -Links[B].Vy2; Bz := -Links[B].Vz2; end;
            Ang := RadToDeg(ArcCos(EnsureRange(Ax*Bx + Ay*By + Az*Bz, -1.0, 1.0)));
            if (Ax*Ax + Ay*Ay + Az*Az < 0.5) or (Bx*Bx + By*By + Bz*Bz < 0.5) then
              Ang := 0;
            // a device on the line: a tee with its outlet (and at a corner
            // an elbow as well)
            if Nodes[N].Device >= 0 then
              AddBoq(Result, Keys, FitGroup, 'Te (' + DeviceShortName(
                Devices[Nodes[N].Device].Kind) + ' çıkışlı)', LinkSizeLabel(Links[Lmax]) +
                ' x ' + OutletSize(Devices[Nodes[N].Device]), 'adet', 1, 0, '');
            if Ang > 60 then
              AddBoq(Result, Keys, FitGroup, 'Dirsek 90°', LinkSizeLabel(Links[Lmax]),
                'adet', 1, 0, '')
            else if Ang > 20 then
              AddBoq(Result, Keys, FitGroup, 'Dirsek 45°', LinkSizeLabel(Links[Lmax]),
                'adet', 1, 0, '');
            if SizeOfLink(Lmax) <> SizeOfLink(Lmin) then
              AddBoq(Result, Keys, FitGroup, 'Redüksiyon', LinkPair(Lmax, Lmin),
                'adet', 1, 0, '');
          end;
        3:
          begin
            // the run is the most nearly straight pair
            Best := 999;
            Run1 := -1; Run2 := -1;
            for A := 0 to 2 do
              for B := 0 to 2 do
              begin
                if A = B then continue;
                with Links[Pipe[A]] do
                  if N2 = N then
                  begin Ax := Vx2; Ay := Vy2; Az := Vz2; end
                  else
                  begin Ax := -Vx1; Ay := -Vy1; Az := -Vz1; end;
                with Links[Pipe[B]] do
                  if N1 = N then
                  begin Bx := Vx1; By := Vy1; Bz := Vz1; end
                  else
                  begin Bx := -Vx2; By := -Vy2; Bz := -Vz2; end;
                if (Ax*Ax + Ay*Ay + Az*Az < 0.5) or (Bx*Bx + By*By + Bz*Bz < 0.5) then
                  continue;
                Ang := RadToDeg(ArcCos(EnsureRange(Ax*Bx + Ay*By + Az*Bz, -1.0, 1.0)));
                if Ang < Best then
                begin
                  Best := Ang;
                  Run1 := A;
                  Run2 := B;
                end;
              end;
            if (Run1 >= 0) and (Best < 30) then
            begin
              C3 := 3 - Run1 - Run2;
              // the larger run pipe and the branch
              if SizeOfLink(Pipe[Run1]) >= SizeOfLink(Pipe[Run2]) then A := Pipe[Run1]
              else A := Pipe[Run2];
              B := Pipe[C3];
              if SizeOfLink(B) > SizeOfLink(A) then
                AddBoq(Result, Keys, FitGroup, 'Te (boğa başı, giriş kolda)',
                  LinkSizeLabel(Links[B]) + ' x ' + LinkSizeLabel(Links[A]), 'adet', 1, 0, '')
              else if (SizeOfLink(A) = SizeOfLink(B)) and
                (Links[A].Series = Links[B].Series) then
                AddBoq(Result, Keys, FitGroup, 'Te', LinkSizeLabel(Links[A]), 'adet', 1, 0, '')
              else
                AddBoq(Result, Keys, FitGroup, 'Te', LinkSizeLabel(Links[A]) + ' x ' +
                  LinkSizeLabel(Links[B]), 'adet', 1, 0, '');
              if SizeOfLink(Pipe[Run1]) <> SizeOfLink(Pipe[Run2]) then
                AddBoq(Result, Keys, FitGroup, 'Redüksiyon',
                  LinkPair(Pipe[Run1], Pipe[Run2]), 'adet', 1, 0, '');
            end
            else
              AddBoq(Result, Keys, FitGroup, 'Te', LinkPair(Lmax, Lmin),
                'adet', 1, 0, 'düz kol bulunamadı (Y bağlantı)');
          end;
        4:
          AddBoq(Result, Keys, FitGroup, 'İstavroz (haç)', LinkPair(Lmax, Lmin),
            'adet', 1, 0, '');
      else
        AddBoq(Result, Keys, FitGroup, Format('Kolektör / özel parça (%d ağızlı)', [Deg]),
          LinkSizeLabel(Links[Lmax]), 'adet', 1, 0, '');
      end;
    end;

    // Bends drawn in pipes and fittings entered by hand
    for I := 0 to High(Links) do
    begin
      if not Links[I].IsPipe then continue;
      for J := 0 to High(Links[I].Bends) do
        if Links[I].Bends[J] > 60 then
          AddBoq(Result, Keys, FitGroup, 'Dirsek 90°', LinkSizeLabel(Links[I]), 'adet', 1, 0, '')
        else if Links[I].Bends[J] > 20 then
          AddBoq(Result, Keys, FitGroup, 'Dirsek 45°', LinkSizeLabel(Links[I]), 'adet', 1, 0, '');
      F := Links[I].Manual;
      for Kind := Low(TFittingKind) to High(TFittingKind) do
      begin
        if F[Kind] = 0 then continue;
        case Kind of
          fkElbow90: AddBoq(Result, Keys, FitGroup, 'Dirsek 90°', LinkSizeLabel(Links[I]), 'adet', F[Kind], 0, '');
          fkElbow45: AddBoq(Result, Keys, FitGroup, 'Dirsek 45°', LinkSizeLabel(Links[I]), 'adet', F[Kind], 0, '');
          fkTee:     AddBoq(Result, Keys, FitGroup, 'Te', LinkSizeLabel(Links[I]), 'adet', F[Kind], 0, 'elle girilen');
        else
          AddBoq(Result, Keys, 'Vanalar ve armatürler', FittingName[Kind],
            LinkSizeLabel(Links[I]), 'adet', F[Kind], 0, '');
        end;
      end;
    end;

    // EPANET valves and pumps
    for I := 0 to High(Links) do
    begin
      if Links[I].LinkType = ltValve then
      begin
        X := 0;
        epanet2.ENgetlinkvalue(Links[I].Index, EN_VALVE_TYPE, X);
        K := Round(X) - EN_PRV;
        if (K >= 0) and (K <= High(project.ValveTypeStr)) then
          Name := 'Vana (' + project.ValveTypeStr[K] + ')'
        else
          Name := 'Vana';
        X := project.GetLinkParam(Links[I].Index, EN_DIAMETER);
        if project.GetUnitsSystem = usUS then X := X * 25.4;
        VSize := NearestSizeIndex(Settings.Series, X);
        AddBoq(Result, Keys, 'Vanalar ve armatürler', Name,
          SizeLabel(Settings.Series, VSize), 'adet', 1, 0, '');
      end;
    end;

    // Devices
    for I := 0 to High(Devices) do
    begin
      D := Devices[I];
      if FindNode(D.NodeID) < 0 then continue;
      case D.Kind of
        dkSprinkler:
          AddBoq(Result, Keys, 'Söndürme cihazları', 'Sprinkler ' + D.Style,
            'K' + Fmt(D.K, 0), 'adet', 1, 0, '');
      else
        AddBoq(Result, Keys, 'Söndürme cihazları', DevicePresets[D.Kind].Name,
          '', 'adet', 1, 0, '');
      end;
    end;

    // Pump set, tank and foam of the last calculation
    if HasFireResults and (Calc.Mode = cmRequired) then
    begin
      AddBoq(Result, Keys, 'Pompa ve depo', 'Asıl yangın pompası', Fmt(Calc.Pump.Flow * 0.06, 1) +
        ' m³/h @ ' + Fmt(Calc.Pump.Head, 1) + ' mSS', 'adet', 1, 0, 'NFPA 20 / EN 12845 listeli');
      AddBoq(Result, Keys, 'Pompa ve depo', 'Yedek yangın pompası', Fmt(Calc.Pump.Flow * 0.06, 1) +
        ' m³/h @ ' + Fmt(Calc.Pump.Head, 1) + ' mSS', 'adet', 1, 0, '');
      AddBoq(Result, Keys, 'Pompa ve depo', 'Jokey pompa', Fmt(Calc.Pump.JockeyFlow * 0.06, 2) +
        ' m³/h @ ' + Fmt(Calc.Pump.JockeyPress / BarPerM, 1) + ' mSS', 'adet', 1, 0, 'öneri');
    end;
    if HasFireResults and (Calc.TankVolume > 0) then
      AddBoq(Result, Keys, 'Pompa ve depo', 'Yangın suyu deposu (net)', '', 'm³',
        Calc.TankVolume, 1, '');
    if HasFireResults and (Calc.FoamConcentrate > 0) then
    begin
      AddBoq(Result, Keys, 'Köpük', 'Köpük konsantresi', '%' + Fmt(Settings.FoamConc, 0),
        'L', Calc.FoamConcentrate, 0, '');
      AddBoq(Result, Keys, 'Köpük', 'Bladder tank', IntToStr(Calc.BladderSize) + ' L',
        'adet', 1, 0, '');
      AddBoq(Result, Keys, 'Köpük', 'Köpük oranlayıcı (bladder tank tipi)', '', 'adet', 1, 0, '');
    end;
  finally
    Keys.Free;
  end;
end;

function BoqText(const Rows: TBoqRows): string;
var
  S: TStringList;
  I: Integer;
  Group: string;
  W: array[0..4] of Integer = (44, 22, 6, 10, 40);
  L: array[0..4] of Boolean = (true, true, true, false, true);
begin
  S := TStringList.Create;
  try
    S.Add('BORU VE MALZEME METRAJI  -  ' + ProjectName);
    S.Add(StringOfChar('-', 100));
    S.Add(Line(['Kalem', 'Boyut', 'Birim', 'Miktar', 'Not'], W, L));
    Group := '';
    for I := 0 to High(Rows) do
    begin
      if Rows[I].Group <> Group then
      begin
        Group := Rows[I].Group;
        S.Add('');
        S.Add(' ' + UTF8UpperCase(Group));
      end;
      S.Add(Line([Rows[I].Item, Rows[I].Size, Rows[I].Unit_,
        Fmt(Rows[I].Qty, Rows[I].Decimals), Rows[I].Note], W, L));
    end;
    if Length(Rows) = 0 then S.Add(' (metraj boş)');
    Result := S.Text;
  finally
    S.Free;
  end;
end;

//---------------------------------------------------------------------
//  Files
//---------------------------------------------------------------------

function ExportReportText(const FileName: string; out Msg: string): Boolean;
var
  S: TStringList;
begin
  Result := false;
  S := TStringList.Create;
  try
    S.Text := ReportText + LineEnding + BoqText(BuildBoq);
    try
      S.WriteBOM := true;
      S.SaveToFile(FileName);
      Result := true;
      Msg := 'Rapor kaydedildi: ' + FileName;
    except
      on E: Exception do Msg := 'Rapor kaydedilemedi: ' + E.Message;
    end;
  finally
    S.Free;
  end;
end;

function ExportXlsx(const FileName: string; out Msg: string): Boolean;
var
  Book: TXlsxBook;
  Sh: TXlsxSheet;
  H: THazard;
  I, Up, Dn: Integer;
  R: TFDevRes;
  Lk: TFLink;
  Rows: TBoqRows;

  procedure Pair(const Name, Value: string);
  begin
    Sh.NewRow;
    Sh.Text(Name, xsBold);
    Sh.Text(Value);
  end;

  procedure PairNum(const Name: string; V: Double; Dec: Integer; const Unit_: string);
  begin
    Sh.NewRow;
    Sh.Text(Name, xsBold);
    Sh.Num(V, Dec);
    Sh.Text(Unit_);
  end;

  procedure Header(const Cols: array of string);
  var
    J: Integer;
  begin
    Sh.NewRow;
    for J := 0 to High(Cols) do Sh.Text(Cols[J], xsHeader);
  end;

begin
  Result := false;
  Msg := '';
  Rows := BuildBoq;
  H := CurrentHazard;
  Book := TXlsxBook.Create;
  try
    // Summary
    Sh := Book.AddSheet('Özet');
    Sh.Width(0, 38); Sh.Width(1, 16); Sh.Width(2, 40);
    Sh.NewRow;
    Sh.Text('YANGIN TESİSATI HİDROLİK HESAP ÖZETİ', xsTitle);
    Pair('Proje', ProjectName);
    Pair('Zon', Settings.ZoneName);
    Pair('Standart', StandardName[Settings.Standard]);
    Pair('Tehlike sınıfı', H.Code + ' - ' + H.Name);
    if Settings.Occupancy <> '' then Pair('Mahal / faaliyet', Settings.Occupancy);
    if HasFireResults then
    begin
      Pair('Tarih', FormatDateTime('dd.mm.yyyy hh:nn', Calc.When));
      Pair('Hesap modu', ModeText);
      PairNum('Tasarım yoğunluğu', Settings.Density, 2, 'mm/dk');
      PairNum('Operasyon alanı', Settings.DesignArea, 1, 'm²');
      PairNum('Açılan başlık', Calc.NSprinkler, 0, 'adet');
      PairNum('Açılan dolap / İSAA', Calc.NCabinet, 0, 'adet');
      PairNum('Açılan hidrant', Calc.NHydrant, 0, 'adet');
      PairNum('Kaynak debisi', Calc.SourceFlow, 1, 'L/dk');
      PairNum('Kaynak basıncı', Calc.SourcePress, 3, 'bar');
      Pair('Kaynak düğümü', Nodes[Calc.Source].ID);
      PairNum('Hortum payı', Settings.HoseAllowance, 1, 'L/dk');
      PairNum('Toplam görev debisi', Calc.TotalFlow, 1, 'L/dk');
      PairNum('Toplam görev debisi', Calc.TotalFlow * 0.06, 1, 'm³/h');
      PairNum('Maks. su hızı', Calc.MaxVel, 2, 'm/s');
      if Calc.MaxVelLink >= 0 then Pair('Maks. hızlı boru', Links[Calc.MaxVelLink].ID);
      PairNum('Borulardaki su hacmi', Calc.WaterVolume, 3, 'm³');
      PairNum('Ortalama yoğunluk', Calc.DensAvg, 2, 'mm/dk');
      PairNum('En düşük yoğunluk', Calc.DensMin, 2, 'mm/dk');
      Pair('En kritik 4 düğüm', CriticalNodesText);
      PairNum('Asıl/yedek pompa debisi', Calc.Pump.Flow * 0.06, 1, 'm³/h');
      PairNum('Asıl/yedek pompa basıncı', Calc.Pump.Press, 2, 'bar');
      PairNum('Jokey pompa debisi (öneri)', Calc.Pump.JockeyFlow * 0.06, 2, 'm³/h');
      PairNum('Jokey pompa basıncı (öneri)', Calc.Pump.JockeyPress, 2, 'bar');
      PairNum('Yangın suyu deposu (net)', Calc.TankVolume, 1, 'm³');
      if Calc.FoamConcentrate > 0 then
      begin
        PairNum('Köpük konsantresi', Calc.FoamConcentrate, 0, 'L');
        PairNum('Bladder tank', Calc.BladderSize, 0, 'L');
      end;
      Pair('Sürtünme formülü', FrictionText);
      Pair('Eşdeğer uzunluklar', FittingSourceText);
      PairNum('Düğüm debi hatası', Calc.NodeFlowErr, 4, 'L/dk');
      PairNum('Yük hatası', Calc.HeadErrBar, 5, 'bar');
      PairNum('Boru/çevrim basınç hatası', Calc.PipeHeadErrBar, 5, 'bar');
      PairNum('Toplam debi dengesi', Calc.BalanceErrPct, 4, '%');
    end
    else
      Pair('Hidrolik sonuç', 'henüz hesap yapılmadı');

    // Devices
    Sh := Book.AddSheet('Cihazlar');
    Header(['No', 'Düğüm', 'Tip', 'Aktif', 'K', 'Debi (L/dk)', 'Alan (m²)',
      'Yoğ. ist. (mm/dk)', 'Yoğ. ger. (mm/dk)', 'Min P (bar)', 'Ger. P (bar)',
      'Pay (bar)', 'Kot (m)', 'Boru']);
    Sh.Width(1, 12); Sh.Width(2, 22);
    for I := 0 to High(DevRes) do
    begin
      R := DevRes[I];
      Sh.NewRow;
      Sh.Num(I + 1, 0);
      Sh.Text(Nodes[R.Node].ID);
      Sh.Text(DevicePresets[R.Kind].Name);
      if R.Active then Sh.Text('evet') else Sh.Text('hayır');
      Sh.Num(Devices[R.Dev].K, 1);
      Sh.Num(R.Flow, 1);
      if R.Kind = dkSprinkler then Sh.Num(R.Area, 2) else Sh.Skip;
      if R.Kind = dkSprinkler then Sh.Num(R.DensReq, 2) else Sh.Skip;
      if R.Kind = dkSprinkler then Sh.Num(R.DensAct, 2) else Sh.Skip;
      Sh.Num(R.ReqPress, 3);
      if HasFireResults then Sh.Num(R.Press, 3) else Sh.Skip;
      if HasFireResults and R.Active then Sh.Num(R.Margin, 3) else Sh.Skip;
      Sh.Num(Nodes[R.Node].Z, 2);
      if R.FeedLink >= 0 then Sh.Text(Links[R.FeedLink].ID) else Sh.Skip;
    end;

    // Pipes
    Sh := Book.AddSheet('Borular');
    Header(['Boru', 'Baş', 'Son', 'Çap', 'İç çap (mm)', 'Tip', 'C', 'Debi (L/dk)',
      'Hız (m/s)', 'Uzunluk (m)', 'Açı', 'Ekler', 'Eş. uz. (m)', 'Kot1 (m)',
      'Kot2 (m)', 'P1 (bar)', 'P2 (bar)', 'Sürtünme (bar)', 'Statik (bar)',
      'Başlangıç çapı']);
    Sh.Width(5, 14); Sh.Width(11, 14);
    for I := 0 to High(Links) do
    begin
      Lk := Links[I];
      if Lk.Flow >= 0 then
      begin
        Up := Lk.N1; Dn := Lk.N2;
      end
      else
      begin
        Up := Lk.N2; Dn := Lk.N1;
      end;
      Sh.NewRow;
      Sh.Text(Lk.ID);
      Sh.Text(Nodes[Up].ID);
      Sh.Text(Nodes[Dn].ID);
      Sh.Text(LinkSizeLabel(Lk));
      if Lk.IsPipe then Sh.Num(Lk.Diam, 1) else Sh.Skip;
      Sh.Text(LinkTypeText(Lk));
      if Lk.IsPipe then Sh.Num(Lk.C, 0) else Sh.Skip;
      Sh.Num(Abs(Lk.Flow), 1);
      Sh.Num(Lk.Velocity, 2);
      if Lk.IsPipe then Sh.Num(Lk.Length, 2) else Sh.Skip;
      Sh.Text(AngleText(Lk));
      Sh.Text(CombinedFittings(Lk));
      Sh.Num(Lk.EqLen, 2);
      Sh.Num(Nodes[Up].Z, 2);
      Sh.Num(Nodes[Dn].Z, 2);
      if HasFireResults then
      begin
        Sh.Num(Nodes[Up].Press, 3);
        Sh.Num(Nodes[Dn].Press, 3);
        Sh.Num(Lk.Friction, 3);
        Sh.Num(Lk.Static, 3);
      end
      else
      begin
        Sh.Skip; Sh.Skip; Sh.Skip; Sh.Skip;
      end;
      if Lk.IsPipe then Sh.Text(SizeLabel(Lk.Series, Lk.StartSize)) else Sh.Skip;
    end;

    // Bill of quantities
    Sh := Book.AddSheet('Metraj');
    Sh.Width(0, 24); Sh.Width(1, 44); Sh.Width(2, 24); Sh.Width(5, 44);
    Header(['Grup', 'Kalem', 'Boyut', 'Birim', 'Miktar', 'Not']);
    for I := 0 to High(Rows) do
    begin
      Sh.NewRow;
      Sh.Text(Rows[I].Group);
      Sh.Text(Rows[I].Item);
      Sh.Text(Rows[I].Size);
      Sh.Text(Rows[I].Unit_);
      Sh.Num(Rows[I].Qty, Rows[I].Decimals);
      Sh.Text(Rows[I].Note);
    end;

    // Warnings and sizing
    Sh := Book.AddSheet('Uyarılar');
    Sh.Width(0, 120);
    Header(['Uyarılar']);
    for I := 0 to Warnings.Count - 1 do
    begin
      Sh.NewRow;
      Sh.Text(Warnings[I]);
    end;
    Sh.NewRow;
    Header(['Çap tayini']);
    for I := 0 to SizingLog.Count - 1 do
    begin
      Sh.NewRow;
      Sh.Text(SizingLog[I]);
    end;

    try
      Book.SaveToFile(FileName);
      Result := true;
      Msg := 'Excel dosyası kaydedildi: ' + FileName;
    except
      on E: Exception do Msg := 'Excel dosyası kaydedilemedi: ' + E.Message;
    end;
  finally
    Book.Free;
  end;
end;

initialization
  TR := DefaultFormatSettings;
  TR.DecimalSeparator := ',';
  TR.ThousandSeparator := '.';

end.
