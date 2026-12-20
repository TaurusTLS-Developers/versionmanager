unit VersionManager.Scanner;

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.IOUtils,
  System.Masks,
  System.Generics.Collections,
  System.Generics.Defaults,
  VersionManager.Types;

type
  /// <summary>Compiled segment-aware glob pattern supporting '*', '?', and recursive '**'.</summary>
  TGlobMatcher = class
  private
    FPattern: string;
    FPatternSegments: TStringDynArray;
    function SplitSegments(const APath: string): TStringDynArray;
    function MatchSegments(const APathSegs: TStringDynArray;
      APathIdx, APatIdx: Integer): Boolean;
  public
    constructor Create(const APattern: string);
    /// <summary>Returns True if ARelativePath matches the compiled pattern (case-insensitive).</summary>
    function IsMatch(const ARelativePath: string): Boolean;
    property Pattern: string read FPattern;
  end;

  /// <summary>Owned list of compiled glob matchers.</summary>
  TGlobMatcherList = TObjectList<TGlobMatcher>;

  /// <summary>Include/exclude filter built from pre-compiled glob matchers.</summary>
  TGlobFilter = class
  private
    FIncludes: TGlobMatcherList;
    FExcludes: TGlobMatcherList;
    procedure AppendPatterns(APatterns: TStrings; ATargetList: TGlobMatcherList);
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddIncludes(APatterns: TStrings);
    procedure AddExcludes(APatterns: TStrings);
    /// <summary>Returns True if ARelativePath matches any exclude pattern.</summary>
    function IsExcluded(const ARelativePath: string): Boolean;
    /// <summary>Returns True if ARelativePath matches an include pattern and no exclude pattern.</summary>
    function IsMatch(const ARelativePath: string): Boolean;
  end;

  /// <summary>Indexes a workspace once and resolves units, forms, and resources for targets.</summary>
  TSourceScanner = class
  private
    FWorkspaceRoot: string;
    FMaxFileSizeBytes: Int64;
    FExcludedDirs: TStringList;
    FWorkspaceFiles: TStringList;
    FFileMap: TDictionary<string, string>;
    FIndexed: Boolean;
    procedure EnsureIndexed;
    function IsExcludedDirectory(const ADirName: string): Boolean;
    function ToRelativePosixPath(const AFullPath: string): string;
    procedure EnumerateDirectory(const ACurrentDir: string);
    procedure TryReadFormHeader(const AFullPath: string;
      out AFormName, AFormType: string);
    function HasRegisterProcedure(const AFullPath: string): Boolean;
    procedure ResolveUnits(ATarget: TTargetConfig; AUnitFilter,
      AFormFilter: TGlobFilter; AOutFiles: TResolvedTargetFiles;
      APairedForms: TDictionary<string, Boolean>);
    procedure ResolveExplicitFormsAndResources(AFormFilter,
      AResourceFilter: TGlobFilter; APairedForms: TDictionary<string, Boolean>;
      AOutFiles: TResolvedTargetFiles);
    procedure SortStringListOrdinal(AList: TStringList);
  public
    constructor Create(AMaster: TMasterConfig);
    destructor Destroy; override;
    /// <summary>Rescans the workspace root, refreshing the cached file index.</summary>
    procedure Refresh;
    /// <summary>Resolves units, paired/explicit forms, and resources against the indexed workspace.</summary>
    function ResolveFiles(ATarget: TTargetConfig;
      ACliOverrides: TCliFileOverrides = nil): TResolvedTargetFiles;
  end;

implementation

function CompareOrdinalItems(AList: TStringList; AIndex1, AIndex2: Integer): Integer;
begin
  Result := CompareStr(AList[AIndex1], AList[AIndex2]);
end;

{ TGlobMatcher }

constructor TGlobMatcher.Create(const APattern: string);
begin
  inherited Create;
  FPattern := Trim(APattern);
  FPatternSegments := SplitSegments(FPattern);
end;

function TGlobMatcher.SplitSegments(const APath: string): TStringDynArray;
var
  LNormalized: string;
  LRaw: TArray<string>;
  LItem: string;
  LCount: Integer;
begin
  LNormalized := Trim(APath).Replace('\', '/');
  while LNormalized.StartsWith('./') do
    Delete(LNormalized, 1, 2);

  LRaw := LNormalized.Split(['/'], TStringSplitOptions.ExcludeEmpty);
  SetLength(Result, Length(LRaw));
  LCount := 0;
  for LItem in LRaw do
  begin
    // Collapse consecutive '**' segments to prevent redundant backtracking.
    if (LItem = '**') and (LCount > 0) and (Result[LCount - 1] = '**') then
      Continue;
    Result[LCount] := LItem.ToLowerInvariant;
    Inc(LCount);
  end;
  SetLength(Result, LCount);
end;

function TGlobMatcher.MatchSegments(const APathSegs: TStringDynArray;
  APathIdx, APatIdx: Integer): Boolean;
begin
  if APatIdx = Length(FPatternSegments) then
    Exit(APathIdx = Length(APathSegs));

  if FPatternSegments[APatIdx] = '**' then
  begin
    // Match zero segments first, then consume one path segment at a time.
    if MatchSegments(APathSegs, APathIdx, APatIdx + 1) then
      Exit(True);
    if APathIdx < Length(APathSegs) then
      Exit(MatchSegments(APathSegs, APathIdx + 1, APatIdx));
    Exit(False);
  end;

  if APathIdx = Length(APathSegs) then
    Exit(False);

  if not MatchesMask(APathSegs[APathIdx], FPatternSegments[APatIdx]) then
    Exit(False);

  Result := MatchSegments(APathSegs, APathIdx + 1, APatIdx + 1);
end;

function TGlobMatcher.IsMatch(const ARelativePath: string): Boolean;
var
  LPathSegs: TStringDynArray;
begin
  if Length(FPatternSegments) = 0 then
    Exit(False);

  LPathSegs := SplitSegments(ARelativePath);
  if Length(LPathSegs) = 0 then
    Exit(False);

  Result := MatchSegments(LPathSegs, 0, 0);
end;

{ TGlobFilter }

constructor TGlobFilter.Create;
begin
  inherited Create;
  FIncludes := TGlobMatcherList.Create(True);
  FExcludes := TGlobMatcherList.Create(True);
end;

destructor TGlobFilter.Destroy;
begin
  FreeAndNil(FExcludes);
  FreeAndNil(FIncludes);
  inherited Destroy;
end;

procedure TGlobFilter.AppendPatterns(APatterns: TStrings;
  ATargetList: TGlobMatcherList);
var
  LPattern: string;
begin
  if APatterns = nil then
    Exit;

  for LPattern in APatterns do
  begin
    if Trim(LPattern) <> '' then
      ATargetList.Add(TGlobMatcher.Create(LPattern));
  end;
end;

procedure TGlobFilter.AddIncludes(APatterns: TStrings);
begin
  AppendPatterns(APatterns, FIncludes);
end;

procedure TGlobFilter.AddExcludes(APatterns: TStrings);
begin
  AppendPatterns(APatterns, FExcludes);
end;

function TGlobFilter.IsExcluded(const ARelativePath: string): Boolean;
var
  LMatcher: TGlobMatcher;
begin
  for LMatcher in FExcludes do
  begin
    if LMatcher.IsMatch(ARelativePath) then
      Exit(True);
  end;
  Result := False;
end;

function TGlobFilter.IsMatch(const ARelativePath: string): Boolean;
var
  LMatcher: TGlobMatcher;
begin
  Result := False;
  for LMatcher in FIncludes do
  begin
    if LMatcher.IsMatch(ARelativePath) then
    begin
      Result := True;
      Break;
    end;
  end;

  if Result and IsExcluded(ARelativePath) then
    Result := False;
end;

{ TSourceScanner }

constructor TSourceScanner.Create(AMaster: TMasterConfig);
begin
  inherited Create;
  if AMaster = nil then
    raise EScannerError.Create('Master configuration cannot be nil');

  FWorkspaceRoot := Trim(AMaster.WorkspaceRoot);
  FMaxFileSizeBytes := AMaster.MaxFileSizeBytes;
  FExcludedDirs := TStringList.Create;
  FExcludedDirs.Assign(AMaster.ExcludedDirs);
  FWorkspaceFiles := TStringList.Create;
  FFileMap := TDictionary<string, string>.Create(TIStringComparer.Ordinal);
  FIndexed := False;
end;

destructor TSourceScanner.Destroy;
begin
  FreeAndNil(FFileMap);
  FreeAndNil(FWorkspaceFiles);
  FreeAndNil(FExcludedDirs);
  inherited Destroy;
end;

procedure TSourceScanner.EnsureIndexed;
begin
  if not FIndexed then
    Refresh;
end;

procedure TSourceScanner.Refresh;
var
  LRelPath: string;
begin
  if (FWorkspaceRoot = '') or (not TDirectory.Exists(FWorkspaceRoot)) then
    raise EScannerError.Create(
      Format('Workspace root directory does not exist: %s', [FWorkspaceRoot]),
      FWorkspaceRoot);

  FWorkspaceFiles.Clear;
  FFileMap.Clear;
  EnumerateDirectory(FWorkspaceRoot);

  for LRelPath in FWorkspaceFiles do
  begin
    if not FFileMap.ContainsKey(LRelPath) then
      FFileMap.Add(LRelPath, LRelPath);
  end;
  FIndexed := True;
end;

function TSourceScanner.IsExcludedDirectory(const ADirName: string): Boolean;
var
  LExcluded: string;
begin
  for LExcluded in FExcludedDirs do
  begin
    if SameText(ADirName, Trim(LExcluded)) then
      Exit(True);
  end;
  Result := False;
end;

function TSourceScanner.ToRelativePosixPath(const AFullPath: string): string;
var
  LRootFull: string;
  LItemFull: string;
begin
  LRootFull := IncludeTrailingPathDelimiter(TPath.GetFullPath(FWorkspaceRoot));
  LItemFull := TPath.GetFullPath(AFullPath);

  if SameText(Copy(LItemFull, 1, Length(LRootFull)), LRootFull) then
    Result := Copy(LItemFull, Length(LRootFull) + 1, MaxInt)
  else
    Result := LItemFull;

  Result := Result.Replace('\', '/');
end;

procedure TSourceScanner.EnumerateDirectory(const ACurrentDir: string);
var
  LFiles: TStringDynArray;
  LDirs: TStringDynArray;
  LFile: string;
  LDir: string;
  LDirName: string;
begin
  LFiles := TDirectory.GetFiles(ACurrentDir);
  for LFile in LFiles do
    FWorkspaceFiles.Add(ToRelativePosixPath(LFile));

  LDirs := TDirectory.GetDirectories(ACurrentDir);
  for LDir in LDirs do
  begin
    LDirName := TPath.GetFileName(ExcludeTrailingPathDelimiter(LDir));
    if IsExcludedDirectory(LDirName) then
      Continue;
    EnumerateDirectory(LDir);
  end;
end;

procedure TSourceScanner.TryReadFormHeader(const AFullPath: string;
  out AFormName, AFormType: string);

  procedure ScanWithEncoding(AStream: TStream; AEncoding: TEncoding;
    ADetectBom: Boolean);
  var
    LReader: TStreamReader;
    LLine: string;
    LRest: string;
    LColonPos: Integer;
    LLinesChecked: Integer;
  begin
    AFormName := '';
    AFormType := '';
    AStream.Position := 0;
    LReader := TStreamReader.Create(AStream, AEncoding, ADetectBom);
    try
      LLinesChecked := 0;
      while (not LReader.EndOfStream) and (LLinesChecked < 8) do
      begin
        LLine := Trim(LReader.ReadLine);
        Inc(LLinesChecked);
        if LLine = '' then
          Continue;

        if SameText(Copy(LLine, 1, 7), 'object ') then
          LRest := Trim(Copy(LLine, 8, MaxInt))
        else if SameText(Copy(LLine, 1, 10), 'inherited ') then
          LRest := Trim(Copy(LLine, 11, MaxInt))
        else
          Exit;

        LColonPos := Pos(':', LRest);
        if LColonPos > 1 then
        begin
          AFormName := Trim(Copy(LRest, 1, LColonPos - 1));
          AFormType := Trim(Copy(LRest, LColonPos + 1, MaxInt));
        end;
        Exit;
      end;
    finally
      LReader.Free;
    end;
  end;

var
  LSize: Int64;
  LStream: TFileStream;
  LFirstByte: Byte;
begin
  AFormName := '';
  AFormType := '';

  LSize := TFile.GetSize(AFullPath);
  if (LSize = 0) or ((FMaxFileSizeBytes > 0) and (LSize > FMaxFileSizeBytes)) then
    Exit;

  LStream := TFileStream.Create(AFullPath, fmOpenRead or fmShareDenyWrite);
  try
    // Binary Delphi DFM files begin with $FF ('TPF0' header).
    if LStream.Read(LFirstByte, 1) <> 1 then
      Exit;
    if LFirstByte = $FF then
      Exit;

    try
      ScanWithEncoding(LStream, TEncoding.UTF8, True);
    except
      on EEncodingError do
        // Fall back to ASCII for legacy ANSI forms; TEncoding.ANSI aliases UTF-8 on Linux.
        ScanWithEncoding(LStream, TEncoding.ASCII, False);
    end;
  finally
    LStream.Free;
  end;
end;

function TSourceScanner.HasRegisterProcedure(const AFullPath: string): Boolean;

  function ScanWithEncoding(AStream: TStream; AEncoding: TEncoding;
    ADetectBom: Boolean): Boolean;
  var
    LReader: TStreamReader;
    LLine: string;
    LRest: string;
    LNextChar: Char;
  begin
    Result := False;
    AStream.Position := 0;
    LReader := TStreamReader.Create(AStream, AEncoding, ADetectBom);
    try
      while not LReader.EndOfStream do
      begin
        LLine := Trim(LReader.ReadLine);
        if (LLine = '') or LLine.StartsWith('//') then
          Continue;

        if not SameText(Copy(LLine, 1, 9), 'procedure') then
          Continue;
        if (Length(LLine) <= 9) or (LLine[10] > #32) then
          Continue;

        LRest := TrimLeft(Copy(LLine, 10, MaxInt));
        if not SameText(Copy(LRest, 1, 8), 'register') then
          Continue;

        if Length(LRest) = 8 then
          Exit(True);

        LNextChar := LRest[9];
        if (LNextChar = ';') or (LNextChar = '(') or (LNextChar <= #32) then
          Exit(True);
      end;
    finally
      LReader.Free;
    end;
  end;

var
  LSize: Int64;
  LStream: TFileStream;
begin
  LSize := TFile.GetSize(AFullPath);
  if (FMaxFileSizeBytes > 0) and (LSize > FMaxFileSizeBytes) then
    raise EScannerError.Create(
      Format('Pascal unit "%s" exceeds maximum allowed size (%d > %d bytes)',
        [AFullPath, LSize, FMaxFileSizeBytes]),
      AFullPath);

  LStream := TFileStream.Create(AFullPath, fmOpenRead or fmShareDenyWrite);
  try
    try
      Result := ScanWithEncoding(LStream, TEncoding.UTF8, True);
    except
      on EEncodingError do
        // Fall back to ASCII for legacy ANSI comments; TEncoding.ANSI aliases UTF-8 on Linux.
        Result := ScanWithEncoding(LStream, TEncoding.ASCII, False);
    end;
  finally
    LStream.Free;
  end;
end;

procedure TSourceScanner.SortStringListOrdinal(AList: TStringList);
begin
  AList.CustomSort(CompareOrdinalItems);
end;

procedure TSourceScanner.ResolveUnits(ATarget: TTargetConfig; AUnitFilter,
  AFormFilter: TGlobFilter; AOutFiles: TResolvedTargetFiles;
  APairedForms: TDictionary<string, Boolean>);
var
  LSeenUnits: TDictionary<string, Boolean>;
  LRelPath: string;
  LFullPath: string;
  LBaseNoExt: string;
  LFormCandidates: TArray<string>;
  LFormExt: string;
  LCandidatePath: string;
  LActualFormPath: string;
  LUnitEntry: TUnitFileEntry;
  LFormName: string;
  LFormType: string;
begin
  if ATarget.Toolchain = tcDelphi then
    LFormCandidates := ['.dfm', '.fmx']
  else
    LFormCandidates := ['.lfm'];

  LSeenUnits := TDictionary<string, Boolean>.Create(TIStringComparer.Ordinal);
  try
    for LRelPath in FWorkspaceFiles do
    begin
      if not SameText(TPath.GetExtension(LRelPath), '.pas') then
        Continue;
      if LSeenUnits.ContainsKey(LRelPath) then
        Continue;
      if not AUnitFilter.IsMatch(LRelPath) then
        Continue;

      LSeenUnits.Add(LRelPath, True);
      LFullPath := TPath.Combine(FWorkspaceRoot,
        LRelPath.Replace('/', TPath.DirectorySeparatorChar));

      // Ownership transfers immediately to AOutFiles.Units.
      LUnitEntry := TUnitFileEntry.Create;
      AOutFiles.Units.Add(LUnitEntry);
      LUnitEntry.UnitIdentifier := TPath.GetFileNameWithoutExtension(LRelPath);
      LUnitEntry.SourcePath := LRelPath;

      if ATarget.AutoDetectForms then
      begin
        LBaseNoExt := Copy(LRelPath, 1, Length(LRelPath) - Length('.pas'));
        for LFormExt in LFormCandidates do
        begin
          LCandidatePath := LBaseNoExt + LFormExt;
          if FFileMap.TryGetValue(LCandidatePath, LActualFormPath) and
            (not AFormFilter.IsExcluded(LActualFormPath)) then
          begin
            LUnitEntry.FormPath := LActualFormPath;
            TryReadFormHeader(
              TPath.Combine(FWorkspaceRoot,
                LActualFormPath.Replace('/', TPath.DirectorySeparatorChar)),
              LFormName, LFormType);
            LUnitEntry.FormName := LFormName;
            LUnitEntry.FormType := LFormType;
            APairedForms.AddOrSetValue(LActualFormPath, True);
            Break;
          end;
        end;
      end;

      if ATarget.PackageType = ptDesignTime then
        LUnitEntry.HasRegisterProc := HasRegisterProcedure(LFullPath);
    end;
  finally
    LSeenUnits.Free;
  end;
end;

procedure TSourceScanner.ResolveExplicitFormsAndResources(AFormFilter,
  AResourceFilter: TGlobFilter; APairedForms: TDictionary<string, Boolean>;
  AOutFiles: TResolvedTargetFiles);
var
  LRelPath: string;
begin
  for LRelPath in FWorkspaceFiles do
  begin
    if AFormFilter.IsMatch(LRelPath) and (not APairedForms.ContainsKey(LRelPath)) then
      AOutFiles.ExplicitForms.Add(LRelPath);

    if AResourceFilter.IsMatch(LRelPath) then
      AOutFiles.Resources.Add(LRelPath);
  end;
end;

function TSourceScanner.ResolveFiles(ATarget: TTargetConfig;
  ACliOverrides: TCliFileOverrides): TResolvedTargetFiles;
var
  LUnitFilter: TGlobFilter;
  LFormFilter: TGlobFilter;
  LResourceFilter: TGlobFilter;
  LPairedForms: TDictionary<string, Boolean>;
begin
  if ATarget = nil then
    raise EScannerError.Create('Target configuration cannot be nil');

  EnsureIndexed;

  Result := TResolvedTargetFiles.Create;
  LUnitFilter := TGlobFilter.Create;
  LFormFilter := TGlobFilter.Create;
  LResourceFilter := TGlobFilter.Create;
  LPairedForms := TDictionary<string, Boolean>.Create(TIStringComparer.Ordinal);
  try
    try
      LUnitFilter.AddIncludes(ATarget.UnitIncludes);
      LUnitFilter.AddExcludes(ATarget.UnitExcludes);
      if ACliOverrides <> nil then
      begin
        LUnitFilter.AddIncludes(ACliOverrides.IncludeGlobs);
        LUnitFilter.AddExcludes(ACliOverrides.ExcludeGlobs);
      end;

      LFormFilter.AddIncludes(ATarget.FormIncludes);
      LFormFilter.AddExcludes(ATarget.FormExcludes);

      if ATarget.Toolchain = tcDelphi then
      begin
        LResourceFilter.AddIncludes(ATarget.DelphiResourceIncludes);
        LResourceFilter.AddExcludes(ATarget.DelphiResourceExcludes);
      end
      else
      begin
        LResourceFilter.AddIncludes(ATarget.LazarusResourceIncludes);
        LResourceFilter.AddExcludes(ATarget.LazarusResourceExcludes);
      end;

      ResolveUnits(ATarget, LUnitFilter, LFormFilter, Result, LPairedForms);
      ResolveExplicitFormsAndResources(LFormFilter, LResourceFilter,
        LPairedForms, Result);

      Result.Units.Sort(TComparer<TUnitFileEntry>.Construct(
        function(const ALeft, ARight: TUnitFileEntry): Integer
        begin
          Result := CompareStr(ALeft.SourcePath, ARight.SourcePath);
        end));
      SortStringListOrdinal(Result.ExplicitForms);
      SortStringListOrdinal(Result.Resources);
    except
      Result.Free;
      raise;
    end;
  finally
    LPairedForms.Free;
    LResourceFilter.Free;
    LFormFilter.Free;
    LUnitFilter.Free;
  end;
end;

end.
