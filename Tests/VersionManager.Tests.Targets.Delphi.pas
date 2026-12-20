unit VersionManager.Tests.Targets.Delphi;

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.JSON,
  Xml.XMLIntf,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Xml,
  VersionManager.Targets.Delphi;

type
  [TestFixture]
  TVersionManagerDelphiTargetsTests = class
  private
    FTempDir: string;
    procedure WriteFixture(const ARelPath, AContent: string);
    function ReadFixture(const ARelPath: string): string;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure DprojTransformer_Transform_UpdatesMultiPlatformVerInfoUnitsFormsAndCompilerOptions;

    [Test]
    procedure GroupProjTransformer_Transform_PreservesProjectGroupXmlAndRespectsDryRun;

    [Test]
    procedure DpkTransformer_Transform_ReplacesOrInsertsContainsUnitsFormsAndResources;

    [Test]
    procedure DspecTransformer_Transform_UpdatesYamlAndJsonSpecVersions;
  end;

implementation

procedure TVersionManagerDelphiTargetsTests.WriteFixture(const ARelPath, AContent: string);
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  TFileHelper.WriteUtf8NoBom(LFullPath, AContent);
end;

function TVersionManagerDelphiTargetsTests.ReadFixture(const ARelPath: string): string;
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  Result := TFile.ReadAllText(LFullPath, TEncoding.UTF8);
end;

procedure TVersionManagerDelphiTargetsTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'DelphiTargetsTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerDelphiTargetsTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerDelphiTargetsTests.DprojTransformer_Transform_UpdatesMultiPlatformVerInfoUnitsFormsAndCompilerOptions;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LUnit1: TUnitFileEntry;
  LUnit2: TUnitFileEntry;
  LCond: TCompilerConditionConfig;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDprojTransformer;
  LXmlIO: TXmlDocumentIO;
  LDoc: IXMLDocument;
  LOutXml: string;
  LGroups: TXmlNodeList;
  LRefs: TXmlNodeList;
  LKeys: string;
begin
  WriteFixture('templates/Pkg_RT.dproj',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup Condition="''$(Base)''!=''''">' +
    '    <VerInfo_MajorVer>1</VerInfo_MajorVer>' +
    '    <VerInfo_Keys>CompanyName=Acme;FileVersion=1.0.0.1;ProductVersion=1.0.0.1</VerInfo_Keys>' +
    '  </PropertyGroup>' +
    '  <PropertyGroup Condition="''$(Base_Android64)''!=''''">' +
    '    <VerInfo_Keys>package=org.demo;versionCode=1;versionName=1.0.0</VerInfo_Keys>' +
    '  </PropertyGroup>' +
    '  <PropertyGroup Condition="''$(Cfg_2)''!=''''">' +
    '    <DCC_Optimize>false</DCC_Optimize>' +
    '  </PropertyGroup>' +
    '  <ItemGroup>' +
    '    <DelphiCompile Include="$(MainSource)"><MainSource>MainSource</MainSource></DelphiCompile>' +
    '    <DCCReference Include="rtl.dcp"/>' +
    '    <DCCReference Include="..\..\Source\OldRemoved.pas"/>' +
    '    <BuildConfiguration Include="Base"><Key>Base</Key></BuildConfiguration>' +
    '  </ItemGroup>' +
    '</Project>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDprojTransformer.Create;
  LXmlIO := TXmlDocumentIO.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Pkg_RT';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.TemplatePath := 'templates/Pkg_RT.dproj';
    LTarget.OutputPath := 'Packages/Delphi/Pkg_RT.dproj';

    LCond := TCompilerConditionConfig.Create('Debug');
    LTarget.CompilerConditions.Add(LCond);
    LCond.Defines.Add('EXTRA_DEBUG');
    LCond.SearchPaths.Add('Source/Include');

    LUnit1 := TUnitFileEntry.Create;
    LFiles.Units.Add(LUnit1);
    LUnit1.UnitIdentifier := 'CoreUnit';
    LUnit1.SourcePath := 'Source/CoreUnit.pas';

    LUnit2 := TUnitFileEntry.Create;
    LFiles.Units.Add(LUnit2);
    LUnit2.UnitIdentifier := 'MainForm';
    LUnit2.SourcePath := 'Source/MainForm.pas';
    LUnit2.FormName := 'frmMain';

    LVersion := TVersionInfo.CreateUTC('Acme', 2, 4, 7, 99, 1.0);
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LDoc := LXmlIO.LoadFromFile(TPath.Combine(FTempDir, 'Packages\Delphi\Pkg_RT.dproj'));
    LOutXml := LXmlIO.FormatXml(LDoc);

    Assert.IsFalse(LOutXml.Contains('OldRemoved.pas'));
    Assert.IsTrue(LOutXml.Contains('rtl.dcp'));

    LGroups := TXmlNodeQuery.FindAllByTag(LDoc.DocumentElement, 'PropertyGroup', False);
    try
      Assert.AreEqual('2', TXmlNodeQuery.FindByPath(LGroups[0], 'VerInfo_MajorVer').Text);
      Assert.AreEqual('4', TXmlNodeQuery.FindByPath(LGroups[0], 'VerInfo_MinorVer').Text);
      Assert.AreEqual('7', TXmlNodeQuery.FindByPath(LGroups[0], 'VerInfo_Release').Text);
      Assert.AreEqual('99', TXmlNodeQuery.FindByPath(LGroups[0], 'VerInfo_Build').Text);

      LKeys := TXmlNodeQuery.FindByPath(LGroups[0], 'VerInfo_Keys').Text;
      Assert.IsTrue(LKeys.Contains('FileVersion=2.4.7.99'));
      Assert.IsTrue(LKeys.Contains('ProductVersion=2.4.7.99'));
      Assert.IsTrue(LKeys.Contains('CompanyName=Acme'));

      LKeys := TXmlNodeQuery.FindByPath(LGroups[1], 'VerInfo_Keys').Text;
      Assert.IsTrue(LKeys.Contains('versionCode=99'));
      Assert.IsTrue(LKeys.Contains('versionName=2.4.7'));
      Assert.IsTrue(LKeys.Contains('package=org.demo'));

      Assert.AreEqual('EXTRA_DEBUG;$(DCC_Define)',
        TXmlNodeQuery.FindByPath(LGroups[2], 'DCC_Define').Text);
      Assert.AreEqual('..\..\Source\Include;$(DCC_UnitSearchPath)',
        TXmlNodeQuery.FindByPath(LGroups[2], 'DCC_UnitSearchPath').Text);
    finally
      LGroups.Free;
    end;

    LRefs := TXmlNodeQuery.FindAllByTag(LDoc.DocumentElement, 'DCCReference', True);
    try
      Assert.AreEqual(3, LRefs.Count);
      Assert.AreEqual('rtl.dcp', TXmlNodeQuery.GetAttribute(LRefs[0], 'Include'));
      Assert.AreEqual('..\..\Source\CoreUnit.pas', TXmlNodeQuery.GetAttribute(LRefs[1], 'Include'));
      Assert.AreEqual('..\..\Source\MainForm.pas', TXmlNodeQuery.GetAttribute(LRefs[2], 'Include'));
      Assert.AreEqual('frmMain', TXmlNodeQuery.FindByPath(LRefs[2], 'Form').Text);
    finally
      LRefs.Free;
    end;
  finally
    LXmlIO.Free;
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.GroupProjTransformer_Transform_PreservesProjectGroupXmlAndRespectsDryRun;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TGroupProjTransformer;
  LOutputPath: string;
begin
  WriteFixture('templates/All.groupproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <ItemGroup><Projects Include="Pkg_RT.dproj"/></ItemGroup>' +
    '</Project>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TGroupProjTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'All';
    LTarget.Kind := tkGroupProj;
    LTarget.TemplatePath := 'templates/All.groupproj';
    LTarget.OutputPath := 'Packages/All.groupproj';
    LOutputPath := TPath.Combine(FTempDir, TPath.Combine('Packages', 'All.groupproj'));
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 1, 1.0);

    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    Assert.IsFalse(TFile.Exists(LOutputPath));

    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    Assert.IsTrue(TFile.Exists(LOutputPath));
    Assert.IsTrue(ReadFixture('Packages/All.groupproj').Contains('Pkg_RT.dproj'));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DpkTransformer_Transform_ReplacesOrInsertsContainsUnitsFormsAndResources;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LUnit1: TUnitFileEntry;
  LUnit2: TUnitFileEntry;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDpkTransformer;
  LOut: string;
begin
  WriteFixture('templates/Pkg_NoContains.dpk',
    'package Pkg_RT;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl;' + sLineBreak +
    'end.' + sLineBreak);

  WriteFixture('templates/Pkg_WithContains.dpk',
    'package Pkg_RT;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'contains' + sLineBreak +
    '  OldUnit in ''old.pas'';' + sLineBreak +
    'end.' + sLineBreak);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDpkTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Pkg_RT';
    LTarget.Kind := tkDpk;
    LTarget.Toolchain := tcDelphi;
    LTarget.TemplatePath := 'templates/Pkg_NoContains.dpk';
    LTarget.OutputPath := 'Packages/Delphi/Pkg_RT.dpk';

    LUnit1 := TUnitFileEntry.Create;
    LFiles.Units.Add(LUnit1);
    LUnit1.UnitIdentifier := 'Alpha';
    LUnit1.SourcePath := 'Source/Alpha.pas';

    LUnit2 := TUnitFileEntry.Create;
    LFiles.Units.Add(LUnit2);
    LUnit2.UnitIdentifier := 'MainDlg';
    LUnit2.SourcePath := 'Source/MainDlg.pas';
    LUnit2.FormName := 'dlgMain';

    LFiles.Resources.Add('Source/Design/Icons.dcr');
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 2, 3, 4, 1.0);

    // Insert contains before end. when missing
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LOut := ReadFixture('Packages/Delphi/Pkg_RT.dpk');
    Assert.IsTrue(LOut.Contains('{$R ''..\..\Source\Design\Icons.dcr''}'));
    Assert.IsTrue(LOut.Contains('Alpha in ''..\..\Source\Alpha.pas'','));
    Assert.IsTrue(LOut.Contains('MainDlg in ''..\..\Source\MainDlg.pas'' {dlgMain};'));

    // Replace existing contains section
    LTarget.TemplatePath := 'templates/Pkg_WithContains.dpk';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LOut := ReadFixture('Packages/Delphi/Pkg_RT.dpk');
    Assert.IsFalse(LOut.Contains('OldUnit'));
    Assert.IsTrue(LOut.Contains('MainDlg in ''..\..\Source\MainDlg.pas'' {dlgMain};'));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DspecTransformer_Transform_UpdatesYamlAndJsonSpecVersions;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDspecTransformer;
  LYamlOut: string;
  LJsonObj: TJSONObject;
begin
  WriteFixture('templates/pkg.dspec',
    '# DPM package spec' + sLineBreak +
    'metadata:' + sLineBreak +
    '  id: Demo.Pkg' + sLineBreak +
    '  version: 1.0.0.1' + sLineBreak +
    '  description: Sample package' + sLineBreak);

  WriteFixture('templates/pkg_json.dspec',
    '{"id":"Demo.Pkg","version":"1.0.0.1"}');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDspecTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'DemoPkg';
    LTarget.Kind := tkDspec;
    LTarget.TemplatePath := 'templates/pkg.dspec';
    LTarget.OutputPath := 'pkg.dspec';
    LVersion := TVersionInfo.CreateUTC('Demo', 3, 2, 1, 88, 1.0);

    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LYamlOut := ReadFixture('pkg.dspec');
    Assert.IsTrue(LYamlOut.Contains('  version: 3.2.1.88'));
    Assert.IsTrue(LYamlOut.Contains('# DPM package spec'));

    LTarget.TemplatePath := 'templates/pkg_json.dspec';
    LTarget.OutputPath := 'pkg_json.dspec';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LJsonObj := TJSONObject.ParseJSONValue(ReadFixture('pkg_json.dspec')) as TJSONObject;
    try
      Assert.IsNotNull(LJsonObj);
      Assert.AreEqual('3.2.1.88', LJsonObj.GetValue<string>('version'));
    finally
      LJsonObj.Free;
    end;
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerDelphiTargetsTests);

end.
