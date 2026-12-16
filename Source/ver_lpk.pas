unit ver_lpk;

interface
uses ver_globals, System.Classes;

type
  TLPKProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  public
    class procedure ReplaceInFile(const AFileName : String); override;
  end;

implementation
uses System.IOUtils, System.SysUtils, xmldom, Xml.XMLIntf, Xml.XMLDoc;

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

class procedure TLPKProject.ReplaceInFile(const AFileName: String);
var LProj : TLPKProject;
  LFileContents : String;
  LFileToWrite : String;
begin
  LProj := TLPKProject.Create;
  try
    LFileContents :=  System.IOUtils.TFile.ReadAllText( AFileName);
    LFileToWrite := CalcOutputFile(AFileName);
    if Pos(LPK_DSGN,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, LPK_DSGN, LProj.ListUnits(GDT_Units, '..\..\Source\Design\'),[rfReplaceAll]);
    end;
    if Pos(LPK_RTL,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, LPK_RTL, LProj.ListUnits(GRT_Units, '..\..\Source\'),[rfReplaceAll]);
    end;
    LFileContents := LProj.ReplaceWithMetaData(LFileContents);
    System.IOUtils.TFile.WriteAllText( LFileToWrite, LFileContents );
  finally
    FreeAndNil(LProj);
  end;
end;

function TLPKProject.ReplaceWithMetaData(const AFileContents: String): String;
var
  LXMLDoc : IXMLDocument;
  LRoot, LXMLNode: IXMLNode;
  i : Integer;
  LFileContents : UTF8String;
begin
  LXMLDoc := NewXMLDocument;

  LXMLDoc.LoadFromXML(AFileContents);
  LXMLDoc.Options := LXMLDoc.Options + [doNodeAutoIndent];
  LXMLDoc.Encoding := 'UTF-8';
  LXMLDoc.NodeIndentStr := '  ';
  LXMLDoc.Active := True;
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

  //Do things through a UTF8String before passing to Result to
  //force UTF8-encoding for the XML output and specify that in
  //the XML Prolog.
  LXMLDoc.SaveToXML(LFileContents);
  //Add EOL after XML Prolog.
  Result := InjectEOLAfterProlog(FormatXMLData(LFileContents));
end;

end.
