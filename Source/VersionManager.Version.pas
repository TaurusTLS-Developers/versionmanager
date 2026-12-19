unit VersionManager.Version;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.IniFiles,
  System.DateUtils,
  VersionManager.Types,
  VersionManager.Config;

type
  /// <summary>Reads and writes the authoritative version.ini file with UTC ISO-8601 LastChange timestamps.</summary>
  TVersionStore = class
  private
    class function HasExplicitTimezone(const AValue: string): Boolean; static;
    class procedure EnsureParentDirectory(const AFilePath: string); static;
    class procedure WriteUtf8NoBom(const AFilePath, AContent: string); static;
    class function SanitizeVersionField(const AValue, AContext, AFilePath,
      AKey: string): string; static;
  public
    /// <summary>Formats a UTC TDateTime as ISO-8601 (YYYY-MM-DDTHH:NN:SSZ) independent of locale settings.</summary>
    class function FormatUtcIso8601(AUtcDateTime: TDateTime): string; static;
    /// <summary>Parses an ISO-8601 timestamp requiring an explicit timezone ('Z' or +/-offset) and converts to UTC.</summary>
    class function ParseUtcIso8601(const AValue: string;
      const AFilePath: string = ''): TDateTime; static;
    /// <summary>Parses a non-negative integer strictly within 0..High(Word).</summary>
    class function ParseWordStrict(const AValue, AKeyName: string;
      const AFilePath: string = ''): Word; static;
    /// <summary>Loads [Version] metadata from AFilePath after validating existence and bounded file size.</summary>
    function Load(const AFilePath: string;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes): TVersionInfo;
    /// <summary>Writes deterministic UTF-8 (no BOM) [Version] metadata to AFilePath.</summary>
    procedure Save(const AFilePath: string; const AVersion: TVersionInfo);
  end;

  /// <summary>Emits the optional read-only version.txt compatibility file.</summary>
  TVersionCompatWriter = class
  private
    class procedure SetFileReadOnly(const AFilePath: string; AReadOnly: Boolean); static;
  public
    /// <summary>Writes header comment, product version line, and UTC ISO-8601 timestamp, marking the file read-only.</summary>
    procedure WriteCompatTxt(const AFilePath: string; const AVersion: TVersionInfo);
  end;

  /// <summary>Generates a Pascal version include (.inc) file from a text template with placeholder expansion.</summary>
  TVersionIncludeWriter = class
  public
    /// <summary>Validates template size/content and expands version placeholders into UTF-8 (no BOM) AOutputPath.</summary>
    procedure WriteInclude(const AOutputPath, ATemplatePath: string;
      const AVersion: TVersionInfo;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes);
  end;

implementation

const
  CVersionSection = 'Version';
  CCompatTemplate =
    '# Auto-generated file, do not edit' + sLineBreak +
    '%s: %s' + sLineBreak +
    '%s' + sLineBreak;

{ TVersionStore }

class function TVersionStore.HasExplicitTimezone(const AValue: string): Boolean;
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

class procedure TVersionStore.EnsureParentDirectory(const AFilePath: string);
var
  LDir: string;
begin
  LDir := TPath.GetDirectoryName(TPath.GetFullPath(AFilePath));
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
end;

class procedure TVersionStore.WriteUtf8NoBom(const AFilePath, AContent: string);
var
  LUtf8NoBom: TEncoding;
begin
  LUtf8NoBom := TUTF8Encoding.Create(False);
  try
    TFile.WriteAllText(AFilePath, AContent, LUtf8NoBom);
  finally
    LUtf8NoBom.Free;
  end;
end;

class function TVersionStore.SanitizeVersionField(const AValue, AContext,
  AFilePath, AKey: string): string;
begin
  try
    Result := TSanitizer.SanitizeText(AValue, AContext, AFilePath,
      CVersionSection, AKey, False);
  except
    on E: EConfigError do
      raise EVersionFormatError.Create(E.Message, AFilePath);
  end;
end;

class function TVersionStore.FormatUtcIso8601(AUtcDateTime: TDateTime): string;
begin
  // Quoted literal separators guarantee locale-independent ISO-8601 UTC output.
  Result := FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', AUtcDateTime);
end;

class function TVersionStore.ParseUtcIso8601(const AValue,
  AFilePath: string): TDateTime;
var
  LClean: string;
begin
  LClean := SanitizeVersionField(AValue, 'Version LastChange', AFilePath, 'LastChange');

  if not HasExplicitTimezone(LClean) then
    raise EVersionFormatError.Create(
      Format('Version LastChange "%s" must use ISO-8601 format with an explicit timezone (e.g. Z or +00:00)',
        [LClean]),
      AFilePath);

  if not TryISO8601ToDate(LClean, Result, True) then
    raise EVersionFormatError.Create(
      Format('Invalid ISO-8601 LastChange timestamp "%s"', [LClean]),
      AFilePath);
end;

class function TVersionStore.ParseWordStrict(const AValue, AKeyName,
  AFilePath: string): Word;
var
  LClean: string;
  LParsed: Integer;
begin
  LClean := SanitizeVersionField(AValue,
    Format('Version %s', [AKeyName]), AFilePath, AKeyName);

  if (not TryStrToInt(LClean, LParsed)) or (LParsed < 0) or (LParsed > High(Word)) then
    raise EVersionFormatError.Create(
      Format('Version %s value "%s" must be an integer between 0 and %d',
        [AKeyName, LClean, High(Word)]),
      AFilePath);

  Result := Word(LParsed);
end;

function TVersionStore.Load(const AFilePath: string;
  AMaxFileSizeBytes: Int64): TVersionInfo;
var
  LNormalizedPath: string;
  LIni: TMemIniFile;
  LProduct: string;
  LMajor: Word;
  LMinor: Word;
  LRelease: Word;
  LBuild: Word;
  LLastChange: TDateTime;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath,
    CVersionSection, '');
  TSanitizer.ValidateFileSize(LNormalizedPath, AMaxFileSizeBytes);

  LIni := TMemIniFile.Create(LNormalizedPath, TEncoding.UTF8);
  try
    if not LIni.SectionExists(CVersionSection) then
      raise EVersionFormatError.Create(
        Format('Missing [%s] section in version file "%s"',
          [CVersionSection, LNormalizedPath]),
        LNormalizedPath);

    LProduct := SanitizeVersionField(
      LIni.ReadString(CVersionSection, 'Product', ''),
      'Version Product', LNormalizedPath, 'Product');
    LMajor := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Major', ''), 'Major', LNormalizedPath);
    LMinor := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Minor', ''), 'Minor', LNormalizedPath);
    LRelease := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Release', ''), 'Release', LNormalizedPath);
    LBuild := ParseWordStrict(
      LIni.ReadString(CVersionSection, 'Build', ''), 'Build', LNormalizedPath);
    LLastChange := ParseUtcIso8601(
      LIni.ReadString(CVersionSection, 'LastChange', ''), LNormalizedPath);

    Result := TVersionInfo.CreateUTC(LProduct, LMajor, LMinor, LRelease, LBuild,
      LLastChange);
  finally
    LIni.Free;
  end;
end;

procedure TVersionStore.Save(const AFilePath: string;
  const AVersion: TVersionInfo);
var
  LNormalizedPath: string;
  LProduct: string;
  LUtf8NoBom: TEncoding;
  LIni: TMemIniFile;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath,
    CVersionSection, '');
  LProduct := SanitizeVersionField(AVersion.Product, 'Version Product',
    LNormalizedPath, 'Product');

  EnsureParentDirectory(LNormalizedPath);

  LUtf8NoBom := TUTF8Encoding.Create(False);
  try
    LIni := TMemIniFile.Create(LNormalizedPath, LUtf8NoBom);
    try
      LIni.WriteString(CVersionSection, 'Product', LProduct);
      LIni.WriteInteger(CVersionSection, 'Major', AVersion.Major);
      LIni.WriteInteger(CVersionSection, 'Minor', AVersion.Minor);
      LIni.WriteInteger(CVersionSection, 'Release', AVersion.Release);
      LIni.WriteInteger(CVersionSection, 'Build', AVersion.Build);
      LIni.WriteString(CVersionSection, 'LastChange',
        FormatUtcIso8601(AVersion.LastChangeUtc));
      LIni.UpdateFile;
    finally
      LIni.Free;
    end;
  finally
    LUtf8NoBom.Free;
  end;
end;

{ TVersionCompatWriter }

class procedure TVersionCompatWriter.SetFileReadOnly(const AFilePath: string;
  AReadOnly: Boolean);
{$WARN SYMBOL_PLATFORM OFF}
var
  LAttrs: TFileAttributes;
begin
  LAttrs := TFile.GetAttributes(AFilePath);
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
  TFile.SetAttributes(AFilePath, LAttrs);
end;
{$WARN SYMBOL_PLATFORM ON}

procedure TVersionCompatWriter.WriteCompatTxt(const AFilePath: string;
  const AVersion: TVersionInfo);
var
  LNormalizedPath: string;
  LProduct: string;
  LContent: string;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath);
  LProduct := TVersionStore.SanitizeVersionField(AVersion.Product,
    'Version Product', LNormalizedPath, 'Product');

  TVersionStore.EnsureParentDirectory(LNormalizedPath);

  // Clear read-only before overwriting a previously generated compatibility file.
  if TFile.Exists(LNormalizedPath) then
    SetFileReadOnly(LNormalizedPath, False);

  LContent := Format(CCompatTemplate, [
    LProduct,
    AVersion.AsDotString,
    TVersionStore.FormatUtcIso8601(AVersion.LastChangeUtc)
  ]);

  TVersionStore.WriteUtf8NoBom(LNormalizedPath, LContent);
  SetFileReadOnly(LNormalizedPath, True);
end;

{ TVersionIncludeWriter }

procedure TVersionIncludeWriter.WriteInclude(const AOutputPath,
  ATemplatePath: string; const AVersion: TVersionInfo;
  AMaxFileSizeBytes: Int64);
var
  LNormalizedOut: string;
  LNormalizedTpl: string;
  LProduct: string;
  LContent: string;
  LLastChange: string;
  LYear: string;
begin
  LNormalizedOut := TPathHelper.NormalizeHostPath(AOutputPath, AOutputPath);
  LNormalizedTpl := TPathHelper.NormalizeHostPath(ATemplatePath, ATemplatePath);
  TSanitizer.ValidateFileSize(LNormalizedTpl, AMaxFileSizeBytes);

  LProduct := TVersionStore.SanitizeVersionField(AVersion.Product,
    'Version Product', LNormalizedOut, 'Product');

  LContent := TFile.ReadAllText(LNormalizedTpl, TEncoding.UTF8);
  if Pos(#0, LContent) > 0 then
    raise EVersionFormatError.Create(
      Format('Version include template "%s" contains null bytes and cannot be treated as text',
        [LNormalizedTpl]),
      LNormalizedTpl);

  LLastChange := TVersionStore.FormatUtcIso8601(AVersion.LastChangeUtc);
  LYear := IntToStr(YearOf(AVersion.LastChangeUtc));

  LContent := StringReplace(LContent, '$(PRODUCT)', LProduct,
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

  TVersionStore.EnsureParentDirectory(LNormalizedOut);
  TVersionStore.WriteUtf8NoBom(LNormalizedOut, LContent);
end;

end.
