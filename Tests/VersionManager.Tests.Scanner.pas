unit VersionManager.Tests.Scanner;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Scanner;

type
  [TestFixture]
  TVersionManagerScannerTests = class
  private
    FTempDir: string;
    procedure WriteFixtureFile(const ARelPath, AContent: string);
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    [TestCase('Source/Alpha.pas,Source/*.pas,True')]
    [TestCase('Source/Sub/Beta.pas,Source/*.pas,False')]
    [TestCase('Source/Sub/Beta.pas,Source/**/*.pas,True')]
    [TestCase('Source/Alpha.pas,Source/**/*.pas,True')]
    [TestCase('source/alpha.PAS,SOURCE/*.pas,True')]
    [TestCase('Source/Design/Reg.pas,Source\**\Reg.pas,True')]
    [TestCase('Source/Alpha.pas,Source/Beta.pas,False')]
    procedure GlobMatcher_IsMatch_HandlesSingleDirRecursiveAndCaseInsensitivePatterns(
      const ARelPath, APattern: string; AExpected: Boolean);

    [Test]
    procedure SourceScanner_ResolveFiles_PrunesExcludedDirsAndPreservesOnDiskCasing;

    [Test]
    procedure SourceScanner_ResolveFiles_PairsFormsExtractsHeaderAndDetectsRegisterProc;

    [Test]
    procedure SourceScanner_ResolveFiles_SeparatesToolchainResourcesReusesIndexAndSortsOrdinally;

    [Test]
    procedure SourceScanner_ResolveFiles_RejectsMissingWorkspaceAndOversizedDesignUnit;

    [Test]
    procedure Scanner_ResolveFiles_HandlesLegacyAnsiPascalAndFormFiles;
  end;

implementation

procedure TVersionManagerScannerTests.WriteFixtureFile(const ARelPath, AContent: string);
var
  LFullPath: string;
  LDir: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  LDir := TPath.GetDirectoryName(LFullPath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
  TFile.WriteAllText(LFullPath, AContent, TEncoding.UTF8);
end;

procedure TVersionManagerScannerTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'ScannerTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerScannerTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerScannerTests.GlobMatcher_IsMatch_HandlesSingleDirRecursiveAndCaseInsensitivePatterns(
  const ARelPath, APattern: string; AExpected: Boolean);
var
  LMatcher: TGlobMatcher;
begin
  LMatcher := TGlobMatcher.Create(APattern);
  try
    Assert.AreEqual(AExpected, LMatcher.IsMatch(ARelPath));
  finally
    LMatcher.Free;
  end;
end;

procedure TVersionManagerScannerTests.SourceScanner_ResolveFiles_PrunesExcludedDirsAndPreservesOnDiskCasing;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LScanner: TSourceScanner;
  LResolved: TResolvedTargetFiles;
begin
  WriteFixtureFile('Source/CoreUnit.pas', 'unit CoreUnit; end.');
  WriteFixtureFile('Source/ExcludedDir/SkipMe.pas', 'unit SkipMe; end.');
  WriteFixtureFile('Source/__history/OldUnit.pas', 'unit OldUnit; end.');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LScanner := nil;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LMaster.ExcludedDirs.Add('__history');
    LMaster.ExcludedDirs.Add('ExcludedDir');

    LTarget.Name := 'Core_RT';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.UnitIncludes.Add('source/**/*.pas');

    LScanner := TSourceScanner.Create(LMaster);
    LResolved := LScanner.ResolveFiles(LTarget);
    try
      Assert.AreEqual(1, LResolved.Units.Count);
      Assert.AreEqual('CoreUnit', LResolved.Units[0].UnitIdentifier);
      Assert.AreEqual('Source/CoreUnit.pas', LResolved.Units[0].SourcePath);
    finally
      LResolved.Free;
    end;
  finally
    LScanner.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerScannerTests.SourceScanner_ResolveFiles_PairsFormsExtractsHeaderAndDetectsRegisterProc;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LScanner: TSourceScanner;
  LResolved: TResolvedTargetFiles;
begin
  WriteFixtureFile('Source/Design/MyEditor.pas',
    'unit MyEditor;' + sLineBreak +
    'interface' + sLineBreak +
    '// procedure Register;' + sLineBreak +
    'procedure RegisterFoo;' + sLineBreak +
    'procedure Register;' + sLineBreak +
    'implementation' + sLineBreak +
    'end.');
  WriteFixtureFile('Source/Design/MyEditor.lfm',
    'object frmMyEditor: TfrmMyEditor' + sLineBreak +
    '  Caption = ''Editor''' + sLineBreak +
    'end');
  WriteFixtureFile('Source/Design/PlainHelper.pas',
    'unit PlainHelper;' + sLineBreak +
    'interface' + sLineBreak +
    'procedure RegisterHelper;' + sLineBreak +
    'implementation' + sLineBreak +
    'end.');
  WriteFixtureFile('Source/Design/DetachedDialog.lfm',
    'inherited dlgDetached: TdlgDetached' + sLineBreak +
    'end');

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LScanner := nil;
  try
    LMaster.WorkspaceRoot := FTempDir;

    LTarget.Name := 'Pkg_DT';
    LTarget.Kind := tkLpk;
    LTarget.Toolchain := tcLazarus;
    LTarget.PackageType := ptDesignTime;
    LTarget.AutoDetectForms := True;
    LTarget.UnitIncludes.Add('Source/Design/*.pas');
    // Include both paired and detached forms to verify deduplication.
    LTarget.FormIncludes.Add('Source/Design/*.lfm');

    LScanner := TSourceScanner.Create(LMaster);
    LResolved := LScanner.ResolveFiles(LTarget);
    try
      Assert.AreEqual(2, LResolved.Units.Count);

      Assert.AreEqual('Source/Design/MyEditor.pas', LResolved.Units[0].SourcePath);
      Assert.AreEqual('Source/Design/MyEditor.lfm', LResolved.Units[0].FormPath);
      Assert.AreEqual('frmMyEditor', LResolved.Units[0].FormName);
      Assert.AreEqual('TfrmMyEditor', LResolved.Units[0].FormType);
      Assert.IsTrue(LResolved.Units[0].HasRegisterProc);

      Assert.AreEqual('Source/Design/PlainHelper.pas', LResolved.Units[1].SourcePath);
      Assert.AreEqual('', LResolved.Units[1].FormPath);
      Assert.IsFalse(LResolved.Units[1].HasRegisterProc);

      Assert.AreEqual(1, LResolved.ExplicitForms.Count);
      Assert.AreEqual('Source/Design/DetachedDialog.lfm', LResolved.ExplicitForms[0]);
    finally
      LResolved.Free;
    end;
  finally
    LScanner.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerScannerTests.SourceScanner_ResolveFiles_SeparatesToolchainResourcesReusesIndexAndSortsOrdinally;
var
  LMaster: TMasterConfig;
  LDelphiTarget: TTargetConfig;
  LLazarusTarget: TTargetConfig;
  LOverrides: TCliFileOverrides;
  LScanner: TSourceScanner;
  LResolved: TResolvedTargetFiles;
begin
  WriteFixtureFile('Source/Zeta.pas', 'unit Zeta; end.');
  WriteFixtureFile('Source/alpha.pas', 'unit alpha; end.');
  WriteFixtureFile('Source/Beta.pas', 'unit Beta; end.');
  WriteFixtureFile('Source/Extra/Added.pas', 'unit Added; end.');
  WriteFixtureFile('Source/Design/Icons.dcr', 'dcr');
  WriteFixtureFile('Source/Design/Icons.lrs', 'lrs');

  LMaster := TMasterConfig.Create;
  LDelphiTarget := TTargetConfig.Create;
  LLazarusTarget := TTargetConfig.Create;
  LOverrides := TCliFileOverrides.Create;
  LScanner := nil;
  try
    LMaster.WorkspaceRoot := FTempDir;

    LDelphiTarget.Name := 'Pkg_Delphi';
    LDelphiTarget.Kind := tkDproj;
    LDelphiTarget.Toolchain := tcDelphi;
    LDelphiTarget.UnitIncludes.Add('Source/*.pas');
    LDelphiTarget.DelphiResourceIncludes.Add('Source/Design/*.dcr');
    LDelphiTarget.LazarusResourceIncludes.Add('Source/Design/*.lrs');

    LLazarusTarget.Name := 'Pkg_Lazarus';
    LLazarusTarget.Kind := tkLpk;
    LLazarusTarget.Toolchain := tcLazarus;
    LLazarusTarget.UnitIncludes.Add('Source/*.pas');
    LLazarusTarget.DelphiResourceIncludes.Add('Source/Design/*.dcr');
    LLazarusTarget.LazarusResourceIncludes.Add('Source/Design/*.lrs');

    LOverrides.IncludeGlobs.Add('Source/Extra/*.pas');
    LOverrides.ExcludeGlobs.Add('Source/Beta.pas');

    // Reuse a single scanner instance across targets to exercise cached indexing.
    LScanner := TSourceScanner.Create(LMaster);
    LResolved := LScanner.ResolveFiles(LDelphiTarget, LOverrides);
    try
      // Ordinal sort order places uppercase ('E', 'Z') before lowercase ('a').
      Assert.AreEqual(3, LResolved.Units.Count);
      Assert.AreEqual('Source/Extra/Added.pas', LResolved.Units[0].SourcePath);
      Assert.AreEqual('Source/Zeta.pas', LResolved.Units[1].SourcePath);
      Assert.AreEqual('Source/alpha.pas', LResolved.Units[2].SourcePath);

      Assert.AreEqual(1, LResolved.Resources.Count);
      Assert.AreEqual('Source/Design/Icons.dcr', LResolved.Resources[0]);
    finally
      LResolved.Free;
    end;

    // Newly added file is invisible until Refresh is called.
    WriteFixtureFile('Source/Gamma.pas', 'unit Gamma; end.');
    LResolved := LScanner.ResolveFiles(LLazarusTarget);
    try
      Assert.AreEqual(3, LResolved.Units.Count);
      Assert.AreEqual(1, LResolved.Resources.Count);
      Assert.AreEqual('Source/Design/Icons.lrs', LResolved.Resources[0]);
    finally
      LResolved.Free;
    end;

    LScanner.Refresh;
    LResolved := LScanner.ResolveFiles(LLazarusTarget);
    try
      Assert.AreEqual(4, LResolved.Units.Count);
    finally
      LResolved.Free;
    end;
  finally
    LScanner.Free;
    LOverrides.Free;
    LLazarusTarget.Free;
    LDelphiTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerScannerTests.SourceScanner_ResolveFiles_RejectsMissingWorkspaceAndOversizedDesignUnit;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LScanner: TSourceScanner;
begin
  WriteFixtureFile('Source/Design/Huge.pas', StringOfChar('X', 128));

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  try
    LMaster.WorkspaceRoot := TPath.Combine(FTempDir, 'does_not_exist');
    LTarget.Name := 'MissingWs';
    LTarget.Kind := tkDproj;

    LScanner := TSourceScanner.Create(LMaster);
    try
      Assert.WillRaise(
        procedure
        var
          LResolved: TResolvedTargetFiles;
        begin
          LResolved := LScanner.ResolveFiles(LTarget);
          LResolved.Free;
        end,
        EScannerError);
    finally
      LScanner.Free;
    end;

    LMaster.WorkspaceRoot := FTempDir;
    LMaster.MaxFileSizeBytes := 32;
    LTarget.PackageType := ptDesignTime;
    LTarget.UnitIncludes.Add('Source/Design/*.pas');

    LScanner := TSourceScanner.Create(LMaster);
    try
      Assert.WillRaise(
        procedure
        var
          LResolved: TResolvedTargetFiles;
        begin
          LResolved := LScanner.ResolveFiles(LTarget);
          LResolved.Free;
        end,
        EScannerError);
    finally
      LScanner.Free;
    end;
  finally
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerScannerTests.Scanner_ResolveFiles_HandlesLegacyAnsiPascalAndFormFiles;
var
  LPasDir: string;
  LPasBytes: TBytes;
  LDfmBytes: TBytes;
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LScanner: TSourceScanner;
  LResolved: TResolvedTargetFiles;
begin
  LPasDir := TPath.Combine(FTempDir, 'Source' + TPath.DirectorySeparatorChar + 'Design');
  TDirectory.CreateDirectory(LPasDir);

  // Raw $A9 (Windows-1252/Latin-1 copyright sign) is invalid UTF-8 and triggers EEncodingError.
  LPasBytes := Concat(
    TEncoding.ASCII.GetBytes('// '),
    TBytes.Create($A9),
    TEncoding.ASCII.GetBytes(' 2026 Legacy' + sLineBreak +
      'unit LegacyReg;' + sLineBreak +
      'interface' + sLineBreak +
      'procedure Register;' + sLineBreak +
      'implementation' + sLineBreak +
      'procedure Register; begin end;' + sLineBreak +
      'end.' + sLineBreak));
  TFile.WriteAllBytes(TPath.Combine(LPasDir, 'LegacyReg.pas'), LPasBytes);

  LDfmBytes := Concat(
    TEncoding.ASCII.GetBytes('object AboutDlg: TAboutDlg' + sLineBreak +
      '  Caption = '''),
    TBytes.Create($A9),
    TEncoding.ASCII.GetBytes(' Demo''' + sLineBreak +
      'end' + sLineBreak));
  TFile.WriteAllBytes(TPath.Combine(LPasDir, 'LegacyReg.dfm'), LDfmBytes);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'LegacyDsgn';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.PackageType := ptDesignTime;
    LTarget.UnitIncludes.Add('Source/Design/*.pas');
    LTarget.AutoDetectForms := True;

    LScanner := TSourceScanner.Create(LMaster);
    try
      LResolved := LScanner.ResolveFiles(LTarget);
      try
        Assert.AreEqual(1, LResolved.Units.Count);
        Assert.IsTrue(LResolved.Units[0].HasRegisterProc);
        Assert.AreEqual('AboutDlg', LResolved.Units[0].FormName);
        Assert.AreEqual('TAboutDlg', LResolved.Units[0].FormType);
      finally
        LResolved.Free;
      end;
    finally
      LScanner.Free;
    end;
  finally
    LTarget.Free;
    LMaster.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerScannerTests);

end.
