unit ver_lpk;

interface
uses ver_globals, System.Classes, System.SysUtils;

type
  TLPKProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  end;

implementation
uses Xml.xmldom, Xml.XMLIntf, Xml.XMLDoc;

{ TLPKProject }

function TLPKProject.ListUnits(AUnits: TStrings; const APath : String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to AUnits.Count - 1 do
  begin
    Result := Result + #9#9#9+'<Item>' + sLineBreak;
    Result := Result + #9#9#9#9+'<Filename Value="'+ APath + AUnits[i] + '"/>' + sLineBreak;
    if GRegister.IndexOf(AUnits[i]) > -1 then
    begin
      Result := Result + #9#9#9#9+'<HasRegisterProc Value="True"/>'  + sLineBreak;
    end;
    Result := Result + #9#9#9#9+'<UnitName Value="' + ChangeFileExt(AUnits[i],
      '') + '"/>' + sLineBreak;
    Result := Result + #9#9#9+'</Item>';
    if i < AUnits.Count -1 then
    begin
      Result := Result + sLineBreak;
    end;
  end;
end;

function TLPKProject.ReplaceWithMetaData(const AFileContents: String): String;
var
  LXMLDoc : TXMLDocument;
  LRoot, LXMLNode: IXMLNode;
  i : Integer;
begin
  LXMLDoc := TXMLDocument.Create(nil);
  try
    LXMLDoc.LoadFromXML(AFileContents);
    LRoot := LXMLDoc.DocumentElement;
    for i := 0 to LRoot.ChildNodes.Count - 1 do
    begin
      LXMLNode := LRoot.ChildNodes[i];
      LXMLNode.ChildNodes['Author'].Attributes['Value'] := GCompanyName;
      LXMLNode.ChildNodes.Delete('Version');
      LXMLNode.ChildNodes['Version'].Attributes['Major'] := GMajorVersion;
      if GMinorVersion <> 0 then
      begin
        LXMLNode.ChildNodes['Version'].Attributes['Minor'] := GMinorVersion;
      end;
      if GRelease <> 0 then
      begin
        LXMLNode.ChildNodes['Version'].Attributes['Release'] := GRelease;
      end;
      if GBuild <> 0 then
      begin
        LXMLNode.ChildNodes['Version'].Attributes['Build'] := GBuild;
      end;
    end;

  finally
    FreeAndNil(LXMLDoc);
  end;
end;

end.
