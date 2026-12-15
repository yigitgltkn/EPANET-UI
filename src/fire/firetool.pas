{====================================================================
 Project:      EPANET-UI
 Module:       firetool
 Description:  window of the fire protection tool
 License:      see LICENSE
=====================================================================}

unit firetool;

{
 A non-modal window, built in code, with the tabs
   Tasarım       standard, hazard class, occupancy advice, sizing and
                 source settings
   Cihazlar      sprinklers, hose cabinets, hydrants on network nodes
   Borular       nominal sizes, pipe series, locks and fittings
   Hat tarifi    a network from a route written as walked on site
   Hidrolik rapor  the four block calculation report
   İzometrik     the dimensioned isometric of the network
   Metraj        the bill of quantities
 and a tool bar that calculates, sizes, selects the design area,
 writes results back into the model and exports Excel, DXF and text.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Grids,
  Dialogs, Graphics, Math, LCLType, HtmlView,
  firetables, firedata, firecalc, firereport, firedxf, fireiso, fireroute;

type
  TFireToolForm = class(TForm)
  private
    FUpdating:   Boolean;
    FShownFor:   string;
    FPipeRows:   array of Integer;
    FPickKind:   TDeviceKind;
    ToolPanel:   TPanel;
    StatusLabel: TLabel;
    Tabs:        TPageControl;
    TabDesign, TabDevices, TabPipes, TabRoute, TabReport, TabIso, TabBoq,
      TabHelp: TTabSheet;
    HelpView:    THtmlViewer;

    // design
    ZoneEdit:     TEdit;
    StdCombo, HazardCombo, OccCombo, SeriesCombo, MinDNCombo, SizingCombo,
      ModeCombo, SourceCombo: TComboBox;
    DensityEdit, AreaEdit, HeadAreaEdit, HeadCountEdit, MinPEdit, KEdit,
      DurEdit, CabDurEdit, HydDurEdit, CabCountEdit, HydCountEdit, HydFlowEdit,
      HoseEdit, VelEdit, SrcElevEdit, AvailEdit, TrialsEdit, WasteEdit,
      FoamEdit, FoamTimeEdit, JockeyEdit: TEdit;
    StartMinCheck, TeleCheck, AutoFitCheck, FhcCheck: TCheckBox;
    AdviceMemo: TMemo;

    // devices
    DevGrid: TStringGrid;
    DevKindCombo, DevStyleCombo: TComboBox;
    DevKEdit, DevFlowEdit, DevMinPEdit, DevAreaEdit, DevLossEdit: TEdit;
    DevActiveCheck: TCheckBox;

    // pipes
    PipeGrid: TStringGrid;
    PipeDNCombo, PipeSeriesCombo: TComboBox;
    PipeLockCheck: TCheckBox;
    PipeFitEdit: TEdit;

    // route, report, isometric, bill of quantities
    RouteMemo, RouteLog, HelpMemo: TMemo;
    ReportMemo, BoqMemo: TMemo;
    IsoView: TIsoView;
    IsoColorCombo: TComboBox;
    IsoLabelsCheck, IsoNodesCheck, IsoPlanCheck: TCheckBox;
    IsoInfo: TLabel;

    function  Sc(X: Integer): Integer;
    function  AddButton(AParent: TWinControl; const ACaption, AHint: string;
                AOnClick: TNotifyEvent; ALeft: Integer): TButton;
    function  AddEdit(AParent: TWinControl; Col, Row: Integer;
                const ACaption, AUnit: string): TEdit;
    function  AddCombo(AParent: TWinControl; Col, Row: Integer;
                const ACaption: string; AWidth: Integer = 0): TComboBox;
    function  AddCheck(AParent: TWinControl; Col, Row: Integer;
                const ACaption: string): TCheckBox;
    function  NewMemo(AParent: TWinControl; Mono: Boolean): TMemo;
    function  NewGrid(AParent: TWinControl; const Cols: array of string;
                const Widths: array of Integer): TStringGrid;
    procedure BuildToolBar;
    procedure BuildDesignTab;
    procedure BuildDevicesTab;
    procedure BuildPipesTab;
    procedure BuildRouteTab;
    procedure BuildReportTabs;
    procedure BuildIsoTab;
    procedure BuildHelpTab;

    procedure FillHazards;
    procedure FillSources;
    procedure WriteSettings;
    procedure ShowAdvice;
    procedure SyncNetwork;
    procedure RefreshDevices;
    procedure RefreshPipes;
    procedure RefreshResults;
    procedure ShowStatus(const S: string);
    procedure LoadDeviceEditor(Row: Integer);
    procedure LoadPipeEditor(Row: Integer);
    procedure AddDeviceAt(NodeIndex: Integer; Kind: TDeviceKind);
    procedure DoCalculate(Sizing: Boolean);

    procedure SettingChanged(Sender: TObject);
    procedure StdChanged(Sender: TObject);
    procedure HazardChanged(Sender: TObject);
    procedure OccChanged(Sender: TObject);
    procedure CalcClick(Sender: TObject);
    procedure SizeClick(Sender: TObject);
    procedure AreaClick(Sender: TObject);
    procedure ApplySizesClick(Sender: TObject);
    procedure ScenarioClick(Sender: TObject);
    procedure XlsxClick(Sender: TObject);
    procedure DxfClick(Sender: TObject);
    procedure TextClick(Sender: TObject);
    procedure HelpClick(Sender: TObject);
    procedure DevGridSelect(Sender: TObject; aCol, aRow: Integer);
    procedure DevApplyClick(Sender: TObject);
    procedure DevPickClick(Sender: TObject);
    procedure DevPicked(Sender: TObject);
    procedure DevCurrentClick(Sender: TObject);
    procedure DevEndsClick(Sender: TObject);
    procedure DevDeleteClick(Sender: TObject);
    procedure DevAllOnClick(Sender: TObject);
    procedure DevAllOffClick(Sender: TObject);
    procedure DevShowClick(Sender: TObject);
    procedure DevKindChanged(Sender: TObject);
    procedure PipeGridSelect(Sender: TObject; aCol, aRow: Integer);
    procedure PipeApplyClick(Sender: TObject);
    procedure PipePickClick(Sender: TObject);
    procedure PipePicked(Sender: TObject);
    procedure RouteCheckClick(Sender: TObject);
    procedure RouteBuildClick(Sender: TObject);
    procedure IsoRotateClick(Sender: TObject);
    procedure IsoFitClick(Sender: TObject);
    procedure IsoPngClick(Sender: TObject);
    procedure IsoOptionChanged(Sender: TObject);
    procedure IsoPicked(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
  public
    constructor CreateTool(AOwner: TComponent);
    procedure ReadSettings;
    procedure RefreshAll;
    procedure ShowTab(Index: Integer);
    function  SavePng(const FileName: string; W, H: Integer; out Msg: string): Boolean;
  end;

procedure ShowFireTool(Tab: Integer = -1);
procedure FireProjectClosed;
function  FireToolVisible: Boolean;
function  AddFireIcon(ImageList: TImageList): Integer;
function  FireToolWindow: TFireToolForm;

implementation

uses
  LazUTF8, project, main, config, utils, firehelp;

var
  Tool: TFireToolForm = nil;

const
{$I fireicon.inc}

function FireToolWindow: TFireToolForm;
begin
  Result := Tool;
end;

function AddFireIcon(ImageList: TImageList): Integer;
var
  Stream: TMemoryStream;
  Png: TPortableNetworkGraphic;
begin
  Result := -1;
  Stream := TMemoryStream.Create;
  Png := TPortableNetworkGraphic.Create;
  try
    Stream.WriteBuffer(IconPng[0], Length(IconPng));
    Stream.Position := 0;
    Png.LoadFromStream(Stream);
    Result := ImageList.Add(Png, nil);
  finally
    Png.Free;
    Stream.Free;
  end;
end;

procedure ShowFireTool(Tab: Integer);
var
  First: Boolean;
begin
  First := Tool = nil;
  if First then Tool := TFireToolForm.CreateTool(Application);
  Tool.RefreshAll;
  // the first time, a network without fire devices opens on the guide
  if (Tab < 0) and First and (Length(firedata.Devices) = 0) then Tab := 7;
  if Tab >= 0 then Tool.ShowTab(Tab);
  Tool.Show;
  Tool.BringToFront;
end;

procedure FireProjectClosed;
begin
  if Tool <> nil then Tool.FShownFor := #1;
end;

function FireToolVisible: Boolean;
begin
  Result := (Tool <> nil) and Tool.Visible;
end;

//---------------------------------------------------------------------
//  Helpers
//---------------------------------------------------------------------

function NumText(V: Double): string;
var
  F: TFormatSettings;
begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := ',';
  Result := FloatToStrF(V, ffGeneral, 10, 0, F);
end;

function NumOf(const S: string; Def: Double): Double;
var
  F: TFormatSettings;
begin
  F := DefaultFormatSettings;
  F.DecimalSeparator := '.';
  Result := StrToFloatDef(StringReplace(Trim(S), ',', '.', [rfReplaceAll]), Def, F);
end;

function TFireToolForm.Sc(X: Integer): Integer;
begin
  Result := MulDiv(X, Screen.PixelsPerInch, 96);
end;

function TFireToolForm.AddButton(AParent: TWinControl; const ACaption, AHint: string;
  AOnClick: TNotifyEvent; ALeft: Integer): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Hint := AHint;
  Result.ShowHint := AHint <> '';
  Result.OnClick := AOnClick;
  Result.AutoSize := true;
  Result.Constraints.MinHeight := Sc(28);
  Result.Left := ALeft;
  Result.Align := alLeft;
  Result.BorderSpacing.Around := Sc(3);
end;

function RowTop(Form: TFireToolForm; Row: Integer): Integer;
begin
  Result := Form.Sc(10) + Row * Form.Sc(29);
end;

function ColLeft(Form: TFireToolForm; Col: Integer): Integer;
begin
  Result := Form.Sc(10) + Col * Form.Sc(430);
end;

function TFireToolForm.AddEdit(AParent: TWinControl; Col, Row: Integer;
  const ACaption, AUnit: string): TEdit;
var
  L: TLabel;
begin
  L := TLabel.Create(Self);
  L.Parent := AParent;
  L.Caption := ACaption;
  L.Left := ColLeft(Self, Col);
  L.Top := RowTop(Self, Row) + Sc(4);
  Result := TEdit.Create(Self);
  Result.Parent := AParent;
  Result.Left := ColLeft(Self, Col) + Sc(220);
  Result.Top := RowTop(Self, Row);
  Result.Width := Sc(110);
  Result.OnChange := @SettingChanged;
  if AUnit <> '' then
  begin
    L := TLabel.Create(Self);
    L.Parent := AParent;
    L.Caption := AUnit;
    L.Left := ColLeft(Self, Col) + Sc(336);
    L.Top := RowTop(Self, Row) + Sc(4);
  end;
end;

function TFireToolForm.AddCombo(AParent: TWinControl; Col, Row: Integer;
  const ACaption: string; AWidth: Integer): TComboBox;
var
  L: TLabel;
begin
  L := TLabel.Create(Self);
  L.Parent := AParent;
  L.Caption := ACaption;
  L.Left := ColLeft(Self, Col);
  L.Top := RowTop(Self, Row) + Sc(4);
  Result := TComboBox.Create(Self);
  Result.Parent := AParent;
  Result.Style := csDropDownList;
  Result.Left := ColLeft(Self, Col) + Sc(220);
  Result.Top := RowTop(Self, Row);
  if AWidth > 0 then Result.Width := Sc(AWidth) else Result.Width := Sc(195);
  Result.DropDownCount := 20;
  Result.OnChange := @SettingChanged;
end;

function TFireToolForm.AddCheck(AParent: TWinControl; Col, Row: Integer;
  const ACaption: string): TCheckBox;
begin
  Result := TCheckBox.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Left := ColLeft(Self, Col);
  Result.Top := RowTop(Self, Row) + Sc(2);
  Result.OnChange := @SettingChanged;
end;

function TFireToolForm.NewMemo(AParent: TWinControl; Mono: Boolean): TMemo;
begin
  Result := TMemo.Create(Self);
  Result.Parent := AParent;
  Result.Align := alClient;
  Result.ScrollBars := ssAutoBoth;
  Result.WordWrap := false;
  if Mono then
  begin
    if config.MonoFont <> '' then Result.Font.Name := config.MonoFont
    else Result.Font.Name := 'Consolas';
    Result.Font.Size := 9;
  end;
end;

function TFireToolForm.NewGrid(AParent: TWinControl; const Cols: array of string;
  const Widths: array of Integer): TStringGrid;
var
  I: Integer;
begin
  Result := TStringGrid.Create(Self);
  Result.Parent := AParent;
  Result.Align := alClient;
  Result.FixedCols := 0;
  Result.FixedRows := 1;
  Result.RowCount := 1;
  Result.ColCount := Length(Cols);
  Result.Options := [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine,
    goRangeSelect, goRowSelect, goColSizing, goThumbTracking];
  Result.DefaultRowHeight := Sc(22);
  for I := 0 to High(Cols) do
  begin
    Result.Cells[I, 0] := Cols[I];
    Result.ColWidths[I] := Sc(Widths[I]);
  end;
end;

//---------------------------------------------------------------------
//  Building the window
//---------------------------------------------------------------------

constructor TFireToolForm.CreateTool(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'Yangın Tesisatı - hidrolik hesap, çap tayini, izometrik, metraj';
  Position := poMainFormCenter;
  Width := Sc(1180);
  Height := Sc(760);
  ShowHint := true;
  OnActivate := @FormActivate;
  OnClose := @FormClose;
  FShownFor := #1;

  BuildToolBar;
  Tabs := TPageControl.Create(Self);
  Tabs.Parent := Self;
  Tabs.Align := alClient;
  BuildDesignTab;
  BuildDevicesTab;
  BuildPipesTab;
  BuildRouteTab;
  BuildReportTabs;
  BuildIsoTab;
  BuildHelpTab;
  Tabs.ActivePage := TabDesign;
end;

procedure TFireToolForm.BuildToolBar;
var
  P: TPanel;
begin
  ToolPanel := TPanel.Create(Self);
  ToolPanel.Parent := Self;
  ToolPanel.Align := alTop;
  ToolPanel.AutoSize := true;
  ToolPanel.BevelOuter := bvNone;
  AddButton(ToolPanel, 'Hesapla', 'Seçili çalışan cihazlarla hidrolik hesap', @CalcClick, 1);
  AddButton(ToolPanel, 'Hesapla + çap tayini',
    'Hız ve basınç sınırlarına göre boru çaplarını belirleyerek hesapla', @SizeClick, 2);
  AddButton(ToolPanel, 'Kritik alanı seç',
    'Hidrolik olarak en elverişsiz operasyon alanını ve dolap/hidrantları seç', @AreaClick, 3);
  AddButton(ToolPanel, 'Çapları modele yaz',
    'Hesaplanan çapları EPANET modeline yaz', @ApplySizesClick, 4);
  AddButton(ToolPanel, 'Senaryoyu modele uygula',
    'Çalışan cihazları emitter/talep olarak modele yaz ve analizi çalıştır (harita, 3B)',
    @ScenarioClick, 5);
  AddButton(ToolPanel, 'Excel...', 'Özet, cihaz, boru, metraj ve uyarı sayfaları (.xlsx)',
    @XlsxClick, 6);
  AddButton(ToolPanel, 'DXF...', 'AutoCAD için ölçülü izometrik (veya plan) çizim',
    @DxfClick, 7);
  AddButton(ToolPanel, 'Rapor (.txt)...', 'Hidrolik rapor ve metraj, düz metin', @TextClick, 8);
  AddButton(ToolPanel, 'Nasıl kullanılır?',
    'Kullanım kılavuzu: ne lazım, ağ nasıl hazırlanır, hangi layer''lar, adım adım hesap',
    @HelpClick, 9).Align := alRight;

  P := TPanel.Create(Self);
  P.Parent := Self;
  P.Align := alTop;
  P.Height := Sc(26);
  P.BevelOuter := bvNone;
  P.Top := Sc(60);
  StatusLabel := TLabel.Create(Self);
  StatusLabel.Parent := P;
  StatusLabel.Align := alClient;
  StatusLabel.BorderSpacing.Left := Sc(8);
  StatusLabel.Layout := tlCenter;
  StatusLabel.Caption := 'Hesap yapılmadı.';
  StatusLabel.Font.Style := [fsBold];
end;

procedure TFireToolForm.BuildDesignTab;
var
  Box: TScrollBox;
  I: Integer;
  L: TLabel;
begin
  TabDesign := Tabs.AddTabSheet;
  TabDesign.Caption := 'Tasarım';
  Box := TScrollBox.Create(Self);
  Box.Parent := TabDesign;
  Box.Align := alClient;
  Box.BorderStyle := bsNone;

  // column 0: hazard and devices
  ZoneEdit := AddEdit(Box, 0, 0, 'Zon adı', '');
  ZoneEdit.Width := Sc(195);
  StdCombo := AddCombo(Box, 0, 1, 'Standart');
  StdCombo.Items.Add(StandardName[stdEN]);
  StdCombo.Items.Add(StandardName[stdNFPA]);
  StdCombo.OnChange := @StdChanged;
  HazardCombo := AddCombo(Box, 0, 2, 'Tehlike sınıfı');
  HazardCombo.OnChange := @HazardChanged;
  OccCombo := AddCombo(Box, 0, 3, 'Mahal / faaliyet (öneri)');
  OccCombo.Items.Add('(seçilmedi)');
  for I := 0 to High(Occupancies) do OccCombo.Items.Add(Occupancies[I].Name);
  OccCombo.OnChange := @OccChanged;
  DensityEdit := AddEdit(Box, 0, 4, 'Tasarım yoğunluğu', 'mm/dk');
  AreaEdit := AddEdit(Box, 0, 5, 'Operasyon alanı', 'm²');
  HeadAreaEdit := AddEdit(Box, 0, 6, 'Başlık başına alan (en çok)', 'm²');
  HeadCountEdit := AddEdit(Box, 0, 7, 'Sabit başlık sayısı (ESFR)', '0 = alan');
  MinPEdit := AddEdit(Box, 0, 8, 'En düşük başlık basıncı', 'bar');
  KEdit := AddEdit(Box, 0, 9, 'Varsayılan sprinkler K', 'L/dk/bar½');
  DurEdit := AddEdit(Box, 0, 10, 'Sprinkler çalışma süresi', 'dk');
  CabCountEdit := AddEdit(Box, 0, 11, 'Eşzamanlı dolap / İSAA', 'adet');
  CabDurEdit := AddEdit(Box, 0, 12, 'Dolap çalışma süresi', 'dk');
  HydCountEdit := AddEdit(Box, 0, 13, 'Eşzamanlı hidrant', 'adet');
  HydFlowEdit := AddEdit(Box, 0, 14, 'Yeni hidrant debisi', 'L/dk');
  HydDurEdit := AddEdit(Box, 0, 15, 'Hidrant çalışma süresi', 'dk');
  HoseEdit := AddEdit(Box, 0, 16, 'Hortum payı (kaynakta)', 'L/dk');

  // column 1: pipes, sizing, source and quantities
  SeriesCombo := AddCombo(Box, 1, 0, 'Boru serisi', 195);
  for I := 0 to SeriesCount - 1 do SeriesCombo.Items.Add(PipeSeries[I].Name);
  VelEdit := AddEdit(Box, 1, 1, 'Hız sınırı', 'm/s');
  SizingCombo := AddCombo(Box, 1, 2, 'Çap tayini');
  SizingCombo.Items.Add('yapma');
  SizingCombo.Items.Add('hız sınırına göre');
  SizingCombo.Items.Add('hız + mevcut basınca göre');
  MinDNCombo := AddCombo(Box, 1, 3, 'En küçük çap', 110);
  for I := 0 to SizeCount - 1 do MinDNCombo.Items.Add('DN' + IntToStr(NominalDN[I]));
  StartMinCheck := AddCheck(Box, 1, 4, 'Çap tayini her boruyu en küçük çaptan başlatsın');
  TeleCheck := AddCheck(Box, 1, 5, 'Teleskopik: akış yönünde çap büyümesin');
  AutoFitCheck := AddCheck(Box, 1, 6, 'Dirsek ve te kayıplarını geometriden bul');
  FhcCheck := AddCheck(Box, 1, 7, 'FHC sürtünme formülü (6,05·10⁵·Q^1,85/C^1,85/d^4,87)');
  TrialsEdit := AddEdit(Box, 1, 8, 'En çok iterasyon', '');
  SourceCombo := AddCombo(Box, 1, 9, 'Kaynak (rezervuar)', 150);
  SrcElevEdit := AddEdit(Box, 1, 10, 'Kaynak / pompa kotu', 'm (boş = komşu)');
  ModeCombo := AddCombo(Box, 1, 11, 'Hesap modu');
  ModeCombo.Items.Add('gerekli kaynak basıncını bul');
  ModeCombo.Items.Add('mevcut kaynak basıncıyla kontrol');
  AvailEdit := AddEdit(Box, 1, 12, 'Mevcut basınç (çap tayini için)', 'bar');
  WasteEdit := AddEdit(Box, 1, 13, 'Boru firesi (metraj)', '%');
  FoamEdit := AddEdit(Box, 1, 14, 'Köpük konsantresi', '%');
  FoamTimeEdit := AddEdit(Box, 1, 15, 'Köpük boşaltma süresi', 'dk');
  JockeyEdit := AddEdit(Box, 1, 16, 'Jokey pompa debisi', '% asıl');

  L := TLabel.Create(Self);
  L.Parent := Box;
  L.Caption := 'Öneri ve uyarılar (tehlike sınıfı ve mahalden)';
  L.Left := ColLeft(Self, 0);
  L.Top := RowTop(Self, 17) + Sc(6);
  L.Font.Style := [fsBold];
  AdviceMemo := TMemo.Create(Self);
  AdviceMemo.Parent := Box;
  AdviceMemo.Left := ColLeft(Self, 0);
  AdviceMemo.Top := RowTop(Self, 18);
  AdviceMemo.Width := Sc(850);
  AdviceMemo.Height := Sc(110);
  AdviceMemo.ReadOnly := true;
  AdviceMemo.ScrollBars := ssAutoVertical;
  AdviceMemo.WordWrap := true;
end;

procedure TFireToolForm.BuildDevicesTab;
var
  Side: TPanel;
  K: TDeviceKind;
  Y: Integer;

  function SideLabel(const S: string): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Parent := Side;
    Result.Caption := S;
    Result.Left := Sc(8);
    Result.Top := Y + Sc(4);
  end;

  function SideEdit(const S: string): TEdit;
  begin
    SideLabel(S);
    Result := TEdit.Create(Self);
    Result.Parent := Side;
    Result.Left := Sc(130);
    Result.Top := Y;
    Result.Width := Sc(150);
    Inc(Y, Sc(29));
  end;

  function SideButton(const S: string; E: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self);
    Result.Parent := Side;
    Result.Caption := S;
    Result.Left := Sc(8);
    Result.Top := Y;
    Result.Width := Sc(272);
    Result.Height := Sc(28);
    Result.OnClick := E;
    Inc(Y, Sc(32));
  end;

begin
  TabDevices := Tabs.AddTabSheet;
  TabDevices.Caption := 'Cihazlar';
  Side := TPanel.Create(Self);
  Side.Parent := TabDevices;
  Side.Align := alRight;
  Side.Width := Sc(292);
  Side.BevelOuter := bvNone;
  Y := Sc(8);
  SideLabel('Tip');
  DevKindCombo := TComboBox.Create(Self);
  DevKindCombo.Parent := Side;
  DevKindCombo.Style := csDropDownList;
  DevKindCombo.Left := Sc(130);
  DevKindCombo.Top := Y;
  DevKindCombo.Width := Sc(150);
  for K := Succ(dkNone) to High(TDeviceKind) do
    DevKindCombo.Items.Add(DevicePresets[K].Name);
  DevKindCombo.ItemIndex := 0;
  DevKindCombo.OnChange := @DevKindChanged;
  Inc(Y, Sc(29));
  DevKEdit := SideEdit('K (0 = sabit debi)');
  DevFlowEdit := SideEdit('Debi (sabit) L/dk');
  DevMinPEdit := SideEdit('En düşük basınç bar');
  DevAreaEdit := SideEdit('Alan m² (0 = sınıf)');
  DevLossEdit := SideEdit('Köpük oranlayıcı kaybı');
  SideLabel('Sprinkler tipi');
  DevStyleCombo := TComboBox.Create(Self);
  DevStyleCombo.Parent := Side;
  DevStyleCombo.Left := Sc(130);
  DevStyleCombo.Top := Y;
  DevStyleCombo.Width := Sc(150);
  DevStyleCombo.Items.CommaText := 'pendent,upright,sidewall,inrack';
  Inc(Y, Sc(29));
  DevActiveCheck := TCheckBox.Create(Self);
  DevActiveCheck.Parent := Side;
  DevActiveCheck.Caption := 'Tasarım senaryosunda çalışıyor';
  DevActiveCheck.Left := Sc(8);
  DevActiveCheck.Top := Y;
  Inc(Y, Sc(30));
  SideButton('Seçili satırlara uygula', @DevApplyClick);
  Inc(Y, Sc(8));
  SideButton('Haritadan düğüm seç, bu tipi ekle...', @DevPickClick);
  SideButton('Haritada seçili düğüme ekle', @DevCurrentClick);
  SideButton('Uç düğümlere sprinkler koy', @DevEndsClick);
  SideButton('Seçili satırları sil', @DevDeleteClick);
  SideButton('Hepsini çalışır yap', @DevAllOnClick);
  SideButton('Hepsini durdur', @DevAllOffClick);
  SideButton('Seçili cihazı haritada göster', @DevShowClick);

  DevGrid := NewGrid(TabDevices, ['Düğüm', 'Tip', 'K', 'Debi L/dk', 'Min P bar',
    'Alan m²', 'Kayıp', 'Sprinkler tipi', 'Çalışıyor', 'Basınç bar', 'Pay bar',
    'Debi (hesap)'], [70, 230, 50, 70, 70, 60, 50, 90, 70, 75, 70, 85]);
  DevGrid.OnSelection := @DevGridSelect;
  DevKindChanged(nil);
end;

procedure TFireToolForm.BuildPipesTab;
var
  Side: TPanel;
  I, Y: Integer;
  L: TLabel;
  B: TButton;
  M: TMemo;
begin
  TabPipes := Tabs.AddTabSheet;
  TabPipes.Caption := 'Borular';
  Side := TPanel.Create(Self);
  Side.Parent := TabPipes;
  Side.Align := alRight;
  Side.Width := Sc(292);
  Side.BevelOuter := bvNone;
  Y := Sc(8);

  L := TLabel.Create(Self); L.Parent := Side; L.Caption := 'Çap';
  L.Left := Sc(8); L.Top := Y + Sc(4);
  PipeDNCombo := TComboBox.Create(Self);
  PipeDNCombo.Parent := Side;
  PipeDNCombo.Style := csDropDownList;
  PipeDNCombo.Left := Sc(110); PipeDNCombo.Top := Y; PipeDNCombo.Width := Sc(170);
  PipeDNCombo.Items.Add('(modeldeki çap)');
  for I := 0 to SizeCount - 1 do
    PipeDNCombo.Items.Add('DN' + IntToStr(NominalDN[I]) + '  ' + NominalInch[I]);
  PipeDNCombo.DropDownCount := 16;
  Inc(Y, Sc(29));

  L := TLabel.Create(Self); L.Parent := Side; L.Caption := 'Seri';
  L.Left := Sc(8); L.Top := Y + Sc(4);
  PipeSeriesCombo := TComboBox.Create(Self);
  PipeSeriesCombo.Parent := Side;
  PipeSeriesCombo.Style := csDropDownList;
  PipeSeriesCombo.Left := Sc(110); PipeSeriesCombo.Top := Y; PipeSeriesCombo.Width := Sc(170);
  PipeSeriesCombo.Items.Add('(tasarım varsayılanı)');
  for I := 0 to SeriesCount - 1 do PipeSeriesCombo.Items.Add(PipeSeries[I].Short);
  Inc(Y, Sc(29));

  L := TLabel.Create(Self); L.Parent := Side; L.Caption := 'Elle ekler';
  L.Left := Sc(8); L.Top := Y + Sc(4);
  PipeFitEdit := TEdit.Create(Self);
  PipeFitEdit.Parent := Side;
  PipeFitEdit.Left := Sc(110); PipeFitEdit.Top := Y; PipeFitEdit.Width := Sc(170);
  PipeFitEdit.Hint := 'Örnek: GV, CV, 2xE90  (E90, E45, T, GV, BV, CV, AV, FS)';
  PipeFitEdit.ShowHint := true;
  Inc(Y, Sc(29));

  PipeLockCheck := TCheckBox.Create(Self);
  PipeLockCheck.Parent := Side;
  PipeLockCheck.Caption := 'Kilitli (çap tayini dokunmaz)';
  PipeLockCheck.Left := Sc(8); PipeLockCheck.Top := Y;
  Inc(Y, Sc(30));

  B := TButton.Create(Self); B.Parent := Side; B.Caption := 'Seçili satırlara uygula';
  B.Left := Sc(8); B.Top := Y; B.Width := Sc(272); B.Height := Sc(28);
  B.OnClick := @PipeApplyClick;
  Inc(Y, Sc(32));
  B := TButton.Create(Self); B.Parent := Side; B.Caption := 'Haritadan boru seç, uygula...';
  B.Left := Sc(8); B.Top := Y; B.Width := Sc(272); B.Height := Sc(28);
  B.OnClick := @PipePickClick;
  Inc(Y, Sc(40));

  M := TMemo.Create(Self);
  M.Parent := Side;
  M.Left := Sc(8); M.Top := Y; M.Width := Sc(272); M.Height := Sc(190);
  M.ReadOnly := true;
  M.WordWrap := true;
  M.Lines.Text :=
    'Ekler: E90 = 90° dirsek, E45 = 45° dirsek, T = te (akış döner), GV = sürgülü vana, ' +
    'BV = kelebek vana, CV = çek valf, AV = alarm vanası, FS = akış anahtarı.' + LineEnding +
    LineEnding +
    'Dirsek ve te kayıpları "Tasarım" sekmesindeki seçenek açıkken boru yönlerinden ' +
    'kendiliğinden bulunur; buradakiler onlara eklenir.' + LineEnding + LineEnding +
    'Debi, hız ve sürtünme sütunları son hesabı gösterir; çap tayini sonrası çaplar ' +
    '"Çapları modele yaz" ile kalıcı olur.';

  PipeGrid := NewGrid(TabPipes, ['Boru', 'Baş', 'Son', 'Uzunluk m', 'Çap', 'Seri',
    'Kilit', 'Ekler (elle)', 'Ekler (geometri)', 'Eş.uz. m', 'Debi L/dk', 'Hız m/s',
    'Sürtünme bar'], [70, 60, 60, 75, 75, 90, 45, 100, 110, 65, 80, 65, 85]);
  PipeGrid.OnSelection := @PipeGridSelect;
end;

procedure TFireToolForm.BuildRouteTab;
var
  Top_, Bottom: TPanel;
  Split: TSplitter;
  L: TLabel;
begin
  TabRoute := Tabs.AddTabSheet;
  TabRoute.Caption := 'Hat tarifi';

  HelpMemo := TMemo.Create(Self);
  HelpMemo.Parent := TabRoute;
  HelpMemo.Align := alTop;
  HelpMemo.Height := Sc(190);
  HelpMemo.ReadOnly := true;
  HelpMemo.WordWrap := true;
  HelpMemo.ScrollBars := ssAutoVertical;
  HelpMemo.Lines.Text := RouteHelpText;

  Top_ := TPanel.Create(Self);
  Top_.Parent := TabRoute;
  Top_.Align := alTop;
  Top_.AutoSize := true;
  Top_.BevelOuter := bvNone;
  Top_.Top := Sc(200);
  AddButton(Top_, 'Kontrol et', 'Tarifi okuyup hataları ve özeti göster', @RouteCheckClick, 1);
  AddButton(Top_, 'Ağı oluştur ve aç...',
    'Tariften yeni bir EPANET projesi (.inp + .yangin.json) yaz ve aç', @RouteBuildClick, 2);
  L := TLabel.Create(Self);
  L.Parent := Top_;
  L.Caption := '  Hat tarifi (kaynaktan başlayarak):';
  L.Left := 3;
  L.Align := alLeft;
  L.Layout := tlCenter;

  Bottom := TPanel.Create(Self);
  Bottom.Parent := TabRoute;
  Bottom.Align := alBottom;
  Bottom.Height := Sc(170);
  Bottom.BevelOuter := bvNone;
  RouteLog := NewMemo(Bottom, true);
  RouteLog.ReadOnly := true;

  Split := TSplitter.Create(Self);
  Split.Parent := TabRoute;
  Split.Align := alBottom;

  RouteMemo := NewMemo(TabRoute, true);
  RouteMemo.WordWrap := true;
  RouteMemo.ScrollBars := ssAutoVertical;
  RouteMemo.Font.Size := 10;
end;

procedure TFireToolForm.BuildReportTabs;
begin
  TabReport := Tabs.AddTabSheet;
  TabReport.Caption := 'Hidrolik rapor';
  ReportMemo := NewMemo(TabReport, true);
  ReportMemo.ReadOnly := true;
  TabBoq := Tabs.AddTabSheet;
  TabBoq.Caption := 'Metraj';
  BoqMemo := NewMemo(TabBoq, true);
  BoqMemo.ReadOnly := true;
end;

procedure TFireToolForm.BuildIsoTab;
var
  Bar: TPanel;
  L: TLabel;
begin
  TabIso := Tabs.AddTabSheet;
  TabIso.Caption := 'İzometrik';
  // keep the tab order: Tasarım, Cihazlar, Borular, Hat tarifi, Hidrolik rapor,
  // İzometrik, Metraj
  TabIso.PageIndex := TabBoq.PageIndex;
  Bar := TPanel.Create(Self);
  Bar.Parent := TabIso;
  Bar.Align := alTop;
  Bar.AutoSize := true;
  Bar.BevelOuter := bvNone;
  AddButton(Bar, '90° döndür', 'Planı 90° çevirerek izometriği yeniden çiz', @IsoRotateClick, 1);
  AddButton(Bar, 'Sığdır', 'Tüm çizimi pencereye sığdır (çift tık da sığdırır)', @IsoFitClick, 2);
  AddButton(Bar, 'PNG kaydet...', 'Görünümü resim olarak kaydet', @IsoPngClick, 3);
  IsoPlanCheck := TCheckBox.Create(Self);
  IsoPlanCheck.Parent := Bar;
  IsoPlanCheck.Caption := 'Plan';
  IsoPlanCheck.Left := 4000;
  IsoPlanCheck.Align := alLeft;
  IsoPlanCheck.BorderSpacing.Left := Sc(12);
  IsoPlanCheck.OnChange := @IsoOptionChanged;
  IsoLabelsCheck := TCheckBox.Create(Self);
  IsoLabelsCheck.Parent := Bar;
  IsoLabelsCheck.Caption := 'Boru etiketleri';
  IsoLabelsCheck.Checked := true;
  IsoLabelsCheck.Left := 5000;
  IsoLabelsCheck.Align := alLeft;
  IsoLabelsCheck.BorderSpacing.Left := Sc(12);
  IsoLabelsCheck.OnChange := @IsoOptionChanged;
  IsoNodesCheck := TCheckBox.Create(Self);
  IsoNodesCheck.Parent := Bar;
  IsoNodesCheck.Caption := 'Düğüm no ve kot';
  IsoNodesCheck.Left := 6000;
  IsoNodesCheck.Align := alLeft;
  IsoNodesCheck.BorderSpacing.Left := Sc(12);
  IsoNodesCheck.OnChange := @IsoOptionChanged;
  L := TLabel.Create(Self);
  L.Parent := Bar;
  L.Caption := 'Renk:';
  L.Left := 7000;
  L.Align := alLeft;
  L.Layout := tlCenter;
  L.BorderSpacing.Left := Sc(14);
  IsoColorCombo := TComboBox.Create(Self);
  IsoColorCombo.Parent := Bar;
  IsoColorCombo.Style := csDropDownList;
  IsoColorCombo.Items.CommaText := '"hat tipi","su hızı","basınç"';
  IsoColorCombo.ItemIndex := 0;
  IsoColorCombo.Width := Sc(110);
  IsoColorCombo.Left := 8000;
  IsoColorCombo.Align := alLeft;
  IsoColorCombo.BorderSpacing.Around := Sc(4);
  IsoColorCombo.OnChange := @IsoOptionChanged;

  IsoInfo := TLabel.Create(Self);
  IsoInfo.Parent := TabIso;
  IsoInfo.Align := alBottom;
  IsoInfo.BorderSpacing.Around := Sc(4);
  IsoInfo.Caption := 'Sürükle: kaydır - tekerlek: yakınlaştır - çift tık: sığdır - tık: boru/düğüm bilgisi';

  IsoView := TIsoView.Create(Self);
  IsoView.Parent := TabIso;
  IsoView.Align := alClient;
  IsoView.OnPick := @IsoPicked;
end;

function TFireToolForm.SavePng(const FileName: string; W, H: Integer;
  out Msg: string): Boolean;
begin
  IsoView.Rebuild;
  IsoView.ZoomToFit;
  Result := IsoView.SaveToPng(FileName, W, H, Msg);
end;

procedure TFireToolForm.BuildHelpTab;
var
  Mono: string;
begin
  TabHelp := Tabs.AddTabSheet;
  TabHelp.Caption := 'Nasıl kullanılır';
  HelpView := THtmlViewer.Create(Self);
  HelpView.Parent := TabHelp;
  HelpView.Align := alClient;
  HelpView.BorderStyle := htNone;
  if config.MonoFont <> '' then Mono := config.MonoFont else Mono := 'Consolas';
  if config.Theme = config.thDark then
  begin
    HelpView.DefBackground := TColor($2B231E);
    HelpView.DefFontColor := TColor($EEE9E6);
    HelpView.DefHotSpotColor := TColor($FFB46C);
  end
  else
  begin
    HelpView.DefBackground := clWhite;
    HelpView.DefFontColor := TColor($2B231E);
    HelpView.DefHotSpotColor := TColor($C5630B);
  end;
  HelpView.DefFontSize := config.FontSize;
  // the guide is UTF-8 text; the viewer takes UTF-16 on Windows
  HelpView.LoadFromString(UTF8Decode(FireHelpHtml(config.Theme = config.thDark,
    {$IFDEF WINDOWS}'Segoe UI'{$ELSE}Screen.SystemFont.Name{$ENDIF}, Mono,
    config.FontSize)));
end;

procedure TFireToolForm.HelpClick(Sender: TObject);
begin
  ShowTab(7);
end;

procedure TFireToolForm.ShowTab(Index: Integer);
begin
  case Index of
    0: Tabs.ActivePage := TabDesign;
    1: Tabs.ActivePage := TabDevices;
    2: Tabs.ActivePage := TabPipes;
    3: Tabs.ActivePage := TabRoute;
    4: Tabs.ActivePage := TabReport;
    5: Tabs.ActivePage := TabIso;
    6: Tabs.ActivePage := TabBoq;
    7: Tabs.ActivePage := TabHelp;
  end;
end;

//---------------------------------------------------------------------
//  Settings
//---------------------------------------------------------------------

procedure TFireToolForm.FillHazards;
var
  I: Integer;
  H: THazard;
begin
  HazardCombo.Items.BeginUpdate;
  try
    HazardCombo.Items.Clear;
    for I := 0 to HazardCount(Settings.Standard) - 1 do
    begin
      H := GetHazard(Settings.Standard, I);
      HazardCombo.Items.Add(H.Code + ' - ' + H.Name);
    end;
  finally
    HazardCombo.Items.EndUpdate;
  end;
  HazardCombo.ItemIndex := Max(FindHazard(Settings.Standard, Settings.HazardCode), 0);
end;

procedure TFireToolForm.FillSources;
var
  I: Integer;
begin
  SourceCombo.Items.Clear;
  SourceCombo.Items.Add('(ilk rezervuar)');
  for I := 1 to project.GetItemCount(ctNodes) do
    if project.GetNodeType(I) = ntReservoir then
      SourceCombo.Items.Add(project.GetID(ctNodes, I));
  SourceCombo.ItemIndex := Max(SourceCombo.Items.IndexOf(Settings.SourceID), 0);
end;

procedure TFireToolForm.WriteSettings;
begin
  FUpdating := true;
  try
    with Settings do
    begin
      ZoneEdit.Text := ZoneName;
      StdCombo.ItemIndex := Ord(Standard);
      FillHazards;
      OccCombo.ItemIndex := Max(OccCombo.Items.IndexOf(Occupancy), 0);
      DensityEdit.Text := NumText(Density);
      AreaEdit.Text := NumText(DesignArea);
      HeadAreaEdit.Text := NumText(HeadArea);
      HeadCountEdit.Text := IntToStr(HeadCount);
      MinPEdit.Text := NumText(MinHeadPress);
      KEdit.Text := NumText(K);
      DurEdit.Text := IntToStr(Duration);
      CabCountEdit.Text := IntToStr(CabinetCount);
      CabDurEdit.Text := IntToStr(CabinetDuration);
      HydCountEdit.Text := IntToStr(HydrantCount);
      HydFlowEdit.Text := NumText(HydrantFlow);
      HydDurEdit.Text := IntToStr(HydrantDuration);
      HoseEdit.Text := NumText(HoseAllowance);
      SeriesCombo.ItemIndex := Series;
      VelEdit.Text := NumText(VelocityLimit);
      SizingCombo.ItemIndex := Ord(Sizing);
      MinDNCombo.ItemIndex := Max(SizeIndex(MinDN), 0);
      StartMinCheck.Checked := StartFromMin;
      TeleCheck.Checked := Telescopic;
      AutoFitCheck.Checked := AutoFittings;
      FhcCheck.Checked := FhcFormula;
      TrialsEdit.Text := IntToStr(MaxTrials);
      FillSources;
      if UseSourceElev then SrcElevEdit.Text := NumText(SourceElev)
      else SrcElevEdit.Text := '';
      ModeCombo.ItemIndex := Ord(Mode);
      AvailEdit.Text := NumText(AvailPressure);
      WasteEdit.Text := NumText(WastePct);
      FoamEdit.Text := NumText(FoamConc);
      FoamTimeEdit.Text := IntToStr(FoamTime);
      JockeyEdit.Text := NumText(JockeyPct);
    end;
  finally
    FUpdating := false;
  end;
  ShowAdvice;
end;

procedure TFireToolForm.ReadSettings;
begin
  if Tool = nil then exit;
  with Settings do
  begin
    ZoneName := Trim(ZoneEdit.Text);
    if ZoneName = '' then ZoneName := 'ZON 1';
    Standard := TStandard(Max(StdCombo.ItemIndex, 0));
    if HazardCombo.ItemIndex >= 0 then
      HazardCode := GetHazard(Standard, HazardCombo.ItemIndex).Code;
    if OccCombo.ItemIndex > 0 then Occupancy := OccCombo.Text else Occupancy := '';
    Density := NumOf(DensityEdit.Text, Density);
    DesignArea := NumOf(AreaEdit.Text, DesignArea);
    HeadArea := Max(NumOf(HeadAreaEdit.Text, HeadArea), 0.1);
    HeadCount := Max(Round(NumOf(HeadCountEdit.Text, HeadCount)), 0);
    MinHeadPress := NumOf(MinPEdit.Text, MinHeadPress);
    K := NumOf(KEdit.Text, K);
    Duration := Round(NumOf(DurEdit.Text, Duration));
    CabinetCount := Max(Round(NumOf(CabCountEdit.Text, CabinetCount)), 0);
    CabinetDuration := Round(NumOf(CabDurEdit.Text, CabinetDuration));
    HydrantCount := Max(Round(NumOf(HydCountEdit.Text, HydrantCount)), 0);
    HydrantFlow := NumOf(HydFlowEdit.Text, HydrantFlow);
    HydrantDuration := Round(NumOf(HydDurEdit.Text, HydrantDuration));
    HoseAllowance := NumOf(HoseEdit.Text, HoseAllowance);
    Series := Max(SeriesCombo.ItemIndex, 0);
    VelocityLimit := Max(NumOf(VelEdit.Text, VelocityLimit), 0.5);
    Sizing := TSizingMode(Max(SizingCombo.ItemIndex, 0));
    MinDN := NominalDN[Max(MinDNCombo.ItemIndex, 0)];
    StartFromMin := StartMinCheck.Checked;
    Telescopic := TeleCheck.Checked;
    AutoFittings := AutoFitCheck.Checked;
    FhcFormula := FhcCheck.Checked;
    MaxTrials := EnsureRange(Round(NumOf(TrialsEdit.Text, MaxTrials)), 50, 10000);
    if SourceCombo.ItemIndex > 0 then SourceID := SourceCombo.Text else SourceID := '';
    UseSourceElev := Trim(SrcElevEdit.Text) <> '';
    if UseSourceElev then SourceElev := NumOf(SrcElevEdit.Text, SourceElev);
    Mode := TCalcMode(Max(ModeCombo.ItemIndex, 0));
    AvailPressure := Max(NumOf(AvailEdit.Text, AvailPressure), 0);
    WastePct := Max(NumOf(WasteEdit.Text, WastePct), 0);
    FoamConc := Max(NumOf(FoamEdit.Text, FoamConc), 0);
    FoamTime := Max(Round(NumOf(FoamTimeEdit.Text, FoamTime)), 0);
    JockeyPct := Max(NumOf(JockeyEdit.Text, JockeyPct), 0);
  end;
end;

procedure TFireToolForm.ShowAdvice;
var
  H: THazard;
  I: Integer;
  S: TStringList;
begin
  H := CurrentHazard;
  S := TStringList.Create;
  try
    S.Add(H.Code + ' - ' + H.Name + ': ' + H.Equipment);
    if H.Density > 0 then
      S.Add(Format('Sınıf değerleri: %s mm/dk, %s m², başlık başına en çok %s m², ' +
        'aralık en çok %s m, %d dk, K%s, en düşük %s bar.', [NumText(H.Density),
        NumText(H.Area), NumText(H.HeadArea), NumText(H.Spacing), H.Duration,
        NumText(H.K), NumText(H.MinPress)]))
    else if H.HeadCount > 0 then
      S.Add(Format('Sınıf değerleri: %d başlık, K%s, en düşük %s bar, %d dk.',
        [H.HeadCount, NumText(H.K), NumText(H.MinPress), H.Duration]));
    for I := 0 to High(Occupancies) do
      if SameText(Occupancies[I].Name, Settings.Occupancy) then
      begin
        S.Add('Mahal önerisi: ' + Occupancies[I].Equipment);
        if Occupancies[I].Warning <> '' then
          S.Add('UYARI: ' + Occupancies[I].Warning);
      end;
    S.Add('Tablo değerleri varsayılandır; tasarımcı ilgili standardın güncel ' +
      'baskısı ve yerel mevzuatla doğrulamalıdır.');
    AdviceMemo.Lines.Assign(S);
  finally
    S.Free;
  end;
end;

procedure TFireToolForm.SettingChanged(Sender: TObject);
begin
  if FUpdating then exit;
  ReadSettings;
  firedata.MarkChanged;
  if Sender = OccCombo then exit;
  if HasFireResults then
    ShowStatus('Ayarlar değişti: sonuçlar için yeniden hesaplayın.');
end;

procedure TFireToolForm.StdChanged(Sender: TObject);
var
  Code: string;
begin
  if FUpdating then exit;
  Code := Settings.HazardCode;
  Settings.Standard := TStandard(Max(StdCombo.ItemIndex, 0));
  Settings.VelocityLimit := DefaultVelocity[Settings.Standard];
  if FindHazard(Settings.Standard, Code) < 0 then
    Code := GetHazard(Settings.Standard, Min(2, HazardCount(Settings.Standard) - 1)).Code;
  ApplyHazard(Code);
  firedata.MarkChanged;
  WriteSettings;
end;

procedure TFireToolForm.HazardChanged(Sender: TObject);
begin
  if FUpdating or (HazardCombo.ItemIndex < 0) then exit;
  ApplyHazard(GetHazard(Settings.Standard, HazardCombo.ItemIndex).Code);
  firedata.MarkChanged;
  WriteSettings;
end;

procedure TFireToolForm.OccChanged(Sender: TObject);
var
  I: Integer;
  Code: string;
begin
  if FUpdating then exit;
  I := OccCombo.ItemIndex - 1;
  if I < 0 then
  begin
    Settings.Occupancy := '';
    ShowAdvice;
    exit;
  end;
  Settings.Occupancy := Occupancies[I].Name;
  if Settings.Standard = stdEN then Code := Occupancies[I].HazardEN
  else Code := Occupancies[I].HazardNFPA;
  if (Code <> '') and (FindHazard(Settings.Standard, Code) >= 0) then ApplyHazard(Code);
  firedata.MarkChanged;
  WriteSettings;
end;

//---------------------------------------------------------------------
//  Lists
//---------------------------------------------------------------------

procedure TFireToolForm.SyncNetwork;
var
  Msg: string;
begin
  firedata.EnsureLoaded;
  if (Length(Nodes) <> project.GetItemCount(ctNodes))
  or (Length(Links) <> project.GetItemCount(ctLinks)) then
    ClearResults;
  if not HasFireResults then
    if project.GetItemCount(ctNodes) > 0 then LoadNetwork(Msg)
    else
    begin
      SetLength(Nodes, 0);
      SetLength(Links, 0);
    end;
end;

procedure TFireToolForm.RefreshAll;
begin
  SyncNetwork;
  FShownFor := project.InpFile;
  WriteSettings;
  RouteMemo.Lines.Text := firedata.RouteText;
  RefreshDevices;
  RefreshPipes;
  RefreshResults;
end;

function DevResOf(Dev: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(DevRes) do
    if DevRes[I].Dev = Dev then exit(I);
end;

procedure TFireToolForm.RefreshDevices;
var
  I, R, Row: Integer;
  D: TFireDevice;
begin
  DevGrid.BeginUpdate;
  try
    Row := DevGrid.Row;
    DevGrid.RowCount := Length(Devices) + 1;
    for I := 0 to High(Devices) do
    begin
      D := Devices[I];
      DevGrid.Cells[0, I + 1] := D.NodeID;
      DevGrid.Cells[1, I + 1] := DevicePresets[D.Kind].Name;
      DevGrid.Cells[2, I + 1] := NumText(D.K);
      DevGrid.Cells[3, I + 1] := NumText(D.Flow);
      DevGrid.Cells[4, I + 1] := NumText(D.MinPress);
      DevGrid.Cells[5, I + 1] := NumText(D.Area);
      DevGrid.Cells[6, I + 1] := NumText(D.Loss);
      DevGrid.Cells[7, I + 1] := D.Style;
      if D.Active then DevGrid.Cells[8, I + 1] := 'evet' else DevGrid.Cells[8, I + 1] := '';
      R := DevResOf(I);
      if HasFireResults and (R >= 0) and DevRes[R].Active then
      begin
        DevGrid.Cells[9, I + 1] := Fmt(DevRes[R].Press, 3);
        DevGrid.Cells[10, I + 1] := Fmt(DevRes[R].Margin, 3);
        DevGrid.Cells[11, I + 1] := Fmt(DevRes[R].Flow, 1);
      end
      else
      begin
        DevGrid.Cells[9, I + 1] := '';
        DevGrid.Cells[10, I + 1] := '';
        DevGrid.Cells[11, I + 1] := '';
      end;
    end;
    if (Row >= 1) and (Row < DevGrid.RowCount) then DevGrid.Row := Row;
  finally
    DevGrid.EndUpdate;
  end;
  TabDevices.Caption := Format('Cihazlar (%d)', [Length(Devices)]);
end;

procedure TFireToolForm.RefreshPipes;
var
  I, N, Row: Integer;
  P: TFirePipe;
  F: TFitCount;
  K: TFittingKind;
begin
  N := 0;
  SetLength(FPipeRows, Length(Links));
  for I := 0 to High(Links) do
    if Links[I].IsPipe then
    begin
      FPipeRows[N] := I;
      Inc(N);
    end;
  SetLength(FPipeRows, N);
  PipeGrid.BeginUpdate;
  try
    Row := PipeGrid.Row;
    PipeGrid.RowCount := N + 1;
    for I := 0 to N - 1 do
      with Links[FPipeRows[I]] do
      begin
        P := firedata.GetPipe(ID);
        PipeGrid.Cells[0, I + 1] := ID;
        PipeGrid.Cells[1, I + 1] := Nodes[N1].ID;
        PipeGrid.Cells[2, I + 1] := Nodes[N2].ID;
        PipeGrid.Cells[3, I + 1] := Fmt(Length, 2);
        PipeGrid.Cells[4, I + 1] := SizeLabel(Series, SizeIdx);
        PipeGrid.Cells[5, I + 1] := PipeSeries[Series].Short;
        if P.Locked then PipeGrid.Cells[6, I + 1] := 'evet' else PipeGrid.Cells[6, I + 1] := '';
        PipeGrid.Cells[7, I + 1] := P.Fittings;
        for K := Low(TFittingKind) to High(TFittingKind) do F[K] := Auto[K];
        PipeGrid.Cells[8, I + 1] := FittingText(F);
        if HasFireResults then
        begin
          PipeGrid.Cells[9, I + 1] := Fmt(EqLen, 2);
          PipeGrid.Cells[10, I + 1] := Fmt(Abs(Flow), 1);
          PipeGrid.Cells[11, I + 1] := Fmt(Velocity, 2);
          PipeGrid.Cells[12, I + 1] := Fmt(Friction, 3);
        end
        else
        begin
          PipeGrid.Cells[9, I + 1] := '';
          PipeGrid.Cells[10, I + 1] := '';
          PipeGrid.Cells[11, I + 1] := '';
          PipeGrid.Cells[12, I + 1] := '';
        end;
      end;
    if (Row >= 1) and (Row < PipeGrid.RowCount) then PipeGrid.Row := Row;
  finally
    PipeGrid.EndUpdate;
  end;
  TabPipes.Caption := Format('Borular (%d)', [N]);
end;

procedure TFireToolForm.ShowStatus(const S: string);
begin
  StatusLabel.Caption := S;
end;

procedure TFireToolForm.RefreshResults;
var
  S: string;
begin
  ReportMemo.Lines.Text := ReportText;
  if Length(Nodes) > 0 then BoqMemo.Lines.Text := BoqText(BuildBoq)
  else BoqMemo.Lines.Text := 'Açık bir ağ yok.';
  IsoView.Rebuild;
  IsoView.ZoomToFit;
  if HasFireResults then
  begin
    S := Format('Kaynak %s: %s L/dk @ %s bar   |   toplam %s L/dk   |   maks. hız %s m/s',
      [Nodes[Calc.Source].ID, Fmt(Calc.SourceFlow, 1), Fmt(Calc.SourcePress, 3),
       Fmt(Calc.TotalFlow, 1), Fmt(Calc.MaxVel, 2)]);
    if Calc.Deficient > 0 then
      S := S + Format('   |   %d cihaz yetersiz', [Calc.Deficient]);
    if Calc.Resized > 0 then
      S := S + Format('   |   %d boru büyütüldü', [Calc.Resized]);
    if Warnings.Count > 0 then
      S := S + Format('   |   %d uyarı (raporda)', [Warnings.Count]);
    ShowStatus(S);
  end
  else if Length(Nodes) = 0 then
    ShowStatus('Açık bir ağ yok: bir proje açın ya da "Hat tarifi" sekmesinden ağ oluşturun.')
  else
    ShowStatus(Format('Hesap yapılmadı.  %d düğüm, %d bağlantı, %d cihaz.',
      [Length(Nodes), Length(Links), Length(Devices)]));
end;

//---------------------------------------------------------------------
//  Calculation buttons
//---------------------------------------------------------------------

procedure TFireToolForm.DoCalculate(Sizing: Boolean);
var
  Msg: string;
  Ok: Boolean;
begin
  ReadSettings;
  Screen.Cursor := crHourGlass;
  try
    Ok := firecalc.Calculate(Sizing, Msg);
  finally
    Screen.Cursor := crDefault;
  end;
  RefreshDevices;
  RefreshPipes;
  RefreshResults;
  if not Ok then
  begin
    ShowStatus(Msg);
    utils.MsgDlg('Yangın Tesisatı', Msg, mtWarning, [mbOK], Self);
  end
  else if (Tabs.ActivePage = TabDesign) or (Tabs.ActivePage = TabRoute) then
    Tabs.ActivePage := TabReport;
end;

procedure TFireToolForm.CalcClick(Sender: TObject);
begin
  DoCalculate(false);
end;

procedure TFireToolForm.SizeClick(Sender: TObject);
begin
  if Settings.Sizing = szNone then
  begin
    Settings.Sizing := szVelocity;
    WriteSettings;
  end;
  DoCalculate(true);
end;

procedure TFireToolForm.AreaClick(Sender: TObject);
var
  Msg: string;
  Ok: Boolean;
begin
  ReadSettings;
  Screen.Cursor := crHourGlass;
  try
    Ok := firecalc.SelectDesignArea(true, true, true, Msg);
  finally
    Screen.Cursor := crDefault;
  end;
  firedata.MarkChanged;
  SyncNetwork;
  RefreshDevices;
  RefreshResults;
  ShowStatus(Msg);
  if not Ok then utils.MsgDlg('Yangın Tesisatı', Msg, mtWarning, [mbOK], Self);
end;

procedure TFireToolForm.ApplySizesClick(Sender: TObject);
var
  Msg: string;
  N: Integer;
begin
  if not HasFireResults then
  begin
    utils.MsgDlg('Yangın Tesisatı', 'Önce hesap yapın.', mtInformation, [mbOK], Self);
    exit;
  end;
  if utils.MsgDlg('Yangın Tesisatı', 'Hesaplanan iç çaplar (ve Hazen-Williams C ' +
    'değerleri) EPANET modelindeki borulara yazılacak. Devam edilsin mi?',
    mtConfirmation, [mbYes, mbNo], Self) <> mrYes then exit;
  N := ApplySizesToProject(Msg);
  MainForm.ProjectFrame.RefreshPropEditor;
  MainForm.MapFrame.RedrawMap;
  ShowStatus(Msg);
  if N >= 0 then RefreshPipes;
end;

procedure TFireToolForm.ScenarioClick(Sender: TObject);
var
  Msg: string;
begin
  if not HasFireResults then
  begin
    utils.MsgDlg('Yangın Tesisatı', 'Önce hesap yapın.', mtInformation, [mbOK], Self);
    exit;
  end;
  if utils.MsgDlg('Yangın Tesisatı',
    'Model yangın senaryosuna göre değiştirilecek: çaplar yazılır, çalışan ' +
    'sprinkler ve dolaplar emitter, hidrantlar talep olur, kaynak görev basıncına ' +
    'ayarlanır, ekler yerel kayıp katsayısı olarak girilir. Diğer düğümlerdeki ' +
    'tüketim talepleri değişmez. Ardından EPANET analizi çalıştırılır.' + LineEnding +
    LineEnding + 'Devam edilsin mi?', mtConfirmation, [mbYes, mbNo], Self) <> mrYes then
    exit;
  if not ApplyScenarioToProject(Msg) then
  begin
    utils.MsgDlg('Yangın Tesisatı', Msg, mtWarning, [mbOK], Self);
    exit;
  end;
  MainForm.ProjectFrame.RefreshPropEditor;
  MainForm.MainMenuFrame.ProjectAnalyzeBtnClick(Self);
  MainForm.MapFrame.RedrawMap;
  ShowStatus(Msg + '  Analiz çalıştırıldı: haritada basınç ve debi temalarını seçin.');
end;

function AskFile(Owner: TForm; const Title, Filter, Ext, Suggest: string;
  out FileName: string): Boolean;
var
  D: TSaveDialog;
begin
  D := TSaveDialog.Create(Owner);
  try
    D.Title := Title;
    D.Filter := Filter;
    D.DefaultExt := Ext;
    D.Options := D.Options + [ofOverwritePrompt];
    if project.InpFile <> '' then
    begin
      D.InitialDir := ExtractFilePath(project.InpFile);
      D.FileName := ChangeFileExt(ExtractFileName(project.InpFile), '') + Suggest;
    end
    else
      D.FileName := 'yangin' + Suggest;
    Result := D.Execute;
    FileName := D.FileName;
  finally
    D.Free;
  end;
end;

procedure TFireToolForm.XlsxClick(Sender: TObject);
var
  F, Msg: string;
begin
  if not AskFile(Self, 'Excel olarak kaydet', 'Excel çalışma kitabı (*.xlsx)|*.xlsx',
    'xlsx', '_yangin.xlsx', F) then exit;
  if Length(Nodes) = 0 then SyncNetwork;
  if ExportXlsx(F, Msg) then ShowStatus(Msg)
  else utils.MsgDlg('Yangın Tesisatı', Msg, mtError, [mbOK], Self);
end;

procedure TFireToolForm.DxfClick(Sender: TObject);
var
  F, Msg: string;
  Opt: TDxfOptions;
begin
  if not AskFile(Self, 'DXF olarak kaydet', 'AutoCAD DXF (*.dxf)|*.dxf', 'dxf',
    '_izometrik.dxf', F) then exit;
  if Length(Nodes) = 0 then SyncNetwork;
  Opt := DefaultDxfOptions;
  Opt.Iso := not IsoPlanCheck.Checked;
  Opt.Rotation := IsoView.Rotation;
  Opt.PipeLabels := IsoLabelsCheck.Checked;
  Opt.NodeLabels := IsoNodesCheck.Checked;
  if ExportDxf(F, Opt, Msg) then ShowStatus(Msg)
  else utils.MsgDlg('Yangın Tesisatı', Msg, mtError, [mbOK], Self);
end;

procedure TFireToolForm.TextClick(Sender: TObject);
var
  F, Msg: string;
begin
  if not AskFile(Self, 'Raporu kaydet', 'Metin dosyası (*.txt)|*.txt', 'txt',
    '_yangin_rapor.txt', F) then exit;
  if ExportReportText(F, Msg) then ShowStatus(Msg)
  else utils.MsgDlg('Yangın Tesisatı', Msg, mtError, [mbOK], Self);
end;

//---------------------------------------------------------------------
//  Devices
//---------------------------------------------------------------------

procedure TFireToolForm.DevKindChanged(Sender: TObject);
var
  D: TFireDevice;
begin
  D := NewDevice('', TDeviceKind(DevKindCombo.ItemIndex + 1));
  DevKEdit.Text := NumText(D.K);
  DevFlowEdit.Text := NumText(D.Flow);
  DevMinPEdit.Text := NumText(D.MinPress);
  DevAreaEdit.Text := NumText(D.Area);
  DevLossEdit.Text := NumText(D.Loss);
  DevStyleCombo.Text := D.Style;
  DevStyleCombo.Enabled := D.Kind = dkSprinkler;
  DevAreaEdit.Enabled := D.Kind = dkSprinkler;
end;

procedure TFireToolForm.LoadDeviceEditor(Row: Integer);
var
  D: TFireDevice;
begin
  if (Row < 1) or (Row > Length(Devices)) then exit;
  D := Devices[Row - 1];
  DevKindCombo.ItemIndex := Ord(D.Kind) - 1;
  DevKEdit.Text := NumText(D.K);
  DevFlowEdit.Text := NumText(D.Flow);
  DevMinPEdit.Text := NumText(D.MinPress);
  DevAreaEdit.Text := NumText(D.Area);
  DevLossEdit.Text := NumText(D.Loss);
  DevStyleCombo.Text := D.Style;
  DevStyleCombo.Enabled := D.Kind = dkSprinkler;
  DevAreaEdit.Enabled := D.Kind = dkSprinkler;
  DevActiveCheck.Checked := D.Active;
end;

procedure TFireToolForm.DevGridSelect(Sender: TObject; aCol, aRow: Integer);
begin
  LoadDeviceEditor(aRow);
end;

procedure TFireToolForm.DevApplyClick(Sender: TObject);
var
  R: Integer;
  D: TFireDevice;
  Kind: TDeviceKind;
begin
  if Length(Devices) = 0 then exit;
  Kind := TDeviceKind(DevKindCombo.ItemIndex + 1);
  for R := Max(DevGrid.Selection.Top, 1) to Min(DevGrid.Selection.Bottom, Length(Devices)) do
  begin
    D := Devices[R - 1];
    if D.Kind <> Kind then D := NewDevice(D.NodeID, Kind);
    D.K := NumOf(DevKEdit.Text, D.K);
    D.Flow := NumOf(DevFlowEdit.Text, D.Flow);
    D.MinPress := NumOf(DevMinPEdit.Text, D.MinPress);
    D.Area := NumOf(DevAreaEdit.Text, D.Area);
    D.Loss := EnsureRange(NumOf(DevLossEdit.Text, D.Loss), 0, 0.9);
    if Kind = dkSprinkler then D.Style := DevStyleCombo.Text else D.Style := '';
    D.Active := DevActiveCheck.Checked;
    Devices[R - 1] := D;
  end;
  firedata.MarkChanged;
  ClearResults;
  SyncNetwork;
  RefreshDevices;
  RefreshResults;
end;

procedure TFireToolForm.AddDeviceAt(NodeIndex: Integer; Kind: TDeviceKind);
var
  D: TFireDevice;
  ID: string;
  I: Integer;
begin
  if project.GetNodeType(NodeIndex) <> ntJunction then exit;
  ID := project.GetID(ctNodes, NodeIndex);
  I := FindDevice(ID);
  D := NewDevice(ID, Kind);
  D.K := NumOf(DevKEdit.Text, D.K);
  D.Flow := NumOf(DevFlowEdit.Text, D.Flow);
  D.MinPress := NumOf(DevMinPEdit.Text, D.MinPress);
  D.Area := NumOf(DevAreaEdit.Text, D.Area);
  D.Loss := EnsureRange(NumOf(DevLossEdit.Text, D.Loss), 0, 0.9);
  if Kind = dkSprinkler then D.Style := DevStyleCombo.Text;
  if I >= 0 then D.Active := Devices[I].Active;
  SetDevice(D);
end;

procedure TFireToolForm.DevPickClick(Sender: TObject);
begin
  if project.GetItemCount(ctNodes) = 0 then exit;
  FPickKind := TDeviceKind(DevKindCombo.ItemIndex + 1);
  Hide;
  MainForm.EnableMainForm(false);
  MainForm.GroupSelectorFrame.OnReturn := @DevPicked;
  MainForm.GroupSelectorFrame.Open(ctNodes, nil);
  MainForm.GroupSelectorFrame.Show;
end;

procedure TFireToolForm.DevPicked(Sender: TObject);
var
  I, N: Integer;
begin
  N := 0;
  with MainForm.GroupSelectorFrame do
  begin
    if GetReturnCode = 1 then
      for I := 1 to project.GetItemCount(ctNodes) do
        if IsSelected(I) and (project.GetNodeType(I) = ntJunction) then
        begin
          AddDeviceAt(I, FPickKind);
          Inc(N);
        end;
    if Visible then Hide;
    Close;
  end;
  MainForm.EnableMainForm(true);
  MainForm.MapFrame.RedrawMap;
  if N > 0 then
  begin
    firedata.MarkChanged;
    ClearResults;
    SyncNetwork;
  end;
  Show;
  RefreshDevices;
  RefreshResults;
  if N > 0 then ShowStatus(Format('%d düğüme %s eklendi.', [N, DevicePresets[FPickKind].Name]));
end;

procedure TFireToolForm.DevCurrentClick(Sender: TObject);
var
  I: Integer;
begin
  I := MainForm.ProjectFrame.SelectedItem[ctNodes];
  if (I < 0) or (I >= project.GetItemCount(ctNodes)) then
  begin
    ShowStatus('Haritada ya da proje ağacında bir düğüm seçin.');
    exit;
  end;
  if project.GetNodeType(I + 1) <> ntJunction then
  begin
    ShowStatus('Cihazlar yalnızca bağlantı düğümlerine (junction) konur.');
    exit;
  end;
  AddDeviceAt(I + 1, TDeviceKind(DevKindCombo.ItemIndex + 1));
  firedata.MarkChanged;
  ClearResults;
  SyncNetwork;
  RefreshDevices;
  RefreshResults;
  ShowStatus(project.GetID(ctNodes, I + 1) + ' düğümüne ' + DevKindCombo.Text + ' eklendi.');
end;

procedure TFireToolForm.DevEndsClick(Sender: TObject);
var
  I, N: Integer;
begin
  SyncNetwork;
  N := 0;
  for I := 0 to High(Nodes) do
    if (Nodes[I].NodeType = ntJunction) and (Length(Nodes[I].Links) = 1)
    and (FindDevice(Nodes[I].ID) < 0) then
    begin
      AddDeviceAt(Nodes[I].Index, dkSprinkler);
      Inc(N);
    end;
  if N > 0 then
  begin
    firedata.MarkChanged;
    ClearResults;
    SyncNetwork;
  end;
  RefreshDevices;
  RefreshResults;
  ShowStatus(Format('%d uç düğüme sprinkler kondu.', [N]));
end;

procedure TFireToolForm.DevDeleteClick(Sender: TObject);
var
  R: Integer;
  IDs: TStringList;
begin
  if Length(Devices) = 0 then exit;
  IDs := TStringList.Create;
  try
    for R := Max(DevGrid.Selection.Top, 1) to Min(DevGrid.Selection.Bottom, Length(Devices)) do
      IDs.Add(Devices[R - 1].NodeID);
    for R := 0 to IDs.Count - 1 do RemoveDevice(IDs[R]);
  finally
    IDs.Free;
  end;
  firedata.MarkChanged;
  ClearResults;
  SyncNetwork;
  RefreshDevices;
  RefreshResults;
end;

procedure TFireToolForm.DevAllOnClick(Sender: TObject);
var
  I: Integer;
begin
  for I := 0 to High(Devices) do Devices[I].Active := true;
  firedata.MarkChanged;
  ClearResults;
  SyncNetwork;
  RefreshDevices;
  RefreshResults;
end;

procedure TFireToolForm.DevAllOffClick(Sender: TObject);
var
  I: Integer;
begin
  for I := 0 to High(Devices) do Devices[I].Active := false;
  firedata.MarkChanged;
  ClearResults;
  SyncNetwork;
  RefreshDevices;
  RefreshResults;
end;

procedure TFireToolForm.DevShowClick(Sender: TObject);
var
  R, I: Integer;
begin
  R := DevGrid.Row;
  if (R < 1) or (R > Length(Devices)) then exit;
  for I := 1 to project.GetItemCount(ctNodes) do
    if SameText(project.GetID(ctNodes, I), Devices[R - 1].NodeID) then
    begin
      MainForm.ProjectFrame.SelectItem(ctNodes, I - 1);
      MainForm.BringToFront;
      exit;
    end;
end;

//---------------------------------------------------------------------
//  Pipes
//---------------------------------------------------------------------

procedure TFireToolForm.LoadPipeEditor(Row: Integer);
var
  P: TFirePipe;
begin
  if (Row < 1) or (Row > Length(FPipeRows)) then exit;
  P := firedata.GetPipe(Links[FPipeRows[Row - 1]].ID);
  if (P.DN > 0) and (SizeIndex(P.DN) >= 0) then PipeDNCombo.ItemIndex := SizeIndex(P.DN) + 1
  else PipeDNCombo.ItemIndex := 0;
  PipeSeriesCombo.ItemIndex := P.Series + 1;
  PipeLockCheck.Checked := P.Locked;
  PipeFitEdit.Text := P.Fittings;
end;

procedure TFireToolForm.PipeGridSelect(Sender: TObject; aCol, aRow: Integer);
begin
  LoadPipeEditor(aRow);
end;

procedure ApplyPipeEdit(const ID: string; DNIdx, SerIdx: Integer; Locked: Boolean;
  const Fits: string);
var
  P: TFirePipe;
begin
  P := firedata.GetPipe(ID);
  if DNIdx > 0 then P.DN := NominalDN[DNIdx - 1] else P.DN := 0;
  P.Series := SerIdx - 1;
  P.Locked := Locked;
  P.Fittings := Trim(Fits);
  firedata.SetPipe(P);
end;

procedure TFireToolForm.PipeApplyClick(Sender: TObject);
var
  R: Integer;
  F: TFitCount;
  Rest: string;
begin
  if Length(FPipeRows) = 0 then exit;
  if not ParseFittings(PipeFitEdit.Text, F, Rest) then
    utils.MsgDlg('Yangın Tesisatı', 'Tanınmayan ekler: ' + Rest + LineEnding +
      'Kullanılabilir kodlar: E90, E45, T, GV, BV, CV, AV, FS.', mtWarning, [mbOK], Self);
  for R := Max(PipeGrid.Selection.Top, 1) to Min(PipeGrid.Selection.Bottom, Length(FPipeRows)) do
    ApplyPipeEdit(Links[FPipeRows[R - 1]].ID, PipeDNCombo.ItemIndex,
      PipeSeriesCombo.ItemIndex, PipeLockCheck.Checked, PipeFitEdit.Text);
  firedata.MarkChanged;
  ClearResults;
  SyncNetwork;
  RefreshPipes;
  RefreshResults;
end;

procedure TFireToolForm.PipePickClick(Sender: TObject);
begin
  if project.GetItemCount(ctLinks) = 0 then exit;
  Hide;
  MainForm.EnableMainForm(false);
  MainForm.GroupSelectorFrame.OnReturn := @PipePicked;
  MainForm.GroupSelectorFrame.Open(ctLinks, nil);
  MainForm.GroupSelectorFrame.Show;
end;

procedure TFireToolForm.PipePicked(Sender: TObject);
var
  I, N: Integer;
begin
  N := 0;
  with MainForm.GroupSelectorFrame do
  begin
    if GetReturnCode = 1 then
      for I := 1 to project.GetItemCount(ctLinks) do
        if IsSelected(I) and (project.GetLinkType(I) in [ltPipe, ltCVPipe]) then
        begin
          ApplyPipeEdit(project.GetID(ctLinks, I), PipeDNCombo.ItemIndex,
            PipeSeriesCombo.ItemIndex, PipeLockCheck.Checked, PipeFitEdit.Text);
          Inc(N);
        end;
    if Visible then Hide;
    Close;
  end;
  MainForm.EnableMainForm(true);
  MainForm.MapFrame.RedrawMap;
  if N > 0 then
  begin
    firedata.MarkChanged;
    ClearResults;
    SyncNetwork;
  end;
  Show;
  RefreshPipes;
  RefreshResults;
  if N > 0 then ShowStatus(Format('%d boruya uygulandı.', [N]));
end;

//---------------------------------------------------------------------
//  Route
//---------------------------------------------------------------------

procedure TFireToolForm.RouteCheckClick(Sender: TObject);
var
  Net: TRouteNet;
  Ok: Boolean;
begin
  ReadSettings;
  RouteLog.Lines.Clear;
  Ok := ParseRoute(RouteMemo.Text, Net, RouteLog.Lines);
  if Ok then
    RouteLog.Lines.Insert(0, 'Tarif geçerli: ' + RouteSummary(Net))
  else
    RouteLog.Lines.Insert(0, 'Tarifte hata var; düzeltip yeniden deneyin.');
end;

procedure TFireToolForm.RouteBuildClick(Sender: TObject);
var
  Net: TRouteNet;
  F, Msg, RText: string;
  D: TSaveDialog;
begin
  ReadSettings;
  RouteLog.Lines.Clear;
  RText := RouteMemo.Text;
  if not ParseRoute(RText, Net, RouteLog.Lines) then
  begin
    RouteLog.Lines.Insert(0, 'Tarifte hata var; ağ oluşturulmadı.');
    exit;
  end;
  RouteLog.Lines.Insert(0, 'Tarif geçerli: ' + RouteSummary(Net));
  if MainForm.SaveFileDlg = mrCancel then exit;
  D := TSaveDialog.Create(Self);
  try
    D.Title := 'Yeni yangın tesisatı projesi';
    D.Filter := 'EPANET girdi dosyası (*.inp)|*.inp';
    D.DefaultExt := 'inp';
    D.Options := D.Options + [ofOverwritePrompt];
    if project.InpFile <> '' then D.InitialDir := ExtractFilePath(project.InpFile);
    D.FileName := 'yangin_hat.inp';
    if not D.Execute then exit;
    F := D.FileName;
  finally
    D.Free;
  end;
  if not WriteRouteProject(Net, RText, F, Msg) then
  begin
    utils.MsgDlg('Yangın Tesisatı', Msg, mtError, [mbOK], Self);
    exit;
  end;
  project.HasChanged := false;
  MainForm.OpenFile(F);
  firedata.EnsureLoaded;
  SelectDesignArea(true, true, true, Msg);
  RefreshAll;
  Tabs.ActivePage := TabIso;
  ShowStatus('Ağ oluşturuldu ve açıldı: ' + ExtractFileName(F) + '.  ' + Msg);
end;

//---------------------------------------------------------------------
//  Isometric
//---------------------------------------------------------------------

procedure TFireToolForm.IsoRotateClick(Sender: TObject);
begin
  IsoView.Rotation := IsoView.Rotation + 1;
end;

procedure TFireToolForm.IsoFitClick(Sender: TObject);
begin
  IsoView.ZoomToFit;
end;

procedure TFireToolForm.IsoPngClick(Sender: TObject);
var
  F, Msg: string;
begin
  if not AskFile(Self, 'Resim olarak kaydet', 'PNG resmi (*.png)|*.png', 'png',
    '_izometrik.png', F) then exit;
  if IsoView.SaveToPng(F, 0, 0, Msg) then ShowStatus(Msg)
  else utils.MsgDlg('Yangın Tesisatı', Msg, mtError, [mbOK], Self);
end;

procedure TFireToolForm.IsoOptionChanged(Sender: TObject);
begin
  if Sender = IsoPlanCheck then IsoView.Iso := not IsoPlanCheck.Checked;
  IsoView.PipeLabels := IsoLabelsCheck.Checked;
  IsoView.NodeLabels := IsoNodesCheck.Checked;
  IsoView.ColorMode := TIsoColorMode(Max(IsoColorCombo.ItemIndex, 0));
end;

procedure TFireToolForm.IsoPicked(Sender: TObject);
begin
  if IsoView.Info <> '' then IsoInfo.Caption := IsoView.Info;
end;

//---------------------------------------------------------------------
//  Form
//---------------------------------------------------------------------

procedure TFireToolForm.FormActivate(Sender: TObject);
begin
  if FShownFor <> project.InpFile then RefreshAll
  else if (Length(Nodes) <> project.GetItemCount(ctNodes))
  or (Length(Links) <> project.GetItemCount(ctLinks)) then RefreshAll;
end;

procedure TFireToolForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  ReadSettings;
  CloseAction := caHide;
end;

end.
