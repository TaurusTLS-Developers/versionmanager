unit VersionManager.Tests.Targets.Delphi;

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.JSON,
  System.Generics.Collections,
  System.Generics.Defaults,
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

    [Test]
    procedure DprojTransformer_SingleTemplate_RenamesReplacesDcpsAndMergesMacroPaths;

    [Test]
    procedure DpkTransformer_SingleTemplate_RenamesPackageAndReplacesRequires;

    [Test]
    procedure GroupProjTransformer_Transform_RebuildsProjectsAndTargetsFromCatalog;

    [Test]
    procedure DprojTransformer_LibSuffix_OmitsAutoAndExplicitVersion;

    [Test]
    procedure DpkTransformer_LibSuffix_OmitsAutoAndExplicitVersion;

    [Test]
    procedure DprojTransformer_Copyright_UpdatesLegalCopyrightAndPreservesWhenUnset;

    [Test]
    procedure DspecTransformer_Copyright_UpdatesOrInsertsYamlAndJsonAndQuotesSpecialValues;

    [Test]
    procedure DprojTransformer_PairedDpk_MissingTemplateFailsAndApplicationSkipsDpk;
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
  WriteFixture('templates/Pkg_RT.dpk',
    'package Pkg_RT;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl;' + sLineBreak +
    'end.' + sLineBreak);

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
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.TemplatePath := 'templates/Pkg_NoContains.dproj';
    LTarget.OutputPath := 'Packages/Delphi/Pkg_RT.dproj';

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
    LTarget.TemplatePath := 'templates/Pkg_WithContains.dproj';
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
    Assert.IsTrue(LYamlOut.Contains('  version: 3.2.65624'));
    Assert.IsTrue(LYamlOut.Contains('# DPM package spec'));
    Assert.IsTrue(LYamlOut.EndsWith(sLineBreak));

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
      Assert.AreEqual('3.2.65624', LJsonObj.GetValue<string>('version'));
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

procedure TVersionManagerDelphiTargetsTests.DprojTransformer_SingleTemplate_RenamesReplacesDcpsAndMergesMacroPaths;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LCond: TCompilerConditionConfig;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDprojTransformer;
  LOutXml: string;
begin
  WriteFixture('templates/Pkg_RT.dproj',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup>' +
    '    <MainSource>Pkg_RT.dpk</MainSource>' +
    '    <ProjectName>Pkg_RT</ProjectName>' +
    '  </PropertyGroup>' +
    '  <PropertyGroup Condition="''$(Base)''!=''''">' +
    '    <SanitizedProjectName>Pkg_RT</SanitizedProjectName>' +
    '    <DCC_UnitSearchPath>..\..\Source;$(DCC_UnitSearchPath)</DCC_UnitSearchPath>' +
    '    <VerInfo_Keys>InternalName=Pkg_RT.bpl;OriginalFilename=Pkg_RT.bpl;FileVersion=1.0.0.0;ProductVersion=1.0.0.0</VerInfo_Keys>' +
    '  </PropertyGroup>' +
    '  <ItemGroup>' +
    '    <DelphiCompile Include="$(MainSource)"><MainSource>MainSource</MainSource></DelphiCompile>' +
    '    <DCCReference Include="rtl.dcp"/>' +
    '    <DCCReference Include="IndyCore.dcp"/>' +
    '  </ItemGroup>' +
    '  <ProjectExtensions><BorlandProject><Delphi.Personality>' +
    '    <Source><Source Name="MainSource">Pkg_RT.dpk</Source></Source>' +
    '  </Delphi.Personality></BorlandProject></ProjectExtensions>' +
    '</Project>');
  WriteFixture('templates/Pkg_RT.dpk',
    'package Pkg_RT;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    '{$LIBSUFFIX AUTO}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl,' + sLineBreak +
    '  IndyCore;' + sLineBreak +
    'end.' + sLineBreak);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDprojTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Pkg_RTForIndy370';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.TemplatePath := 'templates/Pkg_RT.dproj';
    LTarget.OutputPath := 'Packages/Delphi/Pkg_RTForIndy370.dproj';
    LTarget.Dependencies.Add('rtl');
    LTarget.Dependencies.Add('IndySystem370');
    LTarget.Dependencies.Add('IndyCore370.dcp');

    LCond := TCompilerConditionConfig.Create('Common');
    LCond.SearchPaths.Add('$(INDY)');
    LTarget.CompilerConditions.Add(LCond);

    LVersion := TVersionInfo.CreateUTC('Demo', 2, 0, 1, 9);
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LOutXml := ReadFixture('Packages/Delphi/Pkg_RTForIndy370.dproj');
    Assert.IsFalse(LOutXml.Contains('<?xml'));
    Assert.IsTrue(LOutXml.StartsWith('<Project'));
    Assert.IsTrue(LOutXml.Contains(sLineBreak + '    <PropertyGroup>'));
    Assert.IsTrue(LOutXml.Contains('<MainSource>Pkg_RTForIndy370.dpk</MainSource>'));
    Assert.IsTrue(LOutXml.Contains('<ProjectName>Pkg_RTForIndy370</ProjectName>'));
    Assert.IsTrue(LOutXml.Contains('<SanitizedProjectName>Pkg_RTForIndy370</SanitizedProjectName>'));
    Assert.IsTrue(LOutXml.Contains('InternalName=Pkg_RTForIndy370.bpl'));
    Assert.IsTrue(LOutXml.Contains('OriginalFilename=Pkg_RTForIndy370.bpl'));
    Assert.IsTrue(LOutXml.Contains('Include="IndySystem370.dcp"'));
    Assert.IsTrue(LOutXml.Contains('Include="IndyCore370.dcp"'));
    Assert.IsFalse(LOutXml.Contains('Include="IndyCore.dcp"'));
    Assert.IsTrue(LOutXml.Contains('<DCC_UnitSearchPath>$(INDY);..\..\Source;$(DCC_UnitSearchPath)</DCC_UnitSearchPath>'));
    Assert.IsTrue(LOutXml.EndsWith(sLineBreak));

    // Paired .dpk is generated from the same single target config with matching basename.
    Assert.IsTrue(ReadFixture('Packages/Delphi/Pkg_RTForIndy370.dpk').Contains('package Pkg_RTForIndy370;'));
    Assert.IsTrue(ReadFixture('Packages/Delphi/Pkg_RTForIndy370.dpk').Contains('  IndySystem370,'));
    Assert.IsTrue(ReadFixture('Packages/Delphi/Pkg_RTForIndy370.dpk').Contains('  IndyCore370;'));
    Assert.IsFalse(ReadFixture('Packages/Delphi/Pkg_RTForIndy370.dpk').Contains('.dcp'));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DpkTransformer_SingleTemplate_RenamesPackageAndReplacesRequires;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDpkTransformer;
  LOutDpk: string;
begin
  WriteFixture('templates/Pkg_RT.dpk',
    'package Pkg_RT;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    '{$LIBSUFFIX AUTO}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl,' + sLineBreak +
    '  IndyCore;' + sLineBreak +
    'end.' + sLineBreak);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDpkTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Pkg_RTForIndy370_dpk';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.TemplatePath := 'templates/Pkg_RT.dproj';
    LTarget.OutputPath := 'Packages/Delphi/Pkg_RTForIndy370.dproj';
    LTarget.Dependencies.Add('rtl');
    LTarget.Dependencies.Add('IndySystem370.dcp');
    LTarget.Dependencies.Add('IndyCore370');

    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 1);
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LOutDpk := ReadFixture('Packages/Delphi/Pkg_RTForIndy370.dpk');
    Assert.IsTrue(LOutDpk.Contains('package Pkg_RTForIndy370;'));
    Assert.IsTrue(LOutDpk.Contains('  IndySystem370,'));
    Assert.IsTrue(LOutDpk.Contains('  IndyCore370;'));
    Assert.IsFalse(LOutDpk.Contains('  IndyCore;'));
    Assert.IsFalse(LOutDpk.Contains('.dcp'));
    Assert.IsTrue(LOutDpk.EndsWith(sLineBreak));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.GroupProjTransformer_Transform_RebuildsProjectsAndTargetsFromCatalog;
var
  LMaster: TMasterConfig;
  LCatalog: TTargetConfigMap;
  LRT: TTargetConfig;
  LDT: TTargetConfig;
  LGroup: TTargetConfig;
  LMemberRT: TGroupMemberEntry;
  LMemberDT: TGroupMemberEntry;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TGroupProjTransformer;
  LOutXml: string;
begin
  WriteFixture('templates/All.groupproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <ItemGroup><Projects Include="Old.dproj"><Dependencies/></Projects></ItemGroup>' +
    '  <Target Name="Old"><MSBuild Projects="Old.dproj"/></Target>' +
    '  <Import Project="$(BDS)\Bin\CodeGear.Group.Targets"/>' +
    '</Project>');

  LMaster := TMasterConfig.Create;
  LCatalog := TTargetConfigMap.Create([doOwnsValues], TIStringComparer.Ordinal);
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TGroupProjTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;

    LRT := TTargetConfig.Create;
    LRT.Name := 'rt_indy';
    LRT.Kind := tkDproj;
    LRT.OutputPath := 'Packages/Delphi/Pkg_RTForIndy370.dproj';
    LCatalog.Add(LRT.Name, LRT);

    LDT := TTargetConfig.Create;
    LDT.Name := 'dt_indy';
    LDT.Kind := tkDproj;
    LDT.OutputPath := 'Packages/Delphi/Pkg_DTForIndy370.dproj';
    LCatalog.Add(LDT.Name, LDT);

    LGroup := TTargetConfig.Create;
    LGroup.Name := 'grp_indy';
    LGroup.Kind := tkGroupProj;
    LGroup.TemplatePath := 'templates/All.groupproj';
    LGroup.OutputPath := 'Packages/Delphi/AllForIndy370.groupproj';
    LMemberRT := TGroupMemberEntry.Create('rt_indy');
    LGroup.GroupMembers.Add(LMemberRT);
    LMemberDT := TGroupMemberEntry.Create('dt_indy');
    LMemberDT.DependsOn.Add('rt_indy');
    LGroup.GroupMembers.Add(LMemberDT);
    LCatalog.Add(LGroup.Name, LGroup);

    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 1);
    LContext := TTransformContext.Create(LMaster, LGroup, LVersion, LFiles,
      False, LCatalog);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;

    LOutXml := ReadFixture('Packages/Delphi/AllForIndy370.groupproj');
    Assert.IsFalse(LOutXml.Contains('<?xml'));
    Assert.IsTrue(LOutXml.StartsWith('<Project'));
    Assert.IsTrue(LOutXml.Contains(sLineBreak + '    <ItemGroup>'));
    Assert.IsFalse(LOutXml.Contains('Old.dproj'));
    Assert.IsTrue(LOutXml.Contains('Include="Pkg_RTForIndy370.dproj"'));
    Assert.IsTrue(LOutXml.Contains('Include="Pkg_DTForIndy370.dproj"'));
    Assert.IsTrue(LOutXml.Contains('<Dependencies>Pkg_RTForIndy370.dproj</Dependencies>'));
    Assert.IsTrue(LOutXml.Contains('Name="Pkg_DTForIndy370" DependsOnTargets="Pkg_RTForIndy370"'));
    Assert.IsTrue(LOutXml.Contains('Targets="Pkg_RTForIndy370;Pkg_DTForIndy370"'));
    Assert.IsTrue(LOutXml.EndsWith(sLineBreak));
  finally
    LTransformer.Free;
    LFiles.Free;
    LCatalog.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DprojTransformer_LibSuffix_OmitsAutoAndExplicitVersion;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDprojTransformer;
  LOutXml: string;
begin
  WriteFixture('templates/Pkg.dproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup><MainSource>Pkg.dpk</MainSource></PropertyGroup>' +
    '  <PropertyGroup Condition="''$(Config)''==''Base'' or ''$(Base)''!=''''">' +
    '    <Base>true</Base>' +
    '  </PropertyGroup>' +
    '  <PropertyGroup Condition="''$(Base)''!=''''">' +
    '    <DllSuffix>$(Auto)</DllSuffix>' +
    '  </PropertyGroup>' +
    '  <ItemGroup><DelphiCompile Include="$(MainSource)"/></ItemGroup>' +
    '</Project>');
  WriteFixture('templates/Pkg.dpk',
    'package Pkg;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    '{$LIBSUFFIX AUTO}' + sLineBreak +
    '{$RUNONLY}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl;' + sLineBreak +
    'end.' + sLineBreak);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDprojTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Pkg';
    LTarget.Kind := tkDproj;
    LTarget.TemplatePath := 'templates/Pkg.dproj';
    LTarget.OutputPath := 'Packages/Pkg.dproj';
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 1);

    // 1. Omitted -> <DllSuffix> removed
    LTarget.LibSuffix := '';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutXml := ReadFixture('Packages/Pkg.dproj');
    Assert.IsFalse(LOutXml.Contains('<DllSuffix'));

    // 2. auto -> <DllSuffix>$(Auto)</DllSuffix>
    LTarget.LibSuffix := 'auto';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutXml := ReadFixture('Packages/Pkg.dproj');
    Assert.IsTrue(LOutXml.Contains('<DllSuffix>$(Auto)</DllSuffix>'));

    // 3. explicit version -> <DllSuffix>230</DllSuffix>
    LTarget.LibSuffix := '230';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutXml := ReadFixture('Packages/Pkg.dproj');
    Assert.IsTrue(LOutXml.Contains('<DllSuffix>230</DllSuffix>'));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DpkTransformer_LibSuffix_OmitsAutoAndExplicitVersion;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDpkTransformer;
  LOutDpk: string;
begin
  WriteFixture('templates/Pkg.dpk',
    'package Pkg;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    '{$LIBSUFFIX AUTO}' + sLineBreak +
    '{$RUNONLY}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl;' + sLineBreak +
    'end.' + sLineBreak);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDpkTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Pkg';
    LTarget.Kind := tkDproj;
    LTarget.TemplatePath := 'templates/Pkg.dproj';
    LTarget.OutputPath := 'Packages/Pkg.dproj';
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 1);

    // 1. Omitted -> {$LIBSUFFIX ...} removed
    LTarget.LibSuffix := '';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutDpk := ReadFixture('Packages/Pkg.dpk');
    Assert.IsFalse(LOutDpk.Contains('{$LIBSUFFIX'));

    // 2. Template without {$LIBSUFFIX} + LibSuffix=auto -> inserted before {$RUNONLY}
    WriteFixture('templates/PkgNoSuffix.dpk',
      'package Pkg;' + sLineBreak +
      '{$R *.res}' + sLineBreak +
      '{$RUNONLY}' + sLineBreak +
      'requires' + sLineBreak +
      '  rtl;' + sLineBreak +
      'end.' + sLineBreak);
    LTarget.TemplatePath := 'templates/PkgNoSuffix.dproj';
    LTarget.LibSuffix := 'auto';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutDpk := ReadFixture('Packages/Pkg.dpk');
    Assert.IsTrue(LOutDpk.Contains('{$LIBSUFFIX AUTO}'));
    Assert.IsTrue(LOutDpk.IndexOf('{$LIBSUFFIX AUTO}') < LOutDpk.IndexOf('{$RUNONLY}'));

    // 3. Explicit version -> {$LIBSUFFIX '230'}
    LTarget.TemplatePath := 'templates/Pkg.dproj';
    LTarget.LibSuffix := '230';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutDpk := ReadFixture('Packages/Pkg.dpk');
    Assert.IsTrue(LOutDpk.Contains('{$LIBSUFFIX ''230''}'));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DprojTransformer_Copyright_UpdatesLegalCopyrightAndPreservesWhenUnset;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDprojTransformer;
  LOutXml: string;
begin
  WriteFixture('templates/PkgCopyright.dproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup Condition="''$(Base)''!=''''">' +
    '    <VerInfo_Keys>CompanyName=Acme;FileVersion=1.0.0.0;LegalCopyright=Template Copyright;ProductVersion=1.0.0.0</VerInfo_Keys>' +
    '  </PropertyGroup>' +
    '</Project>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDprojTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'PkgCopyright';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.PackageType := ptApplication;
    LTarget.TemplatePath := 'templates/PkgCopyright.dproj';
    LTarget.OutputPath := 'Packages/PkgCopyright.dproj';
    LVersion := TVersionInfo.CreateUTC('TaurusTLS', 2, 1, 0, 7,
      EncodeDate(2026, 3, 15));

    // Unset Author and Copyright preserve template CompanyName and LegalCopyright values.
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutXml := ReadFixture('Packages/PkgCopyright.dproj');
    Assert.IsTrue(LOutXml.Contains('CompanyName=Acme'));
    Assert.IsTrue(LOutXml.Contains('LegalCopyright=Template Copyright'));

    // Configured Author and Copyright expand placeholders and update CompanyName and LegalCopyright.
    LMaster.Author := 'TaurusTLS Team';
    LMaster.Copyright := 'Copyright (c) $(YEAR) $(AUTHOR) ($(PRODUCT)). All Rights Reserved.';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LOutXml := ReadFixture('Packages/PkgCopyright.dproj');
    Assert.IsTrue(LOutXml.Contains('CompanyName=TaurusTLS Team'));
    Assert.IsFalse(LOutXml.Contains('CompanyName=Acme'));
    Assert.IsTrue(LOutXml.Contains(
      'LegalCopyright=Copyright (c) 2026 TaurusTLS Team (TaurusTLS). All Rights Reserved.'));
    Assert.IsFalse(LOutXml.Contains('LegalCopyright=Template Copyright'));
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerDelphiTargetsTests.DspecTransformer_Copyright_UpdatesOrInsertsYamlAndJsonAndQuotesSpecialValues;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDspecTransformer;
  LYamlOut: string;
  LJsonObj: TJSONObject;
  LMetaObj: TJSONObject;
  LAuthorsArr: TJSONArray;
begin
  WriteFixture('templates/with_copyright.dspec',
    'metadata:' + sLineBreak +
    '  id: Demo.Pkg' + sLineBreak +
    '  version: 1.0.0' + sLineBreak +
    '  authors:' + sLineBreak +
    '    - Old Author 1' + sLineBreak +
    '    - Old Author 2' + sLineBreak +
    '  copyright: Old Copyright' + sLineBreak);
  WriteFixture('templates/without_copyright.dspec',
    'metadata:' + sLineBreak +
    '  id: Demo.Pkg' + sLineBreak +
    '  version: 1.0.0' + sLineBreak);
  WriteFixture('templates/meta_json.dspec',
    '{"version":"1.0.0","metadata":{"id":"Demo.Pkg"}}');
  WriteFixture('templates/top_json.dspec',
    '{"version":"1.0.0","authors":["Old Author"],"copyright":"Old"}');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDspecTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LMaster.Author := 'TaurusTLS Developers';
    LMaster.Copyright := 'Copyright (c) $(YEAR) $(AUTHOR). All Rights Reserved.';
    LTarget.Name := 'DemoPkg';
    LTarget.Kind := tkDspec;
    LTarget.Toolchain := tcDelphi;
    LTarget.OutputPath := 'pkg.dspec';
    LVersion := TVersionInfo.CreateUTC('TaurusTLS', 3, 2, 1, 88,
      EncodeDate(2026, 6, 1));

    // Update existing YAML metadata.authors and metadata.copyright.
    LTarget.TemplatePath := 'templates/with_copyright.dspec';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LYamlOut := ReadFixture('pkg.dspec');
    Assert.IsTrue(LYamlOut.Contains(
      '  authors:' + sLineBreak + '    - TaurusTLS Developers'));
    Assert.IsFalse(LYamlOut.Contains('Old Author'));
    Assert.IsTrue(LYamlOut.Contains(
      '  copyright: Copyright (c) 2026 TaurusTLS Developers. All Rights Reserved.'));
    Assert.IsFalse(LYamlOut.Contains('Old Copyright'));

    // Insert YAML metadata.copyright when missing (with Author unset), quoting YAML-special values.
    LMaster.Author := '';
    LMaster.Copyright := 'Copyright: O''Reilly #1';
    LTarget.TemplatePath := 'templates/without_copyright.dspec';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LYamlOut := ReadFixture('pkg.dspec');
    Assert.IsTrue(LYamlOut.Contains('  version: 3.2.65624' + sLineBreak +
      '  copyright: ''Copyright: O''''Reilly #1'''));
    Assert.IsFalse(LYamlOut.Contains('authors:'));

    // Insert both YAML metadata.authors and metadata.copyright when missing.
    LMaster.Author := 'O''Reilly: Team';
    LMaster.Copyright := 'Copyright (c) $(YEAR) $(AUTHOR)';
    LTarget.TemplatePath := 'templates/without_copyright.dspec';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LYamlOut := ReadFixture('pkg.dspec');
    Assert.IsTrue(LYamlOut.Contains(
      '  version: 3.2.65624' + sLineBreak +
      '  authors:' + sLineBreak +
      '    - ''O''''Reilly: Team''' + sLineBreak +
      '  copyright: ''Copyright (c) 2026 O''''Reilly: Team'''));

    // JSON with metadata object inserts metadata.authors and metadata.copyright.
    LMaster.Author := 'TaurusTLS Team';
    LMaster.Copyright := 'Copyright (c) $(YEAR) $(PRODUCT)';
    LTarget.TemplatePath := 'templates/meta_json.dspec';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LJsonObj := TJSONObject.ParseJSONValue(ReadFixture('pkg.dspec')) as TJSONObject;
    try
      Assert.IsNotNull(LJsonObj);
      LMetaObj := LJsonObj.GetValue('metadata') as TJSONObject;
      Assert.IsNotNull(LMetaObj);
      LAuthorsArr := LMetaObj.GetValue('authors') as TJSONArray;
      Assert.IsNotNull(LAuthorsArr);
      Assert.AreEqual(1, LAuthorsArr.Count);
      Assert.AreEqual('TaurusTLS Team', LAuthorsArr.Items[0].Value);
      Assert.AreEqual('Copyright (c) 2026 TaurusTLS', LMetaObj.GetValue<string>('copyright'));
    finally
      LJsonObj.Free;
    end;

    // JSON without metadata object updates top-level authors and copyright.
    LTarget.TemplatePath := 'templates/top_json.dspec';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    LJsonObj := TJSONObject.ParseJSONValue(ReadFixture('pkg.dspec')) as TJSONObject;
    try
      Assert.IsNotNull(LJsonObj);
      LAuthorsArr := LJsonObj.GetValue('authors') as TJSONArray;
      Assert.IsNotNull(LAuthorsArr);
      Assert.AreEqual(1, LAuthorsArr.Count);
      Assert.AreEqual('TaurusTLS Team', LAuthorsArr.Items[0].Value);
      Assert.AreEqual('Copyright (c) 2026 TaurusTLS', LJsonObj.GetValue<string>('copyright'));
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

procedure TVersionManagerDelphiTargetsTests.DprojTransformer_PairedDpk_MissingTemplateFailsAndApplicationSkipsDpk;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LVersion: TVersionInfo;
  LContext: TTransformContext;
  LTransformer: TDprojTransformer;
begin
  WriteFixture('templates/OnlyDproj.dproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup Condition="''$(Base)''!=''''"/>' +
    '  <ItemGroup/>' +
    '</Project>');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TDprojTransformer.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'OnlyDproj';
    LTarget.Kind := tkDproj;
    LTarget.PackageType := ptRunTime;
    LTarget.TemplatePath := 'templates/OnlyDproj.dproj';
    LTarget.OutputPath := 'Packages/OnlyDproj.dproj';
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 1);

    // RunTime package without paired .dpk template fails before writing .dproj.
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      Assert.WillRaise(
        procedure
        begin
          LTransformer.Transform(LContext);
        end,
        ETargetTransformError);
    finally
      LContext.Free;
    end;
    Assert.IsFalse(TFile.Exists(TPath.Combine(FTempDir,
      TPath.Combine('Packages', 'OnlyDproj.dproj'))));

    // Application .dproj succeeds without a paired .dpk template.
    LTarget.PackageType := ptApplication;
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    Assert.IsTrue(TFile.Exists(TPath.Combine(FTempDir,
      TPath.Combine('Packages', 'OnlyDproj.dproj'))));
    Assert.IsFalse(TFile.Exists(TPath.Combine(FTempDir,
      TPath.Combine('Packages', 'OnlyDproj.dpk'))));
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
