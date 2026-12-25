unit VersionManager.Tests.Version;

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Version;

type
  [TestFixture]
  TVersionManagerVersionTests = class
  private
    FTempDir: string;
    procedure ClearReadOnlyRecursive(const ADir: string);
    function IsFileReadOnly(const AFilePath: string): Boolean;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure VersionStore_SaveAndLoad_RoundTripsExactUtcVersion;

    [Test]
    procedure VersionStore_ParseUtcIso8601_ConvertsOffsetsAndRejectsNaiveOrInvalid;

    [Test]
    procedure VersionStore_Load_RejectsOutOfRangeOrMissingKeysAndOversizedFile;

    [Test]
    procedure VersionCompatWriter_Write_CreatesReadOnlyFileAndOverwritesExisting;

    [Test]
    procedure VersionIncludeWriter_Write_ReplacesAllPlaceholdersAndRejectsBinaryTemplate;

    [Test]
    procedure VersionIncludeWriter_Write_ExpandsCopyrightAndEscapesSingleQuotes;
  end;

implementation

procedure TVersionManagerVersionTests.ClearReadOnlyRecursive(const ADir: string);
{$WARN SYMBOL_PLATFORM OFF}
var
  LFiles: TStringDynArray;
  LFile: string;
  LAttrs: TFileAttributes;
begin
  LFiles := TDirectory.GetFiles(ADir, '*', TSearchOption.soAllDirectories);
  for LFile in LFiles do
  begin
    LAttrs := TFile.GetAttributes(LFile);
    {$IFDEF MSWINDOWS}
    if TFileAttribute.faReadOnly in LAttrs then
      TFile.SetAttributes(LFile, LAttrs - [TFileAttribute.faReadOnly]);
    {$ELSE}
    TFile.SetAttributes(LFile, LAttrs + [TFileAttribute.faOwnerWrite]);
    {$ENDIF}
  end;
end;

function TVersionManagerVersionTests.IsFileReadOnly(const AFilePath: string): Boolean;
var
  LAttrs: TFileAttributes;
begin
  LAttrs := TFile.GetAttributes(AFilePath);
  {$IFDEF MSWINDOWS}
  Result := TFileAttribute.faReadOnly in LAttrs;
  {$ELSE}
  Result := not (TFileAttribute.faOwnerWrite in LAttrs);
  {$ENDIF}
end;
{$WARN SYMBOL_PLATFORM ON}

procedure TVersionManagerVersionTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'VersionTest');
  if TDirectory.Exists(FTempDir) then
  begin
    ClearReadOnlyRecursive(FTempDir);
    TDirectory.Delete(FTempDir, True);
  end;
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerVersionTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
  begin
    ClearReadOnlyRecursive(FTempDir);
    TDirectory.Delete(FTempDir, True);
  end;
end;

procedure TVersionManagerVersionTests.VersionStore_SaveAndLoad_RoundTripsExactUtcVersion;
var
  LPath: string;
  LStore: TVersionStore;
  LOriginal: TVersionInfo;
  LLoaded: TVersionInfo;
  LRaw: string;
begin
  LPath := TPath.Combine(TPath.Combine(FTempDir, 'nested'), 'version.ini');
  LOriginal := TVersionInfo.CreateUTC('TaurusTLS', 1, 2, 3, 456,
    EncodeDateTime(2026, 12, 3, 18, 23, 43, 0));

  LStore := TVersionStore.Create(LPath);
  try
    LStore.Save(LOriginal);
    Assert.IsTrue(TFile.Exists(LPath));

    LRaw := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Assert.IsTrue(LRaw.Contains('LastChange=2026-12-03T18:23:43Z'));

    LLoaded := LStore.Load;
    Assert.AreEqual('TaurusTLS', LLoaded.Product);
    Assert.AreEqual<Integer>(1, LLoaded.Major);
    Assert.AreEqual<Integer>(2, LLoaded.Minor);
    Assert.AreEqual<Integer>(3, LLoaded.Release);
    Assert.AreEqual<Integer>(456, LLoaded.Build);
    Assert.AreEqual('2026-12-03T18:23:43Z',
      TVersionInfo.FormatUtcIso8601(LLoaded.LastChangeUtc));
  finally
    LStore.Free;
  end;
end;

procedure TVersionManagerVersionTests.VersionStore_ParseUtcIso8601_ConvertsOffsetsAndRejectsNaiveOrInvalid;
var
  LStore: TVersionStore;
  LParsedZ: TDateTime;
  LParsedOffset: TDateTime;
begin
  LStore := TVersionStore.Create(TPath.Combine(FTempDir, 'version.ini'));
  try
    LParsedZ := LStore.ParseUtcIso8601('2026-12-03T18:23:43Z');
    Assert.AreEqual('2026-12-03T18:23:43Z', TVersionInfo.FormatUtcIso8601(LParsedZ));

    LParsedOffset := LStore.ParseUtcIso8601('2026-12-03T20:23:43+02:00');
    Assert.AreEqual('2026-12-03T18:23:43Z', TVersionInfo.FormatUtcIso8601(LParsedOffset));

    // Reject naive timestamp missing explicit timezone
    Assert.WillRaise(
      procedure
      begin
        LStore.ParseUtcIso8601('2026-12-03T18:23:43');
      end,
      EVersionFormatError);

    // Reject date-only value
    Assert.WillRaise(
      procedure
      begin
        LStore.ParseUtcIso8601('2026-12-03');
      end,
      EVersionFormatError);

    // Reject malformed timestamp
    Assert.WillRaise(
      procedure
      begin
        LStore.ParseUtcIso8601('not-a-dateZ');
      end,
      EVersionFormatError);
  finally
    LStore.Free;
  end;
end;

procedure TVersionManagerVersionTests.VersionStore_Load_RejectsOutOfRangeOrMissingKeysAndOversizedFile;
var
  LOverflowPath: string;
  LMissingKeyPath: string;
  LMissingSectionPath: string;
  LOversizedPath: string;
begin
  LOverflowPath := TPath.Combine(FTempDir, 'overflow.ini');
  TFile.WriteAllText(LOverflowPath,
    '[Version]' + sLineBreak +
    'Product=Sample' + sLineBreak +
    'Major=1' + sLineBreak +
    'Minor=0' + sLineBreak +
    'Release=0' + sLineBreak +
    'Build=70000' + sLineBreak +
    'LastChange=2026-12-03T18:23:43Z' + sLineBreak,
    TEncoding.UTF8);

  LMissingKeyPath := TPath.Combine(FTempDir, 'missing_key.ini');
  TFile.WriteAllText(LMissingKeyPath,
    '[Version]' + sLineBreak +
    'Product=Sample' + sLineBreak +
    'Major=1' + sLineBreak +
    'Minor=0' + sLineBreak +
    'Release=0' + sLineBreak +
    'LastChange=2026-12-03T18:23:43Z' + sLineBreak,
    TEncoding.UTF8);

  LMissingSectionPath := TPath.Combine(FTempDir, 'missing_section.ini');
  TFile.WriteAllText(LMissingSectionPath,
    '[Other]' + sLineBreak +
    'Product=Sample' + sLineBreak,
    TEncoding.UTF8);

  LOversizedPath := TPath.Combine(FTempDir, 'oversized.ini');
  TFile.WriteAllText(LOversizedPath, StringOfChar('A', 64), TEncoding.UTF8);

  Assert.WillRaise(
    procedure
    var
      LStore: TVersionStore;
    begin
      LStore := TVersionStore.Create(LOverflowPath);
      try
        LStore.Load;
      finally
        LStore.Free;
      end;
    end,
    EVersionFormatError);

  Assert.WillRaise(
    procedure
    var
      LStore: TVersionStore;
    begin
      LStore := TVersionStore.Create(LMissingKeyPath);
      try
        LStore.Load;
      finally
        LStore.Free;
      end;
    end,
    EVersionFormatError);

  Assert.WillRaise(
    procedure
    var
      LStore: TVersionStore;
    begin
      LStore := TVersionStore.Create(LMissingSectionPath);
      try
        LStore.Load;
      finally
        LStore.Free;
      end;
    end,
    EVersionFormatError);

  Assert.WillRaise(
    procedure
    var
      LStore: TVersionStore;
    begin
      LStore := TVersionStore.Create(LOversizedPath, 16);
      try
        LStore.Load;
      finally
        LStore.Free;
      end;
    end,
    EConfigError);
end;

procedure TVersionManagerVersionTests.VersionCompatWriter_Write_CreatesReadOnlyFileAndOverwritesExisting;
var
  LPath: string;
  LWriter: TVersionCompatWriter;
  LV1: TVersionInfo;
  LV2: TVersionInfo;
  LContent: string;
begin
  LPath := TPath.Combine(TPath.Combine(FTempDir, 'compat'), 'version.txt');
  LV1 := TVersionInfo.CreateUTC('TaurusTLS', 1, 1, 0, 61,
    EncodeDateTime(2026, 12, 3, 18, 23, 43, 0));
  LV2 := TVersionInfo.CreateUTC('TaurusTLS', 1, 1, 0, 62,
    EncodeDateTime(2026, 12, 18, 10, 0, 0, 0));

  LWriter := TVersionCompatWriter.Create(LPath);
  try
    LWriter.Write(LV1);
    Assert.IsTrue(TFile.Exists(LPath));
    Assert.IsTrue(IsFileReadOnly(LPath));

    LContent := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Assert.AreEqual(
      '# Auto-generated file, do not edit' + sLineBreak +
      'TaurusTLS: 1.1.0.61' + sLineBreak +
      '2026-12-03T18:23:43Z' + sLineBreak,
      LContent);

    // Overwrite previously read-only file and confirm read-only is restored
    LWriter.Write(LV2);
    Assert.IsTrue(IsFileReadOnly(LPath));

    LContent := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Assert.AreEqual(
      '# Auto-generated file, do not edit' + sLineBreak +
      'TaurusTLS: 1.1.0.62' + sLineBreak +
      '2026-12-18T10:00:00Z' + sLineBreak,
      LContent);
  finally
    LWriter.Free;
  end;
end;

procedure TVersionManagerVersionTests.VersionIncludeWriter_Write_ReplacesAllPlaceholdersAndRejectsBinaryTemplate;
var
  LTplPath: string;
  LOutPath: string;
  LBinTplPath: string;
  LWriter: TVersionIncludeWriter;
  LBinWriter: TVersionIncludeWriter;
  LVersion: TVersionInfo;
  LActual: string;
  LBinBytes: TBytes;
begin
  LTplPath := TPath.Combine(FTempDir, 'Product_Vers.inc.template');
  LOutPath := TPath.Combine(TPath.Combine(FTempDir, 'out'), 'Product_Vers.inc');
  LBinTplPath := TPath.Combine(FTempDir, 'binary.template');

  TFile.WriteAllText(LTplPath,
    'Product=$(PRODUCT)' + sLineBreak +
    'Major=$(major)' + sLineBreak +
    'Minor=$(MINOR)' + sLineBreak +
    'Release=$(Release)' + sLineBreak +
    'Build=$(BUILD)' + sLineBreak +
    'Version=$(VERSION)' + sLineBreak +
    'LastChange=$(last_change)' + sLineBreak +
    'Year=$(YEAR)' + sLineBreak,
    TEncoding.UTF8);

  LBinBytes := TBytes.Create(Ord('A'), 0, Ord('B'));
  TFile.WriteAllBytes(LBinTplPath, LBinBytes);

  LVersion := TVersionInfo.CreateUTC('TaurusTLS', 1, 2, 3, 45,
    EncodeDateTime(2026, 12, 18, 9, 30, 15, 0));

  LWriter := TVersionIncludeWriter.Create(LTplPath);
  LBinWriter := TVersionIncludeWriter.Create(LBinTplPath);
  try
    LWriter.Write(LOutPath, LVersion);
    Assert.IsTrue(TFile.Exists(LOutPath));

    LActual := TFile.ReadAllText(LOutPath, TEncoding.UTF8);
    Assert.AreEqual(
      'Product=TaurusTLS' + sLineBreak +
      'Major=1' + sLineBreak +
      'Minor=2' + sLineBreak +
      'Release=3' + sLineBreak +
      'Build=45' + sLineBreak +
      'Version=1.2.3.45' + sLineBreak +
      'LastChange=2026-12-18T09:30:15Z' + sLineBreak +
      'Year=2026' + sLineBreak,
      LActual);

    Assert.WillRaise(
      procedure
      begin
        LBinWriter.Write(LOutPath, LVersion);
      end,
      EVersionFormatError);
  finally
    LBinWriter.Free;
    LWriter.Free;
  end;
end;

procedure TVersionManagerVersionTests.VersionIncludeWriter_Write_ExpandsCopyrightAndEscapesSingleQuotes;
var
  LTplPath: string;
  LOutPath: string;
  LWriter: TVersionIncludeWriter;
  LVersion: TVersionInfo;
  LActual: string;
begin
  LTplPath := TPath.Combine(FTempDir, 'Copyright_Vers.inc.template');
  LOutPath := TPath.Combine(TPath.Combine(FTempDir, 'out'), 'Copyright_Vers.inc');
  TFile.WriteAllText(LTplPath,
    'RSAuthor = ''$(AUTHOR)'';' + sLineBreak +
    'RSCopyright = ''$(COPYRIGHT)'';' + sLineBreak,
    TEncoding.UTF8);

  LVersion := TVersionInfo.CreateUTC('TaurusTLS', 1, 2, 3, 45,
    EncodeDateTime(2026, 12, 18, 9, 30, 15, 0));

  LWriter := TVersionIncludeWriter.Create(LTplPath);
  try
    LWriter.Write(LOutPath, LVersion,
      'Copyright (c) $(YEAR) $(AUTHOR) & $(PRODUCT) Developers.',
      'O''Reilly');
    LActual := TFile.ReadAllText(LOutPath, TEncoding.UTF8);
    Assert.AreEqual(
      'RSAuthor = ''O''''Reilly'';' + sLineBreak +
      'RSCopyright = ''Copyright (c) 2026 O''''Reilly & TaurusTLS Developers.'';' + sLineBreak,
      LActual);
  finally
    LWriter.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerVersionTests);

end.
