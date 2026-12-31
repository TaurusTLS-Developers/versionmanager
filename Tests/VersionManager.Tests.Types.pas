unit VersionManager.Tests.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  DUnitX.TestFramework,
  VersionManager.Types;

type
  [TestFixture]
  TVersionManagerTypesTests = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure VersionInfo_Create_ConvertsLocalToUtc;

    [Test]
    procedure VersionInfo_CreateUTC_PreservesExactUtc;

    [Test]
    procedure VersionInfo_CreateUTC_DefaultsTimestampWhenZero;

    [Test]
    procedure VersionInfo_Formatting_WithAndWithoutProduct;

    [Test]
    procedure VersionInfo_SemVerPatch_PacksReleaseAndBuildWithShiftOr;

    [Test]
    procedure VersionInfo_SetVersion_UpdatesAndBumpsBuild;

    [Test]
    procedure VersionInfo_SetVersionMajor_ResetsMinorOnlyWhenIncreasing;

    [Test]
    procedure VersionInfo_SetVersionMinor_UpdatesMinorAndBumpsBuild;

    [Test]
    procedure VersionInfo_SetVersion_RejectsLoweringMajorMinorOrRelease;

    [Test]
    [TestCase('bkBuild,1.1.0.62')]
    [TestCase('bkMinor,1.2.0.62')]
    [TestCase('bkMajor,2.0.0.62')]
    procedure VersionInfo_BumpVersion_AdvancesExpectedSegment(ABumpKind: TBumpKind;
      const AExpectedDot: string);

    [Test]
    procedure VersionInfo_BumpVersion_WrapsBuildAtHighWordIntoRelease;

    [Test]
    procedure VersionInfo_BumpVersion_RaisesOnOverflow;

    [Test]
    [TestCase('tkDproj,tcDelphi')]
    [TestCase('tkGroupProj,tcDelphi')]
    [TestCase('tkDspec,tcDelphi')]
    [TestCase('tkLpk,tcLazarus')]
    [TestCase('tkLpi,tcLazarus')]
    procedure TargetConfig_DefaultToolchainForKind_MapsExpectedToolchain(
      AKind: TTargetKind; AExpected: TToolchainKind);

    [Test]
    procedure TargetConfig_IsDelphiPackage_OnlyTrueForDelphiPackages;

    [Test]
    procedure MasterConfig_DefaultsMaxFileSizeAndOwnsExcludedDirs;

    [Test]
    procedure TargetConfigMap_LookupIsCaseInsensitiveAndOwnsTargets;

    [Test]
    procedure ContextRequestAndResult_LifecycleAndDefaults;

    [Test]
    procedure DomainExceptions_PreserveDiagnosticFields;

    [Test]
    procedure DomainExceptions_ExitCode_ReturnsExpectedPolymorphicByteCode;

    [Test]
    procedure MemBarrier_LockTryLockTimeoutAndUnlock_SucceedCleanly;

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
    procedure FileHelper_WriteUtf8NoBom_CreatesParentDirAndOmitsBom;

    [Test]
    procedure FileHelper_WriteUtf8NoBom_NormalizesAllLineEndingsToCrlf;
  end;

implementation

procedure TVersionManagerTypesTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'TypesTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerTypesTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerTypesTests.VersionInfo_Create_ConvertsLocalToUtc;
var
  LLocalTime: TDateTime;
  LExpectedUtc: TDateTime;
  LVersion: TVersionInfo;
begin
  LLocalTime := EncodeDateTime(2026, 12, 17, 10, 30, 0, 0);
  LExpectedUtc := TTimeZone.Local.ToUniversalTime(LLocalTime);
  LVersion := TVersionInfo.Create(1, 2, 3, 61, LLocalTime);

  Assert.AreEqual('1.2.3.61', LVersion.AsDotString);
  Assert.AreEqual('TaurusTLS: 1.2.3.61', LVersion.AsProductLine('TaurusTLS'));
  Assert.IsTrue(Abs(LVersion.LastChangeUtc - LExpectedUtc) < 1e-8,
    'Create should convert local timestamp to UTC');
end;

procedure TVersionManagerTypesTests.VersionInfo_CreateUTC_PreservesExactUtc;
var
  LFixedUtc: TDateTime;
  LVersion: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LVersion := TVersionInfo.CreateUTC(1, 1, 0, 61, LFixedUtc);

  Assert.IsTrue(Abs(LVersion.LastChangeUtc - LFixedUtc) < 1e-8,
    'CreateUTC should preserve explicit UTC timestamp verbatim');
end;

procedure TVersionManagerTypesTests.VersionInfo_CreateUTC_DefaultsTimestampWhenZero;
var
  LVersion: TVersionInfo;
begin
  LVersion := TVersionInfo.CreateUTC(2, 0, 1, 0);
  Assert.AreEqual('2.0.1.0', LVersion.AsProductLine(''));
  Assert.IsTrue(LVersion.LastChangeUtc > 0, 'CreateUTC should default LastChangeUtc > 0');
end;

procedure TVersionManagerTypesTests.VersionInfo_Formatting_WithAndWithoutProduct;
var
  LNamed: TVersionInfo;
  LUnnamed: TVersionInfo;
begin
  LNamed := TVersionInfo.CreateUTC(3, 4, 5, 6, 1.0);
  LUnnamed := TVersionInfo.CreateUTC(3, 4, 5, 6, 1.0);

  Assert.AreEqual('3.4.5.6', LNamed.AsDotString);
  Assert.AreEqual('Sample: 3.4.5.6', LNamed.AsProductLine('Sample'));
  Assert.AreEqual('3.4.5.6', LUnnamed.AsProductLine(''));
  Assert.AreEqual('2026-12-03T18:23:43Z',
    TVersionInfo.FormatUtcIso8601(EncodeDateTime(2026, 12, 3, 18, 23, 43, 0)));
end;

procedure TVersionManagerTypesTests.VersionInfo_SetVersion_UpdatesAndBumpsBuild;
var
  LFixedUtc: TDateTime;
  LInitial: TVersionInfo;
  LUpdated: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LInitial := TVersionInfo.CreateUTC(1, 1, 0, 61, LFixedUtc);
  LUpdated := LInitial.SetVersion(3, 4, 5, LFixedUtc);

  Assert.AreEqual('3.4.5.62', LUpdated.AsDotString);
  Assert.IsTrue(Abs(LUpdated.LastChangeUtc - LFixedUtc) < 1e-8);
end;

procedure TVersionManagerTypesTests.VersionInfo_SetVersionMajor_ResetsMinorOnlyWhenIncreasing;
var
  LFixedUtc: TDateTime;
  LVersion: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LVersion := TVersionInfo.CreateUTC(1, 4, 2, 10, LFixedUtc);

  LVersion := LVersion.SetVersionMajor(2, LFixedUtc);
  Assert.AreEqual('2.0.2.11', LVersion.AsDotString);

  LVersion := LVersion.SetVersionMinor(3, LFixedUtc);
  Assert.AreEqual('2.3.2.12', LVersion.AsDotString);

  LVersion := LVersion.SetVersionMajor(2, LFixedUtc);
  Assert.AreEqual('2.3.2.13', LVersion.AsDotString);
end;

procedure TVersionManagerTypesTests.VersionInfo_SetVersionMinor_UpdatesMinorAndBumpsBuild;
var
  LFixedUtc: TDateTime;
  LInitial: TVersionInfo;
  LUpdated: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LInitial := TVersionInfo.CreateUTC(2, 1, 5, 20, LFixedUtc);
  LUpdated := LInitial.SetVersionMinor(7, LFixedUtc);

  Assert.AreEqual('2.7.5.21', LUpdated.AsDotString);
end;

procedure TVersionManagerTypesTests.VersionInfo_SetVersion_RejectsLoweringMajorMinorOrRelease;
var
  LFixedUtc: TDateTime;
  LVersion: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LVersion := TVersionInfo.CreateUTC(4, 7, 5, 65, LFixedUtc);

  Assert.WillRaise(
    procedure
    begin
      LVersion.SetVersion(3, 9, 5, LFixedUtc);
    end,
    EVersionFormatError,
    'Lowering Major must raise EVersionFormatError');

  Assert.WillRaise(
    procedure
    begin
      LVersion.SetVersionMinor(6, LFixedUtc);
    end,
    EVersionFormatError,
    'Lowering Minor must raise EVersionFormatError');

  Assert.WillRaise(
    procedure
    begin
      LVersion.SetVersion(4, 7, 4, LFixedUtc);
    end,
    EVersionFormatError,
    'Lowering Release must raise EVersionFormatError');
end;

procedure TVersionManagerTypesTests.VersionInfo_BumpVersion_AdvancesExpectedSegment(
  ABumpKind: TBumpKind; const AExpectedDot: string);
var
  LFixedUtc: TDateTime;
  LInitial: TVersionInfo;
  LBumped: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LInitial := TVersionInfo.CreateUTC(1, 1, 0, 61, LFixedUtc);
  LBumped := LInitial.BumpVersion(ABumpKind, LFixedUtc);

  Assert.AreEqual(AExpectedDot, LBumped.AsDotString);
end;

procedure TVersionManagerTypesTests.VersionInfo_BumpVersion_WrapsBuildAtHighWordIntoRelease;
var
  LFixedUtc: TDateTime;
  LSource: TVersionInfo;
  LBumped: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LSource := TVersionInfo.CreateUTC(2, 5, 3, High(Word), LFixedUtc);
  LBumped := LSource.BumpVersion(bkBuild, LFixedUtc);

  Assert.AreEqual('2.5.4.0', LBumped.AsDotString);
end;

procedure TVersionManagerTypesTests.VersionInfo_BumpVersion_RaisesOnOverflow;
var
  LFixedUtc: TDateTime;
  LMajorMax: TVersionInfo;
  LMinorMax: TVersionInfo;
  LReleaseMax: TVersionInfo;
begin
  LFixedUtc := EncodeDateTime(2026, 12, 3, 18, 23, 43, 0);
  LMajorMax := TVersionInfo.CreateUTC(High(Word), 0, 0, 1, LFixedUtc);
  LMinorMax := TVersionInfo.CreateUTC(1, High(Word), 0, 1, LFixedUtc);
  LReleaseMax := TVersionInfo.CreateUTC(1, 0, High(Word), High(Word), LFixedUtc);

  Assert.WillRaise(
    procedure
    begin
      LMajorMax.BumpVersion(bkMajor, LFixedUtc);
    end,
    EVersionFormatError);

  Assert.WillRaise(
    procedure
    begin
      LMinorMax.BumpVersion(bkMinor, LFixedUtc);
    end,
    EVersionFormatError);

  Assert.WillRaise(
    procedure
    begin
      LReleaseMax.BumpVersion(bkBuild, LFixedUtc);
    end,
    EVersionFormatError);
end;

procedure TVersionManagerTypesTests.TargetConfig_DefaultToolchainForKind_MapsExpectedToolchain(
  AKind: TTargetKind; AExpected: TToolchainKind);
begin
  Assert.AreEqual(Ord(AExpected), Ord(TTargetConfig.DefaultToolchainForKind(AKind)));
end;

procedure TVersionManagerTypesTests.MasterConfig_DefaultsMaxFileSizeAndOwnsExcludedDirs;
var
  LMaster: TMasterConfig;
begin
  LMaster := TMasterConfig.Create;
  try
    Assert.AreEqual(DefaultMaxTextFileBytes, LMaster.MaxFileSizeBytes);
    LMaster.ExcludedDirs.Add('.git');
    Assert.AreEqual(1, LMaster.ExcludedDirs.Count);
  finally
    LMaster.Free;
  end;
end;

procedure TVersionManagerTypesTests.TargetConfigMap_LookupIsCaseInsensitiveAndOwnsTargets;
var
  LMap: TTargetConfigMap;
  LTarget: TTargetConfig;
  LLookup: TTargetConfig;
  LCond: TCompilerConditionConfig;
begin
  LMap := TTargetConfigMap.Create([doOwnsValues], TIStringComparer.Ordinal);
  try
    LTarget := TTargetConfig.Create;
    LTarget.Name := 'Pkg_RT';
    LTarget.Kind := tkLpk;
    LTarget.Toolchain := TTargetConfig.DefaultToolchainForKind(LTarget.Kind);
    LTarget.PackageType := ptRunTime;
    LTarget.UnitIncludes.Add('Source/*.pas');
    LTarget.LazarusResourceIncludes.Add('Source/*.lrs');

    LCond := TCompilerConditionConfig.Create('Debug');
    LCond.Defines.Add('DEBUG');
    LCond.SearchPaths.Add('Source');
    LTarget.CompilerConditions.Add(LCond);

    LMap.Add(LTarget.Name, LTarget);

    Assert.AreEqual(1, LMap.Count);
    Assert.IsTrue(LMap.TryGetValue('pkg_rt', LLookup), 'Lookup should be case-insensitive');
    Assert.AreSame(LTarget, LLookup);
    Assert.AreEqual(1, LLookup.CompilerConditions.Count);
  finally
    LMap.Free;
  end;
end;

procedure TVersionManagerTypesTests.ContextRequestAndResult_LifecycleAndDefaults;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LResolved: TResolvedTargetFiles;
  LUnit: TUnitFileEntry;
  LContext: TTransformContext;
  LRequest: TEngineRequest;
  LResult: TEngineResult;
  LVersion: TVersionInfo;
begin
  LVersion := TVersionInfo.CreateUTC(1, 0, 0, 1, 1.0);
  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LResolved := TResolvedTargetFiles.Create;
  LRequest := TEngineRequest.Create;
  LResult := TEngineResult.Create;
  LContext := nil;
  try
    LUnit := TUnitFileEntry.Create;
    LUnit.UnitIdentifier := 'Sample.Unit';
    LUnit.SourcePath := 'Source/Sample.Unit.pas';
    LUnit.HasRegisterProc := True;
    LResolved.Units.Add(LUnit);
    LResolved.ExplicitForms.Add('Source/ExtraForm.dfm');
    LResolved.Resources.Add('Source/Pkg.lrs');

    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LResolved, True);
    Assert.IsTrue(LContext.DryRun);
    Assert.AreSame(LMaster, LContext.MasterConfig);
    Assert.AreSame(LTarget, LContext.TargetConfig);
    Assert.AreSame(LResolved, LContext.ResolvedFiles);

    Assert.AreEqual(Ord(caNone), Ord(LRequest.Action));
    Assert.AreEqual(Ord(bkBuild), Ord(LRequest.BumpKind));
    LRequest.Action := caBump;
    LRequest.Overrides.TargetFilter.Add('Pkg_RT');
    Assert.AreEqual(1, LRequest.Overrides.TargetFilter.Count);

    LResult.Success := True;
    LResult.ProcessedTargets.Add('Pkg_RT');
    Assert.IsTrue(LResult.Success);
    Assert.AreEqual(1, LResult.ProcessedTargets.Count);
  finally
    LContext.Free;
    LResult.Free;
    LRequest.Free;
    LResolved.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerTypesTests.DomainExceptions_PreserveDiagnosticFields;
var
  LCfg: EConfigError;
  LXml: EXmlTransformError;
  LVer: EVersionFormatError;
  LScan: EScannerError;
  LTarget: ETargetTransformError;
begin
  LCfg := EConfigError.Create('cfg', 'vm.ini', 'Repo', 'VersionFile');
  try
    Assert.AreEqual('vm.ini', LCfg.ConfigPath);
    Assert.AreEqual('Repo', LCfg.SectionName);
    Assert.AreEqual('VersionFile', LCfg.KeyName);
  finally
    LCfg.Free;
  end;

  LXml := EXmlTransformError.Create('xml', 'pkg.dproj', '//ItemGroup');
  try
    Assert.AreEqual('pkg.dproj', LXml.FilePath);
    Assert.AreEqual('//ItemGroup', LXml.XmlPath);
  finally
    LXml.Free;
  end;

  LVer := EVersionFormatError.Create('ver', 'version.ini');
  try
    Assert.AreEqual('version.ini', LVer.FilePath);
  finally
    LVer.Free;
  end;

  LScan := EScannerError.Create('scan', 'Source');
  try
    Assert.AreEqual('Source', LScan.RootPath);
  finally
    LScan.Free;
  end;

  LTarget := ETargetTransformError.Create('target', 'Pkg_RT', 'Packages/Pkg.lpk');
  try
    Assert.AreEqual('Pkg_RT', LTarget.TargetName);
    Assert.AreEqual('Packages/Pkg.lpk', LTarget.TargetPath);
  finally
    LTarget.Free;
  end;
end;

procedure TVersionManagerTypesTests.MemBarrier_LockTryLockTimeoutAndUnlock_SucceedCleanly;
var
  LBarrier: TMemBarrier;
begin
  LBarrier := TMemBarrier.Create;
  try
    LBarrier.Lock;
    try
      Assert.IsTrue(LBarrier.TryLock, 'Reentrant TryLock should succeed on owning thread');
      LBarrier.Unlock;
    finally
      LBarrier.Unlock;
    end;

    Assert.IsTrue(LBarrier.Lock(100), 'Timed Lock should succeed when unlocked');
    LBarrier.Unlock;
  finally
    LBarrier.Free;
  end;
end;

procedure TVersionManagerTypesTests.PathHelper_NormalizeHostPath_AcceptsMixedSeparatorsSpacesAndUtf8;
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

procedure TVersionManagerTypesTests.PathHelper_NormalizeHostPath_RejectsControlAndInvalidChars;
begin
  Assert.WillRaise(
    procedure
    begin
      TPathHelper.NormalizeHostPath('bad' + #10 + 'path.ini');
    end,
    EConfigError);

  {$IFDEF MSWINDOWS}
  // '<' and '>' are invalid on Windows but legal filename characters on POSIX.
  Assert.WillRaise(
    procedure
    begin
      TPathHelper.NormalizeHostPath('bad<path>.ini');
    end,
    EConfigError);
  {$ENDIF}
end;

procedure TVersionManagerTypesTests.PathHelper_FormatTargetPath_AppliesToolchainSeparator(
  const AInput: string; AToolchain: TToolchainKind; const AExpected: string);
begin
  Assert.AreEqual(AExpected, TPathHelper.FormatTargetPath(AInput, AToolchain));
end;

procedure TVersionManagerTypesTests.Sanitizer_RejectsUnicodeUnprintableAndFormatChars;
begin
  Assert.AreEqual('Valid Text — Café',
    TSanitizer.SanitizeText('  Valid Text — Café  ', 'Test', 'f.ini', 'S', 'K'));

  // Reject ASCII DEL (#127) and C1 control (U+0085)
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

  // Reject BiDi override (U+202E) and zero-width space (U+200B)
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

  // Reject Unicode Line Separator (U+2028)
  Assert.WillRaise(
    procedure
    begin
      TSanitizer.SanitizeText('line' + #$2028 + 'break', 'Test');
    end,
    EConfigError);
end;

procedure TVersionManagerTypesTests.Sanitizer_ValidateFileSize_RejectsMissingAndOversizedFiles;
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

procedure TVersionManagerTypesTests.Sanitizer_ParseSemicolonList_PreservesSpacesAndSkipsBlanks;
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

procedure TVersionManagerTypesTests.FileHelper_WriteUtf8NoBom_CreatesParentDirAndOmitsBom;
var
  LOutPath: string;
  LBytes: TBytes;
begin
  LOutPath := TPath.Combine(TPath.Combine(FTempDir, 'deep'), 'utf8.txt');
  TFileHelper.WriteUtf8NoBom(LOutPath, 'Café');
  Assert.IsTrue(TFile.Exists(LOutPath));

  LBytes := TFile.ReadAllBytes(LOutPath);
  Assert.IsTrue(Length(LBytes) > 0);
  Assert.IsFalse((Length(LBytes) >= 3) and (LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF));
  Assert.AreEqual('Café', TFile.ReadAllText(LOutPath, TEncoding.UTF8));
end;

procedure TVersionManagerTypesTests.DomainExceptions_ExitCode_ReturnsExpectedPolymorphicByteCode;
var
  LBase: EVersionManagerError;
begin
  Assert.AreEqual(ExitCodeUnexpectedError, EVersionManagerError.GetExitCode);
  Assert.AreEqual(ExitCodeConfigError, EConfigError.GetExitCode);
  Assert.AreEqual(ExitCodeVersionError, EVersionFormatError.GetExitCode);
  Assert.AreEqual(ExitCodeScannerError, EScannerError.GetExitCode);
  Assert.AreEqual(ExitCodeTransformError, EXmlTransformError.GetExitCode);
  Assert.AreEqual(ExitCodeTransformError, ETargetTransformError.GetExitCode);

  LBase := EConfigError.Create('cfg');
  try
    Assert.AreEqual(ExitCodeConfigError, LBase.ExitCode);
  finally
    LBase.Free;
  end;

  LBase := EVersionFormatError.Create('ver');
  try
    Assert.AreEqual(ExitCodeVersionError, LBase.ExitCode);
  finally
    LBase.Free;
  end;

  LBase := EScannerError.Create('scan');
  try
    Assert.AreEqual(ExitCodeScannerError, LBase.ExitCode);
  finally
    LBase.Free;
  end;

  LBase := EXmlTransformError.Create('xml');
  try
    Assert.AreEqual(ExitCodeTransformError, LBase.ExitCode);
  finally
    LBase.Free;
  end;

  LBase := ETargetTransformError.Create('target');
  try
    Assert.AreEqual(ExitCodeTransformError, LBase.ExitCode);
  finally
    LBase.Free;
  end;
end;

procedure TVersionManagerTypesTests.VersionInfo_SemVerPatch_PacksReleaseAndBuildWithShiftOr;
var
  LVersion: TVersionInfo;
  LBumped: TVersionInfo;
begin
  LVersion := TVersionInfo.CreateUTC(1, 1, 0, 62);
  Assert.AreEqual(Cardinal(62), LVersion.SemVerPatch);
  Assert.AreEqual('1.1.62', LVersion.AsSemVerString);

  LVersion := TVersionInfo.CreateUTC(1, 1, 1, 62);
  Assert.AreEqual(Cardinal(65598), LVersion.SemVerPatch);
  Assert.AreEqual('1.1.65598', LVersion.AsSemVerString);

  LVersion := TVersionInfo.CreateUTC(1, 1, 0, High(Word));
  Assert.AreEqual(Cardinal(65535), LVersion.SemVerPatch);
  LBumped := LVersion.BumpVersion(bkBuild);
  Assert.AreEqual(Cardinal(65536), LBumped.SemVerPatch);
  Assert.AreEqual('1.1.65536', LBumped.AsSemVerString);

  LVersion := TVersionInfo.CreateUTC(2, 3, High(Word), High(Word));
  Assert.AreEqual(High(Cardinal), LVersion.SemVerPatch);
  Assert.AreEqual('2.3.4294967295', LVersion.AsSemVerString);
end;

procedure TVersionManagerTypesTests.TargetConfig_IsDelphiPackage_OnlyTrueForDelphiPackages;
var
  LTarget: TTargetConfig;
begin
  LTarget := TTargetConfig.Create;
  try
    LTarget.Kind := tkDproj;
    LTarget.PackageType := ptRunTime;
    Assert.IsTrue(LTarget.IsDelphiPackage);

    LTarget.PackageType := ptDesignTime;
    Assert.IsTrue(LTarget.IsDelphiPackage);

    LTarget.PackageType := ptApplication;
    Assert.IsFalse(LTarget.IsDelphiPackage);

    LTarget.PackageType := ptRunTime;
    LTarget.Kind := tkGroupProj;
    Assert.IsFalse(LTarget.IsDelphiPackage);
    LTarget.Kind := tkLpk;
    Assert.IsFalse(LTarget.IsDelphiPackage);
    LTarget.Kind := tkLpi;
    Assert.IsFalse(LTarget.IsDelphiPackage);
    LTarget.Kind := tkDspec;
    Assert.IsFalse(LTarget.IsDelphiPackage);
  finally
    LTarget.Free;
  end;
end;

procedure TVersionManagerTypesTests.FileHelper_WriteUtf8NoBom_NormalizesAllLineEndingsToCrlf;
var
  LFilePath: string;
  LBytes: TBytes;
  LExpected: TBytes;
begin
  LFilePath := TPath.Combine(FTempDir, 'crlf_test.txt');

  // LF-only input
  TFileHelper.WriteUtf8NoBom(LFilePath, 'Line1'#10'Line2'#10'Line3'#10);
  LBytes := TFile.ReadAllBytes(LFilePath);
  LExpected := TEncoding.UTF8.GetBytes('Line1'#13#10'Line2'#13#10'Line3'#13#10);
  Assert.AreEqual(LExpected, LBytes, 'LF-only input should be normalized to CRLF');

  // Mixed CRLF, LF, and bare CR input
  TFileHelper.WriteUtf8NoBom(LFilePath, 'A'#13#10'B'#10'C'#13'D'#10);
  LBytes := TFile.ReadAllBytes(LFilePath);
  LExpected := TEncoding.UTF8.GetBytes('A'#13#10'B'#13#10'C'#13#10'D'#13#10);
  Assert.AreEqual(LExpected, LBytes, 'Mixed line endings should be normalized to CRLF');
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerTypesTests);

end.
