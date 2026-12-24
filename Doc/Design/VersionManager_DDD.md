# VersionManager Detailed Design Document (DDD)

**Status:** Living Document (Adjusted Step-by-Step During Implementation)  
**Parent Architecture:** [VersionManager_HLD.md](VersionManager_HLD.md)  
**Exit Criteria:** [Exit_Criteria.md](Exit_Criteria.md)  
**Tracking:** [Project_Tracker.md](Project_Tracker.md)  

> **Note:** Unit boundaries, class signatures, and schemas in this document represent the **proposed** starting design and will be refined step-by-step during implementation as each gate progresses.

---

## 1. Proposed Unit Layout (`VersionManager.*` — 11 Units)

All source files reside under `Source/` using exact PascalCase dotted filenames:

| # | Proposed Unit / File | Responsibility |
| :--- | :--- | :--- |
| 1 | `VersionManager.Types.pas` | Enums (`TLogLevel`, `TTargetKind`, `TToolchainKind`, `TPackageType`, `TBumpKind`, `TCliAction`), `TVersionInfo` (with `Create`, `CreateUTC`, `SetVersion`, `SetVersionMajor`, `SetVersionMinor`, `BumpVersion`, `FormatUtcIso8601`), `DefaultMaxTextFileBytes` (16 MiB), stateless `record` helpers (`TSanitizer`, `TPathHelper` including `EnsureParentDirectory`, `TFileHelper` with `WriteUtf8NoBom`), config/scan/engine DTOs (`TMasterConfig`, `TTargetConfig`, `TCompilerConditionConfig`, `TUnitFileEntry`, `TResolvedTargetFiles`, `TCliFileOverrides`, `TTransformContext`, `TEngineRequest`, `TEngineResult`), named generic collection aliases (`TCompilerConditionList`, `TTargetConfigMap`, `TUnitFileEntryList`), `TMemBarrier`, and domain exceptions (`EVersionManagerError`, `EConfigError`, `EXmlTransformError`, `EVersionFormatError`, `EScannerError`, `ETargetTransformError`). |
| 2 | `VersionManager.Logging.pas` | `TCustomLogger` abstract base class and concrete sinks (`TConsoleLogger`, `TFileLogger`, `TCompositeLogger`, `TNullLogger`). |
| 3 | `VersionManager.Config.pas` | Stateful `TConfigRepository` (`Create(AMaxFileSizeBytes)`, `LoadMasterConfig`, `LoadTargetConfig`, `LoadTargetConfigs`) loading `versionmanager.ini` and `targets/*.ini` via `TMemIniFile` (UTF-8), reusing `TSanitizer` and `TPathHelper` from `VersionManager.Types`. |
| 4 | `VersionManager.Version.pas` | Stateful `TVersionStore` (`Create(AFilePath, AMaxFileSizeBytes)`, `Load`, `Save`), `TVersionIncludeWriter` (`Create(ATemplatePath, AMaxFileSizeBytes)`, `Write`), and `TVersionCompatWriter` (`Create(AFilePath)`, `Write`), reusing `TVersionInfo.FormatUtcIso8601`, `TSanitizer`, `TPathHelper`, and `TFileHelper` from `VersionManager.Types`. |
| 5 | `VersionManager.Scanner.pas` | Stateful `TGlobMatcher` (pre-compiled segment-aware `*`/`?`/`**` glob pattern), `TGlobMatcherList`, `TGlobFilter` (owned include/exclude matchers), and stateful `TSourceScanner` (`Create(AMaster)`, cached workspace file index with `Refresh`, `ResolveFiles(ATarget, ACliOverrides)` pruning `ExcludedDirs`, pairing forms, detecting designtime `Register` procedures, and separating `Delphi.*`/`Lazarus.*` resources). |
| 6 | `VersionManager.Xml.pas` | `TXmlNodeList`, stateful `TXmlDocumentIO` (`public class constructor Create` setting `DefaultDOMVendor := sOmniXmlVendor`, `Create(AMaxFileSizeBytes, APrettyPrint)`, `LoadFromFile`, `LoadFromString`, `FormatXml`, `SaveToFile` via `TFileHelper`), and stateless `record` helpers `TXmlNodeQuery` (read-only path/attribute/tag lookups) and `TXmlNodeEditor` (in-place DOM mutations) operating directly on `Xml.XMLIntf.IXMLDocument` / `IXMLNode`. |
| 7 | `VersionManager.Targets.pas` | `TCustomTargetTransformer` abstract base class, `TXmlTargetTransformerBase`, and `TTransformerRegistry` owning registered transformers. |
| 8 | `VersionManager.Targets.Delphi.pas` | Concrete Delphi-toolchain transformers: `TDprojTransformer`, `TGroupProjTransformer`, `TDpkTransformer`, `TDspecTransformer`. |
| 9 | `VersionManager.Targets.Lazarus.pas` | Concrete Lazarus-toolchain transformers: `TLpkTransformer`, `TLpiTransformer`. |
| 10 | `VersionManager.Engine.pas` | `TVersionManagerEngine` orchestrating version bump, include/compat output, scanning, and target transformations. |
| 11 | `VersionManager.Cli.pas` | CLI argument parsing (`TCliCommand`), composition root / bootstrap wiring, and console runner invoking `TVersionManagerEngine` (CLI details will be finalized prior to CLI implementation). |

---

## 2. Detailed Domain Model & Ownership Rules

Abstract base classes (`TCustom*`) are used only at the two genuine polymorphic boundaries (`TCustomLogger` and `TCustomTargetTransformer`). Single-implementation domain services (`TConfigRepository`, `TVersionStore`, `TVersionIncludeWriter`, `TVersionCompatWriter`, `TSourceScanner`) and the XML classes (`TXmlDocumentIO`, `TXmlNodeQuery`, `TXmlNodeEditor`) use concrete classes and standard Delphi RTL types/interfaces (`IXMLDocument`, `IXMLNode`, `TDirectory`, `TPath`, `TFile`, `MatchesMask`, `TMemIniFile`) directly; monotonic version mutation (`BumpVersion`, `SetVersion*`) lives cohesively on `TVersionInfo`. Named generic aliases (`TCompilerConditionList`, `TTargetConfigMap`, `TUnitFileEntryList`) replace inline generic parameter instantiations.

### 2.1 Ownership Rules

1. **CLI / Bootstrap Composition Root Ownership:** `VersionManager.Cli` instantiates the selected `TCustomLogger`, `TConfigRepository`, `TVersionStore`, `TVersionIncludeWriter`, `TVersionCompatWriter`, `TSourceScanner`, `TTransformerRegistry`, and `TVersionManagerEngine`, and owns their lifetimes in deterministic reverse order (or passes ownership to `TVersionManagerEngine` via `AOwnsServices = True`).
2. **DTO Container Ownership:** Collection properties in `VersionManager.Types` use named `TObjectList<T>` / `TObjectDictionary<string, T>` aliases (`OwnsObjects = True` / `[doOwnsValues]`, e.g., `TTargetConfigMap`, `TCompilerConditionList`, `TUnitFileEntryList`) so child DTOs (`TUnitFileEntry`, `TTargetConfig`, `TResolvedTargetFiles`) have a single unambiguous owner. `TTargetConfigMap` enforces unique target names (case-insensitively via `TIStringComparer.Ordinal`), while `TVersionManagerEngine` sorts keys ordinally before iteration.
3. **XML DOM Ownership:** Transformers load and mutate project files directly via `Xml.XMLIntf.IXMLDocument` and `IXMLNode` interfaces returned by `TXmlDocumentIO` / `TXmlNodeQuery` / `TXmlNodeEditor` (using `OmniXMLDom`), whose lifetimes are managed natively by Delphi's interface reference counting.

### 2.2 Proposed Class Diagram

```mermaid
classDiagram
    class TCustomLogger {
        <<abstract>>
        +Log(ALevel: TLogLevel; AMsg: string)*
        +Debug(AMsg: string)
        +Info(AMsg: string)
        +Warn(AMsg: string)
        +Error(AMsg: string)
    }
    class TConsoleLogger
    class TFileLogger
    class TCompositeLogger
    class TNullLogger
    TCustomLogger <|-- TConsoleLogger
    TCustomLogger <|-- TFileLogger
    TCustomLogger <|-- TCompositeLogger
    TCustomLogger <|-- TNullLogger

    class TConfigRepository {
        +Create(AMaxFileSizeBytes: Int64)
        +LoadMasterConfig(APath: string; AWorkspaceOverride: string): TMasterConfig
        +LoadTargetConfig(APath: string): TTargetConfig
        +LoadTargetConfigs(AConfigDir: string; ATargetFilter: TStrings): TTargetConfigMap
    }
    class TVersionStore {
        +Create(AFilePath: string; AMaxFileSizeBytes: Int64)
        +Load(): TVersionInfo
        +Save(AVersion: TVersionInfo)
    }
    class TVersionIncludeWriter {
        +Create(ATemplatePath: string; AMaxFileSizeBytes: Int64)
        +Write(AOutputPath: string; AVersion: TVersionInfo)
    }
    class TVersionCompatWriter {
        +Create(AFilePath: string)
        +Write(AVersion: TVersionInfo)
    }
    class TGlobMatcher {
        +Create(APattern: string)
        +IsMatch(ARelativePath: string): Boolean
    }
    class TGlobFilter {
        +AddIncludes(APatterns: TStrings)
        +AddExcludes(APatterns: TStrings)
        +IsExcluded(ARelativePath: string): Boolean
        +IsMatch(ARelativePath: string): Boolean
    }
    class TSourceScanner {
        +Create(AMaster: TMasterConfig)
        +Refresh()
        +ResolveFiles(ATarget: TTargetConfig; ACliOverrides: TCliFileOverrides): TResolvedTargetFiles
    }
    class TXmlDocumentIO {
        +Create(AMaxFileSizeBytes: Int64; APrettyPrint: Boolean)
        +LoadFromFile(APath: string): IXMLDocument
        +LoadFromString(AXml: string; ASourcePath: string): IXMLDocument
        +FormatXml(ADoc: IXMLDocument): string
        +SaveToFile(ADoc: IXMLDocument; APath: string)
    }
    class TXmlNodeQuery {
        <<record>>
        +FindByPath(ARoot: IXMLNode; AXmlPath: string): IXMLNode$
        +FindByAttribute(ARoot: IXMLNode; ATagName, AAttrName, AAttrVal: string): IXMLNode$
        +FindAllByTag(ARoot: IXMLNode; ATagName: string): TXmlNodeList$
        +GetAttribute(ANode: IXMLNode; AAttrName: string): string$
    }
    class TXmlNodeEditor {
        <<record>>
        +EnsurePath(ARoot: IXMLNode; AXmlPath: string): IXMLNode$
        +SetAttribute(ANode: IXMLNode; AAttrName, AValue: string)$
        +RemoveChildElements(AParent: IXMLNode; ATagName: string)$
    }

    class TCustomTargetTransformer {
        <<abstract>>
        +GetKind(): TTargetKind*
        +CanHandle(ATarget: TTargetConfig): Boolean*
        +Transform(AContext: TTransformContext)*
    }
    class TXmlTargetTransformerBase
    class TDprojTransformer
    class TGroupProjTransformer
    class TDpkTransformer
    class TDspecTransformer
    class TLpkTransformer
    class TLpiTransformer

    TCustomTargetTransformer <|-- TXmlTargetTransformerBase
    TCustomTargetTransformer <|-- TDpkTransformer
    TCustomTargetTransformer <|-- TDspecTransformer
    TXmlTargetTransformerBase <|-- TDprojTransformer
    TXmlTargetTransformerBase <|-- TGroupProjTransformer
    TXmlTargetTransformerBase <|-- TLpkTransformer
    TXmlTargetTransformerBase <|-- TLpiTransformer

    class TTransformerRegistry {
        -FMap: TObjectDictionary~TTargetKind, TObjectList~TCustomTargetTransformer~~
        +RegisterTransformer(ATransformer: TCustomTargetTransformer)
        +ResolveForTarget(ATarget: TTargetConfig): TCustomTargetTransformer
    }
    class TVersionManagerEngine {
        +Execute(ARequest: TEngineRequest): TEngineResult
    }

    TTransformerRegistry o-- TCustomTargetTransformer
    TXmlTargetTransformerBase ..> TXmlDocumentIO
    TXmlTargetTransformerBase ..> TXmlNodeQuery
    TXmlTargetTransformerBase ..> TXmlNodeEditor
    TVersionManagerEngine --> TCustomLogger
    TVersionManagerEngine --> TConfigRepository
    TVersionManagerEngine --> TVersionStore
    TVersionManagerEngine --> TVersionIncludeWriter
    TVersionManagerEngine --> TVersionCompatWriter
    TVersionManagerEngine --> TSourceScanner
    TVersionManagerEngine --> TTransformerRegistry
```

---

## 3. Delphi RTL Mapping

| Capability | Delphi Implementation |
| :--- | :--- |
| **Directory & File I/O** | `System.IOUtils` (`TDirectory`, `TPath`, `TFile`, `TEncoding.UTF8`) called directly |
| **Glob & Path Matching** | `System.Masks.MatchesMask` inside `TDirectory.TFilterPredicate` (case-insensitive on Windows & POSIX) |
| **XML DOM Engine** | `Xml.XMLIntf.IXMLDocument` / `IXMLNode` + `Xml.omnixmldom` (`DefaultDOMVendor := sOmniXmlVendor`, pure Pascal) via `TXmlDocumentIO`, `TXmlNodeQuery`, and `TXmlNodeEditor` |
| **INI Configuration** | `System.IniFiles.TMemIniFile` (`TEncoding.UTF8`) |
| **ISO-8601 UTC Dates** | `System.DateUtils.DateToISO8601(..., True)` |
| **Generic Collections** | `System.Generics.Collections` |
| **CLI Host** | `VersionManager.Cli` (`System.SysUtils`) |

---

## 4. Configuration, Version & Scanner Schemas

### 4.1 Master Configuration (`versionmanager.ini`)

```ini
[Repository]
VersionFile=version.ini
VersionCompatFile=version.txt
VersionIncludeFile=Source/Product_Vers.inc
VersionIncludeTemplate=templates/Product_Vers.inc.template
TemplatesDir=templates
TargetsConfigDir=targets

[Scanner]
ExcludedDirs=.git;.svn;__history;__recovery;Temp;backup;lib;bin;DCU;dcu
```

- Paths use `/` by convention; `NormalizeHostPath` accepts both `/` and `\` (including mixed paths) and normalizes to `TPath.DirectorySeparatorChar`.
- `TMemIniFile` natively preserves spaces in paths without mandatory quotes.
- `VersionCompatFile` is optional; when set, `TVersionCompatWriter` emits read-only `version.txt`.

### 4.2 Unified Per-Target INI Schema (`targets/*.ini`)

```ini
[Target]
Name=MyPackage_RT
Kind=dproj                ; dproj | groupproj | dpk | lpk | lpi | dspec
Template=templates/MyPackage_RT.dproj.template
Output=Packages/Delphi/MyPackage_RT.dproj
PackageType=RunTime       ; RunTime | Designtime | Application
LibSuffix=auto            ; omitted = no suffix | auto | explicit version (e.g. 230)

[Units]
Include=Source/*.pas;Source/Core/*.pas
Exclude=Source/Design/*.pas
AutoDetectForms=true

[Forms]
; Explicit form files (for forms whose base name differs from their unit)
Include=
Exclude=

[Resources]
; Toolchain-separated resource globs to prevent Delphi .dcr vs Lazarus .lrs collisions
Delphi.Include=Source/Design/*.dcr
Delphi.Exclude=
Lazarus.Include=Source/Design/*.lrs
Lazarus.Exclude=

[Dependencies]
; Package dependencies or required Lazarus packages
Items=rtl;inet

[Group]
; For Kind=groupproj: ordered member target names with optional Member(Dep1,Dep2) syntax
Members=

[Compiler.Common]
Defines=PROJECT_DEFINE
SearchPaths=Source;Source/Core

[Compiler.Debug]
Defines=DEBUG

[Compiler.Release]
Defines=RELEASE
```

### 4.3 Source Scanner Resolution (`TSourceScanner`)

1. Walks configured search roots via `System.IOUtils.TDirectory.GetFiles` while pruning directories matching `TMasterConfig.ExcludedDirs` (case-insensitively).
2. Evaluates `.pas` glob patterns case-insensitively via `System.Masks.MatchesMask` inside a `TDirectory.TFilterPredicate`, preserving exact on-disk filename casing.
3. Pairs matching `.dfm` / `.fmx` (Delphi) or `.lfm` (Lazarus) form files when `AutoDetectForms=true`, and merges explicit `[Forms]` entries.
4. Evaluates `Delphi.*` vs `Lazarus.*` resource masks independently based on `TToolchainKind`, sorting all resolved lists ordinally (`TStringComparer.Ordinal`).

### 4.4 Version Source (`version.ini`) & Read-Only Compatibility Output (`version.txt`)

`version.ini` (`TVersionStore`, where `LastChange` records the UTC ISO-8601 timestamp of the last version change/bump):
```ini
[Version]
Product=TaurusTLS
Major=1
Minor=1
Release=0
Build=61
LastChange=2026-12-03T18:23:43Z
```

`version.txt` (`TVersionCompatWriter`, read-only attribute managed via `System.IOUtils.TFile` / `System.SysUtils`):
```text
# Auto-generated file, do not edit
TaurusTLS: 1.1.0.61
2026-12-03T18:23:43Z
```

`TVersionInfo` methods (replacing a separate `TVersionBumpPolicy` class):
- `constructor Create(Product, Major, Minor, Release, Build, LastChangeLocal = 0)` — defaults `LastChangeUtc` to current UTC or converts a local `TDateTime` via `TTimeZone.Local.ToUniversalTime`.
- `class function CreateUTC(Product, Major, Minor, Release, Build, LastChangeUtc = 0)` — preserves an explicit UTC timestamp (or defaults `<= 0` to current UTC).
- `SetVersion(Major, Minor, Release, LastChangeUtc = 0)` / `SetVersionMajor(Major, LastChangeUtc = 0)` / `SetVersionMinor(Minor, LastChangeUtc = 0)` — value-returning updaters.
- `BumpVersion(BumpKind = bkBuild, LastChangeUtc = 0)` — increments `Build`; overflowing `High(Word)` (`65535`) wraps `Build := 0` and increments `Release`. `bkMajor` increments `Major` and resets `Minor := 0` while advancing `Release.Build` monotonically; `bkMinor` increments `Minor` while advancing `Release.Build` monotonically.

### 4.5 Input Sanitization & Bounded File Reading

1. **Bounded File Reads (`DefaultMaxTextFileBytes = 16 MiB`):** Before loading any INI config, template, `.dpk`, `.dspec`, or parsed source file into memory, check file size via `TFile.GetSize` (or stream `Size`); reject or skip files exceeding `TMasterConfig.MaxFileSizeBytes` (default `DefaultMaxTextFileBytes = 16 * 1024 * 1024`) with a clear `EConfigError` / `EScannerError` instead of attempting unbounded allocation.
2. **CLI Arguments:** Strip/reject ASCII control characters (`#0..#31`), trim inputs, validate command/enum flags strictly, and reject invalid path characters (`TPath.HasValidPathChars`) or unintended traversal outside workspace boundaries (command-line length remains enforced by the OS).
3. **INI Files:** Reject control characters, validate non-empty required keys, parse version numbers strictly in `0..High(Word)` (`TryStrToInt`), validate ISO-8601 `LastChange` strictly, and validate path/glob/define values.
4. **Parsed Source & Templates:** Reject null bytes/binary payloads, validate Pascal identifiers (`IsValidIdent`) before emitting `.dpk` `contains` or XML entries, and serialize XML/JSON strictly via `IXMLDocument` / `System.JSON`.

---

## 5. Target Transformation Pipelines & CLI Specification

### 5.1 Target Transformers

| Target Kind | Transformer Class | Mechanism | Notes |
| :--- | :--- | :--- | :--- |
| `.dproj` | `TDprojTransformer` | Live XML DOM (`IXMLDocument` + `TXmlDocumentIO` / `TXmlNodeQuery` / `TXmlNodeEditor`) | Updates `<VerInfo_*>`, `<VerInfo_Keys>`, `<DllSuffix>` (`LibSuffix` omitted removes it, `auto` sets `$(Auto)`, explicit version sets that value), `<DCCReference>` Pascal units and optional `*.dcp` dependencies (`[Dependencies]`), merges macro-safe `[Compiler.*]` paths/defines (preserving `$(INDY)` etc.), and syncs project identity when output basename differs from template. |
| `.groupproj` | `TGroupProjTransformer` | Live XML DOM (`IXMLDocument` + `TXmlDocumentIO` / `TXmlNodeQuery` / `TXmlNodeEditor`) | Preserves template XML when `[Group] Members` is empty; otherwise rebuilds `<ItemGroup>` `<Projects>` and MSBuild `<Target>` blocks from catalog-resolved member `.dproj` targets. Engine auto-includes member and paired `.dpk` targets when a group is selected. |
| `.dpk` | `TDpkTransformer` | Structured section writer | Directly updates `{$LIBSUFFIX ...}` (`LibSuffix` omitted removes it, `auto` sets `{$LIBSUFFIX AUTO}`, explicit version sets `{$LIBSUFFIX '<version>'}`), `contains` unit list, resource directives, optional `package <Name>;` rename when output basename differs, and optional `requires` block when `[Dependencies]` is non-empty (no `{$IFDEF}` required in `.dpk`). |
| `.lpk` | `TLpkTransformer` | Live XML DOM (`IXMLDocument` + `TXmlDocumentIO` / `TXmlNodeQuery` / `TXmlNodeEditor`) | Updates `<Package><Version>`, injects `<Files>` (units, forms, `.lrs` resources, `HasRegisterProc`), and `<RequiredPkgs>`. Empirical `Temp/laz_exp/` verification confirmed `lazbuild` auto-generates `<package>.pas` from `.lpk`. |
| `.lpi` | `TLpiTransformer` | Live XML DOM (`IXMLDocument` + `TXmlDocumentIO` / `TXmlNodeQuery` / `TXmlNodeEditor`) | Updates `<VersionInfo>`, `<Units>`, `<RequiredPackages>`, and `<CompilerOptions>` defines/search paths. |
| `.dspec` | `TDspecTransformer` | Structured JSON/metadata updater | Updates package `version` and `files` / `projects` metadata cleanly. |

### 5.2 Planned CLI Invocation & Logging Sinks *(CLI LLD Pending)*

- **Commands:**
  - `versionmanager generate --workspace <repo_root> --config <path/to/versionmanager.ini> [--target <name1,name2>] [--exclude-target <name>] [--include <glob>] [--exclude <glob>] [--dry-run] [--verbose]`
  - `versionmanager bump [--major | --minor] [--workspace <repo_root>] [--config <path/to/versionmanager.ini>] [--generate]`
  - `versionmanager validate --workspace <repo_root> --config <path/to/versionmanager.ini>`
- **Logging (`TCustomLogger`):** `TConsoleLogger` (`stdout` for `llDebug`/`llInfo`, `stderr` for `llWarning`/`llError`), `TFileLogger` / `TCompositeLogger` (`--log-file <path>` with ISO-8601 UTC timestamps), and `TNullLogger` for unit tests.
- Detailed flags, aliases, and exit codes will be finalized in `VersionManager_CLI_DDD.md` before CLI implementation.
