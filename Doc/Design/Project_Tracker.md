# VersionManager — Project Tracker & Decision Log

**High-Level Design:** [VersionManager_HLD.md](VersionManager_HLD.md)  
**Detailed Design:** [VersionManager_DDD.md](VersionManager_DDD.md) *(living document)*  
**Exit Criteria:** [Exit_Criteria.md](Exit_Criteria.md)  

---

## 1. Gate Status Tracker

| Gate | Milestone | Status | Notes |
| :--- | :--- | :--- | :--- |
| **Gate 1** | Architecture & High-Level Design (`VersionManager_HLD.md`) | **Approved** | HLD approved on 2026-12-17; living detailed design in `VersionManager_DDD.md` updated with `LastChange` UTC ISO-8601 key in `version.ini`. |
| **Gate 2** | Core Types, Exceptions & Logging (`VersionManager.Types`, `VersionManager.Logging`) | **Approved** | Committed & signed on `refactor/full_review` (`VersionManager.Types`, `VersionManager.Logging`, DUnitX 2.0.1 tests). |
| **Gate 3** | Config, Versioning, Scanner & XML (`VersionManager.Config`, `Version`, `Scanner`, `Xml`) | **Approved (Ready for Gate 4)** | All 4 Gate 3 units + Gate 2/3 OOP audit committed (`record` helpers in `Types`/`Xml`, stateful services across `Config`/`Version`/`Xml`/`Scanner`, `70/70` DUnitX 2.0.1 tests passing on Win32/Win64, 0 leaks, 0 warnings, 0 hints). |
| **Gate 4** | Target Transformers & XML Templates (`VersionManager.Targets*`) | **Approved (Ready for Gate 5)** | Committed `VersionManager.Targets.pas`, `VersionManager.Targets.Delphi.pas`, and `VersionManager.Targets.Lazarus.pas` with DUnitX tests (`82/82` passing on Win32/Win64, 0 leaks, 0 warnings, 0 hints). |
| **Gate 5** | CLI DDD, Engine, CLI & E2E CI Verification (`VersionManager.Engine`, `VersionManager.Cli`) | **Approved (Complete)** | Committed `VersionManager_CLI_DDD.md`, polymorphic exception exit codes, `VersionManager.Engine.pas`, `VersionManager.Cli.pas` (generic `TCmdLineParser` + adapter), legacy ANSI scanner fallback, and POSIX test fixes. Verified `95/95` DUnitX tests (0 leaks, 0 warnings, 0 hints) on **Win32**, **Win64**, and **Linux64 (`wsl -d CI`)**, plus E2E generation against staged `TaurusTLS` (`validate`, 8/8 SHA-256 idempotency, `bump --generate`, `dcc32`/`dcc64` on 117 units, `lazbuild` `469,538` lines exit 0). |

---

## 2. Resolved Decisions & Open Review Checkpoints

| Topic | Decision / Status |
| :--- | :--- |
| **Tool Compiler vs. Supported Targets** | **Approved.** `VersionManager` itself is compiled exclusively with **Delphi** (dropping FPC/Lazarus compilation of the tool), while retaining full generation of both **Delphi** (`.dproj`, `.groupproj`, `.dpk`, `.dspec`) and **Lazarus** (`.lpk`, `.lpi`) project/package files. |
| **Minimal Abstractions (`TCustom*`)** | **Approved.** Use Delphi's built-in interfaces (`IXMLDocument`, `IXMLNode`) directly without custom `I*` interfaces or wrapper classes (`TFileSystem`, `TGlobMatcher`, `TXmlDocument`); abstract `TCustom*` classes kept strictly for `TCustomLogger` and `TCustomTargetTransformer`. |
| **Dotted Unit Namespaces (`VersionManager.*`)** | **Approved (Proposal in `VersionManager_DDD.md`).** Proposed 11-unit layout (`VersionManager.Types`, `Logging`, `Config`, `Version`, `Scanner`, `Xml`, `Targets`, `Targets.Delphi`, `Targets.Lazarus`, `Engine`, `Cli`) with exact PascalCase filenames; subject to adjustment during implementation. |
| **Server & Desktop Multi-Platform Delphi Targets** | **Approved.** Primary: Windows & Linux; Optional: macOS. Delphi `.dproj` targets: `Win32`, `Win64`, `Linux64`, `OSX64`, `OSXARM64`. Sequential v1 execution with stateless transformers ready for future parallelism. |
| **Standalone Decoupling** | **Approved.** Zero dependencies from `versionmanager` onto `TaurusTLS`; consumer repo supplies its own INI configs/templates; `..\TaurusTLS` used strictly as an external test fixture. |
| **Version Storage & Compatibility Output** | **Approved.** `version.ini` (`TVersionStore`) is the authoritative source with `LastChange` UTC ISO-8601 key; `version.txt` (`TVersionCompatWriter`) is emitted as a read-only compatibility output (`# Auto-generated file, do not edit`). |
| **INI Path Formatting & Quoting** | **Approved.** Standardize INI paths on `/` while normalizing both `/` and `\` at runtime; `TMemIniFile` natively preserves spaces without mandatory quotes. |
| **Logging (`TCustomLogger`)** | **Approved.** Contract (`TCustomLogger`) + concrete sinks (`TConsoleLogger`, `TFileLogger`, `TCompositeLogger`, `TNullLogger`) consolidated in Gate 2 (`VersionManager.Logging.pas`). |
| **Core Collection Types & Ownership** | **Approved.** Use named collection aliases (`TCompilerConditionList`, `TTargetConfigMap`, `TUnitFileEntryList`); `TTargetConfigMap = TObjectDictionary<string, TTargetConfig>` enforces unique target names (`TIStringComparer.Ordinal`). |
| **Version Info Methods (`TVersionInfo`)** | **Approved.** `constructor Create` (local→UTC), `class function CreateUTC` (explicit UTC; avoids `dcc64` `W1029`), `SetVersion`, `SetVersionMajor`, `SetVersionMinor`, and monotonic `BumpVersion` (absorbing `TVersionBumpPolicy`). |
| **Input Sanitization & Bounded File Reading** | **Approved.** Validate/sanitize CLI args (OS governs length), INI configs/version files, and parsed source/template files; reject oversized files exceeding `TMasterConfig.MaxFileSizeBytes` (default `DefaultMaxTextFileBytes = 16 MiB`). |
| **Multi-Form / `{$R *.dfm}` Scanning** | **Deferred.** Skipped for v1 (`TUnitFileEntry` retains single-form pairing plus explicit `[Forms]` entries); revisit if multi-form unit scanning is needed later. |
| **CLI Architecture (`VersionManager.Cli`)** | **Approved.** `VersionManager.Cli` acts strictly as the CLI front-end/request factory; shared `TVersionManagerFactory` (class methods) lives in `VersionManager.Engine`. See `VersionManager_CLI_DDD.md`. |

---

## 3. Daily Tracking Convention

- Detailed daily completion logs and verification results are recorded in `Temp/Tracking/YYYYMMDD.md` (updated throughout the day as tasks finish, with a new file created on each subsequent day).
- This document (`Project_Tracker.md`) remains the concise high-level status summary and decision register.
