unit VersionManager.Tests.Cli;

interface

uses
  System.SysUtils,
  System.IOUtils,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Logging,
  VersionManager.Cli;

type
  /// <summary>Testable CLI subclass capturing stdout and stderr without touching process handles.</summary>
  TSilentCliApplication = class(TCliApplication)
  private
    FStdOut: string;
    FStdErr: string;
  protected
    function CreateLogger(ARequest: TEngineRequest): TCustomLogger; override;
    procedure WriteStdOut(const AText: string); override;
    procedure WriteStdErr(const AText: string); override;
  public
    property StdOutText: string read FStdOut;
    property StdErrText: string read FStdErr;
  end;

  [TestFixture]
  TVersionManagerCliTests = class
  private
    FTempDir: string;
    procedure WriteFixture(const ARelPath, AContent: string);
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure GenericCmdLineParser_RegistersCustomSchemaAndQueriesValues;

    [Test]
    procedure Parser_Generate_ParsesLongShortInlineValuesAndRepeatedLists;

    [Test]
    procedure Parser_Bump_ParsesMajorMinorGenerateAndDefaults;

    [Test]
    procedure Parser_HelpAndVersion_RecognizeAliasesAndEmptyArgs;

    [Test]
    procedure Parser_InvalidArguments_RaiseECliArgumentError;

    [Test]
    procedure Parser_OptionsBeforeCommand_ParsesOrReportsMissingCommand;

    [Test]
    procedure CliApplication_Run_ExecutesValidateAndMapsExitCodes;
  end;

implementation

{ TSilentCliApplication }

function TSilentCliApplication.CreateLogger(
  ARequest: TEngineRequest): TCustomLogger;
begin
  if not ARequest.LogFilePath.IsEmpty then
    Result := TFileLogger.Create(ARequest.LogFilePath, llDebug, True)
  else
    Result := nil;
end;

procedure TSilentCliApplication.WriteStdOut(const AText: string);
begin
  FStdOut := FStdOut + AText + sLineBreak;
end;

procedure TSilentCliApplication.WriteStdErr(const AText: string);
begin
  FStdErr := FStdErr + AText + sLineBreak;
end;

{ TVersionManagerCliTests }

procedure TVersionManagerCliTests.WriteFixture(const ARelPath, AContent: string);
var
  LFullPath: string;
begin
  LFullPath := TPath.Combine(FTempDir, ARelPath.Replace('/', TPath.DirectorySeparatorChar));
  TFileHelper.WriteUtf8NoBom(LFullPath, AContent);
end;

procedure TVersionManagerCliTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(TPath.GetFullPath(ParamStr(0))), 'CliTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerCliTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerCliTests.GenericCmdLineParser_RegistersCustomSchemaAndQueriesValues;
var
  LParser: TCmdLineParser;
  LParsed: TParsedCmdLine;
  LOutDir: string;
  LTags: TArray<string>;
  LPositionals: TArray<string>;
  LUsage: string;
begin
  LParser := TCmdLineParser.Create(True);
  try
    LParser.RegisterCommand('pack', 'Bundle artifacts', ['bundle']);
    LParser.RegisterCommand('clean', 'Clean outputs');
    LParser.SetHelpCommand('help', ['-h', '--help']);
    LParser.RegisterOption('output', '--output', '-o', ovkSingleValue,
      '<dir>', 'Output directory', ['pack']);
    LParser.RegisterOption('tag', '--tag', '-t', ovkListValue,
      '<tags>', 'Release tags', ['pack']);
    LParser.RegisterOption('force', '--force', '-f', ovkFlag,
      '', 'Overwrite existing files');

    LParsed := LParser.Parse(['bundle', '-o', 'dist', '--tag', 'v1,alpha',
      '-t', 'ALPHA', '-f', 'file1.zip', 'file2.zip']);
    try
      Assert.AreEqual('pack', LParsed.CommandName);
      Assert.IsTrue(LParsed.HasOption('force'));
      Assert.IsTrue(LParsed.TryGetOptionValue('output', LOutDir));
      Assert.AreEqual('dist', LOutDir);
      Assert.AreEqual('fallback', LParsed.GetOptionValue('missing', 'fallback'));

      LTags := LParsed.GetOptionValues('tag');
      Assert.AreEqual(2, Length(LTags));
      Assert.AreEqual('v1', LTags[0]);
      Assert.AreEqual('alpha', LTags[1]);

      LPositionals := LParsed.GetPositionals;
      Assert.AreEqual(2, Length(LPositionals));
      Assert.AreEqual('file1.zip', LPositionals[0]);
      Assert.AreEqual('file2.zip', LPositionals[1]);
    finally
      LParsed.Free;
    end;

    // Option restricted to 'pack' must be rejected under 'clean'.
    Assert.WillRaise(
      procedure
      var
        LBad: TParsedCmdLine;
      begin
        LBad := LParser.Parse(['clean', '--output', 'dist']);
        LBad.Free;
      end,
      ECliArgumentError);

    LUsage := LParser.BuildUsageText('MyTool 1.0', 'mytool <cmd> [opts]', '');
    Assert.IsTrue(LUsage.Contains('pack'));
    Assert.IsTrue(LUsage.Contains('Bundle artifacts'));
    Assert.IsTrue(LUsage.Contains('-o, --output <dir>'));
  finally
    LParser.Free;
  end;
end;

procedure TVersionManagerCliTests.Parser_Generate_ParsesLongShortInlineValuesAndRepeatedLists;
var
  LParser: TCliArgParser;
  LRequest: TEngineRequest;
  LShowVersion: Boolean;
begin
  LParser := TCliArgParser.Create;
  try
    LRequest := LParser.Parse([
      'generate',
      '--workspace', FTempDir,
      '-c=config/custom.ini',
      '-t', 'PkgA,PkgB',
      '--target', 'PkgC,pkga',
      '-x', 'PkgSkip',
      '-i', 'Source/*.pas',
      '-e', 'Source/Tmp/*.pas',
      '--dry-run',
      '--verbose',
      '--log-file', 'logs/run.log'
    ], LShowVersion);
    try
      Assert.IsFalse(LShowVersion);
      Assert.AreEqual(caGenerate, LRequest.Action);
      Assert.AreEqual(TPathHelper.NormalizeHostPath(FTempDir), LRequest.WorkspaceDir);
      Assert.AreEqual(TPathHelper.ResolvePath(FTempDir, 'config/custom.ini'), LRequest.ConfigPath);
      Assert.AreEqual(TPathHelper.ResolvePath(FTempDir, 'logs/run.log'), LRequest.LogFilePath);
      Assert.IsTrue(LRequest.DryRun);
      Assert.IsTrue(LRequest.Verbose);
      Assert.IsFalse(LRequest.Quiet);
      // Duplicate 'pkga' must be deduplicated case-insensitively.
      Assert.AreEqual(3, LRequest.Overrides.TargetFilter.Count);
      Assert.AreEqual('PkgA', LRequest.Overrides.TargetFilter[0]);
      Assert.AreEqual('PkgB', LRequest.Overrides.TargetFilter[1]);
      Assert.AreEqual('PkgC', LRequest.Overrides.TargetFilter[2]);
      Assert.AreEqual(1, LRequest.Overrides.ExcludeTargets.Count);
      Assert.AreEqual('PkgSkip', LRequest.Overrides.ExcludeTargets[0]);
      Assert.AreEqual(1, LRequest.Overrides.IncludeGlobs.Count);
      Assert.AreEqual(1, LRequest.Overrides.ExcludeGlobs.Count);
    finally
      LRequest.Free;
    end;
  finally
    LParser.Free;
  end;
end;

procedure TVersionManagerCliTests.Parser_Bump_ParsesMajorMinorGenerateAndDefaults;
var
  LParser: TCliArgParser;
  LRequest: TEngineRequest;
  LShowVersion: Boolean;
begin
  LParser := TCliArgParser.Create;
  try
    LRequest := LParser.Parse(['bump'], LShowVersion);
    try
      Assert.IsFalse(LShowVersion);
      Assert.AreEqual(caBump, LRequest.Action);
      Assert.AreEqual(bkBuild, LRequest.BumpKind);
      Assert.IsFalse(LRequest.GenerateAfterBump);
      Assert.AreEqual(GetCurrentDir, LRequest.WorkspaceDir);
      Assert.AreEqual(TPathHelper.ResolvePath(GetCurrentDir, 'versionmanager.ini'),
        LRequest.ConfigPath);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['bump', '--major', '--generate', '-t', 'PkgA'],
      LShowVersion);
    try
      Assert.AreEqual(caBump, LRequest.Action);
      Assert.AreEqual(bkMajor, LRequest.BumpKind);
      Assert.IsTrue(LRequest.GenerateAfterBump);
      Assert.AreEqual(1, LRequest.Overrides.TargetFilter.Count);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['bump', '--minor'], LShowVersion);
    try
      Assert.AreEqual(caBump, LRequest.Action);
      Assert.AreEqual(bkMinor, LRequest.BumpKind);
      Assert.IsFalse(LRequest.GenerateAfterBump);
    finally
      LRequest.Free;
    end;
  finally
    LParser.Free;
  end;
end;

procedure TVersionManagerCliTests.Parser_HelpAndVersion_RecognizeAliasesAndEmptyArgs;
var
  LParser: TCliArgParser;
  LRequest: TEngineRequest;
  LShowVersion: Boolean;
begin
  LParser := TCliArgParser.Create;
  try
    LRequest := LParser.Parse([], LShowVersion);
    try
      Assert.IsFalse(LShowVersion);
      Assert.AreEqual(caHelp, LRequest.Action);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['help'], LShowVersion);
    try
      Assert.AreEqual(caHelp, LRequest.Action);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['-h'], LShowVersion);
    try
      Assert.AreEqual(caHelp, LRequest.Action);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['generate', '--help'], LShowVersion);
    try
      Assert.AreEqual(caHelp, LRequest.Action);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['version'], LShowVersion);
    try
      Assert.IsTrue(LShowVersion);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['--version'], LShowVersion);
    try
      Assert.IsTrue(LShowVersion);
    finally
      LRequest.Free;
    end;
  finally
    LParser.Free;
  end;
end;

procedure TVersionManagerCliTests.Parser_InvalidArguments_RaiseECliArgumentError;
var
  LParser: TCliArgParser;

  procedure ExpectFailure(const AArgs: TArray<string>);
  var
    LShowVersion: Boolean;
  begin
    Assert.WillRaise(
      procedure
      var
        LReq: TEngineRequest;
      begin
        LReq := LParser.Parse(AArgs, LShowVersion);
        LReq.Free;
      end,
      ECliArgumentError);
  end;

begin
  LParser := TCliArgParser.Create;
  try
    ExpectFailure(['unknowncmd']);
    ExpectFailure(['generate', '--bogus']);
    ExpectFailure(['generate', '--workspace']);
    ExpectFailure(['generate', '-w', 'dir1', '-w', 'dir2']);
    ExpectFailure(['bump', '--major', '--minor']);
    ExpectFailure(['generate', '--verbose', '--quiet']);
    ExpectFailure(['generate', '--major']);
    ExpectFailure(['validate', '--dry-run']);
    ExpectFailure(['bump', '--target', 'PkgA']);
    ExpectFailure(['generate', '--target', 'PkgA,']);
    ExpectFailure(['generate', '--target', 'bad' + #$200B + 'target']);
    ExpectFailure(['generate', 'extra-positional']);
  finally
    LParser.Free;
  end;
end;

procedure TVersionManagerCliTests.Parser_OptionsBeforeCommand_ParsesOrReportsMissingCommand;
var
  LParser: TCliArgParser;
  LRequest: TEngineRequest;
  LShowVersion: Boolean;
  LRaised: Boolean;
begin
  LParser := TCliArgParser.Create;
  try
    // Options before command are supported cleanly.
    LRequest := LParser.Parse(['--workspace', FTempDir, 'bump'], LShowVersion);
    try
      Assert.IsFalse(LShowVersion);
      Assert.AreEqual(caBump, LRequest.Action);
      Assert.AreEqual(TPathHelper.NormalizeHostPath(FTempDir), LRequest.WorkspaceDir);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['-w', FTempDir, '-v', 'generate', '-t', 'PkgA'],
      LShowVersion);
    try
      Assert.IsFalse(LShowVersion);
      Assert.AreEqual(caGenerate, LRequest.Action);
      Assert.IsTrue(LRequest.Verbose);
      Assert.AreEqual(1, LRequest.Overrides.TargetFilter.Count);
      Assert.AreEqual('PkgA', LRequest.Overrides.TargetFilter[0]);
    finally
      LRequest.Free;
    end;

    LRequest := LParser.Parse(['-w', FTempDir, '--help'], LShowVersion);
    try
      Assert.AreEqual(caHelp, LRequest.Action);
    finally
      LRequest.Free;
    end;

    // Options without any command report Missing command explicitly.
    LRaised := False;
    try
      LRequest := LParser.Parse(['-w', FTempDir], LShowVersion);
      LRequest.Free;
    except
      on E: ECliArgumentError do
      begin
        LRaised := True;
        Assert.IsTrue(E.Message.Contains('Missing command'));
      end;
    end;
    Assert.IsTrue(LRaised);

    // Command-restricted flags and no-option commands are still validated after full parse.
    Assert.WillRaise(
      procedure
      var
        LReq: TEngineRequest;
      begin
        LReq := LParser.Parse(['--major', 'generate'], LShowVersion);
        LReq.Free;
      end,
      ECliArgumentError);

    Assert.WillRaise(
      procedure
      var
        LReq: TEngineRequest;
      begin
        LReq := LParser.Parse(['-w', FTempDir, 'version'], LShowVersion);
        LReq.Free;
      end,
      ECliArgumentError);
  finally
    LParser.Free;
  end;
end;

procedure TVersionManagerCliTests.CliApplication_Run_ExecutesValidateAndMapsExitCodes;
var
  LApp: TSilentCliApplication;
  LLogPath: string;
begin
  LApp := TSilentCliApplication.Create;
  try
    Assert.AreEqual(ExitCodeSuccess, LApp.Run(['--help']));
    Assert.IsTrue(LApp.StdOutText.Contains('Usage:'));
    Assert.IsTrue(LApp.StdOutText.Contains('<dir>'));
    Assert.IsTrue(LApp.StdOutText.Contains('<file>'));
    Assert.IsTrue(LApp.StdOutText.Contains('<name[,name...]>'));
    Assert.IsTrue(LApp.StdOutText.Contains('<glob[,glob...]>'));
    Assert.IsTrue(LApp.StdOutText.Contains('Examples:'));

    Assert.AreEqual(ExitCodeSuccess, LApp.Run(['--version']));
    Assert.IsTrue(LApp.StdOutText.Contains(ToolVersionText));

    Assert.AreEqual(ExitCodeCliArgumentError, LApp.Run(['--unknown']));
    Assert.IsTrue(LApp.StdErrText.Contains('Error:'));

    Assert.AreEqual(ExitCodeConfigError,
      LApp.Run(['validate', '-w', FTempDir, '-c', 'missing.ini']));

    WriteFixture('versionmanager.ini',
      '[Repository]' + sLineBreak +
      'VersionFile=version.ini' + sLineBreak +
      'TemplatesDir=templates' + sLineBreak +
      'TargetsConfigDir=targets' + sLineBreak);
    WriteFixture('version.ini',
      '[Version]' + sLineBreak +
      'Product=Demo' + sLineBreak +
      'Major=1' + sLineBreak +
      'Minor=0' + sLineBreak +
      'Release=0' + sLineBreak +
      'Build=1' + sLineBreak +
      'LastChange=2026-12-01T00:00:00Z' + sLineBreak);
    TDirectory.CreateDirectory(TPath.Combine(FTempDir, 'templates'));
    TDirectory.CreateDirectory(TPath.Combine(FTempDir, 'targets'));

    LLogPath := TPath.Combine(FTempDir, 'validate.log');
    Assert.AreEqual(ExitCodeSuccess,
      LApp.Run(['validate', '-w', FTempDir, '--log-file', LLogPath]));
    Assert.IsTrue(TFile.Exists(LLogPath));
  finally
    LApp.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerCliTests);

end.
