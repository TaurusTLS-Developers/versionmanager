# VersionManager High-Level Design (HLD)

**Status:** Approved  
**Scope:** Standalone Delphi Build Artifact & Version Generator  
**Target Host Platforms:** Windows (Primary), Linux (Primary), macOS (Optional)  

---

## 1. Scope, Strict Requirements & Architectural Principles

`VersionManager` is a standalone, project-agnostic CLI and engine tool that replaces brittle string-replacement generation of Delphi and Lazarus project/package files with configuration-driven XML DOM transformations and structured metadata generation.

This tool has **zero direct dependencies** on any specific consumer repository (such as `TaurusTLS`). In production, the `versionmanager` executable operates on configuration files (`versionmanager.ini`, `targets/*.ini`), templates, and `version.ini` supplied by the consuming repository via `--config` / `--workspace`. During local development and testing of `versionmanager`, `..\TaurusTLS` is used strictly as an external test fixture.

### Core Technical Requirements

- **Compiler:** Delphi (`Win32`, `Win64`, `Linux64`, `OSX64`, `OSXARM64`) — `VersionManager` itself is compiled solely with Delphi.
- **Generates:**
  - Delphi targets: `.dproj`, `.groupproj`, `.dpk`, `.dspec`
  - Lazarus targets: `.lpk`, `.lpi`
  - Version artifacts: version include file (`.inc`) and optional read-only compatibility `version.txt`
- **Uses:** Standard Delphi RTL and built-in framework interfaces directly — `System.IOUtils`, `System.Masks`, `System.IniFiles.TMemIniFile`, `System.DateUtils`, `System.Generics.Collections`, and `Xml.XMLIntf.IXMLDocument` / `IXMLNode` backed by pure-Pascal `Xml.omnixmldom`.

### Architectural Principles

1. **Pure-Delphi OOP & Minimal Polymorphism:**
   - Cohesive classes with single responsibilities, constructor-based Dependency Injection (DI), and zero global mutable state.
   - Standard Delphi interfaces (`IXMLDocument`, `IXMLNode`) and RTL classes (`TDirectory`, `TPath`, `TFile`, `MatchesMask`, `TMemIniFile`, `TObjectList<T>`) are used directly without inventing custom `I*` abstraction interfaces or unnecessary wrapper layers.
   - Abstract base classes (`TCustom*`) are limited strictly to the two genuine polymorphic extension points: `TCustomLogger` and `TCustomTargetTransformer`.
2. **Single-Level Dotted Namespace (`VersionManager.*` — Proposed Structure):**
   - Modules are grouped under a compact `VersionManager.*` namespace.
   - The specific unit breakdown is a **proposal** documented in [VersionManager_DDD.md](VersionManager_DDD.md); actual unit boundaries may be adjusted step-by-step during implementation.
   - Every `.pas` filename matches its declared `unit` identifier in exact PascalCase for case-sensitive Linux builds.
3. **Server & Desktop Multi-Platform Support (Windows & Linux Primary, macOS Optional):**
   - Zero Windows-only APIs (`Winapi.*`, registry, COM `MSXML`); pure-Pascal `OmniXMLDom` ensures identical XML behavior across Windows, Linux, and macOS.
4. **Strict Separation of Control Plane and Engine:**
   - CLI argument parsing, exit codes, and console wiring are isolated from the domain engine, allowing independent unit and integration testing.

---

## 2. High-Level System Architecture

Dependencies point strictly inward toward shared domain types and logging. Concrete services and target transformers invoke Delphi RTL and `IXMLDocument` directly.

```mermaid
flowchart TD
    CLI["CLI Control Plane & Bootstrap"] --> Engine["Domain Engine"]
    Engine --> Config["Configuration & Path Normalization"]
    Engine --> Version["Version Store, Bump Policy & Writers"]
    Engine --> Scanner["Configurable Source Scanner"]
    Engine --> Registry["Target Transformer Registry"]
    Registry --> DelphiTargets["Delphi Targets (.dproj, .groupproj, .dpk, .dspec)"]
    Registry --> LazarusTargets["Lazarus Targets (.lpk, .lpi)"]
    DelphiTargets --> Xml["IXMLDocument / IXMLNode (OmniXMLDom)"]
    LazarusTargets --> Xml
    Config --> RTL["Delphi RTL (System.IOUtils, System.Masks, TMemIniFile, DateUtils)"]
    Version --> RTL
    Scanner --> RTL
```

---

## 3. Cross-Platform Portability & Path Rules

1. **Sequential Execution (v1) & Thread Readiness:**
   - Target transformations execute sequentially in deterministic order in v1; all `TCustomTargetTransformer` implementations remain stateless per `Transform` call so parallel execution via `System.Threading` can be added later without refactoring.
2. **INI Path Convention & Runtime Normalization:**
   - Repository INI files standardize on forward slashes (`/`), while runtime path normalization accepts **both `/` and `\`** (including mixed paths) and converts to `TPath.DirectorySeparatorChar` before disk access.
   - Because `TMemIniFile` natively preserves spaces in values, paths with spaces do not require mandatory quoting.
3. **Host OS Paths vs. Target IDE Separators:**
   - Regardless of the host OS running `VersionManager`, generated project files use the target toolchain's canonical separator: `\` for Delphi targets (`.dproj`, `.groupproj`, `.dpk`, `.dspec`) and `/` for Lazarus targets (`.lpk`, `.lpi`).
4. **Case-Insensitive Matching with Exact Casing Preservation:**
   - File glob matching runs case-insensitively (`System.Masks.MatchesMask`) across all host platforms, while matched filenames preserve their exact on-disk casing when written into generated targets.
5. **UTF-8 Consistency:**
   - All configuration, version, include, and XML outputs use UTF-8 (`TEncoding.UTF8`) cleanly without unexpected BOM drift.

---

## 4. Configuration, Versioning & Transformation Strategy

1. **Configuration-Driven Discovery:**
   - Master `versionmanager.ini` defines repository paths (`version.ini`, optional `version.txt` compatibility path, version `.inc` path/template, templates/targets directories) and `[Scanner] ExcludedDirs` (zero hardcoded exclusion lists in code).
   - Both package and application targets share a unified `targets/*.ini` schema (`[Target]`, `[Units]`, `[Forms]`, `[Resources]` split by `Delphi.*` vs `Lazarus.*`, `[Dependencies]`, `[Compiler.*]`).
2. **Versioning Policy & Compatibility Output:**
   - `version.ini` is the authoritative version source with UTC ISO-8601 timestamps.
   - Optional `version.txt` is emitted as a read-only compatibility artifact with a top comment (`# Auto-generated file, do not edit`), version line, and ISO-8601 UTC timestamp.
   - Version bumps advance `Release.Build` monotonically (`Build` wraps at `High(Word)` / `65535` into `Inc(Release)`), independently of `--major` or `--minor` increments.
3. **XML DOM Anchor Transformation & Toolchain Rules:**
   - `.dproj`, `.groupproj`, `.lpk`, and `.lpi` files are generated from valid XML templates containing all multi-platform build configurations and anchor nodes, mutated via `IXMLDocument` / `IXMLNode` (`OmniXMLDom`).
   - Delphi `.dpk` updates its direct `contains` unit list; `.dspec` updates package metadata directly.
   - Empirical `lazbuild` verification confirmed Lazarus auto-generates `<package>.pas` from `.lpk` for both RunTime and Designtime (`HasRegisterProc`) packages, eliminating separate `.pas-template` files.

---

## 5. Control Plane, Error Handling, Logging & Consistent Output

- **Control Plane (`CLI`):** Parses OS arguments (`generate`, `bump`, `validate`), constructs dependencies, invokes the engine, and returns deterministic exit codes (`0` success, non-zero error). Full CLI flag specifications will be reviewed in `VersionManager_CLI_LLD.md` before CLI implementation.
- **Typed Domain Exceptions:** Structured exceptions carry context (config/file path, target name, XML node path) cleanly to the CLI boundary.
- **Logging Architecture *(Not Yet Implemented — Scheduled After Design Sign-Off)*:** Abstract `TCustomLogger` supports severity levels (`llDebug`, `llInfo`, `llWarning`, `llError`) backed by console (`stdout`/`stderr`), optional file/composite logging (`--log-file <path>` with ISO-8601 UTC timestamps), and a no-op test logger.
- **Consistent, Repeatable Output:** All discovered units, forms, and resources are sorted in a fixed alphabetical order (using ordinal string comparison). Generated files keep each file's exact name as stored on disk while using the path separator expected by the target IDE, so running the tool on Windows, Linux, or macOS produces identical output with no unnecessary diffs.

### Input Sanitization & Bounded File Reading

All external inputs must be validated and sanitized before use:
- **CLI Arguments:** Reject control characters (`#0..#31`), trim inputs, validate option names and enum values strictly, and reject invalid path characters or unintended traversal outside workspace boundaries (command-line length remains governed by the host OS).
- **INI Files (`versionmanager.ini`, `targets/*.ini`, `version.ini`):** Reject control characters, validate required keys and integer ranges (`0..High(Word)`), parse ISO-8601 `LastChange` strictly, and validate path/glob/define strings.
- **Parsed Source & Template Files:** Enforce a configurable maximum file size limit (default `16 MiB`) before loading text into memory—rejecting or skipping abnormally large files—reject null/binary payloads, validate Pascal unit identifiers before injection, and serialize XML/JSON strictly through `IXMLDocument` / `System.JSON` rather than raw string interpolation.

---

## Related Documents

- [VersionManager_DDD.md](VersionManager_DDD.md) — Detailed design (living document adjusted step-by-step during implementation).
- [Exit_Criteria.md](Exit_Criteria.md) — Phased delivery plan and per-gate verification exit criteria.
- [Project_Tracker.md](Project_Tracker.md) — Decision log, approval status, and current gate tracking.
