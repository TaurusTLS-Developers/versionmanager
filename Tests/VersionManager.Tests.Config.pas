unit VersionManager.Tests.Config;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Config;

type
  [TestFixture]
  TVersionManagerConfigTests = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure PathHelper_NormalizeHostPath_AcceptsMixedSeparatorsSpacesAndUtf8;

    [Test]
    procedure PathHelper_NormalizeHostPath_RejectsControlAndInvalidChars;

    [Test]
    [TestCase('Source/Core/Unit.pas,tcDelphi,Source\Core\Unit.pas')]
    [TestCase('Source\Core\Unit.pas,tcLazarus,Source/Core/Unit.pas')]
    procedure PathHelper_FormatTargetPath_AppliesToolchainSeparator(
      const AInput: string; AToolchain: TToolchainKind; const AExpected: string);

    [Test]
    procedure Sanitizer_RejectsUnicodeUnprintableAndFormatChars;

    [Test]
    procedure Sanitizer_ValidateFileSize_RejectsMissingAndOversizedFiles;

    [Test]
    procedure Sanitizer_ParseSemicolonList_PreservesSpacesAndSkipsBlanks;

    [Test]
    procedure ConfigRepo_LoadMasterConfig_LoadsDefaultsSpacesAndWorkspaceOverride;

    [Test]
    procedure ConfigRepo_LoadMasterConfig_RejectsInvalidMaxFileSize;

    [Test]
    procedure ConfigRepo_LoadTargetConfig_ParsesFullUnifiedSchemaAndCompilerSections;

    [Test]
    procedure ConfigRepo_LoadTargetConfig_RejectsMissingRequiredKeysAndInvalidValues;

    [Test]
    procedure ConfigRepo_LoadTargetConfigs_DiscoversNestedAppliesFilterAndRejectsDuplicates;
  end;

implementation

procedure TVersionManagerConfigTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'ConfigTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerConfigTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerConfigTests.PathHelper_NormalizeHostPath_AcceptsMixedSeparatorsSpacesAndUtf8;
var
  LNormalized: string;
  LExpected: string;
  LUtf8Path: string;
begin
  LNormalized := TPathHelper.NormalizeHostPath('  My Packages/Sub Dir\Target.ini  ');
  LExpected := 'My Packages' + TPath.DirectorySeparatorChar + 'Sub Dir' +
    TPath.DirectorySeparatorChar + 'Target.ini';
  Assert.AreEqual(LExpected, LNormalized);

  LUtf8Path := TPathHelper.NormalizeHostPath('  Café/Проект/Unit.pas  ');
  Assert.AreEqual('Café' + TPath.DirectorySeparatorChar + 'Проект' +
    TPath.DirectorySeparatorChar + 'Unit.pas', LUtf8Path);

  Assert.AreEqual('', TPathHelper.NormalizeHostPath('   '));
end;

procedure TVersionManagerConfigTests.PathHelper_NormalizeHostPath_RejectsControlAndInvalidChars;
begin
  Assert.WillRaise(
    procedure
    begin
      TPathHelper.NormalizeHostPath('bad' + #10 + 'path.ini');
    end,
    EConfigError);

  Assert.WillRaise(
    procedure
    begin
      TPathHelper.NormalizeHostPath('bad<path>.ini');
    end,
    EConfigError);
end;

procedure TVersionManagerConfigTests.PathHelper_FormatTargetPath_AppliesToolchainSeparator(
  const AInput: string; AToolchain: TToolchainKind; const AExpected: string);
begin
  Assert.AreEqual(AExpected, TPathHelper.FormatTargetPath(AInput, AToolchain));
end;

procedure TVersionManagerConfigTests.Sanitizer_RejectsUnicodeUnprintableAndFormatChars;
begin
  Assert.AreEqual('Valid Text — Café',
    TSanitizer.SanitizeText('  Valid Text — Café  ', 'Test', 'f.ini', 'S', 'K'));

  { Reject ASCII DEL (#127) and C1 control (U+0085) }
  Assert.WillRaise(
    procedure
    begin
      TSanitizer.SanitizeText('abc' + #127 + 'def', 'Test');
    end,
    EConfigError);

  Assert.WillRaise(
    procedure
    begin
      TSanitizer.SanitizeText('abc' + #$0085 + 'def', 'Test');
    end,
    EConfigError);

  { Reject BiDi override (U+202E) and zero-width space (U+200B) }
  Assert.WillRaise(
    procedure
    begin
      TSanitizer.SanitizeText('safe' + #$202E + 'exe.pas', 'Test');
    end,
    EConfigError);

  Assert.WillRaise(
    procedure
    begin
      TSanitizer.SanitizeText('zero' + #$200B + 'width', 'Test');
    end,
    EConfigError);

  { Reject Unicode Line Separator (U+2028) }
  Assert.WillRaise(
    procedure
    begin
      TSanitizer.SanitizeText('line' + #$2028 + 'break', 'Test');
    end,
    EConfigError);
end;

procedure TVersionManagerConfigTests.Sanitizer_ValidateFileSize_RejectsMissingAndOversizedFiles;
var
  LFile: string;
begin
  Assert.WillRaise(
    procedure
    begin
      TSanitizer.ValidateFileSize(TPath.Combine(FTempDir, 'does_not_exist.ini'));
    end,
    EConfigError);

  LFile := TPath.Combine(FTempDir, 'small.txt');
  TFile.WriteAllText(LFile, '1234567890', TEncoding.UTF8);

  TSanitizer.ValidateFileSize(LFile, 100);

  Assert.WillRaise(
    procedure
    begin
      TSanitizer.ValidateFileSize(LFile, 5);
    end,
    EConfigError);
end;

procedure TVersionManagerConfigTests.Sanitizer_ParseSemicolonList_PreservesSpacesAndSkipsBlanks;
var
  LItems: TStringList;
begin
  LItems := TStringList.Create;
  try
    TSanitizer.ParseSemicolonList('Source/*.pas; My Folder/Extra.pas ;; ; Test Dir\*.pas ',
      LItems, 'test.ini', 'Units', 'Include');
    Assert.AreEqual(3, LItems.Count);
    Assert.AreEqual('Source/*.pas', LItems[0]);
    Assert.AreEqual('My Folder/Extra.pas', LItems[1]);
    Assert.AreEqual('Test Dir\*.pas', LItems[2]);
  finally
    LItems.Free;
  end;

  Assert.WillRaise(
    procedure
    var
      LBad: TStringList;
    begin
      LBad := TStringList.Create;
      try
        TSanitizer.ParseSemicolonList('ok;' + #$200B + 'bad', LBad, 'test.ini', 'Units', 'Include');
      finally
        LBad.Free;
      end;
    end,
    EConfigError);
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadMasterConfig_LoadsDefaultsSpacesAndWorkspaceOverride;
var
  LConfigPath: string;
  LRepo: TConfigRepository;
  LMaster: TMasterConfig;
  LOverrideWorkspace: string;
begin
  LConfigPath := TPath.Combine(FTempDir, 'versionmanager.ini');
  TFile.WriteAllText(LConfigPath,
    '[Repository]' + sLineBreak +
    'VersionFile=meta/version.ini' + sLineBreak +
    'VersionCompatFile=version.txt' + sLineBreak +
    'VersionIncludeFile=My Source/Product_Vers.inc' + sLineBreak +
    'VersionIncludeTemplate=My Templates/Vers.inc.template' + sLineBreak +
    'TemplatesDir=My Templates' + sLineBreak +
    'TargetsConfigDir=config/targets' + sLineBreak +
    'MaxFileSizeBytes=4096' + sLineBreak +
    '[Scanner]' + sLineBreak +
    'ExcludedDirs=.git;__history;Temp;DCU' + sLineBreak,
    TEncoding.UTF8);

  LOverrideWorkspace := TPath.Combine(FTempDir, 'custom workspace');
  LRepo := TConfigRepository.Create;
  try
    LMaster := LRepo.LoadMasterConfig(LConfigPath, LOverrideWorkspace);
    try
      Assert.AreEqual(TPath.GetFullPath(LOverrideWorkspace), LMaster.WorkspaceRoot);
      Assert.AreEqual(Int64(4096), LMaster.MaxFileSizeBytes);
      Assert.AreEqual('meta' + TPath.DirectorySeparatorChar + 'version.ini', LMaster.VersionFile);
      Assert.AreEqual('version.txt', LMaster.VersionCompatFile);
      Assert.AreEqual('My Source' + TPath.DirectorySeparatorChar + 'Product_Vers.inc',
        LMaster.VersionIncludeFile);
      Assert.AreEqual(4, LMaster.ExcludedDirs.Count);
      Assert.AreEqual('.git', LMaster.ExcludedDirs[0]);
      Assert.AreEqual('DCU', LMaster.ExcludedDirs[3]);
    finally
      LMaster.Free;
    end;
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadMasterConfig_RejectsInvalidMaxFileSize;
var
  LConfigPath: string;
  LRepo: TConfigRepository;
begin
  LConfigPath := TPath.Combine(FTempDir, 'bad_size.ini');
  TFile.WriteAllText(LConfigPath,
    '[Repository]' + sLineBreak +
    'MaxFileSizeBytes=-10' + sLineBreak,
    TEncoding.UTF8);

  LRepo := TConfigRepository.Create;
  try
    Assert.WillRaise(
      procedure
      var
        LMaster: TMasterConfig;
      begin
        LMaster := LRepo.LoadMasterConfig(LConfigPath);
        LMaster.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadTargetConfig_ParsesFullUnifiedSchemaAndCompilerSections;
var
  LTargetPath: string;
  LRepo: TConfigRepository;
  LTarget: TTargetConfig;
begin
  LTargetPath := TPath.Combine(FTempDir, 'pkg.ini');
  TFile.WriteAllText(LTargetPath,
    '[Target]' + sLineBreak +
    'Name=SamplePkg_DT' + sLineBreak +
    'Kind=lpk' + sLineBreak +
    'PackageType=Designtime' + sLineBreak +
    'Template=templates/SamplePkg.lpk.template' + sLineBreak +
    'Output=Packages/Lazarus/SamplePkg_DT.lpk' + sLineBreak +
    '[Units]' + sLineBreak +
    'Include=Source/*.pas;Source/Design/*.pas' + sLineBreak +
    'Exclude=Source/Legacy/*.pas' + sLineBreak +
    'AutoDetectForms=false' + sLineBreak +
    '[Forms]' + sLineBreak +
    'Include=Source/AltForm.lfm' + sLineBreak +
    '[Resources]' + sLineBreak +
    'Delphi.Include=Source/Design/*.dcr' + sLineBreak +
    'Lazarus.Include=Source/Design/*.lrs' + sLineBreak +
    '[Dependencies]' + sLineBreak +
    'Items=FCL;LCLBase' + sLineBreak +
    '[Compiler.Common]' + sLineBreak +
    'Defines=TAURUS_TLS;USE_ZLIB' + sLineBreak +
    'SearchPaths=Source;Source/Include' + sLineBreak +
    '[Compiler.Debug]' + sLineBreak +
    'Defines=DEBUG' + sLineBreak,
    TEncoding.UTF8);

  LRepo := TConfigRepository.Create;
  try
    LTarget := LRepo.LoadTargetConfig(LTargetPath);
    try
      Assert.AreEqual('SamplePkg_DT', LTarget.Name);
      Assert.AreEqual(Ord(tkLpk), Ord(LTarget.Kind));
      Assert.AreEqual(Ord(tcLazarus), Ord(LTarget.Toolchain));
      Assert.AreEqual(Ord(ptDesignTime), Ord(LTarget.PackageType));
      Assert.IsFalse(LTarget.AutoDetectForms);
      Assert.AreEqual(2, LTarget.UnitIncludes.Count);
      Assert.AreEqual(1, LTarget.UnitExcludes.Count);
      Assert.AreEqual(1, LTarget.FormIncludes.Count);
      Assert.AreEqual(1, LTarget.DelphiResourceIncludes.Count);
      Assert.AreEqual(1, LTarget.LazarusResourceIncludes.Count);
      Assert.AreEqual(2, LTarget.Dependencies.Count);
      Assert.AreEqual(2, LTarget.CompilerConditions.Count);
      Assert.AreEqual('Common', LTarget.CompilerConditions[0].ConditionName);
      Assert.AreEqual(2, LTarget.CompilerConditions[0].Defines.Count);
      Assert.AreEqual(2, LTarget.CompilerConditions[0].SearchPaths.Count);
      Assert.AreEqual('Debug', LTarget.CompilerConditions[1].ConditionName);
    finally
      LTarget.Free;
    end;
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadTargetConfig_RejectsMissingRequiredKeysAndInvalidValues;
var
  LMissingNamePath: string;
  LBadKindPath: string;
  LBadBoolPath: string;
  LRepo: TConfigRepository;
begin
  LMissingNamePath := TPath.Combine(FTempDir, 'no_name.ini');
  TFile.WriteAllText(LMissingNamePath,
    '[Target]' + sLineBreak +
    'Kind=dproj' + sLineBreak +
    'Output=Out.dproj' + sLineBreak,
    TEncoding.UTF8);

  LBadKindPath := TPath.Combine(FTempDir, 'bad_kind.ini');
  TFile.WriteAllText(LBadKindPath,
    '[Target]' + sLineBreak +
    'Name=BadKind' + sLineBreak +
    'Kind=csproj' + sLineBreak +
    'Output=Out.csproj' + sLineBreak,
    TEncoding.UTF8);

  LBadBoolPath := TPath.Combine(FTempDir, 'bad_bool.ini');
  TFile.WriteAllText(LBadBoolPath,
    '[Target]' + sLineBreak +
    'Name=BadBool' + sLineBreak +
    'Kind=dproj' + sLineBreak +
    'Output=Out.dproj' + sLineBreak +
    '[Units]' + sLineBreak +
    'AutoDetectForms=maybe' + sLineBreak,
    TEncoding.UTF8);

  LRepo := TConfigRepository.Create;
  try
    Assert.WillRaise(
      procedure
      var
        LTarget: TTargetConfig;
      begin
        LTarget := LRepo.LoadTargetConfig(LMissingNamePath);
        LTarget.Free;
      end,
      EConfigError);

    Assert.WillRaise(
      procedure
      var
        LTarget: TTargetConfig;
      begin
        LTarget := LRepo.LoadTargetConfig(LBadKindPath);
        LTarget.Free;
      end,
      EConfigError);

    Assert.WillRaise(
      procedure
      var
        LTarget: TTargetConfig;
      begin
        LTarget := LRepo.LoadTargetConfig(LBadBoolPath);
        LTarget.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadTargetConfigs_DiscoversNestedAppliesFilterAndRejectsDuplicates;
var
  LTargetsDir: string;
  LPkgDir: string;
  LTestDir: string;
  LDupDir: string;
  LRepo: TConfigRepository;
  LFilter: TStringList;
  LMap: TTargetConfigMap;
  LFound: TTargetConfig;
begin
  LTargetsDir := TPath.Combine(FTempDir, 'targets');
  LPkgDir := TPath.Combine(LTargetsDir, 'packages');
  LTestDir := TPath.Combine(LTargetsDir, 'tests');
  TDirectory.CreateDirectory(LPkgDir);
  TDirectory.CreateDirectory(LTestDir);

  TFile.WriteAllText(TPath.Combine(LPkgDir, 'rt.ini'),
    '[Target]' + sLineBreak +
    'Name=Pkg_RT' + sLineBreak +
    'Kind=dproj' + sLineBreak +
    'Output=Pkg_RT.dproj' + sLineBreak,
    TEncoding.UTF8);

  TFile.WriteAllText(TPath.Combine(LTestDir, 'ut.ini'),
    '[Target]' + sLineBreak +
    'Name=App_UT' + sLineBreak +
    'Kind=lpi' + sLineBreak +
    'PackageType=Application' + sLineBreak +
    'Output=App_UT.lpi' + sLineBreak,
    TEncoding.UTF8);

  LRepo := TConfigRepository.Create;
  try
    { Load unfiltered }
    LMap := LRepo.LoadTargetConfigs(LTargetsDir);
    try
      Assert.AreEqual(2, LMap.Count);
      Assert.IsTrue(LMap.TryGetValue('pkg_rt', LFound));
      Assert.AreEqual(Ord(tkDproj), Ord(LFound.Kind));
      Assert.IsTrue(LMap.TryGetValue('app_ut', LFound));
      Assert.AreEqual(Ord(ptApplication), Ord(LFound.PackageType));
    finally
      LMap.Free;
    end;

    { Load filtered }
    LFilter := TStringList.Create;
    try
      LFilter.Add('app_ut');
      LMap := LRepo.LoadTargetConfigs(LTargetsDir, LFilter);
      try
        Assert.AreEqual(1, LMap.Count);
        Assert.IsTrue(LMap.ContainsKey('App_UT'));
      finally
        LMap.Free;
      end;
    finally
      LFilter.Free;
    end;

    { Duplicate target names rejected }
    LDupDir := TPath.Combine(FTempDir, 'dup_targets');
    TDirectory.CreateDirectory(LDupDir);
    TFile.WriteAllText(TPath.Combine(LDupDir, 'a.ini'),
      '[Target]' + sLineBreak + 'Name=DupTarget' + sLineBreak +
      'Kind=dpk' + sLineBreak + 'Output=a.dpk' + sLineBreak, TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LDupDir, 'b.ini'),
      '[Target]' + sLineBreak + 'Name=duptarget' + sLineBreak +
      'Kind=dpk' + sLineBreak + 'Output=b.dpk' + sLineBreak, TEncoding.UTF8);

    Assert.WillRaise(
      procedure
      var
        LDupMap: TTargetConfigMap;
      begin
        LDupMap := LRepo.LoadTargetConfigs(LDupDir);
        LDupMap.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerConfigTests);

end.
