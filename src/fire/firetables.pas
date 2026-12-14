{====================================================================
 Project:      EPANET-UI
 Module:       firetables
 Description:  design tables of the fire protection tool: hazard
               classes, pipe series, fitting equivalent lengths and
               device presets
 License:      see LICENSE
=====================================================================}

unit firetables;

{
 These are starting values for a design, gathered from the standards
 named next to each table and from the user's design brief. They are
 defaults that the engineer checks and overrides in the tool, not a
 certified copy of any standard.
}

{$mode objfpc}{$H+}

interface

const
  BarPerM   = 0.0980665;   // bar per metre of water column (1000 kg/m3)
  SizeCount = 13;

  // The ladder of nominal sizes that pipe sizing steps through
  NominalDN: array[0..SizeCount-1] of Integer =
    (20, 25, 32, 40, 50, 65, 80, 100, 125, 150, 200, 250, 300);
  NominalInch: array[0..SizeCount-1] of string =
    ('3/4"', '1"', '1 1/4"', '1 1/2"', '2"', '2 1/2"', '3"', '4"', '5"',
     '6"', '8"', '10"', '12"');

type
  TStandard = (stdEN, stdNFPA);

  TPipeSeries = record
    Name:    string;
    Short:   string;
    C:       Double;        // Hazen-Williams C
    Plastic: Boolean;       // named by outside diameter (OD110 ...)
    ID:      array[0..SizeCount-1] of Double;   // inside diameter, mm
    OD:      array[0..SizeCount-1] of Double;   // outside diameter, mm
  end;

  TFittingKind = (fkElbow90, fkElbow45, fkTee, fkGate, fkButterfly,
                  fkCheck, fkAlarm, fkFlowSwitch);

  THazard = record
    Code:          string;
    Name:          string;
    Density:       Double;   // mm/min (0 = heads at a minimum pressure)
    Area:          Double;   // design (operation) area, m2
    HeadArea:      Double;   // maximum area per head, m2
    Spacing:       Double;   // maximum head spacing, m
    Duration:      Integer;  // min
    MinPress:      Double;   // minimum head pressure, bar
    K:             Double;   // suggested K factor, L/min/bar^0.5
    HeadCount:     Integer;  // fixed number of operating heads (ESFR)
    HoseAllowance: Double;   // hose stream allowance, L/min
    HydrantFlow:   Double;   // hydrant flow, L/min
    Foam:          Boolean;
    Equipment:     string;
  end;

  TOccupancy = record
    Name:      string;
    HazardEN:  string;
    HazardNFPA: string;
    Equipment: string;
    Warning:   string;
  end;

  TDeviceKind = (dkNone, dkSprinkler, dkCabinet1, dkCabinet2, dkFoamCabinet,
                 dkHydrant, dkLanding, dkOutlet);

  TDevicePreset = record
    Name:     string;
    Code:     string;
    K:        Double;    // nozzle K factor, 0 = fixed flow
    Flow:     Double;    // nominal / fixed flow, L/min
    MinPress: Double;    // bar at the nozzle (or outlet)
    Loss:     Double;    // fraction of inlet pressure lost in a foam inductor
  end;

const
  SeriesCount = 5;
  PipeSeries: array[0..SeriesCount-1] of TPipeSeries = (
    (Name: 'Siyah çelik EN 10255 orta seri (M)'; Short: 'EN10255-M'; C: 120;
     Plastic: false;
     ID: (21.7, 27.3, 36.0, 41.9, 53.1, 68.9, 80.9, 105.3, 129.7, 155.1,
          206.5, 260.4, 309.7);
     OD: (26.9, 33.7, 42.4, 48.3, 60.3, 76.1, 88.9, 114.3, 139.7, 165.1,
          219.1, 273.0, 323.9)),
    (Name: 'Çelik ASTM A53 / A795 Sch 40'; Short: 'Sch40'; C: 120;
     Plastic: false;
     ID: (20.9, 26.6, 35.1, 40.9, 52.5, 62.7, 77.9, 102.3, 128.2, 154.1,
          202.7, 254.5, 303.2);
     OD: (26.7, 33.4, 42.2, 48.3, 60.3, 73.0, 88.9, 114.3, 141.3, 168.3,
          219.1, 273.1, 323.9)),
    (Name: 'Çelik ASTM A795 / A135 Sch 10'; Short: 'Sch10'; C: 120;
     Plastic: false;
     ID: (22.5, 27.9, 36.6, 42.7, 54.8, 66.9, 82.8, 108.2, 134.5, 161.5,
          209.5, 263.5, 314.3);
     OD: (26.7, 33.4, 42.2, 48.3, 60.3, 73.0, 88.9, 114.3, 141.3, 168.3,
          219.1, 273.1, 323.9)),
    (Name: 'Galvaniz çelik EN 10255 orta seri (M)'; Short: 'Galv-M'; C: 120;
     Plastic: false;
     ID: (21.7, 27.3, 36.0, 41.9, 53.1, 68.9, 80.9, 105.3, 129.7, 155.1,
          206.5, 260.4, 309.7);
     OD: (26.9, 33.7, 42.4, 48.3, 60.3, 76.1, 88.9, 114.3, 139.7, 165.1,
          219.1, 273.0, 323.9)),
    (Name: 'HDPE PE100 SDR11 PN16 (yeraltı)'; Short: 'PE100-SDR11'; C: 150;
     Plastic: true;
     ID: (20.4, 26.2, 32.6, 40.8, 51.4, 61.4, 73.6, 90.0, 114.6, 130.8,
          184.0, 229.2, 257.8);
     OD: (25, 32, 40, 50, 63, 75, 90, 110, 140, 160, 225, 280, 315)));

  FittingCode: array[TFittingKind] of string =
    ('E90', 'E45', 'T', 'GV', 'BV', 'CV', 'AV', 'FS');
  FittingName: array[TFittingKind] of string =
    ('90° dirsek', '45° dirsek', 'Te / istavroz (branşman)', 'Sürgülü vana',
     'Kelebek vana', 'Çekvalf', 'Alarm vanası', 'Akış anahtarı');

  // Equivalent lengths in metres for C = 120.
  // TS EN 12845 Table 22 (screwed fittings; DN125 and DN300 interpolated
  // or extrapolated; valve values below DN50 taken as those of DN50)
  EqLenEN: array[TFittingKind, 0..SizeCount-1] of Double = (
    (0.76, 0.77, 1.0, 1.2, 1.5, 1.9, 2.4, 3.0, 3.65, 4.3, 5.7, 7.4, 8.9),
    (0.34, 0.40, 0.55, 0.66, 0.76, 1.0, 1.3, 1.6, 1.95, 2.3, 3.1, 3.9, 4.7),
    (1.3, 1.5, 2.1, 2.4, 2.9, 3.8, 4.8, 6.1, 7.35, 8.6, 11.0, 14.0, 17.0),
    (0.38, 0.38, 0.38, 0.38, 0.38, 0.51, 0.63, 0.81, 0.95, 1.1, 1.5, 2.0, 2.4),
    (2.2, 2.2, 2.2, 2.2, 2.2, 2.9, 3.6, 4.6, 5.5, 6.4, 8.6, 9.9, 11.9),
    (2.4, 2.4, 2.4, 2.4, 2.4, 3.2, 3.9, 5.1, 6.15, 7.2, 9.4, 12.0, 14.4),
    (2.4, 2.4, 2.4, 2.4, 2.4, 3.2, 3.9, 5.1, 6.15, 7.2, 9.4, 12.0, 14.4),
    (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));

  // NFPA 13 equivalent Schedule 40 steel pipe length chart, in feet
  // (converted to metres where used); sizes the chart leaves blank take
  // the nearest listed value
  EqLenNFPAft: array[TFittingKind, 0..SizeCount-1] of Double = (
    (2, 2, 3, 4, 5, 6, 7, 10, 12, 14, 18, 22, 27),
    (1, 1, 1, 2, 2, 3, 3, 4, 5, 7, 9, 11, 13),
    (4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 35, 50, 60),
    (1, 1, 1, 1, 1, 1, 1, 2, 2, 3, 4, 5, 6),
    (6, 6, 6, 6, 6, 7, 10, 12, 9, 10, 12, 19, 21),
    (5, 5, 7, 9, 11, 14, 16, 22, 27, 32, 45, 55, 65),
    (5, 5, 7, 9, 11, 14, 16, 22, 27, 32, 45, 55, 65),
    (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));

  HazardCountEN = 10;
  HazardsEN: array[0..HazardCountEN-1] of THazard = (
    (Code: 'DT'; Name: 'Düşük Tehlike (LH)'; Density: 2.25; Area: 84;
     HeadArea: 21; Spacing: 4.6; Duration: 30; MinPress: 0.7; K: 80;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 400; Foam: false;
     Equipment: 'K80 68°C sprinkler + TS EN 671-1 yangın dolabı'),
    (Code: 'OT1'; Name: 'Orta Tehlike Grup 1 (OH1)'; Density: 5.0; Area: 72;
     HeadArea: 12; Spacing: 4.0; Duration: 60; MinPress: 0.35; K: 80;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1000; Foam: false;
     Equipment: 'K80 68°C sprinkler + TS EN 671-1 yangın dolabı'),
    (Code: 'OT2'; Name: 'Orta Tehlike Grup 2 (OH2)'; Density: 5.0; Area: 144;
     HeadArea: 12; Spacing: 4.0; Duration: 60; MinPress: 0.35; K: 80;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1000; Foam: false;
     Equipment: 'K80 68°C sprinkler + TS EN 671-1 yangın dolabı'),
    (Code: 'OT3'; Name: 'Orta Tehlike Grup 3 (OH3)'; Density: 5.0; Area: 216;
     HeadArea: 12; Spacing: 4.0; Duration: 60; MinPress: 0.35; K: 80;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1500; Foam: false;
     Equipment: 'K80-K115 68-93°C sprinkler + TS EN 671-1/2 dolap'),
    (Code: 'OT4'; Name: 'Orta Tehlike Grup 4 (OH4)'; Density: 5.0; Area: 360;
     HeadArea: 12; Spacing: 4.0; Duration: 60; MinPress: 0.35; K: 80;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1500; Foam: false;
     Equipment: 'K80-K115 68-93°C sprinkler + TS EN 671-2 dolap'),
    (Code: 'YT-P1'; Name: 'Yüksek Tehlike Üretim 1 (HHP1)'; Density: 7.5;
     Area: 260; HeadArea: 9; Spacing: 3.7; Duration: 90; MinPress: 0.5; K: 80;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1900; Foam: false;
     Equipment: 'K80-K115 93°C sprinkler + TS EN 671-2 dolap + hidrant'),
    (Code: 'YT-P2'; Name: 'Yüksek Tehlike Üretim 2 (HHP2)'; Density: 10.0;
     Area: 260; HeadArea: 9; Spacing: 3.7; Duration: 90; MinPress: 0.5; K: 115;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1900; Foam: false;
     Equipment: 'K115 93°C sprinkler + TS EN 671-2 dolap + hidrant'),
    (Code: 'YT-P3'; Name: 'Yüksek Tehlike Üretim 3 (HHP3)'; Density: 12.5;
     Area: 260; HeadArea: 9; Spacing: 3.7; Duration: 90; MinPress: 0.5; K: 115;
     HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1900; Foam: false;
     Equipment: 'K115-K160 93°C sprinkler + hidrant'),
    (Code: 'YAG'; Name: 'Yağ / yanıcı sıvı (B sınıfı, köpüklü)';
     Density: 12.2; Area: 232; HeadArea: 9; Spacing: 3.7; Duration: 60;
     MinPress: 0.5; K: 115; HeadCount: 0; HoseAllowance: 0;
     HydrantFlow: 1900; Foam: true;
     Equipment: 'Ayaklı köpüklü yangın dolabı + köpüklü sprinkler (bladder tank)'),
    (Code: 'OZEL'; Name: 'Özel (değerleri elle girin)'; Density: 5.0;
     Area: 144; HeadArea: 12; Spacing: 4.0; Duration: 60; MinPress: 0.5;
     K: 80; HeadCount: 0; HoseAllowance: 0; HydrantFlow: 1000; Foam: false;
     Equipment: ''));

  HazardCountNFPA = 9;
  HazardsNFPA: array[0..HazardCountNFPA-1] of THazard = (
    (Code: 'LH'; Name: 'Light Hazard (Düşük)'; Density: 4.1; Area: 139;
     HeadArea: 18.6; Spacing: 4.6; Duration: 30; MinPress: 0.48; K: 80;
     HeadCount: 0; HoseAllowance: 380; HydrantFlow: 400; Foam: false;
     Equipment: 'K80 (K5.6) 68°C sprinkler + NFPA 14 dolap'),
    (Code: 'OH1'; Name: 'Ordinary Hazard Group 1'; Density: 6.1; Area: 139;
     HeadArea: 12.1; Spacing: 4.6; Duration: 60; MinPress: 0.48; K: 80;
     HeadCount: 0; HoseAllowance: 950; HydrantFlow: 1000; Foam: false;
     Equipment: 'K80 (K5.6) 68°C sprinkler'),
    (Code: 'OH2'; Name: 'Ordinary Hazard Group 2'; Density: 8.1; Area: 139;
     HeadArea: 12.1; Spacing: 4.6; Duration: 60; MinPress: 0.48; K: 80;
     HeadCount: 0; HoseAllowance: 950; HydrantFlow: 1000; Foam: false;
     Equipment: 'K80-K115 68°C sprinkler'),
    (Code: 'EH1'; Name: 'Extra Hazard Group 1'; Density: 12.2; Area: 232;
     HeadArea: 9.3; Spacing: 3.7; Duration: 90; MinPress: 0.48; K: 115;
     HeadCount: 0; HoseAllowance: 1900; HydrantFlow: 1900; Foam: false;
     Equipment: 'K115 (K8.0) 93°C sprinkler + hidrant'),
    (Code: 'EH2'; Name: 'Extra Hazard Group 2'; Density: 16.3; Area: 232;
     HeadArea: 9.3; Spacing: 3.7; Duration: 120; MinPress: 0.48; K: 160;
     HeadCount: 0; HoseAllowance: 1900; HydrantFlow: 1900; Foam: false;
     Equipment: 'K160 (K11.2) 93°C sprinkler + hidrant'),
    (Code: 'B-FOAM'; Name: 'Yanıcı sıvı, köpüklü (NFPA 11/16)'; Density: 12.2;
     Area: 232; HeadArea: 9.0; Spacing: 3.7; Duration: 60; MinPress: 0.48;
     K: 115; HeadCount: 0; HoseAllowance: 1900; HydrantFlow: 1900; Foam: true;
     Equipment: 'Köpüklü sprinkler + bladder tank + köpüklü dolap'),
    (Code: 'ESFR'; Name: 'Depo ESFR (12 başlık, ürün listesine göre)';
     Density: 0; Area: 0; HeadArea: 9.3; Spacing: 3.7; Duration: 60;
     MinPress: 1.0; K: 360; HeadCount: 12; HoseAllowance: 950;
     HydrantFlow: 1900; Foam: false;
     Equipment: 'ESFR K360 (K25.2); min. basıncı depolama yüksekliğine göre girin'),
    (Code: 'RAF'; Name: 'Raf arası (in-rack), ürüne göre';
     Density: 0; Area: 0; HeadArea: 9.3; Spacing: 3.0; Duration: 60;
     MinPress: 1.0; K: 80; HeadCount: 8; HoseAllowance: 950;
     HydrantFlow: 1900; Foam: false;
     Equipment: 'Tavan K115 + raf arası K80 (koruma kafesli, su kalkanlı)'),
    (Code: 'OZEL'; Name: 'Özel (değerleri elle girin)'; Density: 6.1;
     Area: 139; HeadArea: 12.1; Spacing: 4.6; Duration: 60; MinPress: 0.48;
     K: 80; HeadCount: 0; HoseAllowance: 950; HydrantFlow: 1000; Foam: false;
     Equipment: ''));

  OccupancyCount = 12;
  Occupancies: array[0..OccupancyCount-1] of TOccupancy = (
    (Name: 'Ofis, otel, konut, okul, hastane odaları'; HazardEN: 'DT';
     HazardNFPA: 'LH'; Equipment: 'K80 68°C pendent sprinkler + TS EN 671-1 dolap';
     Warning: ''),
    (Name: 'Kapalı otopark'; HazardEN: 'OT2'; HazardNFPA: 'OH1';
     Equipment: 'K80 68°C sprinkler (donma riski varsa kuru borulu) + TS EN 671-1 dolap';
     Warning: 'Donma riski olan otoparkta ıslak sistem yerine kuru/ön tepkili sistem değerlendirin.'),
    (Name: 'Mağaza, AVM, restoran salonu'; HazardEN: 'OT3';
     HazardNFPA: 'OH2'; Equipment: 'K80 68°C sprinkler + TS EN 671-1 dolap';
     Warning: ''),
    (Name: 'Genel üretim (metal, elektronik, montaj)'; HazardEN: 'OT3';
     HazardNFPA: 'OH2'; Equipment: 'K80-K115 sprinkler + TS EN 671-2 dolap + hidrant';
     Warning: ''),
    (Name: 'Tekstil, ahşap, kâğıt üretimi'; HazardEN: 'OT4';
     HazardNFPA: 'EH1'; Equipment: 'K115 93°C sprinkler + TS EN 671-2 dolap + hidrant';
     Warning: ''),
    (Name: 'Yağ fabrikası sevkiyat / paketleme'; HazardEN: 'YAG';
     HazardNFPA: 'B-FOAM';
     Equipment: 'Ayaklı köpüklü yangın dolabı + köpüklü sprinkler (bladder tank + oranlayıcı)';
     Warning: 'Köpük oranlayıcı/indüktör giriş basıncının %30-35''ini kaybettirir; dolap giriş basıncı buna göre hesaplanır.'),
    (Name: 'Boya, solvent, kimyasal depolama'; HazardEN: 'YAG';
     HazardNFPA: 'B-FOAM'; Equipment: 'Köpüklü sprinkler / baskın sistem + köpüklü dolap';
     Warning: 'Ürün sınıfına göre baskın (deluge) sistem gerekebilir.'),
    (Name: 'Yüksek raflı ambar'; HazardEN: 'YT-P3'; HazardNFPA: 'RAF';
     Equipment: 'Tavan K115 + raf arası K80 (koruma kafesli, su kalkanlı) veya ESFR K200/K360';
     Warning: 'Depolama yüksekliği ve ürün sınıfı (EN 12845 HHS / NFPA 13 depo bölümü) ayrıca belirlenmeli.'),
    (Name: 'Depo, ESFR korumalı'; HazardEN: 'YT-P3'; HazardNFPA: 'ESFR';
     Equipment: 'ESFR K360 tavan sprinkleri (12 başlık)';
     Warning: 'ESFR minimum basıncı listeli ürün ve depolama yüksekliğine göre girilmelidir.'),
    (Name: 'Elektrik / trafo odası'; HazardEN: 'OT1'; HazardNFPA: 'OH1';
     Equipment: 'Sulu sistem konulmaz: gazlı söndürme (FM-200 / Novec / CO2)';
     Warning: 'Elektrik ve trafo odalarına sulu söndürme uygulanmaz; gazlı söndürme sistemi önerilir.'),
    (Name: 'Sunucu / veri odası, arşiv'; HazardEN: 'OT1'; HazardNFPA: 'OH1';
     Equipment: 'Gazlı söndürme (sunucu) / ön tepkili sprinkler (arşiv)';
     Warning: 'Veri odalarında gazlı söndürme, arşivlerde ön tepkili (pre-action) sistem değerlendirin.'),
    (Name: 'Endüstriyel mutfak'; HazardEN: 'OT1'; HazardNFPA: 'OH1';
     Equipment: 'Davlumbaz ıslak kimyasal sistem + K80 93°C sprinkler + F sınıfı söndürücü';
     Warning: 'Ocak ve davlumbaz için ıslak kimyasal söndürme sistemi gerekir.'));

  DevicePresets: array[TDeviceKind] of TDevicePreset = (
    (Name: '—'; Code: ''; K: 0; Flow: 0; MinPress: 0; Loss: 0),
    (Name: 'Sprinkler'; Code: 'SPR'; K: 80; Flow: 0; MinPress: 0.5; Loss: 0),
    (Name: 'Yangın dolabı TS EN 671-1 (yarı sert hortum)'; Code: 'YD1';
     K: 50; Flow: 100; MinPress: 4.0; Loss: 0),
    (Name: 'Yangın dolabı TS EN 671-2 (yassı hortum)'; Code: 'YD2';
     K: 200; Flow: 400; MinPress: 4.0; Loss: 0),
    (Name: 'Köpüklü yangın dolabı'; Code: 'KYD'; K: 89.4; Flow: 200;
     MinPress: 5.0; Loss: 0.35),
    (Name: 'Hidrant'; Code: 'HID'; K: 0; Flow: 1000; MinPress: 7.0; Loss: 0),
    (Name: 'İtfaiye su alma ağzı (İSAA DN65)'; Code: 'ISAA'; K: 0;
     Flow: 1893; MinPress: 6.9; Loss: 0),
    (Name: 'Sabit debili çıkış'; Code: 'CIKIS'; K: 0; Flow: 100;
     MinPress: 1.0; Loss: 0));

  BladderSizes: array[0..15] of Integer =
    (100, 150, 200, 300, 400, 500, 600, 800, 1000, 1200, 1500, 2000, 2500,
     3000, 4000, 5000);

  SprinklerKs: array[0..6] of Integer = (57, 80, 115, 160, 200, 240, 360);

  DefaultVelocity: array[TStandard] of Double = (6.0, 10.0);
  StandardName: array[TStandard] of string =
    ('BYKHY + TS EN 12845 / TS EN 671', 'NFPA 13 / 14 / 20 / 24');

function SizeIndex(DN: Integer): Integer;
function NearestSizeIndex(Series: Integer; InsideDiam: Double): Integer;
function SizeLabel(Series, SizeIdx: Integer): string;
function HazardCount(Std: TStandard): Integer;
function GetHazard(Std: TStandard; Index: Integer): THazard;
function FindHazard(Std: TStandard; const Code: string): Integer;
function EquivalentLength(Std: TStandard; Kind: TFittingKind;
  SizeIdx: Integer; C: Double): Double;
function FittingKindFromCode(const Code: string; out Kind: TFittingKind): Boolean;
function DeviceKindFromCode(const Code: string): TDeviceKind;

implementation

uses
  SysUtils, Math;

function SizeIndex(DN: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to SizeCount - 1 do
    if NominalDN[I] = DN then exit(I);
end;

function NearestSizeIndex(Series: Integer; InsideDiam: Double): Integer;
//
//  The size whose inside diameter is closest to InsideDiam (mm).
//
var
  I: Integer;
  Best: Double;
begin
  Result := 0;
  Best := MaxDouble;
  Series := EnsureRange(Series, 0, SeriesCount - 1);
  for I := 0 to SizeCount - 1 do
    if Abs(PipeSeries[Series].ID[I] - InsideDiam) < Best then
    begin
      Best := Abs(PipeSeries[Series].ID[I] - InsideDiam);
      Result := I;
    end;
end;

function SizeLabel(Series, SizeIdx: Integer): string;
begin
  Series := EnsureRange(Series, 0, SeriesCount - 1);
  SizeIdx := EnsureRange(SizeIdx, 0, SizeCount - 1);
  if PipeSeries[Series].Plastic then
    Result := 'Ø' + FloatToStr(PipeSeries[Series].OD[SizeIdx])
  else
    Result := 'DN' + IntToStr(NominalDN[SizeIdx]);
end;

function HazardCount(Std: TStandard): Integer;
begin
  if Std = stdEN then Result := HazardCountEN
  else Result := HazardCountNFPA;
end;

function GetHazard(Std: TStandard; Index: Integer): THazard;
begin
  if Std = stdEN then
    Result := HazardsEN[EnsureRange(Index, 0, HazardCountEN - 1)]
  else
    Result := HazardsNFPA[EnsureRange(Index, 0, HazardCountNFPA - 1)];
end;

function FindHazard(Std: TStandard; const Code: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to HazardCount(Std) - 1 do
    if SameText(GetHazard(Std, I).Code, Code) then exit(I);
end;

function EquivalentLength(Std: TStandard; Kind: TFittingKind;
  SizeIdx: Integer; C: Double): Double;
//
//  Equivalent pipe length (m) of one fitting, adjusted from C = 120 to
//  the pipe's C as the standards prescribe ((C/120)^1.85).
//
begin
  SizeIdx := EnsureRange(SizeIdx, 0, SizeCount - 1);
  if Std = stdEN then
    Result := EqLenEN[Kind, SizeIdx]
  else
    Result := EqLenNFPAft[Kind, SizeIdx] * 0.3048;
  if C > 0 then
    Result := Result * Power(C / 120.0, 1.85);
end;

function FittingKindFromCode(const Code: string; out Kind: TFittingKind): Boolean;
var
  K: TFittingKind;
begin
  Result := false;
  Kind := fkElbow90;
  for K := Low(TFittingKind) to High(TFittingKind) do
    if SameText(FittingCode[K], Code) then
    begin
      Kind := K;
      exit(true);
    end;
end;

function DeviceKindFromCode(const Code: string): TDeviceKind;
var
  K: TDeviceKind;
begin
  Result := dkNone;
  for K := Low(TDeviceKind) to High(TDeviceKind) do
    if (DevicePresets[K].Code <> '') and SameText(DevicePresets[K].Code, Code) then
      exit(K);
end;

end.
