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
    procedure ConfigRepo_LoadMasterConfig_LoadsDefaultsSpacesAndWorkspaceOverride;

    [Test]
    procedure ConfigRepo_LoadMasterConfig_RejectsInvalidMaxFileSize;

    [Test]
    procedure ConfigRepo_LoadTargetConfig_ParsesFullUnifiedSchemaAndCompilerSections;

    [Test]
    procedure ConfigRepo_LoadTargetConfig_RejectsMissingRequiredKeysAndInvalidValues;

    [Test]
    procedure ConfigRepo_LoadTargetConfigs_DiscoversNestedAppliesFilterAndRejectsDuplicates;

    [Test]
    procedure ConfigRepo_LoadTargetConfig_ParsesGroupMembersAndRejectsMalformedSyntax;

    [Test]
    procedure ConfigRepo_LoadTargetConfig_ParsesLibSuffixValues;

    [Test]
    procedure ConfigRepo_LoadMasterConfig_RejectsPartialVersionIncludeConfig;

    [Test]
    procedure ConfigRepo_LoadMasterConfig_LoadsResolvesAndValidatesCopyright;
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
    'Product=SampleProduct' + sLineBreak +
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
  LSmallRepo: TConfigRepository;
begin
  LConfigPath := TPath.Combine(FTempDir, 'bad_size.ini');
  TFile.WriteAllText(LConfigPath,
    '[Repository]' + sLineBreak +
    'MaxFileSizeBytes=-10' + sLineBreak,
    TEncoding.UTF8);

  LRepo := TConfigRepository.Create;
  LSmallRepo := TConfigRepository.Create(16);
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

    Assert.WillRaise(
      procedure
      var
        LMaster: TMasterConfig;
      begin
        LMaster := LSmallRepo.LoadMasterConfig(LConfigPath);
        LMaster.Free;
      end,
      EConfigError);
  finally
    LSmallRepo.Free;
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
      'Kind=dproj' + sLineBreak + 'Output=a.dproj' + sLineBreak, TEncoding.UTF8);
    TFile.WriteAllText(TPath.Combine(LDupDir, 'b.ini'),
      '[Target]' + sLineBreak + 'Name=duptarget' + sLineBreak +
      'Kind=dproj' + sLineBreak + 'Output=b.dproj' + sLineBreak, TEncoding.UTF8);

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

procedure TVersionManagerConfigTests.ConfigRepo_LoadTargetConfig_ParsesGroupMembersAndRejectsMalformedSyntax;
var
  LRepo: TConfigRepository;
  LFile: string;
  LTarget: TTargetConfig;
begin
  LRepo := TConfigRepository.Create;
  try
    LFile := TPath.Combine(FTempDir, 'group.ini');
    TFile.WriteAllText(LFile,
      '[Target]' + sLineBreak +
      'Name=MyGroup' + sLineBreak +
      'Kind=groupproj' + sLineBreak +
      'Output=Out/MyGroup.groupproj' + sLineBreak +
      '[Group]' + sLineBreak +
      'Members=PkgRT;PkgDT(PkgRT,PkgHelper,pkgrt)' + sLineBreak,
      TEncoding.UTF8);

    LTarget := LRepo.LoadTargetConfig(LFile);
    try
      Assert.AreEqual(2, LTarget.GroupMembers.Count);
      Assert.AreEqual('PkgRT', LTarget.GroupMembers[0].TargetName);
      Assert.AreEqual(0, LTarget.GroupMembers[0].DependsOn.Count);
      Assert.AreEqual('PkgDT', LTarget.GroupMembers[1].TargetName);
      Assert.AreEqual(2, LTarget.GroupMembers[1].DependsOn.Count);
      Assert.AreEqual('PkgRT', LTarget.GroupMembers[1].DependsOn[0]);
      Assert.AreEqual('PkgHelper', LTarget.GroupMembers[1].DependsOn[1]);
    finally
      LTarget.Free;
    end;

    // Malformed syntax: missing closing ')'
    TFile.WriteAllText(LFile,
      '[Target]' + sLineBreak +
      'Name=BadGroup' + sLineBreak +
      'Kind=groupproj' + sLineBreak +
      'Output=Out/BadGroup.groupproj' + sLineBreak +
      '[Group]' + sLineBreak +
      'Members=PkgDT(PkgRT' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LBad: TTargetConfig;
      begin
        LBad := LRepo.LoadTargetConfig(LFile);
        LBad.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadTargetConfig_ParsesLibSuffixValues;
var
  LRepo: TConfigRepository;
  LFile: string;
  LTarget: TTargetConfig;
begin
  LRepo := TConfigRepository.Create;
  try
    LFile := TPath.Combine(FTempDir, 'libsuffix.ini');

    TFile.WriteAllText(LFile,
      '[Target]' + sLineBreak +
      'Name=PkgNoSuffix' + sLineBreak +
      'Kind=dproj' + sLineBreak +
      'Output=Out/PkgNoSuffix.dproj' + sLineBreak,
      TEncoding.UTF8);
    LTarget := LRepo.LoadTargetConfig(LFile);
    try
      Assert.AreEqual('', LTarget.LibSuffix);
    finally
      LTarget.Free;
    end;

    TFile.WriteAllText(LFile,
      '[Target]' + sLineBreak +
      'Name=PkgAuto' + sLineBreak +
      'Kind=dproj' + sLineBreak +
      'Output=Out/PkgAuto.dproj' + sLineBreak +
      'LibSuffix=auto' + sLineBreak,
      TEncoding.UTF8);
    LTarget := LRepo.LoadTargetConfig(LFile);
    try
      Assert.AreEqual('auto', LTarget.LibSuffix);
    finally
      LTarget.Free;
    end;

    TFile.WriteAllText(LFile,
      '[Target]' + sLineBreak +
      'Name=Pkg230' + sLineBreak +
      'Kind=dproj' + sLineBreak +
      'Output=Out/Pkg230.dproj' + sLineBreak +
      'LibSuffix=230' + sLineBreak,
      TEncoding.UTF8);
    LTarget := LRepo.LoadTargetConfig(LFile);
    try
      Assert.AreEqual('230', LTarget.LibSuffix);
    finally
      LTarget.Free;
    end;

    // Standalone Kind=dpk is removed; packages use Kind=dproj.
    TFile.WriteAllText(LFile,
      '[Target]' + sLineBreak +
      'Name=LegacyDpk' + sLineBreak +
      'Kind=dpk' + sLineBreak +
      'Output=Out/LegacyDpk.dpk' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LInvalid: TTargetConfig;
      begin
        LInvalid := LRepo.LoadTargetConfig(LFile);
        LInvalid.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadMasterConfig_RejectsPartialVersionIncludeConfig;
var
  LRepo: TConfigRepository;
  LFile: string;
begin
  LRepo := TConfigRepository.Create;
  try
    LFile := TPath.Combine(FTempDir, 'master_include_file_only.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=SampleProduct' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'VersionIncludeFile=Source/Ver.inc' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LMaster: TMasterConfig;
      begin
        LMaster := LRepo.LoadMasterConfig(LFile);
        LMaster.Free;
      end,
      EConfigError);

    LFile := TPath.Combine(FTempDir, 'master_include_template_only.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=SampleProduct' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'VersionIncludeTemplate=templates/Ver.inc.template' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LMaster: TMasterConfig;
      begin
        LMaster := LRepo.LoadMasterConfig(LFile);
        LMaster.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

procedure TVersionManagerConfigTests.ConfigRepo_LoadMasterConfig_LoadsResolvesAndValidatesCopyright;
var
  LFile: string;
  LRepo: TConfigRepository;
  LMaster: TMasterConfig;
  LVersion: TVersionInfo;
begin
  LRepo := TConfigRepository.Create;
  try
    LVersion := TVersionInfo.CreateUTC(1, 2, 0, 5,
      EncodeDate(2026, 5, 1));

    LFile := TPath.Combine(FTempDir, 'master_no_copyright.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=TaurusTLS' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak,
      TEncoding.UTF8);
    LMaster := LRepo.LoadMasterConfig(LFile);
    try
      Assert.AreEqual('TaurusTLS', LMaster.Product);
      Assert.AreEqual('', LMaster.Author);
      Assert.AreEqual('', LMaster.Copyright);
      Assert.AreEqual('', LMaster.ResolveCopyright(LVersion));
    finally
      LMaster.Free;
    end;

    LFile := TPath.Combine(FTempDir, 'master_copyright.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=TaurusTLS' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'Author=Acme Developers' + sLineBreak +
      'Copyright=Copyright (c) $(YEAR) $(AUTHOR) ($(PRODUCT)). All Rights Reserved.' + sLineBreak,
      TEncoding.UTF8);
    LMaster := LRepo.LoadMasterConfig(LFile);
    try
      Assert.AreEqual('Acme Developers', LMaster.Author);
      Assert.AreEqual(
        'Copyright (c) $(YEAR) $(AUTHOR) ($(PRODUCT)). All Rights Reserved.',
        LMaster.Copyright);
      Assert.AreEqual(
        'Copyright (c) 2026 Acme Developers (TaurusTLS). All Rights Reserved.',
        LMaster.ResolveCopyright(LVersion));
    finally
      LMaster.Free;
    end;

    LFile := TPath.Combine(FTempDir, 'master_missing_product.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LInvalid: TMasterConfig;
      begin
        LInvalid := LRepo.LoadMasterConfig(LFile);
        LInvalid.Free;
      end,
      EConfigError);

    LFile := TPath.Combine(FTempDir, 'master_product_semicolon.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=Acme;Suite' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LInvalid: TMasterConfig;
      begin
        LInvalid := LRepo.LoadMasterConfig(LFile);
        LInvalid.Free;
      end,
      EConfigError);

    LFile := TPath.Combine(FTempDir, 'master_author_semicolon.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=TaurusTLS' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'Author=Acme; Inc.' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LInvalid: TMasterConfig;
      begin
        LInvalid := LRepo.LoadMasterConfig(LFile);
        LInvalid.Free;
      end,
      EConfigError);

    LFile := TPath.Combine(FTempDir, 'master_copyright_missing_author.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=TaurusTLS' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'Copyright=Copyright (c) $(YEAR) $(AUTHOR). All Rights Reserved.' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LInvalid: TMasterConfig;
      begin
        LInvalid := LRepo.LoadMasterConfig(LFile);
        LInvalid.Free;
      end,
      EConfigError);

    LFile := TPath.Combine(FTempDir, 'master_copyright_semicolon.ini');
    TFile.WriteAllText(LFile,
      '[Repository]' + sLineBreak +
      'Product=TaurusTLS' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'Copyright=Copyright (c) 2026 Acme; Inc.' + sLineBreak,
      TEncoding.UTF8);
    Assert.WillRaise(
      procedure
      var
        LInvalid: TMasterConfig;
      begin
        LInvalid := LRepo.LoadMasterConfig(LFile);
        LInvalid.Free;
      end,
      EConfigError);
  finally
    LRepo.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerConfigTests);

end.
