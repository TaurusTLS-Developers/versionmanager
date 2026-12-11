unit ver_globals;

interface
uses
  System.Classes, System.SysUtils;

const
 DPK_DSGN =  '{$DPK_FILES_DT}';
 DPK_RTL = '{$DPK_FILES_RT}';
 DPROJ_DSGN = '{$DPROJ_FILES_DT}';
 DPROJ_RTL = '{$DPROJ_FILES_RT}';
 PAS_DSGN = '{$PAS_FILES_DT}';
 PAS_RTL = '{$PAS_FILES_RT}';
 LPK_DSGN = '{$LPK_FILES_DT}';
 LPK_RTL = '{$LPK_FILES_RT}';

type
  TProjectFile = class(TObject)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; virtual; abstract;
    function ReplaceWithMetaData(const AFileContents : String) : String; virtual; abstract;
  public
    function ReplaceUnitsIn(AUnits : TStrings; const APath, AFileContents, APattern : String) : String; virtual;

  end;

var
  GRT_Units, GDT_Units, GRegister : TStrings;
  GMajorVersion, GMinorVersion, GRelease, GBuild: Integer;
  GCompanyName, GCopyright : String;

procedure IterateThroughSourceDir(AExcludeFile : TStrings; const ASrcRootDir : String);

implementation
uses IOUtils;

procedure IterateThroughSourceDir(AExcludeFile : TStrings; const ASrcRootDir : String);
var
  LCurFile: TSearchRec;
begin
  GRT_Units.Clear;
  GDT_Units.Clear;
  GRegister.Clear;
  if FindFirst(IOUtils.TPath.Combine([ASrcRootDir,'Source','*.pas']), faAnyFile, LCurFile) = 0 then
  begin
    repeat
      if (LCurFile.Attr and faDirectory) = 0 then
      begin
        if AExcludeFile.IndexOf(LCurFile.Name) = -1 then
        begin
          GRT_Units.Add(LCurFile.Name);
        end;
      end;
    until FindNext(LCurFile) <> 0;
    FindClose(LCurFile);
  end;
  if FindFirst(IOUtils.TPath.Combine([ASrcRootDir,'Source','Design','*.pas']), faAnyFile, LCurFile) = 0 then
  begin
    repeat
      GDT_Units.Add(LCurFile.Name);
      if Pos('procedure Register;', IOUtils.TFile.ReadAllText(IOUtils.TPath.Combine([ASrcRootDir,'Source','Design',LCurFile.Name]))) > 0 then
      begin
        GRegister.Add(LCurFile.Name);
      end;
    until FindNext(LCurFile) <> 0;
    FindClose(LCurFile);
  end;
end;

{ TProjectFile }

function TProjectFile.ReplaceUnitsIn(AUnits: TStrings; const APath,
  AFileContents, APattern: String): String;
begin
  Result := System.SysUtils.StringReplace(AFileContents,APattern,ListUnits(AUnits,APath),[]);
  Result := ReplaceWithMetaData(Result);
end;

initialization
  GRT_Units := TStringList.Create;
  GDT_Units := TStringList.Create;
  GRegister := TStringList.Create;
finalization
  FreeAndNil(GRegister);
  FreeAndNil(GDT_Units);
  FreeAndNil(GRT_Units);
end.
