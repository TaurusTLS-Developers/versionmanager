# VersionManager — CLI & Engine Detailed Design (DDD)

**Parent Design:** [VersionManager_HLD.md](VersionManager_HLD.md)  
**Detailed Design:** [VersionManager_DDD.md](VersionManager_DDD.md)  
**Exit Criteria:** [Exit_Criteria.md](Exit_Criteria.md)  
**Project Tracker:** [Project_Tracker.md](Project_Tracker.md)  
**Status:** Approved (Gate 5 Step 1)

---

## 1. Purpose & Separation of Concerns

`VersionManager` enforces a strict boundary between the **control plane** (`VersionManager.Cli`) and **execution orchestration** (`VersionManager.Engine`):

- **`VersionManager.Cli` (CLI Front-End / Request Factory):**
  - Parses OS command-line arguments into a validated `TEngineRequest`.
  - Sanitizes path and free-form filter values and normalizes host paths before passing data inward.
  - Configures CLI-specific logging sinks (`TConsoleLogger`, optional `TFileLogger` via `TCompositeLogger`).
  - Calls `TVersionManagerFactory` (in `VersionManager.Engine`) to construct the default transformer registry and engine, executes `TVersionManagerEngine.Execute(Request)`, prints concise usage/error output, and maps outcomes to deterministic process exit codes.
  - Contains **zero** XML, INI parsing, glob scanning, version arithmetic, or target-generation logic. A future GUI front-end can reuse `VersionManager.Engine` directly without depending on `VersionManager.Cli`.
- **`VersionManager.Engine` (Shared Application Layer & Factory):**
  - Owns `TVersionManagerFactory` (`CreateDefaultRegistry`, `CreateEngine`) so any front-end (CLI or future GUI) only needs to build a `TEngineRequest` and supply its own `TCustomLogger` sink (e.g., console vs. memo/callback logger).
  - Accepts an initialized `TEngineRequest` and a `TCustomLogger`.
  - Coordinates `TConfigRepository`, `TVersionStore`, `TVersionIncludeWriter`, `TVersionCompatWriter`, `TSourceScanner`, and `TTransformerRegistry`.
  - Returns a caller-owned `TEngineResult` containing success status, exit code, resolved `TVersionInfo`, processed target names, updated output paths, and error descriptions.
  - Never calls `ParamStr`, `ParamCount`, `Writeln`, or `Halt`, enabling full DUnitX testing in isolation.

---

## 2. Command Synopsis & Subcommands

```text
versionmanager <command> [options]
```

| Subcommand | Aliases | `TCliAction` | Behavior |
| :--- | :--- | :--- | :--- |
| `generate` | *(none)* | `caGenerate` | Loads config and version, scans units/forms/resources per target, writes version include/compat outputs, and transforms matching targets. |
| `bump` | *(none)* | `caBump` | Increments version monotonically in `version.ini` (default: `bkBuild`; optional `--major` or `--minor`). Updates compat/include files unless `--dry-run`. Runs target generation too when `--generate` is specified. |
| `validate` | *(none)* | `caValidate` | Read-only check: validates master/target INIs, `version.ini`, template existence and size limits, transformer registration, and scanner resolution without writing any files. |
| `help` | `--help`, `-h`, `/?` | `caHelp` | Prints command synopsis, options, and exit codes to `stdout` and exits `0`. |
| `version` | `--version` | *(handled in CLI)* | Prints the tool version banner to `stdout` and exits `0` without touching `version.ini` or modifying `TCliAction`. *(Can be promoted to `caVersion` later if programmatic engine access is needed.)* |

**No arguments:** treated as `caHelp` returning exit code `0` (or `2` if preferred — default proposal is `caHelp` / exit code `0` for interactive discoverability).

---

## 3. Flags, Aliases, Value Formats & Defaults

### 3.1 Value Formats
- Long flags accept both `--flag value` and `--flag=value`.
- Short flags accept `-f value` (and `-f=value` for consistency).
- Unknown flags, missing values after value-taking flags, duplicate singleton flags, and unexpected positional arguments raise `ECliArgumentError` (exit code `2`).
- List flags may be repeated and/or comma-separated (`--target A,B --target C`); empty items after trimming are rejected or ignored (proposal: reject empty segments to catch typos such as `--target A,`).

### 3.2 Option Reference

| Long Flag | Short | Value | Applicable Commands | Default | Maps To |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `--workspace` | `-w` | `<dir>` | `generate`, `bump`, `validate` | Current working directory (`TDirectory.GetCurrentDirectory`) | `TEngineRequest.WorkspaceDir` |
| `--config` | `-c` | `<file>` | `generate`, `bump`, `validate` | `<workspace>/versionmanager.ini` | `TEngineRequest.ConfigPath` |
| `--target` | `-t` | `<name[,name...]>` | `generate`, `validate`, `bump --generate` | *(all targets)* | `Overrides.TargetFilter` |
| `--exclude-target` | `-x` | `<name[,name...]>` | `generate`, `validate`, `bump --generate` | *(none)* | `Overrides.ExcludeTargets` |
| `--include` | `-i` | `<glob[,glob...]>` | `generate`, `validate`, `bump --generate` | *(none)* | `Overrides.IncludeGlobs` |
| `--exclude` | `-e` | `<glob[,glob...]>` | `generate`, `validate`, `bump --generate` | *(none)* | `Overrides.ExcludeGlobs` |
| `--major` | *(none)* | *(flag)* | `bump` | `False` (`bkBuild`) | `BumpKind := bkMajor` |
| `--minor` | *(none)* | *(flag)* | `bump` | `False` (`bkBuild`) | `BumpKind := bkMinor` |
| `--generate` | *(none)* | *(flag)* | `bump` | `False` | `GenerateAfterBump := True` |
| `--dry-run` | `-n` | *(flag)* | `generate`, `bump` | `False` | `TEngineRequest.DryRun` |
| `--verbose` | `-v` | *(flag)* | all except `help`/`version` | `False` | `TEngineRequest.Verbose` |
| `--quiet` | `-q` | *(flag)* | all except `help`/`version` | `False` | `TEngineRequest.Quiet` |
| `--log-file` | `-l` | `<file>` | all except `help`/`version` | *(none)* | `TEngineRequest.LogFilePath` |
| `--help` | `-h` | *(flag)* | any | — | `Action := caHelp` |
| `--version` | *(none)* | *(flag)* | standalone | — | Tool version banner |

### 3.3 Mutual Exclusion & Scope Validation
- `--major` and `--minor` cannot be combined (`ECliArgumentError`).
- `--major`, `--minor`, and `--generate` are rejected outside the `bump` command (`ECliArgumentError`).
- `--verbose` and `--quiet` cannot be combined (`ECliArgumentError`).
- `--target`, `--exclude-target`, `--include`, and `--exclude` on `bump` without `--generate` raise `ECliArgumentError` (to avoid silently ignoring filter flags).

---

## 4. Input Sanitization & Validation Rules

> **Parser Choice (`TCliArgParser` vs. `FindCmdLineSwitch`):**  
> A small (~150-line) pure-RTL `TCliArgParser` accepting `TArray<string>` is used instead of `System.SysUtils.FindCmdLineSwitch`. `FindCmdLineSwitch` reads global `ParamStr`/`ParamCount` directly (hindering isolated DUnitX testing), silently ignores unknown flags, lacks subcommand/positional and repeated list-flag grammar (`--target A --target B`), and behaves inconsistently across Windows and POSIX (`/` switch prefix collides with POSIX paths).

1. **Keyword Matching (No Sanitizer Scan Needed):** Subcommands and flag names are matched strictly against a fixed ASCII keyword whitelist (`SameText`), so unexpected or control characters are rejected automatically without a separate sanitizer pass.
2. **Path Normalization & Validation:** `--workspace`, `--config`, and `--log-file` are normalized and validated via `TPathHelper.NormalizeHostPath` (accepting `/` and `\`, preserving spaces without mandatory quotes).
3. **Free-Form Filter Sanitization:** Target names and glob values (`--target`, `--exclude-target`, `--include`, `--exclude`) are sanitized via `TSanitizer.SanitizeText`, preventing control-character or Unicode BiDi injection into logs and matching logic.
4. **Relative `--config` Resolution:** If `--config` is relative, resolve it against `--workspace` (or current directory if `--workspace` is omitted) via `TPathHelper.ResolvePath`.
5. **Target & Glob Deduplication:** Target names are trimmed and validated non-empty; duplicate target entries are deduplicated case-insensitively (`SameText`).
6. **Command-Line Length:** Enforced by the host OS; no artificial truncation inside `TCliArgParser`.

---

## 5. Deterministic Exit Codes

| Exit Code | Constant Name | Condition / Exception |
| :---: | :--- | :--- |
| `0` | `ExitCodeSuccess` | Command succeeded (`caGenerate`, `caBump`, `caValidate`, `caHelp`, `version`). |
| `1` | `ExitCodeUnexpectedError` | Unhandled runtime or I/O exception not matched by a domain exception. |
| `2` | `ExitCodeCliArgumentError` | Invalid subcommand, unknown flag, missing/invalid value, or conflicting options (`ECliArgumentError`). |
| `3` | `ExitCodeConfigError` | Master or target INI missing, malformed, or invalid (`EConfigError`). |
| `4` | `ExitCodeVersionError` | `version.ini` missing, malformed, invalid timestamp, or `High(Word)` overflow (`EVersionFormatError`). |
| `5` | `ExitCodeScannerError` | Source scanning or glob resolution failure (`EScannerError`). |
| `6` | `ExitCodeTransformError` | XML template error or target artifact transformation failure (`EXmlTransformError`, `ETargetTransformError`). |

---

## 6. Class Design (`VersionManager.Cli` & `VersionManager.Engine`)

### 6.1 `VersionManager.Cli.pas`

```pascal
type
  /// <summary>Raised when command-line syntax, flags, or option combinations are invalid.</summary>
  ECliArgumentError = class(EVersionManagerError);

  /// <summary>Parses raw CLI arguments into a validated TEngineRequest without touching ParamStr.</summary>
  TCliArgParser = class
  public
    /// <summary>Parses AArgs and returns a caller-owned TEngineRequest, or sets AShowToolVersion=True.</summary>
    function Parse(const AArgs: TArray<string>;
      out AShowToolVersion: Boolean): TEngineRequest;
    /// <summary>Formats the full help/usage text.</summary>
    function BuildUsageText: string;
  end;

  /// <summary>Console application runner executing parsed CLI commands and mapping exit codes.</summary>
  TCliApplication = class
  private
    FParser: TCliArgParser;
    function CreateLogger(ARequest: TEngineRequest): TCustomLogger;
    function MapExceptionToExitCode(AException: Exception): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Executes the CLI for AArgs and returns a deterministic process exit code.</summary>
    function Run(const AArgs: TArray<string>): Integer;
  end;
```

**Logging Sink Configuration:**
- Default: `TConsoleLogger` with minimum level `llInfo` (`llDebug`/`llInfo` -> `stdout`, `llWarning`/`llError` -> `stderr`).
- `--verbose`: lowers minimum level to `llDebug`.
- `--quiet`: raises minimum level to `llWarning` (errors and warnings only).
- `--log-file <path>`: creates `TCompositeLogger` owning both `TConsoleLogger` and `TFileLogger` (UTF-8, ISO-8601 UTC timestamps; `TFileLogger` records `llDebug` or configured level).

**Program Entry (`Source/versionmanager.dpr`):**
- Collects `ParamStr(1)..ParamStr(ParamCount)` into `TArray<string>`.
- Instantiates `TCliApplication`, invokes `ExitCode := LApp.Run(LArgs)`, and frees `LApp` inside `try..finally`.

### 6.2 `VersionManager.Engine.pas`

```pascal
type
  /// <summary>Shared factory constructing default transformer registries and engine instances for any front-end (CLI or GUI).</summary>
  TVersionManagerFactory = class
  public
    /// <summary>Creates a TTransformerRegistry populated with all Delphi and Lazarus transformers.</summary>
    class function CreateDefaultRegistry: TTransformerRegistry; static;
    /// <summary>Creates a TVersionManagerEngine wired with ALogger and ARegistry (non-owning).</summary>
    class function CreateEngine(ALogger: TCustomLogger;
      ARegistry: TTransformerRegistry): TVersionManagerEngine; static;
  end;

  /// <summary>Coordinates configuration loading, versioning, scanning, and target transformation.</summary>
  TVersionManagerEngine = class
  private
    FLogger: TCustomLogger;
    FRegistry: TTransformerRegistry;
    function ExecuteValidate(ARequest: TEngineRequest; AResult: TEngineResult): Integer;
    function ExecuteBump(ARequest: TEngineRequest; AResult: TEngineResult): Integer;
    function ExecuteGenerate(ARequest: TEngineRequest; AResult: TEngineResult): Integer;
    procedure RunGenerationPipeline(ARequest: TEngineRequest;
      AMaster: TMasterConfig; ATargets: TTargetConfigMap;
      const AVersion: TVersionInfo; AResult: TEngineResult);
  public
    /// <summary>Creates an engine using non-owned logger and transformer registry instances.</summary>
    constructor Create(ALogger: TCustomLogger; ARegistry: TTransformerRegistry);
    /// <summary>Executes ARequest and returns a caller-owned TEngineResult.</summary>
    function Execute(ARequest: TEngineRequest): TEngineResult;
  end;
```

**Orchestration Flows:**
1. **`caValidate`:**
   - Load `TMasterConfig` (`TConfigRepository`) and `TTargetConfigMap` (applying target filters).
   - Load `TVersionInfo` (`TVersionStore`).
   - For each target: resolve transformer (`FRegistry.ResolveForTarget`), verify template file exists and obeys `MaxFileSizeBytes`, and execute `TSourceScanner.ResolveFiles`.
   - Write **no** files; return `ExitCodeSuccess` with `ProcessedTargets` populated.
2. **`caBump`:**
   - Load `TMasterConfig` and `TVersionInfo`.
   - Compute `LNewVersion := LOldVersion.BumpVersion(ARequest.BumpKind)`.
   - Unless `ARequest.DryRun`: save `version.ini` (`TVersionStore.Save`), emit `version.txt` if `VersionCompatFile` is set (`TVersionCompatWriter.Write`), and emit version `.inc` if `VersionIncludeFile` and `VersionIncludeTemplate` are set (`TVersionIncludeWriter.Write`).
   - If `ARequest.GenerateAfterBump`: run `RunGenerationPipeline` using `LNewVersion`.
   - Return `ExitCodeSuccess` with `Result.Version := LNewVersion`.
3. **`caGenerate`:**
   - Load `TMasterConfig`, `TTargetConfigMap` (applying target filters), and `TVersionInfo`.
   - Unless `ARequest.DryRun`: emit `version.txt` (if configured) and version `.inc` (if configured).
   - Run `RunGenerationPipeline`: scan each target via `TSourceScanner`, resolve transformer via `FRegistry.ResolveForTarget`, build `TTransformContext`, call `LTransformer.Transform(LContext)`, record target name and resolved output path.
   - Return `ExitCodeSuccess` (or map domain exception to its exit code).

---

## 7. Example Invocations

```text
# Generate all targets in CI from an external consumer repo
versionmanager generate --workspace . --config config/versionmanager.ini

# Generate only specific Delphi targets with extra exclusion glob (dry run)
versionmanager generate -w ..\TaurusTLS -c config/versionmanager.ini -t TaurusTLS_RT,TaurusTLS_DT -e "Source/Experimental/*.pas" --dry-run --verbose

# Bump build number and regenerate all targets in one step
versionmanager bump --workspace . --config config/versionmanager.ini --generate

# Bump minor version without touching generated project files yet
versionmanager bump --minor --workspace . --config config/versionmanager.ini

# Validate configs, templates, and source scanning in CI without writing files
versionmanager validate --workspace . --config config/versionmanager.ini --log-file Temp/validate.log
```

---

## 8. Testability & Gate 5 Verification Plan

1. **`Tests/VersionManager.Tests.Engine.pas` (DUnitX 2.0.1):**
   - `caValidate` succeeds on valid fixture without writing outputs.
   - `caBump` increments `Build` / `Minor` / `Major`, updates `version.ini`, emits read-only `version.txt` + `.inc`, respects `--dry-run`, and chains generation when `GenerateAfterBump = True`.
   - `caGenerate` filters targets (`TargetFilter` / `ExcludeTargets`), applies CLI glob overrides, writes `.dproj` / `.dpk` / `.dspec` / `.lpk` / `.lpi` outputs, and maps domain exceptions to expected exit codes.
2. **`Tests/VersionManager.Tests.Cli.pas` (DUnitX 2.0.1):**
   - Parsing all subcommands, long/short flags, `--flag=value` syntax, defaults, and repeatable/comma-separated lists.
   - Rejecting unknown flags, missing values, invalid option combinations (`--major --minor`, `--verbose --quiet`, `--major` on `generate`, `--target` on `bump` without `--generate`), and control characters.
   - Exit-code mapping verification via `TCliApplication.Run` using an isolated temp workspace.
3. **End-to-End Verification (External Fixture `..\TaurusTLS`, Output Strictly to `Temp\`):**
   - Run compiled `Temp\Bin\Win32\versionmanager.exe` (and `Win64`) generating real Delphi and Lazarus targets into `Temp\E2E\`.
   - Verify generated Delphi packages with `dcc32` / `dcc64` and generated Lazarus `.lpk` / `.lpi` targets with `C:\fpcupdeluxe\lazarus\lazbuild.exe`.
   - Confirm zero modifications to `..\TaurusTLS`.
