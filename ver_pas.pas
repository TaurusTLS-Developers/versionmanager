unit ver_pas;

interface
uses System.Classes, ver_globals;

type
  TPASProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  end;

implementation
uses SysUtils;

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

function TPASProject.ReplaceWithMetaData(const AFileContents: String): String;
begin
  Result := AFileContents;
end;

end.
