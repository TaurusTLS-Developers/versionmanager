unit VersionManager.Tests.Xml;

interface

uses
  System.SysUtils,
  System.IOUtils,
  Xml.XMLIntf,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Xml;

type
  [TestFixture]
  TVersionManagerXmlTests = class
  private
    FTempDir: string;
    FXmlIO: TXmlDocumentIO;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure XmlDocumentIO_LoadFromStringAndSaveToFile_RoundTripsWithOmniXml;

    [Test]
    procedure XmlDocumentIO_LoadFromFile_RejectsMissingOversizedBinaryAndMalformedXml;

    [Test]
    procedure XmlNodeQueryAndEditor_FindByPathAndEnsurePath_NavigatesAndCreatesHierarchy;

    [Test]
    procedure XmlNodeQuery_FindByAttributeAndFindAllByTag_MatchesNestedElements;

    [Test]
    procedure XmlNodeEditor_SetAttributeAndRemoveChildElements_MutatesDomCleanly;

    [Test]
    procedure XmlIO_FormatXml_PrettyPrintsIndentedAndOmitsXmlDeclarationWhenConfigured;
  end;

implementation

procedure TVersionManagerXmlTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'XmlTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
  FXmlIO := TXmlDocumentIO.Create;
end;

procedure TVersionManagerXmlTests.TearDown;
begin
  FreeAndNil(FXmlIO);
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerXmlTests.XmlDocumentIO_LoadFromStringAndSaveToFile_RoundTripsWithOmniXml;
var
  LDoc: IXMLDocument;
  LReloaded: IXMLDocument;
  LOutPath: string;
  LBytes: TBytes;
  LNode: IXMLNode;
begin
  LDoc := FXmlIO.LoadFromString(
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<Project><PropertyGroup><VerInfo_MajorVer>1</VerInfo_MajorVer></PropertyGroup></Project>',
    'inline.xml');

  Assert.IsNotNull(LDoc);
  Assert.AreEqual('Project', LDoc.DocumentElement.NodeName);

  LOutPath := TPath.Combine(TPath.Combine(FTempDir, 'nested'), 'sample.dproj');
  FXmlIO.SaveToFile(LDoc, LOutPath);
  Assert.IsTrue(TFile.Exists(LOutPath));

  // Verify output has no UTF-8 BOM (EF BB BF).
  LBytes := TFile.ReadAllBytes(LOutPath);
  Assert.IsTrue(Length(LBytes) > 3);
  Assert.IsFalse((LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF));

  LReloaded := FXmlIO.LoadFromFile(LOutPath);
  LNode := TXmlNodeQuery.FindByPath(LReloaded.DocumentElement, 'PropertyGroup/VerInfo_MajorVer');
  Assert.IsNotNull(LNode);
  Assert.AreEqual('1', LNode.Text);
end;

procedure TVersionManagerXmlTests.XmlDocumentIO_LoadFromFile_RejectsMissingOversizedBinaryAndMalformedXml;
var
  LOversizedPath: string;
  LBinaryPath: string;
  LMalformedPath: string;
  LSmallIO: TXmlDocumentIO;
begin
  LOversizedPath := TPath.Combine(FTempDir, 'large.xml');
  TFile.WriteAllText(LOversizedPath, '<Root>' + StringOfChar('X', 64) + '</Root>', TEncoding.UTF8);

  LBinaryPath := TPath.Combine(FTempDir, 'binary.xml');
  TFile.WriteAllBytes(LBinaryPath, TBytes.Create(Ord('<'), Ord('a'), 0, Ord('>')));

  LMalformedPath := TPath.Combine(FTempDir, 'bad.xml');
  TFile.WriteAllText(LMalformedPath, '<Root><Unclosed></Root>', TEncoding.UTF8);

  Assert.WillRaise(
    procedure
    begin
      FXmlIO.LoadFromFile(TPath.Combine(FTempDir, 'missing.xml'));
    end,
    EConfigError);

  LSmallIO := TXmlDocumentIO.Create(16);
  try
    Assert.WillRaise(
      procedure
      begin
        LSmallIO.LoadFromFile(LOversizedPath);
      end,
      EConfigError);
  finally
    LSmallIO.Free;
  end;

  Assert.WillRaise(
    procedure
    begin
      FXmlIO.LoadFromFile(LBinaryPath);
    end,
    EXmlTransformError);

  Assert.WillRaise(
    procedure
    begin
      FXmlIO.LoadFromFile(LMalformedPath);
    end,
    EXmlTransformError);

  Assert.WillRaise(
    procedure
    begin
      FXmlIO.LoadFromString('   ');
    end,
    EXmlTransformError);
end;

procedure TVersionManagerXmlTests.XmlNodeQueryAndEditor_FindByPathAndEnsurePath_NavigatesAndCreatesHierarchy;
var
  LDoc: IXMLDocument;
  LFound: IXMLNode;
  LCreated: IXMLNode;
begin
  LDoc := FXmlIO.LoadFromString('<CONFIG><Package><Name Value="Pkg"/></Package></CONFIG>');

  LFound := TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Package/Name');
  Assert.IsNotNull(LFound);
  Assert.AreEqual('Pkg', TXmlNodeQuery.GetAttribute(LFound, 'Value'));

  Assert.IsNull(TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'package/name'));
  Assert.IsNull(TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Package/Missing'));

  LCreated := TXmlNodeEditor.EnsurePath(LDoc.DocumentElement, 'Package/Version/Major');
  Assert.IsNotNull(LCreated);
  TXmlNodeEditor.SetAttribute(LCreated, 'Value', '2');

  Assert.AreEqual('2',
    TXmlNodeQuery.GetAttribute(
      TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Package/Version/Major'),
      'Value'));

  Assert.WillRaise(
    procedure
    begin
      TXmlNodeEditor.EnsurePath(nil, 'A/B');
    end,
    EXmlTransformError);
end;

procedure TVersionManagerXmlTests.XmlNodeQuery_FindByAttributeAndFindAllByTag_MatchesNestedElements;
var
  LDoc: IXMLDocument;
  LMatch: IXMLNode;
  LAll: TXmlNodeList;
  LDirect: TXmlNodeList;
begin
  LDoc := FXmlIO.LoadFromString(
    '<Project>' +
    '  <ItemGroup Label="Units">' +
    '    <DCCReference Include="A.pas"/>' +
    '    <DCCReference Include="B.pas"/>' +
    '  </ItemGroup>' +
    '  <ItemGroup Label="Other">' +
    '    <DCCReference Include="C.pas"/>' +
    '  </ItemGroup>' +
    '</Project>');

  LMatch := TXmlNodeQuery.FindByAttribute(LDoc.DocumentElement, 'ItemGroup', 'Label', 'Units');
  Assert.IsNotNull(LMatch);
  Assert.AreEqual('Units', TXmlNodeQuery.GetAttribute(LMatch, 'Label'));

  Assert.IsNull(TXmlNodeQuery.FindByAttribute(LDoc.DocumentElement, 'ItemGroup', 'Label', 'Missing'));

  LAll := TXmlNodeQuery.FindAllByTag(LDoc.DocumentElement, 'DCCReference', True);
  try
    Assert.AreEqual(3, LAll.Count);
  finally
    LAll.Free;
  end;

  LDirect := TXmlNodeQuery.FindAllByTag(LMatch, 'DCCReference', False);
  try
    Assert.AreEqual(2, LDirect.Count);
    Assert.AreEqual('A.pas', TXmlNodeQuery.GetAttribute(LDirect[0], 'Include'));
    Assert.AreEqual('B.pas', TXmlNodeQuery.GetAttribute(LDirect[1], 'Include'));
  finally
    LDirect.Free;
  end;
end;

procedure TVersionManagerXmlTests.XmlNodeEditor_SetAttributeAndRemoveChildElements_MutatesDomCleanly;
var
  LDoc: IXMLDocument;
  LGroup: IXMLNode;
  LRemaining: TXmlNodeList;
begin
  LDoc := FXmlIO.LoadFromString(
    '<Root>' +
    '  <Group Key="Old">' +
    '    <Keep/>' +
    '    <Item Name="One"/>' +
    '    <Item Name="Two"/>' +
    '  </Group>' +
    '</Root>');

  LGroup := TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Group');
  Assert.AreEqual('Old', TXmlNodeQuery.GetAttribute(LGroup, 'Key'));
  Assert.AreEqual('fallback', TXmlNodeQuery.GetAttribute(LGroup, 'Missing', 'fallback'));

  TXmlNodeEditor.SetAttribute(LGroup, 'Key', 'New');
  Assert.AreEqual('New', TXmlNodeQuery.GetAttribute(LGroup, 'Key'));

  TXmlNodeEditor.RemoveChildElements(LGroup, 'Item');
  LRemaining := TXmlNodeQuery.FindAllByTag(LGroup, '', False);
  try
    Assert.AreEqual(1, LRemaining.Count);
    Assert.AreEqual('Keep', LRemaining[0].NodeName);
  finally
    LRemaining.Free;
  end;

  TXmlNodeEditor.RemoveChildElements(LGroup);
  LRemaining := TXmlNodeQuery.FindAllByTag(LGroup, '', False);
  try
    Assert.AreEqual(0, LRemaining.Count);
  finally
    LRemaining.Free;
  end;
end;

procedure TVersionManagerXmlTests.XmlIO_FormatXml_PrettyPrintsIndentedAndOmitsXmlDeclarationWhenConfigured;
var
  LDoc: IXMLDocument;
  LWithDecl: string;
  LWithoutDecl: string;
  LRoundTrip: IXMLDocument;
begin
  LDoc := FXmlIO.LoadFromString(
    '<Project><PropertyGroup><MainSource>Demo.dpk</MainSource>' +
    '<Empty/></PropertyGroup><ItemGroup>' +
    '<Note Text="a &gt; b&#xA;line2"/></ItemGroup></Project>');

  FXmlIO.IndentSize := 4;
  FXmlIO.OmitXmlDeclaration := False;
  LWithDecl := FXmlIO.FormatXml(LDoc);
  Assert.IsTrue(LWithDecl.StartsWith(
    '<?xml version="1.0" encoding="UTF-8"?>' + sLineBreak + '<Project>'));
  Assert.IsTrue(LWithDecl.Contains(sLineBreak + '    <PropertyGroup>'));
  Assert.IsTrue(LWithDecl.Contains(sLineBreak + '        <MainSource>Demo.dpk</MainSource>'));
  Assert.IsTrue(LWithDecl.Contains(sLineBreak + '        <Empty/>'));
  Assert.IsTrue(LWithDecl.EndsWith(sLineBreak));

  FXmlIO.OmitXmlDeclaration := True;
  LWithoutDecl := FXmlIO.FormatXml(LDoc);
  Assert.IsFalse(LWithoutDecl.Contains('<?xml'));
  Assert.IsTrue(LWithoutDecl.StartsWith('<Project>'));
  Assert.IsTrue(LWithoutDecl.Contains(sLineBreak + '    <PropertyGroup>'));
  Assert.IsTrue(LWithoutDecl.EndsWith(sLineBreak));

  LRoundTrip := FXmlIO.LoadFromString(LWithoutDecl);
  Assert.AreEqual('Project', LRoundTrip.DocumentElement.NodeName);
  Assert.AreEqual('Demo.dpk',
    TXmlNodeQuery.FindByPath(LRoundTrip.DocumentElement, 'PropertyGroup/MainSource').Text);
  Assert.AreEqual('a > b'#10'line2',
    TXmlNodeQuery.GetAttribute(
      TXmlNodeQuery.FindByPath(LRoundTrip.DocumentElement, 'ItemGroup/Note'), 'Text'));
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerXmlTests);

end.
