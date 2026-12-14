{====================================================================
 Project:      EPANET-UI
 Module:       firexlsx
 Description:  writes simple Excel (.xlsx) workbooks: text and number
               cells, a header style and column widths
 License:      see LICENSE
=====================================================================}

unit firexlsx;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  xsNormal = 0;
  xsHeader = 1;
  xsNum0   = 2;
  xsNum1   = 3;
  xsNum2   = 4;
  xsNum3   = 5;
  xsTitle  = 6;
  xsBold   = 7;

type
  TXlsxCell = record
    IsNum: Boolean;
    Text:  string;
    Num:   Double;
    Style: Integer;
  end;

  TXlsxRow = array of TXlsxCell;

  TXlsxSheet = class
  private
    FRows:   array of TXlsxRow;
    FWidths: array of Double;
    procedure Put(const Cell: TXlsxCell);
  public
    Name: string;
    constructor Create(const AName: string);
    procedure NewRow;
    procedure Text(const S: string; Style: Integer = xsNormal);
    procedure Num(V: Double; Decimals: Integer = 2);
    procedure Skip;
    procedure Width(Col: Integer; W: Double);
    function  XML: string;
  end;

  TXlsxBook = class
  private
    FSheets: TList;
  public
    constructor Create;
    destructor Destroy; override;
    function  AddSheet(const AName: string): TXlsxSheet;
    procedure SaveToFile(const FileName: string);
  end;

implementation

uses
  Math, zipper;

var
  XFormat: TFormatSettings;

function Esc(const S: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case C of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': Result := Result + '&quot;';
      #9:  Result := Result + ' ';
      #10, #13: Result := Result + ' ';
    else
      if Ord(C) >= 32 then Result := Result + C;
    end;
  end;
end;

function ColName(C: Integer): string;
begin
  Result := '';
  Inc(C);
  while C > 0 do
  begin
    Result := Chr(Ord('A') + (C - 1) mod 26) + Result;
    C := (C - 1) div 26;
  end;
end;

{ TXlsxSheet }

constructor TXlsxSheet.Create(const AName: string);
begin
  inherited Create;
  Name := AName;
end;

procedure TXlsxSheet.NewRow;
begin
  SetLength(FRows, Length(FRows) + 1);
end;

procedure TXlsxSheet.Put(const Cell: TXlsxCell);
var
  R: Integer;
begin
  if Length(FRows) = 0 then NewRow;
  R := High(FRows);
  SetLength(FRows[R], Length(FRows[R]) + 1);
  FRows[R][High(FRows[R])] := Cell;
end;

procedure TXlsxSheet.Text(const S: string; Style: Integer);
var
  Cell: TXlsxCell;
begin
  Cell.IsNum := false;
  Cell.Text := S;
  Cell.Num := 0;
  Cell.Style := Style;
  Put(Cell);
end;

procedure TXlsxSheet.Num(V: Double; Decimals: Integer);
var
  Cell: TXlsxCell;
begin
  Cell.IsNum := true;
  Cell.Text := '';
  Cell.Num := V;
  case Decimals of
    0: Cell.Style := xsNum0;
    1: Cell.Style := xsNum1;
    2: Cell.Style := xsNum2;
  else
    Cell.Style := xsNum3;
  end;
  Put(Cell);
end;

procedure TXlsxSheet.Skip;
begin
  Text('');
end;

procedure TXlsxSheet.Width(Col: Integer; W: Double);
var
  I: Integer;
begin
  if Col >= Length(FWidths) then
  begin
    I := Length(FWidths);
    SetLength(FWidths, Col + 1);
    while I < Col do
    begin
      FWidths[I] := 0;
      Inc(I);
    end;
  end;
  FWidths[Col] := W;
end;

function TXlsxSheet.XML: string;
var
  S: TStringList;
  R, C: Integer;
  Cell: TXlsxCell;
  Line: string;
begin
  S := TStringList.Create;
  try
    S.Add('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    S.Add('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    if Length(FWidths) > 0 then
    begin
      S.Add('<cols>');
      for C := 0 to High(FWidths) do
        if FWidths[C] > 0 then
          S.Add(Format('<col min="%d" max="%d" width="%s" customWidth="1"/>',
            [C + 1, C + 1, FloatToStr(FWidths[C], XFormat)]));
      S.Add('</cols>');
    end;
    S.Add('<sheetData>');
    for R := 0 to High(FRows) do
    begin
      Line := Format('<row r="%d">', [R + 1]);
      for C := 0 to High(FRows[R]) do
      begin
        Cell := FRows[R][C];
        if Cell.IsNum then
        begin
          if IsNan(Cell.Num) or IsInfinite(Cell.Num) then continue;
          Line := Line + Format('<c r="%s%d" s="%d"><v>%s</v></c>',
            [ColName(C), R + 1, Cell.Style, FloatToStr(Cell.Num, XFormat)]);
        end
        else if Cell.Text <> '' then
          Line := Line + Format('<c r="%s%d" s="%d" t="inlineStr"><is><t xml:space="preserve">%s</t></is></c>',
            [ColName(C), R + 1, Cell.Style, Esc(Cell.Text)]);
      end;
      S.Add(Line + '</row>');
    end;
    S.Add('</sheetData>');
    S.Add('</worksheet>');
    Result := S.Text;
  finally
    S.Free;
  end;
end;

{ TXlsxBook }

constructor TXlsxBook.Create;
begin
  inherited Create;
  FSheets := TList.Create;
end;

destructor TXlsxBook.Destroy;
var
  I: Integer;
begin
  for I := 0 to FSheets.Count - 1 do TXlsxSheet(FSheets[I]).Free;
  FSheets.Free;
  inherited Destroy;
end;

function TXlsxBook.AddSheet(const AName: string): TXlsxSheet;
begin
  Result := TXlsxSheet.Create(AName);
  FSheets.Add(Result);
end;

procedure TXlsxBook.SaveToFile(const FileName: string);
const
  NsMain = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  NsRel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  NsPkg = 'http://schemas.openxmlformats.org/package/2006/relationships';
  CtSheet = 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml';
var
  Zip: TZipper;
  Streams: TList;
  Types_, Rels, WbRels, Workbook, Styles: string;
  I: Integer;

  procedure AddPart(const Name, Content: string);
  var
    St: TStringStream;
  begin
    St := TStringStream.Create(Content);
    Streams.Add(St);
    Zip.Entries.AddFileEntry(St, Name);
  end;

begin
  Types_ := '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
    '<Default Extension="xml" ContentType="application/xml"/>' +
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>';
  for I := 0 to FSheets.Count - 1 do
    Types_ := Types_ + Format('<Override PartName="/xl/worksheets/sheet%d.xml" ContentType="%s"/>',
      [I + 1, CtSheet]);
  Types_ := Types_ + '</Types>';

  Rels := '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="' + NsPkg + '">' +
    '<Relationship Id="rId1" Type="' + NsRel + '/officeDocument" Target="xl/workbook.xml"/>' +
    '</Relationships>';

  Workbook := '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<workbook xmlns="' + NsMain + '" xmlns:r="' + NsRel + '"><sheets>';
  WbRels := '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="' + NsPkg + '">';
  for I := 0 to FSheets.Count - 1 do
  begin
    Workbook := Workbook + Format('<sheet name="%s" sheetId="%d" r:id="rId%d"/>',
      [Esc(Copy(TXlsxSheet(FSheets[I]).Name, 1, 31)), I + 1, I + 1]);
    WbRels := WbRels + Format('<Relationship Id="rId%d" Type="%s/worksheet" Target="worksheets/sheet%d.xml"/>',
      [I + 1, NsRel, I + 1]);
  end;
  Workbook := Workbook + '</sheets></workbook>';
  WbRels := WbRels + Format('<Relationship Id="rId%d" Type="%s/styles" Target="styles.xml"/>',
    [FSheets.Count + 1, NsRel]) + '</Relationships>';

  // Styles: 0 normal, 1 header, 2..5 numbers with 0..3 decimals,
  // 6 title, 7 bold
  Styles := '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<styleSheet xmlns="' + NsMain + '">' +
    '<numFmts count="2"><numFmt numFmtId="164" formatCode="0.0"/>' +
    '<numFmt numFmtId="165" formatCode="0.000"/></numFmts>' +
    '<fonts count="3">' +
    '<font><sz val="10"/><name val="Arial"/></font>' +
    '<font><b/><sz val="10"/><name val="Arial"/></font>' +
    '<font><b/><sz val="13"/><name val="Arial"/></font>' +
    '</fonts>' +
    '<fills count="3"><fill><patternFill patternType="none"/></fill>' +
    '<fill><patternFill patternType="gray125"/></fill>' +
    '<fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/><bgColor indexed="64"/></patternFill></fill>' +
    '</fills>' +
    '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>' +
    '<border><left/><right/><top/><bottom style="thin"><color auto="1"/></bottom><diagonal/></border></borders>' +
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
    '<cellXfs count="8">' +
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"><alignment wrapText="1" vertical="center"/></xf>' +
    '<xf numFmtId="1" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +
    '<xf numFmtId="2" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +
    '</cellXfs>' +
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>' +
    '</styleSheet>';

  Streams := TList.Create;
  Zip := TZipper.Create;
  try
    Zip.FileName := FileName;
    AddPart('[Content_Types].xml', Types_);
    AddPart('_rels/.rels', Rels);
    AddPart('xl/workbook.xml', Workbook);
    AddPart('xl/_rels/workbook.xml.rels', WbRels);
    AddPart('xl/styles.xml', Styles);
    for I := 0 to FSheets.Count - 1 do
      AddPart(Format('xl/worksheets/sheet%d.xml', [I + 1]),
        TXlsxSheet(FSheets[I]).XML);
    Zip.ZipAllFiles;
  finally
    Zip.Free;
    for I := 0 to Streams.Count - 1 do TStringStream(Streams[I]).Free;
    Streams.Free;
  end;
end;

initialization
  XFormat := DefaultFormatSettings;
  XFormat.DecimalSeparator := '.';
  XFormat.ThousandSeparator := #0;

end.
