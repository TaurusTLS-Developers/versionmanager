unit ver_dpk;

interface
uses System.Classes, ver_globals;

type
  TDPKProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  public
    class procedure ReplaceInFile(const AFileName : String); override;
  end;

implementation
uses System.IOUtils, System.SysUtils;

{ TDPKProject }

function TDPKProject.ListUnits(AUnits: TStrings; const APath: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to AUnits.Count - 1 do
  begin
    Result := Result + '  ' + ChangeFileExt(AUnits[i], '') + ' in '''+APath
      + AUnits[i] + '''';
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

class procedure TDPKProject.ReplaceInFile(const AFileName: String);
var LProj : TDPKProject;
  LFileContents : String;
  LFileToWrite : String;
begin
  LProj := TDPKProject.Create;
  try
    LFileContents :=  System.IOUtils.TFile.ReadAllText( AFileName);
    LFileToWrite := CalcOutputFile(AFileName);
    if Pos(DPK_DSGN,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, DPK_DSGN, LProj.ListUnits(GDT_Units,'..\..\Source\Design\'),[rfReplaceAll]);
    end;
    if Pos(DPK_RTL,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, DPK_RTL, LProj.ListUnits(GRT_Units,'..\..\Source\'),[rfReplaceAll]);
    end;
    System.IOUtils.TFile.WriteAllText( LFileToWrite, LFileContents );
  finally
    FreeAndNil(LProj);
  end;
end;

function TDPKProject.ReplaceWithMetaData(const AFileContents: String): String;
begin
  Result := AFileContents;
end;

end.
