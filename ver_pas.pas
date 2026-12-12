unit ver_pas;

interface
uses System.Classes, ver_globals;

type
  TPASProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  public
    class procedure ReplaceInFile(const AFileName : String); override;
  end;

implementation
uses System.IOUtils, System.SysUtils;

{ TPASProject }

function TPASProject.ListUnits(AUnits: TStrings; const APath: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to AUnits.Count - 1 do
  begin
    Result := Result + '  ' + ChangeFileExt(AUnits[i], '');
    if i = AUnits.Count - 1 then
    begin
      Result := Result + ';';
    end
    else
    begin
      Result := Result + ',' + sLineBreak;
    end;
  end;
end;

class procedure TPASProject.ReplaceInFile(const AFileName: String);
var LProj : TPASProject;
  LFileContents : String;
  LFileToWrite : String;
begin
  LProj := TPASProject.Create;
  try
    LFileContents :=  System.IOUtils.TFile.ReadAllText( AFileName);
    LFileToWrite := CalcOutputFile(AFileName);
    if Pos(PAS_DSGN,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, PAS_DSGN, LProj.ListUnits(GDT_Units,''),[rfReplaceAll]);
    end;
    if  Pos(PAS_RTL,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, PAS_RTL, LProj.ListUnits(GRT_Units,''),[rfReplaceAll]);
    end;
    System.IOUtils.TFile.WriteAllText( LFileToWrite, LFileContents );
  finally
    FreeAndNil(LProj);
  end;
end;

function TPASProject.ReplaceWithMetaData(const AFileContents: String): String;
begin
  Result := AFileContents;
end;

end.
