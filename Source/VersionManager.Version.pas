unit VersionManager.Version;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.IniFiles,
  System.DateUtils,
  VersionManager.Types;

type
  /// <summary>Reads and writes an authoritative version.ini file with UTC ISO-8601 LastChange timestamps.</summary>
  TVersionStore = class
  private
    FFilePath: string;
    FMaxFileSizeBytes: Int64;
    function HasExplicitTimezone(const AValue: string): Boolean;
    function SanitizeVersionField(const AValue, AContext, AKey: string): string;
  public
    /// <summary>Creates a store bound to AFilePath with bounded read limit AMaxFileSizeBytes.</summary>
    constructor Create(const AFilePath: string;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes);
    /// <summary>Parses an ISO-8601 timestamp requiring an explicit timezone ('Z' or +/-offset) and converts to UTC.</summary>
    function ParseUtcIso8601(const AValue: string): TDateTime;
    /// <summary>Parses a non-negative integer strictly within 0..High(Word).</summary>
    function ParseWordStrict(const AValue, AKeyName: string): Word;
    /// <summary>Loads [Version] metadata from FilePath after validating existence and bounded file size.</summary>
    function Load: TVersionInfo;
    /// <summary>Writes deterministic UTF-8 (no BOM) [Version] metadata to FilePath via TMemIniFile.</summary>
    procedure Save(const AVersion: TVersionInfo);
    /// <summary>Normalized path to the managed version.ini file.</summary>
    property FilePath: string read FFilePath;
    /// <summary>Maximum file size in bytes allowed when loading version.ini.</summary>
    property MaxFileSizeBytes: Int64 read FMaxFileSizeBytes write FMaxFileSizeBytes;
  end;

  /// <summary>Emits an optional read-only version.txt compatibility file.</summary>
  TVersionCompatWriter = class
  private
    FFilePath: string;
    procedure SetFileReadOnly(AReadOnly: Boolean);
  public
    /// <summary>Creates a writer targeting AFilePath.</summary>
    constructor Create(const AFilePath: string);
    /// <summary>Writes header comment, product version line, and UTC ISO-8601 timestamp, marking FilePath read-only.</summary>
    procedure Write(const AVersion: TVersionInfo);
    /// <summary>Normalized path to the generated compatibility version.txt file.</summary>
    property FilePath: string read FFilePath;
  end;

  /// <summary>Generates Pascal version include (.inc) files from a bound text template.</summary>
  TVersionIncludeWriter = class
  private
    FTemplatePath: string;
    FMaxFileSizeBytes: Int64;
  public
    /// <summary>Creates an include writer bound to ATemplatePath and read limit AMaxFileSizeBytes.</summary>
    constructor Create(const ATemplatePath: string;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes);
    /// <summary>Validates template size/content and expands version placeholders into UTF-8 (no BOM) AOutputPath.</summary>
    procedure Write(const AOutputPath: string; const AVersion: TVersionInfo;
      const ACopyright: string = '');
    /// <summary>Normalized path to the source include template file.</summary>
    property TemplatePath: string read FTemplatePath;
    /// <summary>Maximum template file size in bytes allowed when reading TemplatePath.</summary>
    property MaxFileSizeBytes: Int64 read FMaxFileSizeBytes write FMaxFileSizeBytes;
  end;

implementation

const
  CVersionSection = 'Version';
  CCompatTemplate =
    '# Auto-generated file, do not edit' + sLineBreak +
    '%s: %s' + sLineBreak +
    '%s' + sLineBreak;

function SanitizeProduct(const AProduct, AFilePath: string): string;
begin
  try
    Result := TSanitizer.SanitizeText(AProduct, 'Version Product', AFilePath,
      CVersionSection, 'Product', False);
  except
    on E: EConfigError do
      raise EVersionFormatError.Create(E.Message, AFilePath);
  end;
end;

{ TVersionStore }

constructor TVersionStore.Create(const AFilePath: string;
  AMaxFileSizeBytes: Int64);
begin
  inherited Create;
  FFilePath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath,
    CVersionSection, '');
  FMaxFileSizeBytes := AMaxFileSizeBytes;
end;

function TVersionStore.HasExplicitTimezone(const AValue: string): Boolean;
var
  LTPos: Integer;
  I: Integer;
  LLen: Integer;
  C: Char;
begin
  LLen := Length(AValue);
  // Require both a date/time separator and an explicit timezone indicator.
  LTPos := Pos('T', AValue);
  if LTPos = 0 then
    LTPos := Pos('t', AValue);
  if (LTPos <= 1) or (LTPos >= LLen) then
    Exit(False);

  C := AValue[LLen];
  if (C = 'Z') or (C = 'z') then
    Exit(True);

  for I := LTPos + 1 to LLen do
  begin
    if (AValue[I] = '+') or (AValue[I] = '-') then
      Exit(I < LLen);
  end;

  Result := False;
end;

function TVersionStore.SanitizeVersionField(const AValue, AContext,
  AKey: string): string;
begin
  try
    Result := TSanitizer.SanitizeText(AValue, AContext, FFilePath,
      CVersionSection, AKey, False);
  except
    on E: EConfigError do
      raise EVersionFormatError.Create(E.Message, FFilePath);
  end;
end;

function TVersionStore.ParseUtcIso8601(const AValue: string): TDateTime;
var
  LClean: string;
begin
  LClean := SanitizeVersionField(AValue, 'Version LastChange', 'LastChange');

  if not HasExplicitTimezone(LClean) then
    raise EVersionFormatError.Create(
      Format('Version LastChange "%s" must use ISO-8601 format with an explicit timezone (e.g. Z or +00:00)',
        [LClean]),
      FFilePath);

  if not TryISO8601ToDate(LClean, Result, True) then
    raise EVersionFormatError.Create(
      Format('Invalid ISO-8601 LastChange timestamp "%s"', [LClean]),
      FFilePath);
end;

function TVersionStore.ParseWordStrict(const AValue, AKeyName: string): Word;
var
  LClean: string;
  LParsed: Integer;
begin
  LClean := SanitizeVersionField(AValue,
    Format('Version %s', [AKeyName]), AKeyName);

  if (not TryStrToInt(LClean, LParsed)) or (LParsed < 0) or (LParsed > High(Word)) then
    raise EVersionFormatError.Create(
      Format('Version %s value "%s" must be an integer between 0 and %d',
        [AKeyName, LClean, High(Word)]),
      FFilePath);

  Result := Word(LParsed);
end;

function TVersionStore.Load: TVersionInfo;
var
  LIni: TMemIniFile;
  LProduct: string;
  LAuthor: string;
  LMajor: Word;
  LMinor: Word;
  LRelease: Word;
  LBuild: Word;
  LLastChange: TDateTime;
begin
  TSanitizer.ValidateFileSize(FFilePath, FMaxFileSizeBytes);

  LIni := TMemIniFile.Create(FFilePath, TEncoding.UTF8);
  try
    if not LIni.SectionExists(CVersionSection) then
      raise EVersionFormatError.Create(
        Format('Missing [%s] section in version file "%s"',
          [CVersionSection, FFilePath]),
        FFilePath);

    LProduct := SanitizeVersionField(
      LIni.ReadString(CVersionSection, 'Product', ''),
      'Version Product', 'Product');
    LAuthor := SanitizeVersionField(
      LIni.ReadString(CVersionSection, 'Author', ''),
      'Version Author', 'Author');
    LMajor := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Major', ''), 'Major');
    LMinor := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Minor', ''), 'Minor');
    LRelease := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Release', ''), 'Release');
    LBuild := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Build', ''), 'Build');
    LLastChange := ParseUtcIso8601(
      LIni.ReadString(CVersionSection, 'LastChange', ''));

    Result := TVersionInfo.CreateUTC(LProduct, LAuthor, LMajor, LMinor, LRelease, LBuild,
      LLastChange);
  finally
    LIni.Free;
  end;
end;

procedure TVersionStore.Save(const AVersion: TVersionInfo);
var
  LProduct: string;
  LAuthor : string;
  LUtf8NoBom: TEncoding;
  LIni: TMemIniFile;
begin
  LProduct := SanitizeVersionField(AVersion.Product, 'Version Product', 'Product');
  LAuthor := SanitizeVersionField(AVersion.Author,'Version Author', 'Author');
  TPathHelper.EnsureParentDirectory(FFilePath);

  LUtf8NoBom := TUTF8Encoding.Create(False);
  try
    LIni := TMemIniFile.Create(FFilePath, LUtf8NoBom);
    try
      LIni.WriteString(CVersionSection, 'Product', LProduct);
      LIni.WriteString(CVersionSection, 'Author', LAuthor);
      LIni.WriteInteger(CVersionSection, 'Major', AVersion.Major);
      LIni.WriteInteger(CVersionSection, 'Minor', AVersion.Minor);
      LIni.WriteInteger(CVersionSection, 'Release', AVersion.Release);
      LIni.WriteInteger(CVersionSection, 'Build', AVersion.Build);
      LIni.WriteString(CVersionSection, 'LastChange',
        TVersionInfo.FormatUtcIso8601(AVersion.LastChangeUtc));
      LIni.UpdateFile;
    finally
      LIni.Free;
    end;
  finally
    LUtf8NoBom.Free;
  end;
end;

{ TVersionCompatWriter }

constructor TVersionCompatWriter.Create(const AFilePath: string);
begin
  inherited Create;
  FFilePath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath);
end;

procedure TVersionCompatWriter.SetFileReadOnly(AReadOnly: Boolean);
{$WARN SYMBOL_PLATFORM OFF}
var
  LAttrs: TFileAttributes;
begin
  LAttrs := TFile.GetAttributes(FFilePath);
  {$IFDEF MSWINDOWS}
  if AReadOnly then
    LAttrs := LAttrs + [TFileAttribute.faReadOnly]
  else
    LAttrs := LAttrs - [TFileAttribute.faReadOnly];
  {$ELSE}
  if AReadOnly then
    LAttrs := LAttrs - [TFileAttribute.faOwnerWrite, TFileAttribute.faGroupWrite,
      TFileAttribute.faOthersWrite]
  else
    LAttrs := LAttrs + [TFileAttribute.faOwnerWrite];
  {$ENDIF}
  TFile.SetAttributes(FFilePath, LAttrs);
end;
{$WARN SYMBOL_PLATFORM ON}

procedure TVersionCompatWriter.Write(const AVersion: TVersionInfo);
var
  LProduct: string;
  LContent: string;
begin
  LProduct := SanitizeProduct(AVersion.Product, FFilePath);

  // Clear read-only before overwriting a previously generated compatibility file.
  if TFile.Exists(FFilePath) then
    SetFileReadOnly(False);

  LContent := Format(CCompatTemplate, [
    LProduct,
    AVersion.AsDotString,
    TVersionInfo.FormatUtcIso8601(AVersion.LastChangeUtc)
  ]);

  TFileHelper.WriteUtf8NoBom(FFilePath, LContent);
  SetFileReadOnly(True);
end;

{ TVersionIncludeWriter }

constructor TVersionIncludeWriter.Create(const ATemplatePath: string;
  AMaxFileSizeBytes: Int64);
begin
  inherited Create;
  FTemplatePath := TPathHelper.NormalizeHostPath(ATemplatePath, ATemplatePath);
  FMaxFileSizeBytes := AMaxFileSizeBytes;
end;

procedure TVersionIncludeWriter.Write(const AOutputPath: string;
  const AVersion: TVersionInfo; const ACopyright: string);
var
  LNormalizedOut: string;
  LProduct: string;
  LAuthor: string;
  LCopyright: string;
  LContent: string;
  LLastChange: string;
  LYear: string;
begin
  LNormalizedOut := TPathHelper.NormalizeHostPath(AOutputPath, AOutputPath);
  TSanitizer.ValidateFileSize(FTemplatePath, FMaxFileSizeBytes);

  LProduct := SanitizeProduct(AVersion.Product, LNormalizedOut);
  LAuthor := SanitizeProduct(AVersion.Author, LNormalizedOut);
  LCopyright := '';
  if not ACopyright.Trim.IsEmpty then
  begin
    LCopyright := TSanitizer.SanitizeText(ACopyright, 'Copyright',
      LNormalizedOut, 'Repository', 'Copyright', True);
    // Escape single quotes so $(COPYRIGHT) stays valid inside Pascal single-quoted string literals.
    LCopyright := LCopyright.Replace('''', '''''');
  end;

  LContent := TFile.ReadAllText(FTemplatePath, TEncoding.UTF8);
  if Pos(#0, LContent) > 0 then
    raise EVersionFormatError.Create(
      Format('Version include template "%s" contains null bytes and cannot be treated as text',
        [FTemplatePath]),
      FTemplatePath);

  LLastChange := TVersionInfo.FormatUtcIso8601(AVersion.LastChangeUtc);
  LYear := IntToStr(YearOf(AVersion.LastChangeUtc));

  // Expand $(COPYRIGHT) before $(PRODUCT), $(AUTHOR) and $(YEAR) so embedded placeholders also resolve.
  LContent := StringReplace(LContent, '$(COPYRIGHT)', LCopyright,
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(PRODUCT)', LProduct,
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(AUTHOR)', LAuthor,
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(MAJOR)', IntToStr(AVersion.Major),
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(MINOR)', IntToStr(AVersion.Minor),
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(RELEASE)', IntToStr(AVersion.Release),
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(BUILD)', IntToStr(AVersion.Build),
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(VERSION)', AVersion.AsDotString,
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(LAST_CHANGE)', LLastChange,
    [rfReplaceAll, rfIgnoreCase]);
  LContent := StringReplace(LContent, '$(YEAR)', LYear,
    [rfReplaceAll, rfIgnoreCase]);

  if (LContent <> '') and (not LContent.EndsWith(sLineBreak)) then
    LContent := LContent + sLineBreak;

  TFileHelper.WriteUtf8NoBom(LNormalizedOut, LContent);
end;

end.
