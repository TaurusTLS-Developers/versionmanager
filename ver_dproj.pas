unit ver_dproj;

interface
uses System.Classes, ver_globals;

type
  TDPROJProject = class(TProjectFile)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; override;
    function ReplaceWithMetaData(const AFileContents : String) : String; override;
  public
    class procedure ReplaceInFile(const AFileName : String); override;
  end;

implementation
uses System.IOUtils, System.SysUtils, System.Variants, Xml.omnixmldom, Xml.xmldom, Xml.XMLIntf, Xml.XMLDoc;

{ TDPROJProject }

function TDPROJProject.ListUnits(AUnits: TStrings; const APath: String): String;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to AUnits.Count - 1 do
  begin
     Result := Result + '		<DCCReference Include="' + APath + AUnits[i] + '"/>' + sLineBreak;
  end;
end;

class procedure TDPROJProject.ReplaceInFile(const AFileName: String);
var
  LProj : TDPROJProject;
  LFileContents : String;
  LFileToWrite : String;
  LWarn : Boolean;
begin
  LProj := TDPROJProject.Create;
  try
    LFileContents :=  System.IOUtils.TFile.ReadAllText( AFileName);
    LFileToWrite := CalcOutputFile(AFileName);
    if Pos(DPROJ_DSGN,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, DPROJ_DSGN, LProj.ListUnits(GDT_Units,'..\..\Source\Design\'),[rfReplaceAll]);
    end;
    if Pos(DPROJ_RTL,LFileContents) > 0 then
    begin
      LFileContents := StringReplace( LFileContents, DPROJ_RTL, LProj.ListUnits(GRT_Units,'..\..\Source\'),[rfReplaceAll]);
    end;
    LFileContents := LProj.ReplaceWithMetaData(LFileContents);
    System.IOUtils.TFile.WriteAllText( LFileToWrite, LFileContents );
  finally
    FreeAndNil(LProj);
  end;
end;

function TDPROJProject.ReplaceWithMetaData(const AFileContents: String): String;
var
  LXMLDoc : TXMLDocument;
  LRoot, LXMLNode: IXMLNode;
  LKeys: TStringList;
  LVersion, LBundleVersion, LShortVersion, LCondition: string;
  i: Integer;

  procedure SetKey(const AName, AValue: string);
  begin
    LKeys.Values[AName] := AValue;
  end;

begin
  LVersion := Format('%d.%d.%d.%d',
    [GMajorVersion, GMinorVersion, GRelease, GBuild]);
  LShortVersion := Format('%d.%d.%d',
    [GMajorVersion, GMinorVersion, GRelease]);
  LBundleVersion := Format('%d.%d.%d',
    [GMajorVersion, GMinorVersion, GBuild]);
  LKeys := TStringList.Create;
  try
    LKeys.Delimiter := ';';
    LKeys.StrictDelimiter := True;
    LKeys.QuoteChar := #0;
    LXMLDoc := TXMLDocument.Create(nil);
    try
      LXMLDoc.DOMVendor := GetDOMVendor(sOmniXmlVendor);
      LXMLDoc.LoadFromXML(AFileContents);
      LXMLDoc.Active := True;
      LRoot := LXMLDoc.DocumentElement;
      for i := 0 to LRoot.ChildNodes.Count - 1 do
      begin
        LXMLNode := LRoot.ChildNodes[i];
        if LXMLNode.NodeName <> 'PropertyGroup' then
          Continue;
        LCondition := '';
        if LXMLNode.HasAttribute('Condition') then
          LCondition := VarToStr(LXMLNode.Attributes['Condition']);
        if not VarIsNull(LXMLNode['VerInfo_Build']) then
          LXMLNode['VerInfo_Build'] := GBuild;
        if VarIsNull(LXMLNode['VerInfo_Keys']) then
          Continue;

        LKeys.DelimitedText := VarToStr(LXMLNode['VerInfo_Keys']);
        if (Pos('Android', LCondition) > 0) or
          (LKeys.IndexOfName('versionCode') >= 0) or
          (LKeys.IndexOfName('versionName') >= 0) or
          (LKeys.IndexOfName('minSdkVersion') >= 0) then
        begin
          SetKey('versionCode', IntToStr(GBuild));
          SetKey('versionName', LVersion);
        end
        else if (Pos('iOS', LCondition) > 0) or
          (Pos('OSX', LCondition) > 0) or
          (LKeys.IndexOfName('CFBundleVersion') >= 0) or
          (LKeys.IndexOfName('CFBundleIdentifier') >= 0) then
        begin
          SetKey('CFBundleVersion', LBundleVersion);
          SetKey('CFBundleShortVersionString', LShortVersion);
        end
        else
        begin
          SetKey('CompanyName', GCompanyName);
          SetKey('FileVersion', LVersion);
          SetKey('ProductVersion', LVersion);
          SetKey('LegalCopyright', GCopyright);
        end;
        // Keep SDK levels, bundle identity and custom metadata from the template.
        LXMLNode['VerInfo_Keys'] := LKeys.DelimitedText;
      end;
      LXMLDoc.SaveToXML(Result)
    finally
      FreeAndNil(LXMLDoc);
    end;
  finally
    LKeys.Free;
  end;
end;

end.
