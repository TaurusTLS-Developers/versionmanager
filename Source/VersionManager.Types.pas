unit VersionManager.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Character,
  System.IOUtils,
  System.DateUtils,
  System.Generics.Collections;

const
  /// <summary>Default maximum size (16 MiB) allowed when loading text, INI, template, or source files.</summary>
  DefaultMaxTextFileBytes = Int64(16 * 1024 * 1024);
  /// <summary>Process exit code indicating successful execution.</summary>
  ExitCodeSuccess: Byte = 0;
  /// <summary>Process exit code for unexpected unhandled runtime or I/O errors.</summary>
  ExitCodeUnexpectedError: Byte = 1;
  /// <summary>Process exit code for invalid CLI command syntax or option conflicts.</summary>
  ExitCodeCliArgumentError: Byte = 2;
  /// <summary>Process exit code for master or target INI configuration failures.</summary>
  ExitCodeConfigError: Byte = 3;
  /// <summary>Process exit code for version file format, timestamp, or overflow errors.</summary>
  ExitCodeVersionError: Byte = 4;
  /// <summary>Process exit code for source scanning or glob resolution errors.</summary>
  ExitCodeScannerError: Byte = 5;
  /// <summary>Process exit code for XML template or target artifact transformation errors.</summary>
  ExitCodeTransformError: Byte = 6;

type
  /// <summary>Logging severity levels supported across VersionManager components.</summary>
  TLogLevel = (llDebug, llInfo, llWarning, llError);

  /// <summary>Supported target project or package artifact formats.</summary>
  TTargetKind = (tkDproj, tkGroupProj, tkLpk, tkLpi, tkDspec);

  /// <summary>Target IDE/compiler toolchain controlling path separators and resource rules.</summary>
  TToolchainKind = (tcDelphi, tcLazarus);

  /// <summary>Target artifact category controlling package registration and build behavior.</summary>
  TPackageType = (ptRunTime, ptDesignTime, ptApplication);

  /// <summary>Version increment mode applied by the monotonic bump policy.</summary>
  TBumpKind = (bkBuild, bkMinor, bkMajor);

  /// <summary>Top-level CLI / engine command action.</summary>
  TCliAction = (caNone, caHelp, caGenerate, caBump, caValidate);

  /// <summary>Base exception for all VersionManager domain and operational failures.</summary>
  EVersionManagerError = class(Exception)
  private
    // Instance getter delegates to virtual class method so E.ExitCode works polymorphically.
    function ReadExitCode: Byte; inline;
  public
    /// <summary>Returns the deterministic process exit code associated with this exception class.</summary>
    class function GetExitCode: Byte; virtual;
    /// <summary>Deterministic process exit code for this exception instance.</summary>
    property ExitCode: Byte read ReadExitCode;
  end;

  /// <summary>Raised when master or target INI configuration is missing, malformed, or invalid.</summary>
  EConfigError = class(EVersionManagerError)
  private
    FConfigPath: string;
    FSectionName: string;
    FKeyName: string;
  public
    constructor Create(const AMessage: string; const AConfigPath: string = '';
      const ASectionName: string = ''; const AKeyName: string = '');
    class function GetExitCode: Byte; override;
    property ConfigPath: string read FConfigPath;
    property SectionName: string read FSectionName;
    property KeyName: string read FKeyName;
  end;

  /// <summary>Raised when XML loading, anchor lookup, DOM mutation, or serialization fails.</summary>
  EXmlTransformError = class(EVersionManagerError)
  private
    FFilePath: string;
    FXmlPath: string;
  public
    constructor Create(const AMessage: string; const AFilePath: string = '';
      const AXmlPath: string = '');
    class function GetExitCode: Byte; override;
    property FilePath: string read FFilePath;
    property XmlPath: string read FXmlPath;
  end;

  /// <summary>Raised when version metadata is missing, unparseable, or violates constraints.</summary>
  EVersionFormatError = class(EVersionManagerError)
  private
    FFilePath: string;
  public
    constructor Create(const AMessage: string; const AFilePath: string = '');
    class function GetExitCode: Byte; override;
    property FilePath: string read FFilePath;
  end;

  /// <summary>Raised when source directory traversal or glob resolution encounters an error.</summary>
  EScannerError = class(EVersionManagerError)
  private
    FRootPath: string;
  public
    constructor Create(const AMessage: string; const ARootPath: string = '');
    class function GetExitCode: Byte; override;
    property RootPath: string read FRootPath;
  end;

  /// <summary>Raised when transforming or writing a target project/package artifact fails.</summary>
  ETargetTransformError = class(EVersionManagerError)
  private
    FTargetName: string;
    FTargetPath: string;
  public
    constructor Create(const AMessage: string; const ATargetName: string = '';
      const ATargetPath: string = '');
    class function GetExitCode: Byte; override;
    property TargetName: string read FTargetName;
    property TargetPath: string read FTargetPath;
  end;

  /// <summary>Semantic + monotonic build version metadata with UTC last-change timestamp.</summary>
  TVersionInfo = record
  private
    class function ResolveUtcTimestamp(ALastChangeUtc: TDateTime): TDateTime; static;
  public
    Major: Word;
    Minor: Word;
    Release: Word;
    Build: Word;
    LastChangeUtc: TDateTime;
    /// <summary>Constructs TVersionInfo, converting ALastChangeLocal from local timezone to UTC when &gt; 0.</summary>
    constructor Create(AMajor, AMinor, ARelease, ABuild: Word;
      ALastChangeLocal: TDateTime = 0);
    /// <summary>Constructs TVersionInfo using an already-UTC ALastChangeUtc timestamp (or current UTC when &lt;= 0).</summary>
    class function CreateUTC(AMajor, AMinor, ARelease, ABuild: Word;
      ALastChangeUtc: TDateTime = 0): TVersionInfo; static;
    /// <summary>Returns a copy with Major, Minor, and Release updated (non-lowering) and Build bumped monotonically.</summary>
    function SetVersion(AMajor, AMinor, ARelease: Word; ALastChangeUtc: TDateTime = 0): TVersionInfo;
    /// <summary>Returns a copy with Major updated (resetting Minor to 0 when Major increases) and Build bumped monotonically.</summary>
    function SetVersionMajor(AMajor: Word; ALastChangeUtc: TDateTime = 0): TVersionInfo;
    /// <summary>Returns a copy with Minor updated (non-lowering) and Build bumped monotonically.</summary>
    function SetVersionMinor(AMinor: Word; ALastChangeUtc: TDateTime = 0): TVersionInfo;
    /// <summary>Returns a bumped copy advancing Release.Build monotonically (Build wraps at High(Word)).</summary>
    function BumpVersion(ABumpKind: TBumpKind = bkBuild; ALastChangeUtc: TDateTime = 0): TVersionInfo;
    /// <summary>Returns the dotted numeric version string (Major.Minor.Release.Build).</summary>
    function AsDotString: string;
    /// <summary>Packs Release and Build into a monotonic 32-bit SemVer patch component ((Release shl 16) or Build).</summary>
    function SemVerPatch: Cardinal;
    /// <summary>Returns the 3-part SemVer version string (Major.Minor.SemVerPatch) used by .dspec packages.</summary>
    function AsSemVerString: string;
    /// <summary>Returns the product-prefixed version line (Product: Major.Minor.Release.Build).</summary>
    function AsProductLine(const AProduct: string): string;
    /// <summary>Formats a UTC TDateTime as ISO-8601 (YYYY-MM-DDTHH:NN:SSZ) independent of locale settings.</summary>
    class function FormatUtcIso8601(AUtcDateTime: TDateTime): string; static;
  end;

  /// <summary>Conditional compiler settings ([Compiler.&lt;Condition&gt;]) for a target configuration.</summary>
  TCompilerConditionConfig = class
  private
    FConditionName: string;
    FDefines: TStringList;
    FSearchPaths: TStringList;
  public
    constructor Create(const AConditionName: string = '');
    destructor Destroy; override;
    property ConditionName: string read FConditionName write FConditionName;
    property Defines: TStringList read FDefines;
    property SearchPaths: TStringList read FSearchPaths;
  end;

  /// <summary>Owned list of compiler condition configurations.</summary>
  TCompilerConditionList = TObjectList<TCompilerConditionConfig>;

  /// <summary>Member target entry inside a project-group ([Group] Members) target configuration.</summary>
  TGroupMemberEntry = class
  private
    FTargetName: string;
    FDependsOn: TStringList;
  public
    /// <summary>Creates a group member entry referencing ATargetName.</summary>
    constructor Create(const ATargetName: string = '');
    /// <summary>Releases the dependency name list.</summary>
    destructor Destroy; override;
    property TargetName: string read FTargetName write FTargetName;
    property DependsOn: TStringList read FDependsOn;
  end;

  /// <summary>Owned list of project-group member entries.</summary>
  TGroupMemberList = TObjectList<TGroupMemberEntry>;

  /// <summary>Per-target generation configuration loaded from targets/*.ini.</summary>
  TTargetConfig = class
  private
    FName: string;
    FKind: TTargetKind;
    FToolchain: TToolchainKind;
    FPackageType: TPackageType;
    FLibSuffix: string;
    FTemplatePath: string;
    FOutputPath: string;
    FUnitIncludes: TStringList;
    FUnitExcludes: TStringList;
    FAutoDetectForms: Boolean;
    FFormIncludes: TStringList;
    FFormExcludes: TStringList;
    FDelphiResourceIncludes: TStringList;
    FDelphiResourceExcludes: TStringList;
    FLazarusResourceIncludes: TStringList;
    FLazarusResourceExcludes: TStringList;
    FDependencies: TStringList;
    FGroupMembers: TGroupMemberList;
    FCompilerConditions: TCompilerConditionList;
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Returns the canonical toolchain associated with a target format.</summary>
    class function DefaultToolchainForKind(AKind: TTargetKind): TToolchainKind; static;
    /// <summary>Returns True when this target is a Delphi package (.dproj with RunTime or DesignTime).</summary>
    function IsDelphiPackage: Boolean;
    property Name: string read FName write FName;
    property Kind: TTargetKind read FKind write FKind;
    property Toolchain: TToolchainKind read FToolchain write FToolchain;
    property PackageType: TPackageType read FPackageType write FPackageType;
    /// <summary>Optional Delphi package suffix: empty omits suffix, "auto" uses AUTO/$(Auto), otherwise explicit version suffix.</summary>
    property LibSuffix: string read FLibSuffix write FLibSuffix;
    property TemplatePath: string read FTemplatePath write FTemplatePath;
    property OutputPath: string read FOutputPath write FOutputPath;
    property UnitIncludes: TStringList read FUnitIncludes;
    property UnitExcludes: TStringList read FUnitExcludes;
    property AutoDetectForms: Boolean read FAutoDetectForms write FAutoDetectForms;
    property FormIncludes: TStringList read FFormIncludes;
    property FormExcludes: TStringList read FFormExcludes;
    property DelphiResourceIncludes: TStringList read FDelphiResourceIncludes;
    property DelphiResourceExcludes: TStringList read FDelphiResourceExcludes;
    property LazarusResourceIncludes: TStringList read FLazarusResourceIncludes;
    property LazarusResourceExcludes: TStringList read FLazarusResourceExcludes;
    property Dependencies: TStringList read FDependencies;
    property GroupMembers: TGroupMemberList read FGroupMembers;
    property CompilerConditions: TCompilerConditionList read FCompilerConditions;
  end;

  /// <summary>Owned map of target configurations keyed by unique target name.</summary>
  TTargetConfigMap = TObjectDictionary<string, TTargetConfig>;

  /// <summary>Repository-level master configuration loaded from versionmanager.ini.</summary>
  TMasterConfig = class
  private
    FWorkspaceRoot: string;
    FConfigRoot: string;
    FVersionFile: string;
    FVersionCompatFile: string;
    FVersionIncludeFile: string;
    FVersionIncludeTemplate: string;
    FProduct: string;
    FAuthor: string;
    FCopyright: string;
    FTemplatesDir: string;
    FTargetsConfigDir: string;
    FMaxFileSizeBytes: Int64;
    FExcludedDirs: TStringList;
    function ResolveConfigAsset(const ARelOrAbsPath: string;
      AExpectDirectory: Boolean): string;
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Resolves a config directory relative to WorkspaceRoot, falling back to ConfigRoot and its parent directory.</summary>
    function ResolveConfigDir(const ARelOrAbsPath: string): string;
    /// <summary>Resolves a config or template file relative to WorkspaceRoot, falling back to ConfigRoot and its parent directory.</summary>
    function ResolveConfigFile(const ARelOrAbsPath: string): string;
    /// <summary>Expands $(YEAR), $(AUTHOR), and $(PRODUCT) placeholders in Copyright using AVersion, returning empty when unset.</summary>
    function ResolveCopyright(const AVersion: TVersionInfo): string;
    property WorkspaceRoot: string read FWorkspaceRoot write FWorkspaceRoot;
    /// <summary>Directory containing the loaded master INI file, used as fallback root for external configs and templates.</summary>
    property ConfigRoot: string read FConfigRoot write FConfigRoot;
    property VersionFile: string read FVersionFile write FVersionFile;
    property VersionCompatFile: string read FVersionCompatFile write FVersionCompatFile;
    property VersionIncludeFile: string read FVersionIncludeFile write FVersionIncludeFile;
    property VersionIncludeTemplate: string read FVersionIncludeTemplate write FVersionIncludeTemplate;
    /// <summary>Mandatory product name applied to version.txt, $(PRODUCT) placeholders in version includes, and Copyright.</summary>
    property Product: string read FProduct write FProduct;
    /// <summary>Optional author/company name applied to $(AUTHOR), Delphi VerInfo_Keys CompanyName, .dspec authors, and Lazarus .lpk Author.</summary>
    property Author: string read FAuthor write FAuthor;
    /// <summary>Optional copyright template supporting $(YEAR), $(PRODUCT), and $(AUTHOR) placeholders.</summary>
    property Copyright: string read FCopyright write FCopyright;
    property TemplatesDir: string read FTemplatesDir write FTemplatesDir;
    property TargetsConfigDir: string read FTargetsConfigDir write FTargetsConfigDir;
    property MaxFileSizeBytes: Int64 read FMaxFileSizeBytes write FMaxFileSizeBytes;
    property ExcludedDirs: TStringList read FExcludedDirs;
  end;

  /// <summary>Discovered Pascal source unit and optional paired form metadata.</summary>
  TUnitFileEntry = class
  private
    FUnitIdentifier: string;
    FSourcePath: string;
    FFormPath: string;
    FFormName: string;
    FFormType: string;
    FHasRegisterProc: Boolean;
  public
    property UnitIdentifier: string read FUnitIdentifier write FUnitIdentifier;
    property SourcePath: string read FSourcePath write FSourcePath;
    property FormPath: string read FFormPath write FFormPath;
    property FormName: string read FFormName write FFormName;
    property FormType: string read FFormType write FFormType;
    /// <summary>True when a Lazarus designtime unit exports Register and requires HasRegisterProc="True" in .lpk.</summary>
    property HasRegisterProc: Boolean read FHasRegisterProc write FHasRegisterProc;
  end;

  /// <summary>Owned list of discovered Pascal unit entries.</summary>
  TUnitFileEntryList = TObjectList<TUnitFileEntry>;

  /// <summary>Resolved units, explicit forms, and toolchain-specific resources for a target.</summary>
  TResolvedTargetFiles = class
  private
    FUnits: TUnitFileEntryList;
    FExplicitForms: TStringList;
    FResources: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    property Units: TUnitFileEntryList read FUnits;
    property ExplicitForms: TStringList read FExplicitForms;
    property Resources: TStringList read FResources;
  end;

  /// <summary>Command-line include/exclude/target filtering overrides passed into scanning.</summary>
  TCliFileOverrides = class
  private
    FIncludeGlobs: TStringList;
    FExcludeGlobs: TStringList;
    FTargetFilter: TStringList;
    FExcludeTargets: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    property IncludeGlobs: TStringList read FIncludeGlobs;
    property ExcludeGlobs: TStringList read FExcludeGlobs;
    property TargetFilter: TStringList read FTargetFilter;
    property ExcludeTargets: TStringList read FExcludeTargets;
  end;

  /// <summary>Non-owning execution context passed to a target transformer.</summary>
  TTransformContext = class
  private
    FMasterConfig: TMasterConfig;
    FTargetConfig: TTargetConfig;
    FVersionInfo: TVersionInfo;
    FResolvedFiles: TResolvedTargetFiles;
    FDryRun: Boolean;
    FTargetCatalog: TTargetConfigMap;
  public
    constructor Create(AMasterConfig: TMasterConfig; ATargetConfig: TTargetConfig;
      const AVersionInfo: TVersionInfo; AResolvedFiles: TResolvedTargetFiles;
      ADryRun: Boolean; ATargetCatalog: TTargetConfigMap = nil);
    property MasterConfig: TMasterConfig read FMasterConfig;
    property TargetConfig: TTargetConfig read FTargetConfig;
    property VersionInfo: TVersionInfo read FVersionInfo;
    property ResolvedFiles: TResolvedTargetFiles read FResolvedFiles;
    property DryRun: Boolean read FDryRun;
    /// <summary>Optional non-owning catalog of all loaded targets used by groupproj transformers.</summary>
    property TargetCatalog: TTargetConfigMap read FTargetCatalog;
  end;

  /// <summary>Input command object accepted by TVersionManagerEngine.</summary>
  TEngineRequest = class
  private
    FAction: TCliAction;
    FWorkspaceDir: string;
    FConfigPath: string;
    FBumpKind: TBumpKind;
    FGenerateAfterBump: Boolean;
    FDryRun: Boolean;
    FVerbose: Boolean;
    FQuiet: Boolean;
    FLogFilePath: string;
    FOverrides: TCliFileOverrides;
  public
    constructor Create;
    destructor Destroy; override;
    property Action: TCliAction read FAction write FAction;
    property WorkspaceDir: string read FWorkspaceDir write FWorkspaceDir;
    property ConfigPath: string read FConfigPath write FConfigPath;
    property BumpKind: TBumpKind read FBumpKind write FBumpKind;
    property GenerateAfterBump: Boolean read FGenerateAfterBump write FGenerateAfterBump;
    property DryRun: Boolean read FDryRun write FDryRun;
    property Verbose: Boolean read FVerbose write FVerbose;
    property Quiet: Boolean read FQuiet write FQuiet;
    property LogFilePath: string read FLogFilePath write FLogFilePath;
    property Overrides: TCliFileOverrides read FOverrides;
  end;

  /// <summary>Structured outcome returned by TVersionManagerEngine.</summary>
  TEngineResult = class
  private
    FSuccess: Boolean;
    FExitCode: Integer;
    FVersion: TVersionInfo;
    FProcessedTargets: TStringList;
    FUpdatedFiles: TStringList;
    FErrors: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    property Success: Boolean read FSuccess write FSuccess;
    property ExitCode: Integer read FExitCode write FExitCode;
    property Version: TVersionInfo read FVersion write FVersion;
    property ProcessedTargets: TStringList read FProcessedTargets;
    property UpdatedFiles: TStringList read FUpdatedFiles;
    property Errors: TStringList read FErrors;
  end;

  /// <summary>Lightweight thread synchronization wrapper backed by System.TMonitor.</summary>
  TMemBarrier = class
  strict private
    FLock: TObject;
  public
    constructor Create;
    destructor Destroy; override;
    function TryLock: Boolean; inline;
    procedure Lock; overload; inline;
    function Lock(ATimeOut: Cardinal): Boolean; overload; inline;
    procedure Unlock; inline;
  end;

  /// <summary>Single-pass input validation, Unicode unprintable filtering, and bounded file-size guard.</summary>
  TSanitizer = record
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
  TPathHelper = record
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
  TFileHelper = record
    /// <summary>Writes AContent to AFilePath as UTF-8 without BOM, creating parent directories if needed.</summary>
    class procedure WriteUtf8NoBom(const AFilePath, AContent: string); static;
  end;

implementation

{ EVersionManagerError }

function EVersionManagerError.ReadExitCode: Byte;
begin
  Result := GetExitCode;
end;

class function EVersionManagerError.GetExitCode: Byte;
begin
  Result := ExitCodeUnexpectedError;
end;

{ EConfigError }

constructor EConfigError.Create(const AMessage, AConfigPath, ASectionName, AKeyName: string);
begin
  inherited Create(AMessage);
  FConfigPath := AConfigPath;
  FSectionName := ASectionName;
  FKeyName := AKeyName;
end;

class function EConfigError.GetExitCode: Byte;
begin
  Result := ExitCodeConfigError;
end;

{ EXmlTransformError }

constructor EXmlTransformError.Create(const AMessage, AFilePath, AXmlPath: string);
begin
  inherited Create(AMessage);
  FFilePath := AFilePath;
  FXmlPath := AXmlPath;
end;

class function EXmlTransformError.GetExitCode: Byte;
begin
  Result := ExitCodeTransformError;
end;

{ EVersionFormatError }

constructor EVersionFormatError.Create(const AMessage, AFilePath: string);
begin
  inherited Create(AMessage);
  FFilePath := AFilePath;
end;

class function EVersionFormatError.GetExitCode: Byte;
begin
  Result := ExitCodeVersionError;
end;

{ EScannerError }

constructor EScannerError.Create(const AMessage, ARootPath: string);
begin
  inherited Create(AMessage);
  FRootPath := ARootPath;
end;

class function EScannerError.GetExitCode: Byte;
begin
  Result := ExitCodeScannerError;
end;

{ ETargetTransformError }

constructor ETargetTransformError.Create(const AMessage, ATargetName, ATargetPath: string);
begin
  inherited Create(AMessage);
  FTargetName := ATargetName;
  FTargetPath := ATargetPath;
end;

class function ETargetTransformError.GetExitCode: Byte;
begin
  Result := ExitCodeTransformError;
end;

{ TVersionInfo }

class function TVersionInfo.ResolveUtcTimestamp(ALastChangeUtc: TDateTime): TDateTime;
begin
  if ALastChangeUtc <= 0 then
    Result := TTimeZone.Local.ToUniversalTime(Now)
  else
    Result := ALastChangeUtc;
end;

constructor TVersionInfo.Create(AMajor, AMinor, ARelease, ABuild: Word;
  ALastChangeLocal: TDateTime);
begin
  if ALastChangeLocal <= 0 then
    ALastChangeLocal := TTimeZone.Local.ToUniversalTime(Now)
  else
    ALastChangeLocal := TTimeZone.Local.ToUniversalTime(ALastChangeLocal);
  Self := CreateUTC(AMajor, AMinor, ARelease, ABuild, ALastChangeLocal);
end;

class function TVersionInfo.CreateUTC(AMajor, AMinor, ARelease,
  ABuild: Word; ALastChangeUtc: TDateTime): TVersionInfo;
begin
  Result.Major := AMajor;
  Result.Minor := AMinor;
  Result.Release := ARelease;
  Result.Build := ABuild;
  Result.LastChangeUtc := ResolveUtcTimestamp(ALastChangeUtc);
end;

function TVersionInfo.SetVersion(AMajor, AMinor, ARelease: Word;
  ALastChangeUtc: TDateTime): TVersionInfo;
begin
  if (AMajor < Major) or ((AMajor = Major) and (AMinor < Minor)) then
    raise EVersionFormatError.CreateFmt(
      'Cannot lower version %d.%d to %d.%d', [Major, Minor, AMajor, AMinor]);
  if ARelease < Release then
    raise EVersionFormatError.CreateFmt(
      'Cannot lower release version %d to %d', [Release, ARelease]);

  Result := Self;
  Result.Major := AMajor;
  Result.Minor := AMinor;
  Result.Release := ARelease;
  Result := Result.BumpVersion(bkBuild, ALastChangeUtc);
end;

function TVersionInfo.SetVersionMajor(AMajor: Word; ALastChangeUtc: TDateTime): TVersionInfo;
begin
  if AMajor > Major then
    Result := SetVersion(AMajor, 0, Release, ALastChangeUtc)
  else
    Result := SetVersion(AMajor, Minor, Release, ALastChangeUtc);
end;

function TVersionInfo.SetVersionMinor(AMinor: Word; ALastChangeUtc: TDateTime): TVersionInfo;
begin
  Result := SetVersion(Major, AMinor, Release, ALastChangeUtc);
end;

function TVersionInfo.BumpVersion(ABumpKind: TBumpKind;
  ALastChangeUtc: TDateTime): TVersionInfo;
begin
  Result := Self;

  case ABumpKind of
    bkMajor:
      begin
        if Result.Major = High(Word) then
          raise EVersionFormatError.CreateFmt('Major version overflow: cannot increment past %d', [High(Word)]);
        Inc(Result.Major);
        Result.Minor := 0;
      end;
    bkMinor:
      begin
        if Result.Minor = High(Word) then
          raise EVersionFormatError.CreateFmt('Minor version overflow: cannot increment past %d', [High(Word)]);
        Inc(Result.Minor);
      end;
    bkBuild:
      ;
  end;

  if Result.Build = High(Word) then
  begin
    if Result.Release = High(Word) then
      raise EVersionFormatError.CreateFmt('Release version overflow: cannot increment past %d', [High(Word)]);
    Result.Build := 0;
    Inc(Result.Release);
  end
  else
    Inc(Result.Build);

  Result.LastChangeUtc := ResolveUtcTimestamp(ALastChangeUtc);
end;

function TVersionInfo.AsDotString: string;
begin
  Result := Format('%d.%d.%d.%d', [Major, Minor, Release, Build]);
end;

function TVersionInfo.SemVerPatch: Cardinal;
begin
  // Combine 16-bit Release (high word) and Build (low word) into a monotonic 32-bit patch value.
  Result := (Cardinal(Release) shl 16) or Cardinal(Build);
end;

function TVersionInfo.AsSemVerString: string;
begin
  // Format with %u so SemVerPatch values >= 2^31 (Release >= 32768) do not display as negative numbers.
  Result := Format('%u.%u.%u', [Major, Minor, SemVerPatch]);
end;

function TVersionInfo.AsProductLine(const AProduct: string): string;
begin
  if AProduct <> '' then
    Result := Format('%s: %s', [AProduct, AsDotString])
  else
    Result := AsDotString;
end;

class function TVersionInfo.FormatUtcIso8601(AUtcDateTime: TDateTime): string;
begin
  // Prefer FormatDateTime over DateToISO8601 to emit whole-second UTC timestamps
  // without .sss millisecond noise; quoted separators keep output locale-independent.
  Result := FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', AUtcDateTime);
end;

{ TCompilerConditionConfig }

constructor TCompilerConditionConfig.Create(const AConditionName: string);
begin
  inherited Create;
  FConditionName := AConditionName;
  FDefines := TStringList.Create;
  FSearchPaths := TStringList.Create;
end;

destructor TCompilerConditionConfig.Destroy;
begin
  FreeAndNil(FSearchPaths);
  FreeAndNil(FDefines);
  inherited Destroy;
end;

{ TGroupMemberEntry }

constructor TGroupMemberEntry.Create(const ATargetName: string);
begin
  inherited Create;
  FTargetName := ATargetName.Trim;
  FDependsOn := TStringList.Create;
end;

destructor TGroupMemberEntry.Destroy;
begin
  FreeAndNil(FDependsOn);
  inherited Destroy;
end;

{ TTargetConfig }

constructor TTargetConfig.Create;
begin
  inherited Create;
  FUnitIncludes := TStringList.Create;
  FUnitExcludes := TStringList.Create;
  FAutoDetectForms := True;
  FFormIncludes := TStringList.Create;
  FFormExcludes := TStringList.Create;
  FDelphiResourceIncludes := TStringList.Create;
  FDelphiResourceExcludes := TStringList.Create;
  FLazarusResourceIncludes := TStringList.Create;
  FLazarusResourceExcludes := TStringList.Create;
  FDependencies := TStringList.Create;
  FGroupMembers := TGroupMemberList.Create(True);
  FCompilerConditions := TCompilerConditionList.Create(True);
end;

destructor TTargetConfig.Destroy;
begin
  FreeAndNil(FCompilerConditions);
  FreeAndNil(FGroupMembers);
  FreeAndNil(FDependencies);
  FreeAndNil(FLazarusResourceExcludes);
  FreeAndNil(FLazarusResourceIncludes);
  FreeAndNil(FDelphiResourceExcludes);
  FreeAndNil(FDelphiResourceIncludes);
  FreeAndNil(FFormExcludes);
  FreeAndNil(FFormIncludes);
  FreeAndNil(FUnitExcludes);
  FreeAndNil(FUnitIncludes);
  inherited Destroy;
end;

class function TTargetConfig.DefaultToolchainForKind(AKind: TTargetKind): TToolchainKind;
begin
  if AKind in [tkLpk, tkLpi] then
    Result := tcLazarus
  else
    Result := tcDelphi;
end;

function TTargetConfig.IsDelphiPackage: Boolean;
begin
  Result := (FKind = tkDproj) and (FPackageType in [ptRunTime, ptDesignTime]);
end;

{ TMasterConfig }

constructor TMasterConfig.Create;
begin
  inherited Create;
  FMaxFileSizeBytes := DefaultMaxTextFileBytes;
  FExcludedDirs := TStringList.Create;
end;

destructor TMasterConfig.Destroy;
begin
  FreeAndNil(FExcludedDirs);
  inherited Destroy;
end;

function TMasterConfig.ResolveConfigAsset(const ARelOrAbsPath: string;
  AExpectDirectory: Boolean): string;

  function AssetExists(const APath: string): Boolean;
  begin
    if AExpectDirectory then
      Result := TDirectory.Exists(APath)
    else
      Result := TFile.Exists(APath);
  end;

var
  LNormalized: string;
  LPrimary: string;
  LCandidate: string;
  LParent: string;
begin
  LNormalized := TPathHelper.NormalizeHostPath(ARelOrAbsPath, ARelOrAbsPath);
  if LNormalized.IsEmpty then
    Exit('');

  if TPath.IsPathRooted(LNormalized) then
    Exit(TPath.GetFullPath(LNormalized));

  LPrimary := TPathHelper.ResolvePath(FWorkspaceRoot, LNormalized);
  if AssetExists(LPrimary) then
    Exit(LPrimary);

  // When -c points outside --workspace, also look alongside the master INI and its parent folder.
  if not FConfigRoot.Trim.IsEmpty then
  begin
    LCandidate := TPathHelper.ResolvePath(FConfigRoot, LNormalized);
    if AssetExists(LCandidate) then
      Exit(LCandidate);

    LParent := TPath.GetDirectoryName(
      FConfigRoot.TrimRight([TPath.DirectorySeparatorChar, '/']));
    if not LParent.IsEmpty then
    begin
      LCandidate := TPathHelper.ResolvePath(LParent, LNormalized);
      if AssetExists(LCandidate) then
        Exit(LCandidate);
    end;
  end;

  Result := LPrimary;
end;

function TMasterConfig.ResolveConfigDir(const ARelOrAbsPath: string): string;
begin
  Result := ResolveConfigAsset(ARelOrAbsPath, True);
end;

function TMasterConfig.ResolveConfigFile(const ARelOrAbsPath: string): string;
begin
  Result := ResolveConfigAsset(ARelOrAbsPath, False);
end;

function TMasterConfig.ResolveCopyright(const AVersion: TVersionInfo): string;
var
  LYear: string;
begin
  Result := FCopyright.Trim;
  if Result.IsEmpty then
    Exit('');

  LYear := IntToStr(YearOf(AVersion.LastChangeUtc));
  Result := StringReplace(Result, '$(YEAR)', LYear, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '$(PRODUCT)', FProduct, [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '$(AUTHOR)', FAuthor, [rfReplaceAll, rfIgnoreCase]);
end;

{ TResolvedTargetFiles }

constructor TResolvedTargetFiles.Create;
begin
  inherited Create;
  FUnits := TUnitFileEntryList.Create(True);
  FExplicitForms := TStringList.Create;
  FResources := TStringList.Create;
end;

destructor TResolvedTargetFiles.Destroy;
begin
  FreeAndNil(FResources);
  FreeAndNil(FExplicitForms);
  FreeAndNil(FUnits);
  inherited Destroy;
end;

{ TCliFileOverrides }

constructor TCliFileOverrides.Create;
begin
  inherited Create;
  FIncludeGlobs := TStringList.Create;
  FExcludeGlobs := TStringList.Create;
  FTargetFilter := TStringList.Create;
  FExcludeTargets := TStringList.Create;
end;

destructor TCliFileOverrides.Destroy;
begin
  FreeAndNil(FExcludeTargets);
  FreeAndNil(FTargetFilter);
  FreeAndNil(FExcludeGlobs);
  FreeAndNil(FIncludeGlobs);
  inherited Destroy;
end;

{ TTransformContext }

constructor TTransformContext.Create(AMasterConfig: TMasterConfig; ATargetConfig: TTargetConfig;
  const AVersionInfo: TVersionInfo; AResolvedFiles: TResolvedTargetFiles; ADryRun: Boolean;
  ATargetCatalog: TTargetConfigMap);
begin
  inherited Create;
  FMasterConfig := AMasterConfig;
  FTargetConfig := ATargetConfig;
  FVersionInfo := AVersionInfo;
  FResolvedFiles := AResolvedFiles;
  FDryRun := ADryRun;
  FTargetCatalog := ATargetCatalog;
end;

{ TEngineRequest }

constructor TEngineRequest.Create;
begin
  inherited Create;
  FAction := caNone;
  FBumpKind := bkBuild;
  FOverrides := TCliFileOverrides.Create;
end;

destructor TEngineRequest.Destroy;
begin
  FreeAndNil(FOverrides);
  inherited Destroy;
end;

{ TEngineResult }

constructor TEngineResult.Create;
begin
  inherited Create;
  FProcessedTargets := TStringList.Create;
  FUpdatedFiles := TStringList.Create;
  FErrors := TStringList.Create;
end;

destructor TEngineResult.Destroy;
begin
  FreeAndNil(FErrors);
  FreeAndNil(FUpdatedFiles);
  FreeAndNil(FProcessedTargets);
  inherited Destroy;
end;

{ TMemBarrier }

constructor TMemBarrier.Create;
begin
  inherited Create;
  FLock := TObject.Create;
end;

destructor TMemBarrier.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TMemBarrier.TryLock: Boolean;
begin
  Result := TMonitor.TryEnter(FLock);
end;

procedure TMemBarrier.Lock;
begin
  TMonitor.Enter(FLock);
end;

function TMemBarrier.Lock(ATimeOut: Cardinal): Boolean;
begin
  Result := TMonitor.Enter(FLock, ATimeOut);
end;

procedure TMemBarrier.Unlock;
begin
  TMonitor.Exit(FLock);
end;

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
    TFile.WriteAllText(AFilePath,
      AdjustLineBreaks(AContent, tlbsCRLF),
      LUtf8NoBom
    );
  finally
    LUtf8NoBom.Free;
  end;
end;

end.
