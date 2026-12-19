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
    procedure VersionCompatWriter_WriteCompatTxt_CreatesReadOnlyFileAndOverwritesExisting;

    [Test]
    procedure VersionIncludeWriter_WriteInclude_ReplacesAllPlaceholdersAndRejectsBinaryTemplate;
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

  LStore := TVersionStore.Create;
  try
    LStore.Save(LPath, LOriginal);
    Assert.IsTrue(TFile.Exists(LPath));

    LRaw := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Assert.IsTrue(LRaw.Contains('LastChange=2026-12-03T18:23:43Z'));

    LLoaded := LStore.Load(LPath);
    Assert.AreEqual('TaurusTLS', LLoaded.Product);
    Assert.AreEqual<Integer>(1, LLoaded.Major);
    Assert.AreEqual<Integer>(2, LLoaded.Minor);
    Assert.AreEqual<Integer>(3, LLoaded.Release);
    Assert.AreEqual<Integer>(456, LLoaded.Build);
    Assert.AreEqual('2026-12-03T18:23:43Z',
      TVersionStore.FormatUtcIso8601(LLoaded.LastChangeUtc));
  finally
    LStore.Free;
  end;
end;

procedure TVersionManagerVersionTests.VersionStore_ParseUtcIso8601_ConvertsOffsetsAndRejectsNaiveOrInvalid;
var
  LParsedZ: TDateTime;
  LParsedOffset: TDateTime;
begin
  LParsedZ := TVersionStore.ParseUtcIso8601('2026-12-03T18:23:43Z', 'version.ini');
  Assert.AreEqual('2026-12-03T18:23:43Z', TVersionStore.FormatUtcIso8601(LParsedZ));

  LParsedOffset := TVersionStore.ParseUtcIso8601('2026-12-03T20:23:43+02:00', 'version.ini');
  Assert.AreEqual('2026-12-03T18:23:43Z', TVersionStore.FormatUtcIso8601(LParsedOffset));

  // Reject naive timestamp missing explicit timezone
  Assert.WillRaise(
    procedure
    begin
      TVersionStore.ParseUtcIso8601('2026-12-03T18:23:43', 'version.ini');
    end,
    EVersionFormatError);

  // Reject date-only value
  Assert.WillRaise(
    procedure
    begin
      TVersionStore.ParseUtcIso8601('2026-12-03', 'version.ini');
    end,
    EVersionFormatError);

  // Reject malformed timestamp
  Assert.WillRaise(
    procedure
    begin
      TVersionStore.ParseUtcIso8601('not-a-dateZ', 'version.ini');
    end,
    EVersionFormatError);
end;

procedure TVersionManagerVersionTests.VersionStore_Load_RejectsOutOfRangeOrMissingKeysAndOversizedFile;
var
  LStore: TVersionStore;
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

  LStore := TVersionStore.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        LStore.Load(LOverflowPath);
      end,
      EVersionFormatError);

    Assert.WillRaise(
      procedure
      begin
        LStore.Load(LMissingKeyPath);
      end,
      EVersionFormatError);

    Assert.WillRaise(
      procedure
      begin
        LStore.Load(LMissingSectionPath);
      end,
      EVersionFormatError);

    Assert.WillRaise(
      procedure
      begin
        LStore.Load(LOversizedPath, 16);
      end,
      EConfigError);
  finally
    LStore.Free;
  end;
end;

procedure TVersionManagerVersionTests.VersionCompatWriter_WriteCompatTxt_CreatesReadOnlyFileAndOverwritesExisting;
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

  LWriter := TVersionCompatWriter.Create;
  try
    LWriter.WriteCompatTxt(LPath, LV1);
    Assert.IsTrue(TFile.Exists(LPath));
    Assert.IsTrue(IsFileReadOnly(LPath));

    LContent := TFile.ReadAllText(LPath, TEncoding.UTF8);
    Assert.AreEqual(
      '# Auto-generated file, do not edit' + sLineBreak +
      'TaurusTLS: 1.1.0.61' + sLineBreak +
      '2026-12-03T18:23:43Z' + sLineBreak,
      LContent);

    // Overwrite previously read-only file and confirm read-only is restored
    LWriter.WriteCompatTxt(LPath, LV2);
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

procedure TVersionManagerVersionTests.VersionIncludeWriter_WriteInclude_ReplacesAllPlaceholdersAndRejectsBinaryTemplate;
var
  LTplPath: string;
  LOutPath: string;
  LBinTplPath: string;
  LWriter: TVersionIncludeWriter;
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

  LWriter := TVersionIncludeWriter.Create;
  try
    LWriter.WriteInclude(LOutPath, LTplPath, LVersion);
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
        LWriter.WriteInclude(LOutPath, LBinTplPath, LVersion);
      end,
      EVersionFormatError);
  finally
    LWriter.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerVersionTests);

end.
