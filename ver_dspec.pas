unit ver_dspec;

interface
uses System.Classes, ver_globals;

type
  TDSPECProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  public
    function ReplaceUnitsIn(AUnits : TStrings; const APath, AFileContents, APattern : String) : String; override;
    class procedure ReplaceInFile(const AFileName : String); override;
  end;

implementation
uses System.IOUtils, System.SysUtils;

{ TDSPECProject }

function TDSPECProject.ListUnits(AUnits: TStrings; const APath: String): String;
begin
  Result := '';
end;

class procedure TDSPECProject.ReplaceInFile(const AFileName: String);
var
  LProj : TDSPECProject;
  LFileContents : String;
  LFileToWrite : String;
begin
  LProj := TDSPECProject.Create;
  try
    LFileContents :=  System.IOUtils.TFile.ReadAllText( AFileName);
    LFileToWrite := CalcOutputFile(AFileName);
    LFileContents := LProj.ReplaceWithMetaData(LFileContents);
    System.IOUtils.TFile.WriteAllText( LFileToWrite, LFileContents );
  finally
    FreeAndNil(LProj);
  end;
end;

function TDSPECProject.ReplaceUnitsIn(AUnits: TStrings; const APath,
  AFileContents, APattern: String): String;
begin
  Result := ReplaceWithMetaData(AFileContents);
end;

function TDSPECProject.ReplaceWithMetaData(const AFileContents: String): String;
begin
  Result := StringReplace(AFileContents,'{$BUNDLEVERSION}',
   Format('%d.%d.%d',
    [GMajorVersion, GMinorVersion, GBuild]),[rfReplaceAll]);
  Result := StringReplace(Result,'{$COPYRIGHT}',GCopyright,[rfReplaceAll]);
  Result := StringReplace(Result,'{$COMPANY}',GCompanyName,[rfReplaceAll]);

end;

end.
