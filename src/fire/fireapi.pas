{====================================================================
 Project:      EPANET-UI
 Module:       fireapi
 Description:  the part of the EPANET 2.2+ project-handle API used by
               the fire protection design tool
 License:      see LICENSE
=====================================================================}

unit fireapi;

{
 The rest of EPANET-UI works on the engine's single default project
 (the ENxxx functions declared in epanet2.pas). The fire protection tool
 runs its calculations on a copy of the network opened in a project of
 its own, so the user's network, its results and its undo state are
 never touched by a calculation. These declarations use the double
 precision EN_xxx functions of the same DLL.
}

{$mode objfpc}{$H+}

interface

uses
  epanet2;

{$MACRO ON}
{$ifdef MSWINDOWS}
  {$DEFINE fcall := stdcall}
{$else}
  {$DEFINE fcall := cdecl}
{$endif}

{$ifdef UNIX}
  {$DEFINE TimeType:=Int64}
{$else}
  {$DEFINE TimeType:=Integer}
{$endif}

type
  TENProject = Pointer;

function EN_createproject(out ph: TENProject): Integer; fcall; external EpanetLib;
function EN_deleteproject(ph: TENProject): Integer; fcall; external EpanetLib;
function EN_open(ph: TENProject; InpFile, RptFile, OutFile: PAnsiChar): Integer; fcall; external EpanetLib;
function EN_close(ph: TENProject): Integer; fcall; external EpanetLib;
function EN_solveH(ph: TENProject): Integer; fcall; external EpanetLib;
function EN_saveinpfile(ph: TENProject; FileName: PAnsiChar): Integer; fcall; external EpanetLib;

function EN_getcount(ph: TENProject; Obj: Integer; out Count: Integer): Integer; fcall; external EpanetLib;
function EN_getnodeindex(ph: TENProject; ID: PAnsiChar; out Index: Integer): Integer; fcall; external EpanetLib;
function EN_getnodeid(ph: TENProject; Index: Integer; ID: PAnsiChar): Integer; fcall; external EpanetLib;
function EN_getnodetype(ph: TENProject; Index: Integer; out NodeType: Integer): Integer; fcall; external EpanetLib;
function EN_getnodevalue(ph: TENProject; Index, Prop: Integer; out Value: Double): Integer; fcall; external EpanetLib;
function EN_setnodevalue(ph: TENProject; Index, Prop: Integer; Value: Double): Integer; fcall; external EpanetLib;
function EN_getnumdemands(ph: TENProject; Index: Integer; out Count: Integer): Integer; fcall; external EpanetLib;
function EN_setbasedemand(ph: TENProject; Index, DemandIndex: Integer; Value: Double): Integer; fcall; external EpanetLib;
function EN_adddemand(ph: TENProject; Index: Integer; BaseDemand: Double; PatName, DemandName: PAnsiChar): Integer; fcall; external EpanetLib;
function EN_setdemandpattern(ph: TENProject; Index, DemandIndex, PatIndex: Integer): Integer; fcall; external EpanetLib;
function EN_setdemandmodel(ph: TENProject; Model: Integer; Pmin, Preq, Pexp: Double): Integer; fcall; external EpanetLib;

function EN_getlinkindex(ph: TENProject; ID: PAnsiChar; out Index: Integer): Integer; fcall; external EpanetLib;
function EN_getlinkid(ph: TENProject; Index: Integer; ID: PAnsiChar): Integer; fcall; external EpanetLib;
function EN_getlinktype(ph: TENProject; Index: Integer; out LinkType: Integer): Integer; fcall; external EpanetLib;
function EN_getlinknodes(ph: TENProject; Index: Integer; out Node1, Node2: Integer): Integer; fcall; external EpanetLib;
function EN_getlinkvalue(ph: TENProject; Index, Prop: Integer; out Value: Double): Integer; fcall; external EpanetLib;
function EN_setlinkvalue(ph: TENProject; Index, Prop: Integer; Value: Double): Integer; fcall; external EpanetLib;

function EN_getoption(ph: TENProject; Option: Integer; out Value: Double): Integer; fcall; external EpanetLib;
function EN_setoption(ph: TENProject; Option: Integer; Value: Double): Integer; fcall; external EpanetLib;
function EN_setflowunits(ph: TENProject; Units: Integer): Integer; fcall; external EpanetLib;
function EN_settimeparam(ph: TENProject; Param: Integer; Value: TimeType): Integer; fcall; external EpanetLib;
function EN_setstatusreport(ph: TENProject; Level: Integer): Integer; fcall; external EpanetLib;
function EN_getstatistic(ph: TENProject; StatType: Integer; out Value: Double): Integer; fcall; external EpanetLib;

function EN_geterror(ErrCode: Integer; Msg: PAnsiChar; MaxLen: Integer): Integer; fcall; external EpanetLib;

function EngineErrorText(ErrCode: Integer): string;

implementation

uses
  SysUtils;

function EngineErrorText(ErrCode: Integer): string;
var
  Buf: array[0..EN_MAXMSG] of AnsiChar;
begin
  Buf[0] := #0;
  EN_geterror(ErrCode, @Buf[0], EN_MAXMSG);
  Result := Format('%d: %s', [ErrCode, string(PAnsiChar(@Buf[0]))]);
end;

end.
