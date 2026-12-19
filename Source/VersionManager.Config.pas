unit VersionManager.Config;

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.Character,
  System.IOUtils,
  System.IniFiles,
  System.Masks,
  System.Generics.Collections,
  System.Generics.Defaults,
  VersionManager.Types;

type
  /// <summary>Single-pass input validation, Unicode unprintable filtering, and bounded file-size guard.</summary>
  TSanitizer = class
  public
    /// <summary>Returns True for ASCII/Unicode control, format (e.g. BiDi/ZWSP), or Unicode separator chars.</summary>
    class function IsDisallowedChar(AChar: Char): Boolean; static; inline;
    /// <summary>Single-pass trim and character validation, raising EConfigError on disallowed chars.</summary>
    class function SanitizeText(const AValue, AContext: string;
      const AFilePath: string = ''; const ASection: string = '';
      const AKey: string = ''; AAllowEmpty: Boolean = True): string; static;
    /// <summary>Single-pass semicolon list parser trimming items and rejecting disallowed characters.</summary>
    class procedure ParseSemicolonList(const ARawValue: string; AOutList: TStrings;
      const AFilePath: string = ''; const ASection: string = '';
      const AKey: string = ''); static;
    /// <summary>Verifies file existence and enforces AMaxBytes limit prior to loading contents.</summary>
    class procedure ValidateFileSize(const AFilePath: string;
      AMaxBytes: Int64 = DefaultMaxTextFileBytes); static;
  end;

  /// <summary>Host-OS path normalization and target-IDE path formatting helpers.</summary>
  TPathHelper = class
  public
    /// <summary>Normalizes mixed '/' and '\' separators to host PathDelim and validates path characters.</summary>
    class function NormalizeHostPath(const APath: string;
      const AFilePath: string = ''; const ASection: string = '';
      const AKey: string = ''): string; static;
    /// <summary>Resolves a relative or rooted path against ABaseDir using host separators.</summary>
    class function ResolvePath(const ABaseDir, ARelativeOrAbsPath: string): string; static;
    /// <summary>Formats path separators for the target IDE toolchain ('\' for Delphi, '/' for Lazarus).</summary>
    class function FormatTargetPath(const APath: string; AToolchain: TToolchainKind): string; static;
    /// <summary>Creates the parent directory for AFilePath if it does not already exist.</summary>
    class procedure EnsureParentDirectory(const AFilePath: string); static;
  end;

  /// <summary>Shared deterministic file writing helpers.</summary>
  TFileHelper = class
  public
    /// <summary>Writes AContent to AFilePath as UTF-8 without BOM, creating parent directories if needed.</summary>
    class procedure WriteUtf8NoBom(const AFilePath, AContent: string); static;
  end;

  /// <summary>Loads master and per-target INI configuration files using UTF-8 TMemIniFile.</summary>
  TConfigRepository = class
  private
    class function ReadSanitizedString(AIni: TCustomIniFile;
      const AFilePath, ASection, AKey: string; const ADefault: string = '';
      ARequired: Boolean = False): string; static;
    class procedure ReadSemicolonList(AIni: TCustomIniFile;
      const AFilePath, ASection, AKey: string; AOutList: TStrings); static;
    class function ContainsIgnoreCase(AList: TStrings; const AValue: string): Boolean; static;
  public
    class function ParseTargetKind(const AValue: string;
      const AFilePath: string = ''): TTargetKind; static;
    class function ParseToolchainKind(const AValue: string;
      const AFilePath: string = ''): TToolchainKind; static;
    class function ParsePackageType(const AValue: string;
      const AFilePath: string = ''): TPackageType; static;
    class function ParseBoolStrict(const AValue: string; ADefault: Boolean;
      const AFilePath: string = ''; const ASection: string = '';
      const AKey: string = ''): Boolean; static;
    /// <summary>Loads master repository settings and [Scanner] exclusions from versionmanager.ini.</summary>
    function LoadMasterConfig(const AConfigPath: string;
      const AWorkspaceOverride: string = '';
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes): TMasterConfig;
    /// <summary>Loads a single per-target INI file into a TTargetConfig instance.</summary>
    function LoadTargetConfig(const AFilePath: string;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes): TTargetConfig;
    /// <summary>Recursively discovers *.ini files under ATargetsDir into a unique TTargetConfigMap.</summary>
    function LoadTargetConfigs(const ATargetsDir: string; ATargetFilter: TStrings = nil;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes): TTargetConfigMap;
  end;

implementation

{ TSanitizer }

class function TSanitizer.IsDisallowedChar(AChar: Char): Boolean;
begin
  if AChar < #32 then
    Exit(True);
  if AChar < #127 then
    Exit(False);

  Result := AChar.GetUnicodeCategory in [
    TUnicodeCategory.ucControl,
    TUnicodeCategory.ucFormat,
    TUnicodeCategory.ucLineSeparator,
    TUnicodeCategory.ucParagraphSeparator
  ];
end;

class function TSanitizer.SanitizeText(const AValue, AContext, AFilePath, ASection,
  AKey: string; AAllowEmpty: Boolean): string;
var
  I, LLen, LStart, LEnd: Integer;
  C: Char;
begin
  LLen := Length(AValue);
  LStart := LLen + 1;
  LEnd := 0;

  for I := 1 to LLen do
  begin
    C := AValue[I];
    if IsDisallowedChar(C) then
      raise EConfigError.Create(
        Format('%s contains disallowed control or unprintable Unicode character (U+%4.4X)',
          [AContext, Ord(C)]),
        AFilePath, ASection, AKey);
    if C > #32 then
    begin
      if I < LStart then
        LStart := I;
      LEnd := I;
    end;
  end;

  if LStart > LEnd then
    Result := ''
  else if (LStart = 1) and (LEnd = LLen) then
    Result := AValue
  else
    Result := Copy(AValue, LStart, LEnd - LStart + 1);

  if (not AAllowEmpty) and (Result = '') then
    raise EConfigError.Create(
      Format('%s cannot be empty', [AContext]),
      AFilePath, ASection, AKey);
end;

class procedure TSanitizer.ParseSemicolonList(const ARawValue: string; AOutList: TStrings;
  const AFilePath, ASection, AKey: string);
var
  I, LLen, LStart, LEnd: Integer;
  C: Char;
begin
  if AOutList = nil then
    raise EArgumentNilException.Create('AOutList');

  LLen := Length(ARawValue);
  LStart := LLen + 1;
  LEnd := 0;

  for I := 1 to LLen do
  begin
    C := ARawValue[I];
    if IsDisallowedChar(C) then
      raise EConfigError.Create(
        Format('List value contains disallowed control or unprintable Unicode character (U+%4.4X)',
          [Ord(C)]),
        AFilePath, ASection, AKey);

    if C = ';' then
    begin
      if LStart <= LEnd then
        AOutList.Add(Copy(ARawValue, LStart, LEnd - LStart + 1));
      LStart := LLen + 1;
      LEnd := 0;
    end
    else if C > #32 then
    begin
      if I < LStart then
        LStart := I;
      LEnd := I;
    end;
  end;

  if LStart <= LEnd then
    AOutList.Add(Copy(ARawValue, LStart, LEnd - LStart + 1));
end;

class procedure TSanitizer.ValidateFileSize(const AFilePath: string; AMaxBytes: Int64);
var
  LFileSize: Int64;
begin
  if (AFilePath = '') or (not TFile.Exists(AFilePath)) then
    raise EConfigError.Create(
      Format('Required file does not exist: %s', [AFilePath]),
      AFilePath);

  LFileSize := TFile.GetSize(AFilePath);
  if (AMaxBytes > 0) and (LFileSize > AMaxBytes) then
    raise EConfigError.Create(
      Format('File "%s" exceeds maximum allowed size (%d > %d bytes)',
        [AFilePath, LFileSize, AMaxBytes]),
      AFilePath);
end;

{ TPathHelper }

class function TPathHelper.NormalizeHostPath(const APath, AFilePath, ASection,
  AKey: string): string;
var
  LClean: string;
begin
  LClean := TSanitizer.SanitizeText(APath, 'Path', AFilePath, ASection, AKey, True);
  if LClean = '' then
    Exit('');

  Result := LClean.Replace('/', TPath.DirectorySeparatorChar).Replace(
    '\', TPath.DirectorySeparatorChar);

  if not TPath.HasValidPathChars(Result, False) then
    raise EConfigError.Create(
      Format('Path contains invalid characters: %s', [Result]),
      AFilePath, ASection, AKey);
end;

class function TPathHelper.ResolvePath(const ABaseDir, ARelativeOrAbsPath: string): string;
var
  LNormalizedTarget: string;
  LNormalizedBase: string;
begin
  LNormalizedTarget := NormalizeHostPath(ARelativeOrAbsPath);
  if LNormalizedTarget = '' then
    Exit('');

  if TPath.IsPathRooted(LNormalizedTarget) then
    Result := TPath.GetFullPath(LNormalizedTarget)
  else
  begin
    LNormalizedBase := NormalizeHostPath(ABaseDir);
    if LNormalizedBase = '' then
      Result := TPath.GetFullPath(LNormalizedTarget)
    else
      Result := TPath.GetFullPath(TPath.Combine(LNormalizedBase, LNormalizedTarget));
  end;
end;

class function TPathHelper.FormatTargetPath(const APath: string;
  AToolchain: TToolchainKind): string;
begin
  if AToolchain = tcDelphi then
    Result := APath.Replace('/', '\')
  else
    Result := APath.Replace('\', '/');
end;

class procedure TPathHelper.EnsureParentDirectory(const AFilePath: string);
var
  LDir: string;
begin
  LDir := TPath.GetDirectoryName(TPath.GetFullPath(AFilePath));
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
end;

{ TFileHelper }

class procedure TFileHelper.WriteUtf8NoBom(const AFilePath, AContent: string);
var
  LUtf8NoBom: TEncoding;
begin
  TPathHelper.EnsureParentDirectory(AFilePath);
  LUtf8NoBom := TUTF8Encoding.Create(False);
  try
    TFile.WriteAllText(AFilePath, AContent, LUtf8NoBom);
  finally
    LUtf8NoBom.Free;
  end;
end;

{ TConfigRepository }

class function TConfigRepository.ReadSanitizedString(AIni: TCustomIniFile;
  const AFilePath, ASection, AKey, ADefault: string; ARequired: Boolean): string;
var
  LRaw: string;
begin
  LRaw := AIni.ReadString(ASection, AKey, ADefault);
  Result := TSanitizer.SanitizeText(LRaw,
    Format('INI value [%s] %s', [ASection, AKey]),
    AFilePath, ASection, AKey, not ARequired);
end;

class procedure TConfigRepository.ReadSemicolonList(AIni: TCustomIniFile;
  const AFilePath, ASection, AKey: string; AOutList: TStrings);
var
  LRaw: string;
begin
  LRaw := AIni.ReadString(ASection, AKey, '');
  TSanitizer.ParseSemicolonList(LRaw, AOutList, AFilePath, ASection, AKey);
end;

class function TConfigRepository.ContainsIgnoreCase(AList: TStrings;
  const AValue: string): Boolean;
var
  LItem: string;
begin
  if AList = nil then
    Exit(False);

  for LItem in AList do
  begin
    if SameText(Trim(LItem), AValue) then
      Exit(True);
  end;
  Result := False;
end;

class function TConfigRepository.ParseTargetKind(const AValue, AFilePath: string): TTargetKind;
var
  LNormalized: string;
begin
  LNormalized := TSanitizer.SanitizeText(AValue, 'Target Kind',
    AFilePath, 'Target', 'Kind', False).ToLowerInvariant;

  if LNormalized = 'dproj' then
    Result := tkDproj
  else if LNormalized = 'groupproj' then
    Result := tkGroupProj
  else if LNormalized = 'dpk' then
    Result := tkDpk
  else if LNormalized = 'lpk' then
    Result := tkLpk
  else if LNormalized = 'lpi' then
    Result := tkLpi
  else if LNormalized = 'dspec' then
    Result := tkDspec
  else
    raise EConfigError.Create(
      Format('Unsupported target Kind "%s"', [AValue]),
      AFilePath, 'Target', 'Kind');
end;

class function TConfigRepository.ParseToolchainKind(const AValue,
  AFilePath: string): TToolchainKind;
var
  LNormalized: string;
begin
  LNormalized := TSanitizer.SanitizeText(AValue, 'Toolchain',
    AFilePath, 'Target', 'Toolchain', False).ToLowerInvariant;

  if LNormalized = 'delphi' then
    Result := tcDelphi
  else if LNormalized = 'lazarus' then
    Result := tcLazarus
  else
    raise EConfigError.Create(
      Format('Unsupported Toolchain "%s"', [AValue]),
      AFilePath, 'Target', 'Toolchain');
end;

class function TConfigRepository.ParsePackageType(const AValue,
  AFilePath: string): TPackageType;
var
  LNormalized: string;
begin
  LNormalized := TSanitizer.SanitizeText(AValue, 'PackageType',
    AFilePath, 'Target', 'PackageType', False).ToLowerInvariant;

  if LNormalized = 'runtime' then
    Result := ptRunTime
  else if LNormalized = 'designtime' then
    Result := ptDesignTime
  else if LNormalized = 'application' then
    Result := ptApplication
  else
    raise EConfigError.Create(
      Format('Unsupported PackageType "%s"', [AValue]),
      AFilePath, 'Target', 'PackageType');
end;

class function TConfigRepository.ParseBoolStrict(const AValue: string; ADefault: Boolean;
  const AFilePath, ASection, AKey: string): Boolean;
var
  LNormalized: string;
begin
  LNormalized := TSanitizer.SanitizeText(AValue,
    Format('Boolean [%s] %s', [ASection, AKey]),
    AFilePath, ASection, AKey, True).ToLowerInvariant;

  if LNormalized = '' then
    Exit(ADefault);

  if (LNormalized = 'true') or (LNormalized = '1') or (LNormalized = 'yes') then
    Result := True
  else if (LNormalized = 'false') or (LNormalized = '0') or (LNormalized = 'no') then
    Result := False
  else
    raise EConfigError.Create(
      Format('Invalid boolean value "%s" in [%s] %s', [AValue, ASection, AKey]),
      AFilePath, ASection, AKey);
end;

function TConfigRepository.LoadMasterConfig(const AConfigPath, AWorkspaceOverride: string;
  AMaxFileSizeBytes: Int64): TMasterConfig;
var
  LNormalizedPath: string;
  LIni: TMemIniFile;
  LMaxSizeRaw: string;
  LParsedMaxSize: Int64;
  LConfigWorkspace: string;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AConfigPath, AConfigPath, 'CLI', 'config');
  TSanitizer.ValidateFileSize(LNormalizedPath, AMaxFileSizeBytes);

  Result := TMasterConfig.Create;
  LIni := nil;
  try
    try
      LIni := TMemIniFile.Create(LNormalizedPath, TEncoding.UTF8);

      LMaxSizeRaw := ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'MaxFileSizeBytes', '');
      if LMaxSizeRaw <> '' then
      begin
        if (not TryStrToInt64(LMaxSizeRaw, LParsedMaxSize)) or (LParsedMaxSize <= 0) then
          raise EConfigError.Create(
            Format('Invalid MaxFileSizeBytes "%s"', [LMaxSizeRaw]),
            LNormalizedPath, 'Repository', 'MaxFileSizeBytes');
        Result.MaxFileSizeBytes := LParsedMaxSize;
      end
      else
        Result.MaxFileSizeBytes := AMaxFileSizeBytes;

      if Trim(AWorkspaceOverride) <> '' then
        Result.WorkspaceRoot := TPath.GetFullPath(
          TPathHelper.NormalizeHostPath(AWorkspaceOverride, AWorkspaceOverride, 'CLI', 'workspace'))
      else
      begin
        LConfigWorkspace := ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'WorkspaceRoot', '');
        if LConfigWorkspace <> '' then
          Result.WorkspaceRoot := TPathHelper.ResolvePath(
            TPath.GetDirectoryName(TPath.GetFullPath(LNormalizedPath)), LConfigWorkspace)
        else
          Result.WorkspaceRoot := TPath.GetDirectoryName(TPath.GetFullPath(LNormalizedPath));
      end;

      Result.VersionFile := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'VersionFile', 'version.ini'),
        LNormalizedPath, 'Repository', 'VersionFile');
      Result.VersionCompatFile := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'VersionCompatFile', ''),
        LNormalizedPath, 'Repository', 'VersionCompatFile');
      Result.VersionIncludeFile := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'VersionIncludeFile', ''),
        LNormalizedPath, 'Repository', 'VersionIncludeFile');
      Result.VersionIncludeTemplate := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'VersionIncludeTemplate', ''),
        LNormalizedPath, 'Repository', 'VersionIncludeTemplate');
      Result.TemplatesDir := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'TemplatesDir', 'templates'),
        LNormalizedPath, 'Repository', 'TemplatesDir');
      Result.TargetsConfigDir := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'TargetsConfigDir', 'targets'),
        LNormalizedPath, 'Repository', 'TargetsConfigDir');

      ReadSemicolonList(LIni, LNormalizedPath, 'Scanner', 'ExcludedDirs', Result.ExcludedDirs);
    finally
      LIni.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TConfigRepository.LoadTargetConfig(const AFilePath: string;
  AMaxFileSizeBytes: Int64): TTargetConfig;
const
  CCompilerPrefix = 'Compiler.';
var
  LNormalizedPath: string;
  LIni: TMemIniFile;
  LToolchainRaw: string;
  LPackageTypeRaw: string;
  LOutputRaw: string;
  LSections: TStringList;
  LSection: string;
  LCondName: string;
  LCondConfig: TCompilerConditionConfig;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath);
  TSanitizer.ValidateFileSize(LNormalizedPath, AMaxFileSizeBytes);

  Result := TTargetConfig.Create;
  LIni := nil;
  LSections := nil;
  try
    try
      LIni := TMemIniFile.Create(LNormalizedPath, TEncoding.UTF8);

      Result.Name := ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'Name', '', True);
      Result.Kind := ParseTargetKind(
        ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'Kind', '', True),
        LNormalizedPath);

      LToolchainRaw := ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'Toolchain', '');
      if LToolchainRaw <> '' then
        Result.Toolchain := ParseToolchainKind(LToolchainRaw, LNormalizedPath)
      else
        Result.Toolchain := TTargetConfig.DefaultToolchainForKind(Result.Kind);

      LPackageTypeRaw := ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'PackageType', '');
      if LPackageTypeRaw <> '' then
        Result.PackageType := ParsePackageType(LPackageTypeRaw, LNormalizedPath)
      else
        Result.PackageType := ptRunTime;

      Result.TemplatePath := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'Template', ''),
        LNormalizedPath, 'Target', 'Template');

      LOutputRaw := ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'Output', '', True);
      Result.OutputPath := TPathHelper.NormalizeHostPath(LOutputRaw,
        LNormalizedPath, 'Target', 'Output');

      ReadSemicolonList(LIni, LNormalizedPath, 'Units', 'Include', Result.UnitIncludes);
      ReadSemicolonList(LIni, LNormalizedPath, 'Units', 'Exclude', Result.UnitExcludes);
      Result.AutoDetectForms := ParseBoolStrict(
        ReadSanitizedString(LIni, LNormalizedPath, 'Units', 'AutoDetectForms', ''),
        True, LNormalizedPath, 'Units', 'AutoDetectForms');

      ReadSemicolonList(LIni, LNormalizedPath, 'Forms', 'Include', Result.FormIncludes);
      ReadSemicolonList(LIni, LNormalizedPath, 'Forms', 'Exclude', Result.FormExcludes);

      ReadSemicolonList(LIni, LNormalizedPath, 'Resources', 'Delphi.Include',
        Result.DelphiResourceIncludes);
      ReadSemicolonList(LIni, LNormalizedPath, 'Resources', 'Delphi.Exclude',
        Result.DelphiResourceExcludes);
      ReadSemicolonList(LIni, LNormalizedPath, 'Resources', 'Lazarus.Include',
        Result.LazarusResourceIncludes);
      ReadSemicolonList(LIni, LNormalizedPath, 'Resources', 'Lazarus.Exclude',
        Result.LazarusResourceExcludes);

      ReadSemicolonList(LIni, LNormalizedPath, 'Dependencies', 'Items', Result.Dependencies);

      LSections := TStringList.Create;
      LIni.ReadSections(LSections);
      for LSection in LSections do
      begin
        if LSection.StartsWith(CCompilerPrefix, True) then
        begin
          LCondName := TSanitizer.SanitizeText(
            LSection.Substring(Length(CCompilerPrefix)),
            'Compiler condition name', LNormalizedPath, LSection, '', False);
          LCondConfig := TCompilerConditionConfig.Create(LCondName);
          Result.CompilerConditions.Add(LCondConfig);
          ReadSemicolonList(LIni, LNormalizedPath, LSection, 'Defines', LCondConfig.Defines);
          ReadSemicolonList(LIni, LNormalizedPath, LSection, 'SearchPaths', LCondConfig.SearchPaths);
        end;
      end;
    finally
      LSections.Free;
      LIni.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TConfigRepository.LoadTargetConfigs(const ATargetsDir: string;
  ATargetFilter: TStrings; AMaxFileSizeBytes: Int64): TTargetConfigMap;
var
  LNormalizedDir: string;
  LFiles: TStringDynArray;
  LFile: string;
  LSeenNames: TDictionary<string, string>;
  LExistingFile: string;
  LTarget: TTargetConfig;
  LFilterActive: Boolean;
begin
  LNormalizedDir := TPathHelper.NormalizeHostPath(ATargetsDir, ATargetsDir);
  if (LNormalizedDir = '') or (not TDirectory.Exists(LNormalizedDir)) then
    raise EConfigError.Create(
      Format('Targets configuration directory does not exist: %s', [ATargetsDir]),
      ATargetsDir);

  LFiles := TDirectory.GetFiles(LNormalizedDir, '*', TSearchOption.soAllDirectories,
    function(const APath: string; const ASearchRec: TSearchRec): Boolean
    begin
      Result := MatchesMask(ASearchRec.Name, '*.ini');
    end);
  TArray.Sort<string>(LFiles, TStringComparer.Ordinal);

  Result := TTargetConfigMap.Create([doOwnsValues], TIStringComparer.Ordinal);
  LSeenNames := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  LFilterActive := (ATargetFilter <> nil) and (ATargetFilter.Count > 0);
  try
    try
      for LFile in LFiles do
      begin
        LTarget := LoadTargetConfig(LFile, AMaxFileSizeBytes);
        try
          if LSeenNames.TryGetValue(LTarget.Name, LExistingFile) then
            raise EConfigError.Create(
              Format('Duplicate target name "%s" in "%s" (already defined in "%s")',
                [LTarget.Name, LFile, LExistingFile]),
              LFile, 'Target', 'Name');
          LSeenNames.Add(LTarget.Name, LFile);

          if (not LFilterActive) or ContainsIgnoreCase(ATargetFilter, LTarget.Name) then
          begin
            // Ownership transfers to Result (doOwnsValues); clear LTarget so finally does not free it.
            Result.Add(LTarget.Name, LTarget);
            LTarget := nil;
          end;
        finally
          // Frees LTarget on exception or when filtered out; no-op after ownership transfer.
          LTarget.Free;
        end;
      end;
    finally
      LSeenNames.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

end.
