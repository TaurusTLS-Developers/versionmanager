unit VersionManager.Config;

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.IOUtils,
  System.IniFiles,
  System.Masks,
  System.Generics.Collections,
  System.Generics.Defaults,
  VersionManager.Types;

type
  /// <summary>Loads master and per-target INI configuration files using UTF-8 TMemIniFile.</summary>
  TConfigRepository = class
  private
    FMaxFileSizeBytes: Int64;
    function ReadSanitizedString(AIni: TCustomIniFile;
      const AFilePath, ASection, AKey: string; const ADefault: string = '';
      ARequired: Boolean = False): string;
    procedure ReadSemicolonList(AIni: TCustomIniFile;
      const AFilePath, ASection, AKey: string; AOutList: TStrings);
    procedure ParseGroupMembers(AIni: TCustomIniFile;
      const AFilePath: string; AOutMembers: TGroupMemberList);
    function ContainsIgnoreCase(AList: TStrings; const AValue: string): Boolean;
  public
    /// <summary>Creates a repository enforcing AMaxFileSizeBytes when reading INI files.</summary>
    constructor Create(AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes);
    /// <summary>Parses a target Kind string strictly, raising EConfigError on unsupported values.</summary>
    function ParseTargetKind(const AValue: string;
      const AFilePath: string = ''): TTargetKind;
    /// <summary>Parses a Toolchain string strictly, raising EConfigError on unsupported values.</summary>
    function ParseToolchainKind(const AValue: string;
      const AFilePath: string = ''): TToolchainKind;
    /// <summary>Parses a PackageType string strictly, raising EConfigError on unsupported values.</summary>
    function ParsePackageType(const AValue: string;
      const AFilePath: string = ''): TPackageType;
    /// <summary>Parses a boolean INI value strictly, returning ADefault when empty.</summary>
    function ParseBoolStrict(const AValue: string; ADefault: Boolean;
      const AFilePath: string = ''; const ASection: string = '';
      const AKey: string = ''): Boolean;
    /// <summary>Loads master repository settings and [Scanner] exclusions from versionmanager.ini.</summary>
    function LoadMasterConfig(const AConfigPath: string;
      const AWorkspaceOverride: string = ''): TMasterConfig;
    /// <summary>Loads a single per-target INI file into a TTargetConfig instance.</summary>
    function LoadTargetConfig(const AFilePath: string): TTargetConfig;
    /// <summary>Recursively discovers *.ini files under ATargetsDir into a unique TTargetConfigMap.</summary>
    function LoadTargetConfigs(const ATargetsDir: string;
      ATargetFilter: TStrings = nil): TTargetConfigMap;
    /// <summary>Maximum file size in bytes allowed when loading INI configuration files.</summary>
    property MaxFileSizeBytes: Int64 read FMaxFileSizeBytes write FMaxFileSizeBytes;
  end;

implementation

{ TConfigRepository }

constructor TConfigRepository.Create(AMaxFileSizeBytes: Int64);
begin
  inherited Create;
  FMaxFileSizeBytes := AMaxFileSizeBytes;
end;

function TConfigRepository.ReadSanitizedString(AIni: TCustomIniFile;
  const AFilePath, ASection, AKey, ADefault: string; ARequired: Boolean): string;
var
  LRaw: string;
begin
  LRaw := AIni.ReadString(ASection, AKey, ADefault);
  Result := TSanitizer.SanitizeText(LRaw,
    Format('INI value [%s] %s', [ASection, AKey]),
    AFilePath, ASection, AKey, not ARequired);
end;

procedure TConfigRepository.ReadSemicolonList(AIni: TCustomIniFile;
  const AFilePath, ASection, AKey: string; AOutList: TStrings);
var
  LRaw: string;
begin
  LRaw := AIni.ReadString(ASection, AKey, '');
  TSanitizer.ParseSemicolonList(LRaw, AOutList, AFilePath, ASection, AKey);
end;

procedure TConfigRepository.ParseGroupMembers(AIni: TCustomIniFile;
  const AFilePath: string; AOutMembers: TGroupMemberList);
var
  LRawItems: TStringList;
  LItem: string;
  LOpenPos: Integer;
  LClosePos: Integer;
  LMemberName: string;
  LDepsRaw: string;
  LDepParts: TArray<string>;
  LDep: string;
  LDepName: string;
  LEntry: TGroupMemberEntry;
begin
  LRawItems := TStringList.Create;
  try
    ReadSemicolonList(AIni, AFilePath, 'Group', 'Members', LRawItems);
    for LItem in LRawItems do
    begin
      LOpenPos := Pos('(', LItem);
      LClosePos := Pos(')', LItem);
      if (LOpenPos = 0) and (LClosePos = 0) then
      begin
        AOutMembers.Add(TGroupMemberEntry.Create(LItem));
        Continue;
      end;

      // Dependency syntax requires a single trailing parenthesized list: Member(Dep1,Dep2).
      if (LOpenPos <= 1) or (LClosePos <> Length(LItem)) or
        (LClosePos <= LOpenPos + 1) then
        raise EConfigError.Create(
          Format('Invalid [Group] Members entry "%s" (expected Name or Name(Dep1,Dep2))',
            [LItem]),
          AFilePath, 'Group', 'Members');

      LMemberName := Copy(LItem, 1, LOpenPos - 1).Trim;
      LDepsRaw := Copy(LItem, LOpenPos + 1, LClosePos - LOpenPos - 1);
      if LMemberName.IsEmpty then
        raise EConfigError.Create(
          Format('Empty target name in [Group] Members entry "%s"', [LItem]),
          AFilePath, 'Group', 'Members');

      LEntry := TGroupMemberEntry.Create(LMemberName);
      try
        LDepParts := LDepsRaw.Split([','], TStringSplitOptions.None);
        for LDep in LDepParts do
        begin
          LDepName := LDep.Trim;
          if LDepName.IsEmpty then
            raise EConfigError.Create(
              Format('Empty dependency in [Group] Members entry "%s"', [LItem]),
              AFilePath, 'Group', 'Members');
          if not ContainsIgnoreCase(LEntry.DependsOn, LDepName) then
            LEntry.DependsOn.Add(LDepName);
        end;
        AOutMembers.Add(LEntry);
        // Ownership transferred to AOutMembers.
        LEntry := nil;
      except
        LEntry.Free;
        raise;
      end;
    end;
  finally
    LRawItems.Free;
  end;
end;

function TConfigRepository.ContainsIgnoreCase(AList: TStrings;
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

function TConfigRepository.ParseTargetKind(const AValue, AFilePath: string): TTargetKind;
var
  LNormalized: string;
begin
  LNormalized := TSanitizer.SanitizeText(AValue, 'Target Kind',
    AFilePath, 'Target', 'Kind', False).ToLowerInvariant;

  if LNormalized = 'dproj' then
    Result := tkDproj
  else if LNormalized = 'groupproj' then
    Result := tkGroupProj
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

function TConfigRepository.ParseToolchainKind(const AValue,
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

function TConfigRepository.ParsePackageType(const AValue,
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

function TConfigRepository.ParseBoolStrict(const AValue: string; ADefault: Boolean;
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

function TConfigRepository.LoadMasterConfig(const AConfigPath,
  AWorkspaceOverride: string): TMasterConfig;
var
  LNormalizedPath: string;
  LIni: TMemIniFile;
  LMaxSizeRaw: string;
  LParsedMaxSize: Int64;
  LConfigWorkspace: string;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AConfigPath, AConfigPath, 'CLI', 'config');
  TSanitizer.ValidateFileSize(LNormalizedPath, FMaxFileSizeBytes);

  Result := TMasterConfig.Create;
  Result.ConfigRoot := TPath.GetDirectoryName(TPath.GetFullPath(LNormalizedPath));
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
        Result.MaxFileSizeBytes := FMaxFileSizeBytes;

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
      Result.Product := ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'Product', '', True);
      // Reject ';' because Product may be embedded into Delphi VerInfo_Keys via Copyright.
      if Pos(';', Result.Product) > 0 then
        raise EConfigError.Create(
          'Product cannot contain ";" because Delphi VerInfo_Keys uses ";" as a delimiter',
          LNormalizedPath, 'Repository', 'Product');
      Result.Author := ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'Author', '');
      // Reject ';' because Delphi VerInfo_Keys uses semicolons as key=value delimiters.
      if Pos(';', Result.Author) > 0 then
        raise EConfigError.Create(
          'Author cannot contain ";" because Delphi VerInfo_Keys uses ";" as a delimiter',
          LNormalizedPath, 'Repository', 'Author');
      Result.Copyright := ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'Copyright', '');
      // Reject ';' because Delphi VerInfo_Keys uses semicolons as key=value delimiters.
      if Pos(';', Result.Copyright) > 0 then
        raise EConfigError.Create(
          'Copyright cannot contain ";" because Delphi VerInfo_Keys uses ";" as a delimiter',
          LNormalizedPath, 'Repository', 'Copyright');
      if Result.Author.IsEmpty and (Pos('$(author)', Result.Copyright.ToLower) > 0) then
        raise EConfigError.Create(
          'Copyright references $(AUTHOR), but [Repository] Author is empty or not configured',
          LNormalizedPath, 'Repository', 'Author');
      Result.TemplatesDir := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'TemplatesDir', 'templates'),
        LNormalizedPath, 'Repository', 'TemplatesDir');
      Result.TargetsConfigDir := TPathHelper.NormalizeHostPath(
        ReadSanitizedString(LIni, LNormalizedPath, 'Repository', 'TargetsConfigDir', 'targets'),
        LNormalizedPath, 'Repository', 'TargetsConfigDir');

      if (Result.VersionIncludeFile <> '') xor (Result.VersionIncludeTemplate <> '') then
        raise EConfigError.Create(
          'Both VersionIncludeFile and VersionIncludeTemplate must be configured together in [Repository]',
          LNormalizedPath, 'Repository', 'VersionIncludeFile');

      ReadSemicolonList(LIni, LNormalizedPath, 'Scanner', 'ExcludedDirs', Result.ExcludedDirs);
    finally
      LIni.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TConfigRepository.LoadTargetConfig(const AFilePath: string): TTargetConfig;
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
  TSanitizer.ValidateFileSize(LNormalizedPath, FMaxFileSizeBytes);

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

      Result.LibSuffix := ReadSanitizedString(LIni, LNormalizedPath, 'Target', 'LibSuffix', '');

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
      ParseGroupMembers(LIni, LNormalizedPath, Result.GroupMembers);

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
  ATargetFilter: TStrings): TTargetConfigMap;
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
        LTarget := LoadTargetConfig(LFile);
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
