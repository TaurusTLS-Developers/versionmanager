unit VersionManager.Tests.Logging;

interface

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.IOUtils,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Logging;

type
  TMemoryTestLogger = class(TCustomLogger)
  private
    FEntries: TStringList;
  protected
    procedure DoLog(ALevel: TLogLevel; const ASanitizedMessage: string); override;
  public
    constructor Create(AMinLevel: TLogLevel = llDebug);
    destructor Destroy; override;
    property Entries: TStringList read FEntries;
  end;

  [TestFixture]
  TVersionManagerLoggingTests = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    [TestCase('llDebug,DEBUG')]
    [TestCase('llInfo,INFO')]
    [TestCase('llWarning,WARN')]
    [TestCase('llError,ERROR')]
    procedure LevelToText_ReturnsExpectedLabel(ALevel: TLogLevel; const AExpected: string);

    [Test]
    procedure SanitizeMessage_ReplacesControlCharsWithSpaces;

    [Test]
    procedure FormatUtcLine_FormatsIso8601UtcEntry;

    [Test]
    procedure CustomLogger_FiltersByMinLevelAndFormatsArguments;

    [Test]
    procedure NullLogger_SuppressesAllMessages;

    [Test]
    procedure FileLogger_CreatesParentDirsWritesUtf8NoBomAndAppends;

    [Test]
    procedure FileLogger_RejectsEmptyControlCharsAndInvalidPaths;

    [Test]
    procedure CompositeLogger_FansOutRespectingChildMinLevelAndOwnsChildren;

    [Test]
    procedure ConsoleLogger_CreateDestroyAndFilterByMinLevel;
  end;

implementation

{ TMemoryTestLogger }

constructor TMemoryTestLogger.Create(AMinLevel: TLogLevel);
begin
  inherited Create(AMinLevel);
  FEntries := TStringList.Create;
end;

destructor TMemoryTestLogger.Destroy;
begin
  FEntries.Free;
  inherited Destroy;
end;

procedure TMemoryTestLogger.DoLog(ALevel: TLogLevel; const ASanitizedMessage: string);
begin
  FEntries.Add(Format('[%s] %s', [LevelToText(ALevel), ASanitizedMessage]));
end;

{ TVersionManagerLoggingTests }

procedure TVersionManagerLoggingTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'LogTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerLoggingTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerLoggingTests.LevelToText_ReturnsExpectedLabel(
  ALevel: TLogLevel; const AExpected: string);
begin
  Assert.AreEqual(AExpected, TCustomLogger.LevelToText(ALevel));
end;

procedure TVersionManagerLoggingTests.SanitizeMessage_ReplacesControlCharsWithSpaces;
var
  LRaw: string;
  LSanitized: string;
begin
  LRaw := 'Line1' + #0 + 'Tab' + #9 + 'CR' + #13 + 'LF' + #10 + 'End';
  LSanitized := TCustomLogger.SanitizeMessage(LRaw);
  Assert.AreEqual('Line1 Tab CR LF End', LSanitized);
  Assert.AreEqual('', TCustomLogger.SanitizeMessage(''));
end;

procedure TVersionManagerLoggingTests.FormatUtcLine_FormatsIso8601UtcEntry;
var
  LUtc: TDateTime;
  LLine: string;
begin
  LUtc := EncodeDateTime(2026, 12, 17, 9, 5, 3, 0);
  LLine := TCustomLogger.FormatUtcLine(llWarning, 'Check' + #10 + 'Value', LUtc);
  Assert.AreEqual('2026-12-17T09:05:03Z [WARN] Check Value', LLine);
end;

procedure TVersionManagerLoggingTests.CustomLogger_FiltersByMinLevelAndFormatsArguments;
var
  LLogger: TMemoryTestLogger;
begin
  LLogger := TMemoryTestLogger.Create(llWarning);
  try
    LLogger.Debug('ignored debug');
    LLogger.Debug('ignored %d', [1]);
    LLogger.Info('ignored info');
    LLogger.Info('ignored %s', ['two']);
    LLogger.Warn('warn plain');
    LLogger.Warn('warn %d', [42]);
    LLogger.Error('err plain');
    LLogger.Error('err %s', ['msg' + #13 + #10 + 'line2']);

    Assert.AreEqual(4, LLogger.Entries.Count);
    Assert.AreEqual('[WARN] warn plain', LLogger.Entries[0]);
    Assert.AreEqual('[WARN] warn 42', LLogger.Entries[1]);
    Assert.AreEqual('[ERROR] err plain', LLogger.Entries[2]);
    Assert.AreEqual('[ERROR] err msg  line2', LLogger.Entries[3]);
  finally
    LLogger.Free;
  end;
end;

procedure TVersionManagerLoggingTests.NullLogger_SuppressesAllMessages;
var
  LLogger: TNullLogger;
begin
  LLogger := TNullLogger.Create(llDebug);
  try
    LLogger.Debug('dbg');
    LLogger.Info('inf');
    LLogger.Warn('wrn');
    LLogger.Error('err');
    Assert.AreEqual(Ord(llDebug), Ord(LLogger.MinLevel));
  finally
    LLogger.Free;
  end;
end;

procedure TVersionManagerLoggingTests.FileLogger_CreatesParentDirsWritesUtf8NoBomAndAppends;
var
  LLogPath: string;
  LLogger: TFileLogger;
  LBytes: TBytes;
  LLines: TStringList;
begin
  LLogPath := TPath.Combine(FTempDir, 'nested/sub/run.log');
  LLogger := TFileLogger.Create(LLogPath, llInfo, False);
  try
    LLogger.Debug('filtered out');
    LLogger.Info('First line');
  finally
    LLogger.Free;
  end;

  Assert.IsTrue(TFile.Exists(LLogPath), 'Log file should exist');

  { Append mode preserves previous entries }
  LLogger := TFileLogger.Create(LLogPath, llDebug, True);
  try
    LLogger.Warn('Second line — UTF8');
  finally
    LLogger.Free;
  end;

  LBytes := TFile.ReadAllBytes(LLogPath);
  Assert.IsTrue(Length(LBytes) >= 3);
  Assert.IsFalse((LBytes[0] = $EF) and (LBytes[1] = $BB) and (LBytes[2] = $BF),
    'Log file must not emit a UTF-8 BOM');

  LLines := TStringList.Create;
  try
    LLines.LoadFromFile(LLogPath, TEncoding.UTF8);
    Assert.AreEqual(2, LLines.Count);
    Assert.IsTrue(LLines[0].EndsWith('Z [INFO] First line'));
    Assert.IsTrue(LLines[1].EndsWith('Z [WARN] Second line — UTF8'));
  finally
    LLines.Free;
  end;
end;

procedure TVersionManagerLoggingTests.FileLogger_RejectsEmptyControlCharsAndInvalidPaths;
begin
  Assert.WillRaise(
    procedure
    var
      LBad: TFileLogger;
    begin
      LBad := TFileLogger.Create('   ');
      LBad.Free;
    end,
    EConfigError);

  Assert.WillRaise(
    procedure
    var
      LBad: TFileLogger;
    begin
      LBad := TFileLogger.Create(FTempDir + PathDelim + 'bad' + #10 + 'name.log');
      LBad.Free;
    end,
    EConfigError);

  {$IFDEF MSWINDOWS}
  // '<' and '>' are invalid on Windows but legal filename characters on POSIX.
  Assert.WillRaise(
    procedure
    var
      LBad: TFileLogger;
    begin
      LBad := TFileLogger.Create(FTempDir + PathDelim + 'bad<name>.log');
      LBad.Free;
    end,
    EConfigError);
  {$ENDIF}
end;

procedure TVersionManagerLoggingTests.CompositeLogger_FansOutRespectingChildMinLevelAndOwnsChildren;
var
  LComposite: TCompositeLogger;
  LInfoSink: TMemoryTestLogger;
  LErrorSink: TMemoryTestLogger;
begin
  LComposite := TCompositeLogger.Create(True, llDebug);
  try
    Assert.WillRaise(
      procedure
      begin
        LComposite.AddLogger(nil);
      end,
      EArgumentNilException);

    LInfoSink := TMemoryTestLogger.Create(llInfo);
    LErrorSink := TMemoryTestLogger.Create(llError);
    LComposite.AddLogger(LInfoSink);
    LComposite.AddLogger(LErrorSink);
    Assert.AreEqual(2, LComposite.Count);

    LComposite.Debug('dbg');
    LComposite.Info('inf');
    LComposite.Warn('wrn');
    LComposite.Error('err');

    Assert.AreEqual(3, LInfoSink.Entries.Count);
    Assert.AreEqual(1, LErrorSink.Entries.Count);
    Assert.AreEqual('[ERROR] err', LErrorSink.Entries[0]);
  finally
    LComposite.Free;
  end;
end;

procedure TVersionManagerLoggingTests.ConsoleLogger_CreateDestroyAndFilterByMinLevel;
var
  LLogger: TConsoleLogger;
begin
  LLogger := TConsoleLogger.Create(llError);
  try
    LLogger.Debug('suppressed');
    LLogger.Info('suppressed');
    LLogger.Warn('suppressed');
    Assert.AreEqual(Ord(llError), Ord(LLogger.MinLevel));
  finally
    LLogger.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerLoggingTests);

end.
