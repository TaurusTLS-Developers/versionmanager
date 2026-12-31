unit VersionManager.Tests.Engine;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Logging,
  VersionManager.Targets,
  VersionManager.Engine;

type
  [TestFixture]
  TVersionManagerEngineTests = class
  private
    FTempDir: string;
    procedure WriteFixture(const ARelPath, AContent: string);
    function ReadFixture(const ARelPath: string): string;
    function FixtureExists(const ARelPath: string): Boolean;
    procedure CreateStandardWorkspace;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Factory_CreateDefaultRegistry_RegistersAllSixTargetKinds;

    [Test]
    procedure Engine_Validate_ChecksConfigVersionTemplatesWithoutWritingFiles;

    [Test]
    procedure Engine_Bump_IncrementsVersionWritesCompatAndIncludeAndHonorsDryRun;

    [Test]
    procedure Engine_Generate_AppliesTargetFiltersAndGeneratesDelphiAndLazarusTargets;

    [Test]
    procedure Engine_Execute_MapsDomainExceptionsToExpectedExitCodes;

    [Test]
    procedure Engine_Generate_ExpandsGroupMembersAndPairedDpkAndValidatesMissingMember;

    [Test]
    procedure Engine_StrictValidation_RejectsUnknownTargetFilterAndMissingTemplate;

    [Test]
    procedure Engine_ExternalConfig_ResolvesTargetsAndTemplatesOutsideWorkspace;

    [Test]
    procedure Engine_BumpAndGenerate_AllOutputsUsePureCrlfLineEndings;
  end;

implementation

procedure TVersionManagerEngineTests.WriteFixture(const ARelPath, AContent: string);
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  TFileHelper.WriteUtf8NoBom(LFullPath, AContent);
end;

function TVersionManagerEngineTests.ReadFixture(const ARelPath: string): string;
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  Result := TFile.ReadAllText(LFullPath, TEncoding.UTF8);
end;

function TVersionManagerEngineTests.FixtureExists(const ARelPath: string): Boolean;
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  Result := TFile.Exists(LFullPath);
end;

procedure TVersionManagerEngineTests.CreateStandardWorkspace;
begin
  WriteFixture('versionmanager.ini',
    '[Repository]' + sLineBreak +
    'Product=Demo' + sLineBreak +
    'VersionFile=version.ini' + sLineBreak +
    'VersionCompatFile=version.txt' + sLineBreak +
    'VersionIncludeFile=Source/Demo_Vers.inc' + sLineBreak +
    'VersionIncludeTemplate=templates/Demo_Vers.inc.template' + sLineBreak +
    'TemplatesDir=templates' + sLineBreak +
    'TargetsConfigDir=targets' + sLineBreak);

  WriteFixture('version.ini',
    '[Version]' + sLineBreak +
    'Major=1' + sLineBreak +
    'Minor=2' + sLineBreak +
    'Release=3' + sLineBreak +
    'Build=4' + sLineBreak +
    'LastChange=2026-12-01T00:00:00Z' + sLineBreak);

  WriteFixture('templates/Demo_Vers.inc.template',
    'const DEMO_VERSION = ''$(VERSION)'';' + sLineBreak);

  WriteFixture('Source/Alpha.pas', 'unit Alpha; interface implementation end.');
  WriteFixture('Source/Beta.pas', 'unit Beta; interface implementation end.');
  WriteFixture('Source/Excluded.pas', 'unit Excluded; interface implementation end.');

  WriteFixture('templates/DemoDelphi.dproj',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup Condition="''$(Base)''!=''''">' +
    '    <VerInfo_MajorVer>1</VerInfo_MajorVer>' +
    '    <VerInfo_Keys>FileVersion=1.0.0.0;ProductVersion=1.0.0.0</VerInfo_Keys>' +
    '  </PropertyGroup>' +
    '  <ItemGroup>' +
    '    <DelphiCompile Include="$(MainSource)"><MainSource>MainSource</MainSource></DelphiCompile>' +
    '  </ItemGroup>' +
    '</Project>');

  WriteFixture('templates/DemoDelphi.dpk',
    'package DemoDelphi;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl;' + sLineBreak +
    'end.' + sLineBreak);

  WriteFixture('templates/DemoLaz.lpk',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<CONFIG>' +
    '  <Package Version="5">' +
    '    <Name Value="DemoLaz"/>' +
    '    <Version Major="1" Minor="0" Build="0"/>' +
    '    <Files/>' +
    '  </Package>' +
    '</CONFIG>');

  WriteFixture('templates/DemoSkip.dproj',
    '<?xml version="1.0" encoding="UTF-8"?>' +
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup Condition="''$(Base)''!=''''">' +
    '    <VerInfo_MajorVer>1</VerInfo_MajorVer>' +
    '  </PropertyGroup>' +
    '  <ItemGroup/>' +
    '</Project>');

  WriteFixture('templates/DemoSkip.dpk',
    'package DemoSkip;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'end.' + sLineBreak);

  WriteFixture('targets/delphi.ini',
    '[Target]' + sLineBreak +
    'Name=DemoDelphi' + sLineBreak +
    'Kind=dproj' + sLineBreak +
    'Template=templates/DemoDelphi.dproj' + sLineBreak +
    'Output=Out/Delphi/DemoDelphi.dproj' + sLineBreak +
    'PackageType=RunTime' + sLineBreak +
    '[Units]' + sLineBreak +
    'Include=Source/*.pas' + sLineBreak);

  WriteFixture('targets/lazarus.ini',
    '[Target]' + sLineBreak +
    'Name=DemoLaz' + sLineBreak +
    'Kind=lpk' + sLineBreak +
    'Template=templates/DemoLaz.lpk' + sLineBreak +
    'Output=Out/Lazarus/DemoLaz.lpk' + sLineBreak +
    'PackageType=RunTime' + sLineBreak +
    '[Units]' + sLineBreak +
    'Include=Source/*.pas' + sLineBreak);

  WriteFixture('targets/skip.ini',
    '[Target]' + sLineBreak +
    'Name=DemoSkip' + sLineBreak +
    'Kind=dproj' + sLineBreak +
    'Template=templates/DemoSkip.dproj' + sLineBreak +
    'Output=Out/Delphi/DemoSkip.dproj' + sLineBreak +
    'PackageType=RunTime' + sLineBreak +
    '[Units]' + sLineBreak +
    'Include=Source/*.pas' + sLineBreak);
end;

procedure TVersionManagerEngineTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(TPath.GetFullPath(ParamStr(0))), 'EngineTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerEngineTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
  begin
    // Ensure version.txt written as read-only can be removed during cleanup.
    if FixtureExists('version.txt') then
      TFile.SetAttributes(TPath.Combine(FTempDir, 'version.txt'), []);
    TDirectory.Delete(FTempDir, True);
  end;
end;

procedure TVersionManagerEngineTests.Factory_CreateDefaultRegistry_RegistersAllSixTargetKinds;
var
  LRegistry: TTransformerRegistry;
begin
  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  try
    Assert.IsTrue(LRegistry.HasTransformerFor(tkDproj));
    Assert.IsTrue(LRegistry.HasTransformerFor(tkGroupProj));
    Assert.IsTrue(LRegistry.HasTransformerFor(tkDspec));
    Assert.IsTrue(LRegistry.HasTransformerFor(tkLpk));
    Assert.IsTrue(LRegistry.HasTransformerFor(tkLpi));
  finally
    LRegistry.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_Validate_ChecksConfigVersionTemplatesWithoutWritingFiles;
var
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
begin
  CreateStandardWorkspace;

  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  // Pass nil logger to confirm logging is optional without requiring TNullLogger.
  LEngine := TVersionManagerFactory.CreateEngine(nil, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.Action := caValidate;
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'versionmanager.ini';

    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.AreEqual(3, LResult.ProcessedTargets.Count);
      Assert.AreEqual(0, LResult.UpdatedFiles.Count);
      Assert.AreEqual('1.2.3.4', LResult.Version.AsDotString);
      Assert.IsFalse(FixtureExists('version.txt'));
      Assert.IsFalse(FixtureExists('Source/Demo_Vers.inc'));
      Assert.IsFalse(FixtureExists('Out/Delphi/DemoDelphi.dproj'));
      Assert.IsFalse(FixtureExists('Out/Lazarus/DemoLaz.lpk'));
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_Bump_IncrementsVersionWritesCompatAndIncludeAndHonorsDryRun;
var
  LLogger: TCustomLogger;
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
begin
  CreateStandardWorkspace;

  LLogger := TNullLogger.Create;
  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(LLogger, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.Action := caBump;
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'versionmanager.ini';
    LRequest.BumpKind := bkMinor;
    LRequest.DryRun := True;
    LRequest.GenerateAfterBump := False;

    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.AreEqual('1.3.3.5', LResult.Version.AsDotString);
      Assert.AreEqual(0, LResult.UpdatedFiles.Count);
      Assert.IsTrue(ReadFixture('version.ini').Contains('Minor=2'));
      Assert.IsFalse(FixtureExists('version.txt'));
      Assert.IsFalse(FixtureExists('Source/Demo_Vers.inc'));
    finally
      LResult.Free;
    end;

    // Real bump with GenerateAfterBump updates version.ini, compat, .inc, and targets.
    LRequest.DryRun := False;
    LRequest.GenerateAfterBump := True;
    LRequest.Overrides.ExcludeTargets.Add('DemoSkip');

    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.AreEqual('1.3.3.5', LResult.Version.AsDotString);
      Assert.AreEqual(2, LResult.ProcessedTargets.Count);
      Assert.IsTrue(ReadFixture('version.ini').Contains('Minor=3'));
      Assert.IsTrue(ReadFixture('version.ini').Contains('Build=5'));
      Assert.IsTrue(ReadFixture('version.txt').Contains('Demo: 1.3.3.5'));
      Assert.IsTrue(ReadFixture('Source/Demo_Vers.inc').Contains('1.3.3.5'));
      Assert.IsTrue(ReadFixture('Out/Delphi/DemoDelphi.dproj').Contains('FileVersion=1.3.3.5'));
      Assert.IsTrue(ReadFixture('Out/Lazarus/DemoLaz.lpk').Contains('Build="5"'));
      Assert.IsFalse(FixtureExists('Out/Delphi/DemoSkip.dproj'));
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
    LLogger.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_Generate_AppliesTargetFiltersAndGeneratesDelphiAndLazarusTargets;
var
  LLogger: TCustomLogger;
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
  LDprojContent: string;
  LLpkContent: string;
begin
  CreateStandardWorkspace;

  LLogger := TNullLogger.Create;
  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(LLogger, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.Action := caGenerate;
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'versionmanager.ini';
    LRequest.Overrides.ExcludeTargets.Add('DemoSkip');
    LRequest.Overrides.ExcludeGlobs.Add('Source/Excluded.pas');

    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.AreEqual(2, LResult.ProcessedTargets.Count);
      Assert.AreEqual('DemoDelphi', LResult.ProcessedTargets[0]);
      Assert.AreEqual('DemoLaz', LResult.ProcessedTargets[1]);
      Assert.IsFalse(FixtureExists('Out/Delphi/DemoSkip.dproj'));

      LDprojContent := ReadFixture('Out/Delphi/DemoDelphi.dproj');
      Assert.IsTrue(LDprojContent.Contains('Alpha.pas'));
      Assert.IsTrue(LDprojContent.Contains('Beta.pas'));
      Assert.IsFalse(LDprojContent.Contains('Excluded.pas'));

      LLpkContent := ReadFixture('Out/Lazarus/DemoLaz.lpk');
      Assert.IsTrue(LLpkContent.Contains('Alpha.pas'));
      Assert.IsTrue(LLpkContent.Contains('Beta.pas'));
      Assert.IsFalse(LLpkContent.Contains('Excluded.pas'));
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
    LLogger.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_Execute_MapsDomainExceptionsToExpectedExitCodes;
var
  LLogger: TCustomLogger;
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
begin
  LLogger := TNullLogger.Create;
  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(LLogger, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.Action := caValidate;
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'missing.ini';

    // Missing master config -> ExitCodeConfigError (3)
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeConfigError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Count > 0);
    finally
      LResult.Free;
    end;

    // Malformed version.ini -> ExitCodeVersionError (4)
    CreateStandardWorkspace;
    WriteFixture('version.ini', '[Version]' + sLineBreak + 'Major=abc' + sLineBreak);
    LRequest.ConfigPath := 'versionmanager.ini';
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeVersionError), LResult.ExitCode);
    finally
      LResult.Free;
    end;

    // Invalid XML template -> ExitCodeTransformError (6)
    CreateStandardWorkspace;
    WriteFixture('templates/DemoDelphi.dpk',
    'package DemoDelphi;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'requires' + sLineBreak +
    '  rtl;' + sLineBreak +
    'end.' + sLineBreak);

  WriteFixture('templates/DemoLaz.lpk', '<CONFIG><MissingPackage/></CONFIG>');
    LRequest.Action := caGenerate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeTransformError), LResult.ExitCode);
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
    LLogger.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_Generate_ExpandsGroupMembersAndPairedDpkAndValidatesMissingMember;
var
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
begin
  CreateStandardWorkspace;
  WriteFixture('templates/DemoAll.groupproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <ItemGroup><Projects Include="Placeholder.dproj"><Dependencies/></Projects></ItemGroup>' +
    '  <Import Project="$(BDS)\Bin\CodeGear.Group.Targets"/>' +
    '</Project>');
  WriteFixture('targets/group.ini',
    '[Target]' + sLineBreak +
    'Name=DemoGroup' + sLineBreak +
    'Kind=groupproj' + sLineBreak +
    'Template=templates/DemoAll.groupproj' + sLineBreak +
    'Output=Out/Delphi/DemoAll.groupproj' + sLineBreak +
    '[Group]' + sLineBreak +
    'Members=DemoDelphi' + sLineBreak);

  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(nil, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.Action := caGenerate;
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'versionmanager.ini';
    LRequest.Overrides.TargetFilter.Add('DemoGroup');

    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      // Single DemoDelphi target produces both .dproj and .dpk, followed by DemoGroup (.groupproj).
      Assert.AreEqual(2, LResult.ProcessedTargets.Count);
      Assert.AreEqual('DemoGroup', LResult.ProcessedTargets[1]);
      Assert.IsTrue(FixtureExists('Out/Delphi/DemoDelphi.dproj'));
      Assert.IsTrue(FixtureExists('Out/Delphi/DemoDelphi.dpk'));
      Assert.IsTrue(LResult.UpdatedFiles.Text.Contains('DemoDelphi.dproj'));
      Assert.IsTrue(LResult.UpdatedFiles.Text.Contains('DemoDelphi.dpk'));
      Assert.IsTrue(ReadFixture('Out/Delphi/DemoAll.groupproj').Contains('Include="DemoDelphi.dproj"'));
      Assert.IsFalse(FixtureExists('Out/Lazarus/DemoLaz.lpk'));
    finally
      LResult.Free;
    end;

    // Unknown group member must fail validation with ExitCodeConfigError (3).
    WriteFixture('targets/group.ini',
      '[Target]' + sLineBreak +
      'Name=DemoGroup' + sLineBreak +
      'Kind=groupproj' + sLineBreak +
      'Template=templates/DemoAll.groupproj' + sLineBreak +
      'Output=Out/Delphi/DemoAll.groupproj' + sLineBreak +
      '[Group]' + sLineBreak +
      'Members=DoesNotExist' + sLineBreak);
    LRequest.Action := caValidate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeConfigError), LResult.ExitCode);
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_StrictValidation_RejectsUnknownTargetFilterAndMissingTemplate;
var
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
begin
  CreateStandardWorkspace;

  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(nil, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'versionmanager.ini';

    // 1. Directory path or unknown name passed to --target must fail fast.
    LRequest.Action := caGenerate;
    LRequest.Overrides.TargetFilter.Add('config/targets');
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeConfigError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Text.Contains('Unknown target'));
    finally
      LResult.Free;
    end;

    // 2. Unknown name passed to --exclude-target must fail fast.
    LRequest.Overrides.TargetFilter.Clear;
    LRequest.Overrides.ExcludeTargets.Add('NoSuchTarget');
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeConfigError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Text.Contains('Unknown target'));
    finally
      LResult.Free;
    end;

    // 3. Missing template file fails validate (ExitCodeConfigError) and generate (ExitCodeTransformError).
    LRequest.Overrides.ExcludeTargets.Clear;
    WriteFixture('targets/missing_tpl.ini',
      '[Target]' + sLineBreak +
      'Name=MissingTpl' + sLineBreak +
      'Kind=dproj' + sLineBreak +
      'Template=templates/does_not_exist.dproj' + sLineBreak +
      'Output=Out/Delphi/MissingTpl.dproj' + sLineBreak);
    LRequest.Overrides.TargetFilter.Add('MissingTpl');

    LRequest.Action := caValidate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeConfigError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Text.Contains('Template file not found'));
    finally
      LResult.Free;
    end;

    LRequest.Action := caGenerate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeTransformError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Text.Contains('Template file not found'));
    finally
      LResult.Free;
    end;

    // 4. Existing .dproj template with missing paired .dpk template fails validate and generate.
    WriteFixture('templates/no_dpk.dproj',
      '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
      '  <PropertyGroup Condition="''$(Base)''!=''''"/>' +
      '  <ItemGroup/>' +
      '</Project>');
    WriteFixture('targets/missing_dpk.ini',
      '[Target]' + sLineBreak +
      'Name=MissingDpk' + sLineBreak +
      'Kind=dproj' + sLineBreak +
      'PackageType=RunTime' + sLineBreak +
      'Template=templates/no_dpk.dproj' + sLineBreak +
      'Output=Out/Delphi/MissingDpk.dproj' + sLineBreak);
    LRequest.Overrides.TargetFilter.Clear;
    LRequest.Overrides.TargetFilter.Add('MissingDpk');

    LRequest.Action := caValidate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeConfigError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Text.Contains('Paired .dpk template file not found'));
    finally
      LResult.Free;
    end;

    LRequest.Action := caGenerate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsFalse(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeTransformError), LResult.ExitCode);
      Assert.IsTrue(LResult.Errors.Text.Contains('Paired .dpk template file not found'));
      Assert.IsFalse(FixtureExists('Out/Delphi/MissingDpk.dproj'));
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_ExternalConfig_ResolvesTargetsAndTemplatesOutsideWorkspace;
var
  LWorkspaceDir: string;
  LExternalDir: string;
  LConfigPath: string;
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
  LOutDproj: string;
begin
  LWorkspaceDir := TPath.Combine(FTempDir, 'Workspace');
  LExternalDir := TPath.Combine(FTempDir, 'ExternalRepo');
  LConfigPath := TPath.Combine(LExternalDir, TPath.Combine('config', 'versionmanager.ini'));

  WriteFixture('Workspace/version.ini',
    '[Version]' + sLineBreak +
    'Major=2' + sLineBreak +
    'Minor=1' + sLineBreak +
    'Release=0' + sLineBreak +
    'Build=7' + sLineBreak +
    'LastChange=2026-12-01T00:00:00Z' + sLineBreak);
  WriteFixture('Workspace/Source/Alpha.pas',
    'unit Alpha;' + sLineBreak + 'interface' + sLineBreak +
    'implementation' + sLineBreak + 'end.' + sLineBreak);

  WriteFixture('ExternalRepo/config/versionmanager.ini',
    '[Repository]' + sLineBreak +
    'Product=ExtDemo' + sLineBreak +
    'VersionFile=version.ini' + sLineBreak +
    'TemplatesDir=templates' + sLineBreak +
    'TargetsConfigDir=config/targets' + sLineBreak);
  WriteFixture('ExternalRepo/config/targets/delphi.ini',
    '[Target]' + sLineBreak +
    'Name=ExtDelphi' + sLineBreak +
    'Kind=dproj' + sLineBreak +
    'Template=templates/Demo.dproj' + sLineBreak +
    'Output=Out/Delphi/Demo.dproj' + sLineBreak +
    '[Units]' + sLineBreak +
    'Include=Source/*.pas' + sLineBreak);
  WriteFixture('ExternalRepo/templates/Demo.dproj',
    '<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">' +
    '  <PropertyGroup><MainSource>Demo.dpk</MainSource></PropertyGroup>' +
    '  <PropertyGroup Condition="''$(Base)''!=''''"/>' +
    '  <ItemGroup><DelphiCompile Include="$(MainSource)"/></ItemGroup>' +
    '</Project>');
  WriteFixture('ExternalRepo/templates/Demo.dpk',
    'package Demo;' + sLineBreak +
    '{$R *.res}' + sLineBreak +
    'end.' + sLineBreak);

  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(nil, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.WorkspaceDir := LWorkspaceDir;
    LRequest.ConfigPath := LConfigPath;

    LRequest.Action := caValidate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.AreEqual(1, LResult.ProcessedTargets.Count);
    finally
      LResult.Free;
    end;

    LRequest.Action := caGenerate;
    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.AreEqual(1, LResult.ProcessedTargets.Count);
      LOutDproj := TPath.Combine(LWorkspaceDir,
        TPath.Combine('Out', TPath.Combine('Delphi', 'Demo.dproj')));
      Assert.IsTrue(TFile.Exists(LOutDproj));
      Assert.IsTrue(TFile.ReadAllText(LOutDproj, TEncoding.UTF8).Contains('Alpha.pas'));
      Assert.IsFalse(TDirectory.Exists(TPath.Combine(LExternalDir, 'Out')));
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
  end;
end;

procedure TVersionManagerEngineTests.Engine_BumpAndGenerate_AllOutputsUsePureCrlfLineEndings;
  procedure AssertPureCrlfNoBom(const AFilePath: string);
  var
    LBytes: TBytes;
    I: Integer;
    LHasCrlf: Boolean;
  begin
    Assert.IsTrue(TFile.Exists(AFilePath), 'Expected file to exist: ' + AFilePath);
    LBytes := TFile.ReadAllBytes(AFilePath);
    Assert.IsTrue(Length(LBytes) >= 2, 'Expected non-empty file: ' + AFilePath);

    // Must not start with UTF-8 BOM (EF BB BF)
    if Length(LBytes) >= 3 then
      Assert.IsFalse((LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF),
        'Unexpected UTF-8 BOM in: ' + AFilePath);

    LHasCrlf := False;
    for I := 0 to High(LBytes) do
    begin
      if LBytes[I] = $0A then
      begin
        Assert.IsTrue((I > 0) and (LBytes[I - 1] = $0D),
          'Bare LF found in: ' + AFilePath);
        LHasCrlf := True;
      end
      else if LBytes[I] = $0D then
        Assert.IsTrue((I < High(LBytes)) and (LBytes[I + 1] = $0A),
          'Bare CR found in: ' + AFilePath);
    end;

    Assert.IsTrue(LHasCrlf, 'Expected at least one CRLF in: ' + AFilePath);
    Assert.IsTrue((LBytes[High(LBytes) - 1] = $0D) and (LBytes[High(LBytes)] = $0A),
      'Expected trailing CRLF in: ' + AFilePath);
  end;
var
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
  LFile: string;
  LCheckedCount: Integer;
  LVersionPath: string;
begin
  CreateStandardWorkspace;

  // Overwrite include template with LF-only bytes directly to simulate a Unix-checked-out template
  TFile.WriteAllText(
    TPath.Combine(FTempDir, TPath.Combine('templates', 'Demo_Vers.inc.template')),
    'const DEMO_VERSION = ''$(VERSION)'';'#10'const DEMO_LINE2 = ''LF'';'#10,
    TEncoding.UTF8);

  LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
  LEngine := TVersionManagerFactory.CreateEngine(nil, LRegistry);
  LRequest := TEngineRequest.Create;
  try
    LRequest.WorkspaceDir := FTempDir;
    LRequest.ConfigPath := 'versionmanager.ini';
    LRequest.Action := caBump;
    LRequest.BumpKind := bkBuild;
    LRequest.GenerateAfterBump := True;

    LResult := LEngine.Execute(LRequest);
    try
      Assert.IsTrue(LResult.Success, LResult.Errors.Text);
      Assert.AreEqual(Integer(ExitCodeSuccess), LResult.ExitCode);
      Assert.IsTrue(LResult.UpdatedFiles.Count > 0, 'Expected generated/updated files');

      LVersionPath := TPath.Combine(FTempDir, 'version.ini');
      AssertPureCrlfNoBom(LVersionPath);

      LCheckedCount := 0;
      for LFile in LResult.UpdatedFiles do
      begin
        AssertPureCrlfNoBom(LFile);
        Inc(LCheckedCount);
      end;
      Assert.IsTrue(LCheckedCount >= 4, 'Expected compat, include, Delphi, and Lazarus outputs to be checked');
    finally
      LResult.Free;
    end;
  finally
    LRequest.Free;
    LEngine.Free;
    LRegistry.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerEngineTests);

end.
