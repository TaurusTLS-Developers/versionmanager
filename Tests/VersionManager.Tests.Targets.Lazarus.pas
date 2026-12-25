unit VersionManager.Tests.Targets.Lazarus;

interface

uses
  System.SysUtils,
  System.IOUtils,
  Xml.XMLIntf,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Xml,
  VersionManager.Targets.Lazarus;

type
  [TestFixture]
  TLazarusTargetsTests = class
  private
    FTempDir: string;
    procedure WriteFixture(const ARelPath, AContent: string);
    function ReadFixture(const ARelPath: string): string;
    function FixtureExists(const ARelPath: string): Boolean;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Lpk_UpdatesVersionFilesFormsResourcesRegisterProcAndDeps;

    [Test]
    procedure Lpk_PreservesTemplateDependenciesWhenConfigEmpty_AndHonorsDryRun;

    [Test]
    procedure Lpi_UpdatesVersionInfoUnitsPreservingLprAndBuildModeOptions;

    [Test]
    procedure LpkAndLpi_RaiseXmlErrorWhenRootSectionMissing;
  end;

implementation

procedure TLazarusTargetsTests.WriteFixture(const ARelPath, AContent: string);
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  TFileHelper.WriteUtf8NoBom(LFullPath, AContent);
end;

function TLazarusTargetsTests.ReadFixture(const ARelPath: string): string;
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  Result := TFile.ReadAllText(LFullPath, TEncoding.UTF8);
end;

function TLazarusTargetsTests.FixtureExists(const ARelPath: string): Boolean;
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  Result := TFile.Exists(LFullPath);
end;

procedure TLazarusTargetsTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'LazarusTargetsTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TLazarusTargetsTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TLazarusTargetsTests.Lpk_UpdatesVersionFilesFormsResourcesRegisterProcAndDeps;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LUnitReg: TUnitFileEntry;
  LUnitPlain: TUnitFileEntry;
  LCond: TCompilerConditionConfig;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TLpkTransformer;
  LXmlIO: TXmlDocumentIO;
  LDoc: IXMLDocument;
  LPackageNode: IXMLNode;
  LVersionNode: IXMLNode;
  LFilesNode: IXMLNode;
  LFileItems: TXmlNodeList;
  LReqNode: IXMLNode;
  LReqItems: TXmlNodeList;
  LOtherUnits: IXMLNode;
  LCustomOpts: IXMLNode;
begin
  WriteFixture('templates/DemoDsgn.lpk',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<CONFIG>' +
    '  <Package Version="5">' +
    '    <Name Value="DemoDsgn"/>' +
    '    <Author Value="Template Author"/>' +
    '    <Type Value="DesignTime"/>' +
    '    <CompilerOptions>' +
    '      <Version Value="11"/>' +
    '      <SearchPaths>' +
    '        <OtherUnitFiles Value="../../Existing"/>' +
    '      </SearchPaths>' +
    '      <Other>' +
    '        <CustomOptions Value="-Ur -dOLD_FLAG"/>' +
    '      </Other>' +
    '    </CompilerOptions>' +
    '    <Version Major="1" Minor="0" Build="1"/>' +
    '    <Files Count="1">' +
    '      <Item><Filename Value="../../Source/Stale.pas"/><UnitName Value="Stale"/></Item>' +
    '    </Files>' +
    '    <RequiredPkgs Count="1">' +
    '      <Item><PackageName Value="OldPkg"/></Item>' +
    '    </RequiredPkgs>' +
    '  </Package>' +
    '</CONFIG>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TLpkTransformer.Create;
  LXmlIO := TXmlDocumentIO.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LMaster.Author := 'TaurusTLS Developers';
    LTarget.Name := 'DemoDsgn';
    LTarget.Kind := tkLpk;
    LTarget.Toolchain := tcLazarus;
    LTarget.PackageType := ptDesignTime;
    LTarget.TemplatePath := 'templates/DemoDsgn.lpk';
    LTarget.OutputPath := 'Packages/Lazarus/DemoDsgn.lpk';
    LTarget.Dependencies.Add('IDEIntf');
    LTarget.Dependencies.Add('LCL');

    LCond := TCompilerConditionConfig.Create('Common');
    LCond.SearchPaths.Add('Source/Design');
    LCond.SearchPaths.Add('Existing');
    LCond.Defines.Add('MY_DEFINE');
    LCond.Defines.Add('-dSECOND_DEFINE');
    LTarget.CompilerConditions.Add(LCond);

    LUnitReg := TUnitFileEntry.Create;
    LUnitReg.UnitIdentifier := 'Demo.Register';
    LUnitReg.SourcePath := 'Source/Design/Demo.Register.pas';
    LUnitReg.FormPath := 'Source/Design/Demo.Register.lfm';
    LUnitReg.HasRegisterProc := True;
    LFiles.Units.Add(LUnitReg);

    LUnitPlain := TUnitFileEntry.Create;
    LUnitPlain.UnitIdentifier := 'DemoHelper';
    LUnitPlain.SourcePath := 'Source/Design/DemoHelper.pas';
    LUnitPlain.HasRegisterProc := False;
    LFiles.Units.Add(LUnitPlain);

    LFiles.ExplicitForms.Add('Source/Design/ExtraDialog.lfm');
    LFiles.Resources.Add('Source/Design/Icons.lrs');

    LVersion := TVersionInfo.CreateUTC('Demo', 2, 3, 4, 56);
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      Assert.AreEqual(tkLpk, LTransformer.GetKind);
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LDoc := LXmlIO.LoadFromString(ReadFixture('Packages/Lazarus/DemoDsgn.lpk'));
    LPackageNode := TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Package');
    Assert.IsNotNull(LPackageNode);

    Assert.AreEqual('TaurusTLS Developers',
      TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LPackageNode, 'Author'), 'Value'));

    LVersionNode := TXmlNodeQuery.FindByPath(LPackageNode, 'Version');
    Assert.AreEqual('2', TXmlNodeQuery.GetAttribute(LVersionNode, 'Major'));
    Assert.AreEqual('3', TXmlNodeQuery.GetAttribute(LVersionNode, 'Minor'));
    Assert.AreEqual('4', TXmlNodeQuery.GetAttribute(LVersionNode, 'Release'));
    Assert.AreEqual('56', TXmlNodeQuery.GetAttribute(LVersionNode, 'Build'));

    LFilesNode := TXmlNodeQuery.FindByPath(LPackageNode, 'Files');
    Assert.AreEqual('5', TXmlNodeQuery.GetAttribute(LFilesNode, 'Count'));
    LFileItems := TXmlNodeQuery.FindAllByTag(LFilesNode, 'Item', False);
    try
      Assert.AreEqual(5, LFileItems.Count);
      // Item 0: designtime unit with HasRegisterProc="True"
      Assert.AreEqual('../../Source/Design/Demo.Register.pas',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[0], 'Filename'), 'Value'));
      Assert.AreEqual('True',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[0], 'HasRegisterProc'), 'Value'));
      Assert.AreEqual('Demo.Register',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[0], 'UnitName'), 'Value'));
      // Item 1: paired .lfm form
      Assert.AreEqual('../../Source/Design/Demo.Register.lfm',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[1], 'Filename'), 'Value'));
      Assert.AreEqual('LFM',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[1], 'Type'), 'Value'));
      // Item 2: plain unit without HasRegisterProc
      Assert.AreEqual('../../Source/Design/DemoHelper.pas',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[2], 'Filename'), 'Value'));
      Assert.IsNull(TXmlNodeQuery.FindByPath(LFileItems[2], 'HasRegisterProc'));
      // Item 3: explicit .lfm form
      Assert.AreEqual('../../Source/Design/ExtraDialog.lfm',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[3], 'Filename'), 'Value'));
      Assert.AreEqual('LFM',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[3], 'Type'), 'Value'));
      // Item 4: .lrs resource
      Assert.AreEqual('../../Source/Design/Icons.lrs',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[4], 'Filename'), 'Value'));
      Assert.AreEqual('LRS',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LFileItems[4], 'Type'), 'Value'));
    finally
      LFileItems.Free;
    end;

    LReqNode := TXmlNodeQuery.FindByPath(LPackageNode, 'RequiredPkgs');
    Assert.AreEqual('2', TXmlNodeQuery.GetAttribute(LReqNode, 'Count'));
    LReqItems := TXmlNodeQuery.FindAllByTag(LReqNode, 'Item', False);
    try
      Assert.AreEqual(2, LReqItems.Count);
      Assert.AreEqual('IDEIntf',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LReqItems[0], 'PackageName'), 'Value'));
      Assert.AreEqual('LCL',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LReqItems[1], 'PackageName'), 'Value'));
    finally
      LReqItems.Free;
    end;

    LOtherUnits := TXmlNodeQuery.FindByPath(LPackageNode,
      'CompilerOptions/SearchPaths/OtherUnitFiles');
    Assert.AreEqual('../../Existing;../../Source/Design',
      TXmlNodeQuery.GetAttribute(LOtherUnits, 'Value'));

    LCustomOpts := TXmlNodeQuery.FindByPath(LPackageNode,
      'CompilerOptions/Other/CustomOptions');
    Assert.AreEqual('-Ur -dOLD_FLAG -dMY_DEFINE -dSECOND_DEFINE',
      TXmlNodeQuery.GetAttribute(LCustomOpts, 'Value'));
  finally
    LXmlIO.Free;
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TLazarusTargetsTests.Lpk_PreservesTemplateDependenciesWhenConfigEmpty_AndHonorsDryRun;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TLpkTransformer;
  LXmlIO: TXmlDocumentIO;
  LDoc: IXMLDocument;
  LReqItems: TXmlNodeList;
  LOutXml: string;
begin
  WriteFixture('templates/DemoRT.lpk',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<CONFIG>' +
    '  <Package Version="5">' +
    '    <Name Value="DemoRT"/>' +
    '    <Author Value="Template Author"/>' +
    '    <Version Major="1" Minor="0" Build="0"/>' +
    '    <Files/>' +
    '    <RequiredPkgs>' +
    '      <Item><PackageName Value="indylaz"/></Item>' +
    '      <Item><PackageName Value="FCL"/></Item>' +
    '    </RequiredPkgs>' +
    '  </Package>' +
    '</CONFIG>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TLpkTransformer.Create;
  LXmlIO := TXmlDocumentIO.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'DemoRT';
    LTarget.Kind := tkLpk;
    LTarget.Toolchain := tcLazarus;
    LTarget.PackageType := ptRunTime;
    LTarget.TemplatePath := 'templates/DemoRT.lpk';
    LTarget.OutputPath := 'Packages/Lazarus/DemoRT.lpk';

    LVersion := TVersionInfo.CreateUTC('Demo', 1, 2, 0, 9);

    // DryRun must not create the output file.
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    Assert.IsFalse(FixtureExists('Packages/Lazarus/DemoRT.lpk'));

    // Real run with empty Dependencies preserves template RequiredPkgs.
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    Assert.IsTrue(FixtureExists('Packages/Lazarus/DemoRT.lpk'));
    LOutXml := ReadFixture('Packages/Lazarus/DemoRT.lpk');
    Assert.IsTrue(LOutXml.StartsWith(
      '<?xml version="1.0" encoding="UTF-8"?>' + sLineBreak + '<CONFIG>'));
    Assert.IsTrue(LOutXml.Contains(sLineBreak + '  <Package'));
    Assert.IsTrue(LOutXml.EndsWith(sLineBreak));
    LDoc := LXmlIO.LoadFromString(LOutXml);
    Assert.AreEqual('Template Author',
      TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Package/Author'), 'Value'));
    LReqItems := TXmlNodeQuery.FindAllByTag(
      TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Package/RequiredPkgs'),
      'Item', False);
    try
      Assert.AreEqual(2, LReqItems.Count);
      Assert.AreEqual('indylaz',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LReqItems[0], 'PackageName'), 'Value'));
      Assert.AreEqual('FCL',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LReqItems[1], 'PackageName'), 'Value'));
    finally
      LReqItems.Free;
    end;
  finally
    LXmlIO.Free;
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TLazarusTargetsTests.Lpi_UpdatesVersionInfoUnitsPreservingLprAndBuildModeOptions;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LUnit: TUnitFileEntry;
  LCondCommon: TCompilerConditionConfig;
  LCondDebug: TCompilerConditionConfig;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TLpiTransformer;
  LXmlIO: TXmlDocumentIO;
  LDoc: IXMLDocument;
  LProjectOpts: IXMLNode;
  LVersionInfo: IXMLNode;
  LStringTable: IXMLNode;
  LUnitsNode: IXMLNode;
  LUnitItems: TXmlNodeList;
  LReqItems: TXmlNodeList;
  LDebugMode: IXMLNode;
begin
  WriteFixture('templates/TestApp.lpi',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<CONFIG>' +
    '  <ProjectOptions>' +
    '    <Version Value="12"/>' +
    '    <VersionInfo>' +
    '      <UseVersionInfo Value="False"/>' +
    '      <StringTable FileVersion="0.0.0.0" ProductVersion="0.0.0.0"/>' +
    '    </VersionInfo>' +
    '    <BuildModes>' +
    '      <Item Name="Default" Default="True"/>' +
    '      <Item Name="Debug"/>' +
    '    </BuildModes>' +
    '    <RequiredPackages>' +
    '      <Item><PackageName Value="OldReq"/></Item>' +
    '    </RequiredPackages>' +
    '    <Units Count="2">' +
    '      <Unit><Filename Value="TestApp.lpr"/><IsPartOfProject Value="True"/></Unit>' +
    '      <Unit><Filename Value="../../Source/Removed.pas"/><UnitName Value="Removed"/></Unit>' +
    '    </Units>' +
    '  </ProjectOptions>' +
    '  <CompilerOptions>' +
    '    <Version Value="11"/>' +
    '    <SearchPaths><UnitOutputDirectory Value="lib"/></SearchPaths>' +
    '  </CompilerOptions>' +
    '</CONFIG>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TLpiTransformer.Create;
  LXmlIO := TXmlDocumentIO.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'TestApp';
    LTarget.Kind := tkLpi;
    LTarget.Toolchain := tcLazarus;
    LTarget.PackageType := ptApplication;
    LTarget.TemplatePath := 'templates/TestApp.lpi';
    LTarget.OutputPath := 'Tests/Lazarus/TestApp.lpi';
    LTarget.Dependencies.Add('LCL');

    LCondCommon := TCompilerConditionConfig.Create('Common');
    LCondCommon.SearchPaths.Add('Source');
    LCondCommon.Defines.Add('APP_COMMON');
    LTarget.CompilerConditions.Add(LCondCommon);

    LCondDebug := TCompilerConditionConfig.Create('Debug');
    LCondDebug.Defines.Add('DEBUG_TRACE');
    LTarget.CompilerConditions.Add(LCondDebug);

    LUnit := TUnitFileEntry.Create;
    LUnit.UnitIdentifier := 'MainFormUnit';
    LUnit.SourcePath := 'Source/MainFormUnit.pas';
    LUnit.FormName := 'MainForm';
    LFiles.Units.Add(LUnit);

    LVersion := TVersionInfo.CreateUTC('DemoApp', 3, 1, 2, 77);
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      Assert.AreEqual(tkLpi, LTransformer.GetKind);
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LDoc := LXmlIO.LoadFromString(ReadFixture('Tests/Lazarus/TestApp.lpi'));
    LProjectOpts := TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'ProjectOptions');
    Assert.IsNotNull(LProjectOpts);

    LVersionInfo := TXmlNodeQuery.FindByPath(LProjectOpts, 'VersionInfo');
    Assert.AreEqual('True', TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LVersionInfo, 'UseVersionInfo'), 'Value'));
    Assert.AreEqual('3', TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LVersionInfo, 'MajorVersionNr'), 'Value'));
    Assert.AreEqual('1', TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LVersionInfo, 'MinorVersionNr'), 'Value'));
    Assert.AreEqual('2', TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LVersionInfo, 'RevisionNr'), 'Value'));
    Assert.AreEqual('77', TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LVersionInfo, 'BuildNr'), 'Value'));
    LStringTable := TXmlNodeQuery.FindByPath(LVersionInfo, 'StringTable');
    Assert.AreEqual('3.1.2.77', TXmlNodeQuery.GetAttribute(LStringTable, 'FileVersion'));
    Assert.AreEqual('3.1.2.77', TXmlNodeQuery.GetAttribute(LStringTable, 'ProductVersion'));

    LUnitsNode := TXmlNodeQuery.FindByPath(LProjectOpts, 'Units');
    Assert.AreEqual('2', TXmlNodeQuery.GetAttribute(LUnitsNode, 'Count'));
    LUnitItems := TXmlNodeQuery.FindAllByTag(LUnitsNode, 'Unit', False);
    try
      Assert.AreEqual(2, LUnitItems.Count);
      Assert.AreEqual('TestApp.lpr',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LUnitItems[0], 'Filename'), 'Value'));
      Assert.AreEqual('../../Source/MainFormUnit.pas',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LUnitItems[1], 'Filename'), 'Value'));
      Assert.AreEqual('MainForm',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LUnitItems[1], 'ComponentName'), 'Value'));
      Assert.AreEqual('True',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LUnitItems[1], 'HasResources'), 'Value'));
      Assert.AreEqual('Form',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LUnitItems[1], 'ResourceBaseClass'), 'Value'));
      Assert.AreEqual('MainFormUnit',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LUnitItems[1], 'UnitName'), 'Value'));
    finally
      LUnitItems.Free;
    end;

    LReqItems := TXmlNodeQuery.FindAllByTag(
      TXmlNodeQuery.FindByPath(LProjectOpts, 'RequiredPackages'), 'Item', False);
    try
      Assert.AreEqual(1, LReqItems.Count);
      Assert.AreEqual('LCL',
        TXmlNodeQuery.GetAttribute(TXmlNodeQuery.FindByPath(LReqItems[0], 'PackageName'), 'Value'));
    finally
      LReqItems.Free;
    end;

    Assert.AreEqual('../../Source',
      TXmlNodeQuery.GetAttribute(
        TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'CompilerOptions/SearchPaths/OtherUnitFiles'),
        'Value'));
    Assert.AreEqual('-dAPP_COMMON',
      TXmlNodeQuery.GetAttribute(
        TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'CompilerOptions/Other/CustomOptions'),
        'Value'));

    LDebugMode := TXmlNodeQuery.FindByAttribute(
      TXmlNodeQuery.FindByPath(LProjectOpts, 'BuildModes'), 'Item', 'Name', 'Debug', False);
    Assert.IsNotNull(LDebugMode);
    Assert.AreEqual('-dDEBUG_TRACE',
      TXmlNodeQuery.GetAttribute(
        TXmlNodeQuery.FindByPath(LDebugMode, 'CompilerOptions/Other/CustomOptions'),
        'Value'));
  finally
    LXmlIO.Free;
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TLazarusTargetsTests.LpkAndLpi_RaiseXmlErrorWhenRootSectionMissing;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LLpk: TLpkTransformer;
  LLpi: TLpiTransformer;
begin
  WriteFixture('templates/Invalid.xml',
    '<?xml version="1.0" encoding="UTF-8"?><CONFIG><Empty/></CONFIG>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LLpk := TLpkTransformer.Create;
  LLpi := TLpiTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'BadTarget';
    LTarget.TemplatePath := 'templates/Invalid.xml';
    LTarget.OutputPath := 'out/BadTarget.lpk';
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 0);

    LTarget.Kind := tkLpk;
    LTarget.Toolchain := tcLazarus;
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      Assert.WillRaise(
        procedure
        begin
          LLpk.Transform(LContext);
        end,
        EXmlTransformError);
    finally
      LContext.Free;
    end;

    LTarget.Kind := tkLpi;
    LTarget.OutputPath := 'out/BadTarget.lpi';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      Assert.WillRaise(
        procedure
        begin
          LLpi.Transform(LContext);
        end,
        EXmlTransformError);
    finally
      LContext.Free;
    end;
  finally
    LLpi.Free;
    LLpk.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TLazarusTargetsTests);

end.
