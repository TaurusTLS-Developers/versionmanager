# VersionManager — Supervised Delivery Plan & Gate Exit Criteria

**Parent Design:** [VersionManager_HLD.md](VersionManager_HLD.md)  
**Detailed Design:** [VersionManager_DDD.md](VersionManager_DDD.md)  
**Tracking:** [Project_Tracker.md](Project_Tracker.md)  

Execution proceeds gate-by-gate with review and compilation/test verification at each step. `VersionManager` itself is compiled exclusively with Delphi (`Win32`, `Win64`, `Linux64`, `OSX64`, `OSXARM64`), while generating targets for both Delphi and Lazarus. Detailed unit boundaries are tracked in [VersionManager_DDD.md](VersionManager_DDD.md) and may be refined step-by-step during implementation.

---

## Gate 1 — Architecture & High-Level Design Sign-Off
- **Scope:** [VersionManager_HLD.md](VersionManager_HLD.md), [VersionManager_DDD.md](VersionManager_DDD.md), [Exit_Criteria.md](Exit_Criteria.md), [Project_Tracker.md](Project_Tracker.md).
- **Exit Criteria:**
  - All inline HLD and DDD review comments resolved (`LastChange` UTC ISO-8601 key in `version.ini`).
  - Standalone boundary (zero direct dependencies on `TaurusTLS`), Delphi-only tool compilation with dual Delphi + Lazarus target generation, minimal `TCustom*` abstractions (`TCustomLogger`, `TCustomTargetTransformer`), direct Delphi RTL + `IXMLDocument` (`OmniXMLDom`) usage, compact `VersionManager.*` namespace, and Server & Desktop multi-platform targets (`Win32`, `Win64`, `Linux64`, `OSX64`, `OSXARM64`) approved.

## Gate 2 — Core Types, Exceptions & Logging (`VersionManager.Types`, `VersionManager.Logging`)
- **Scope:**
  - `VersionManager.Types.pas` (enums, `TVersionInfo` with `Create`/`CreateUTC`/`SetVersion*`/`BumpVersion`, `DefaultMaxTextFileBytes`, config/scan/engine DTOs, named generic aliases `TCompilerConditionList`, `TTargetConfigMap`, `TUnitFileEntryList`, and domain exceptions)
  - `VersionManager.Logging.pas` (`TCustomLogger`, `TConsoleLogger`, `TFileLogger`, `TCompositeLogger`, `TNullLogger`)
  - Retire earlier `VersionManager.Core.*` draft units once aligned.
- **Exit Criteria:**
  - Exact PascalCase dotted filenames for all units.
  - Pure Delphi RTL (`System.*`), zero custom `I*` interfaces, zero `Winapi.*`/`Xml.*` dependencies.
  - Clean compilation (0 warnings, 0 hints) and passing unit/smoke tests for DTO ownership, exceptions, and console/file/null loggers on Delphi (`Win32`/`Win64`, plus `Linux64`/`OSX64`/`OSXARM64` as configured).

## Gate 3 — Configuration, Versioning, Scanner & XML (`VersionManager.Config`, `VersionManager.Version`, `VersionManager.Scanner`, `VersionManager.Xml`)
- **Scope:**
  - `VersionManager.Config.pas` (`TConfigRepository` via UTF-8 `TMemIniFile`, spaces without mandatory quotes, `NormalizeHostPath` accepting `/` and `\`, target IDE separator formatting)
  - `VersionManager.Version.pas` (`TVersionStore` for `version.ini` with UTC ISO-8601 `LastChange`, `TVersionIncludeWriter` for `.inc`, `TVersionCompatWriter` emitting read-only `version.txt` with `# Auto-generated file, do not edit`, using `TVersionInfo.BumpVersion` `High(Word)` overflow)
  - `VersionManager.Scanner.pas` (`TSourceScanner` using `System.IOUtils.TDirectory.GetFiles` + `System.Masks.MatchesMask`, config-driven `[Scanner] ExcludedDirs`, auto-detected forms, toolchain-separated `Delphi.*`/`Lazarus.*` resources, ordinal-sorted output preserving on-disk casing)
  - `VersionManager.Xml.pas` (`TXmlHelper` operating directly on `Xml.XMLIntf.IXMLDocument` / `IXMLNode` with `DefaultDOMVendor := sOmniXmlVendor`)
- **Exit Criteria:**
  - Automated unit tests pass proving XML DOM round-trip via `OmniXMLDom`, UTF-8 encoding, case-insensitive glob matching preserving exact on-disk casing, dual-separator (`/` and `\`) runtime normalization, monotonic `Release.Build` overflow at `65535`, ISO-8601 UTC `LastChange` generation, read-only attribute handling on `version.txt`, input sanitization / bounded file-size limits, and deterministic scanner results across test fixtures.

## Gate 4 — Target Transformers & XML Templates (`VersionManager.Targets*`)
- **Scope:**
  - `VersionManager.Targets.pas` (`TCustomTargetTransformer`, `TXmlTargetTransformerBase`, `TTransformerRegistry`)
  - `VersionManager.Targets.Delphi.pas` (`TDprojTransformer`, `TGroupProjTransformer`, `TDpkTransformer`, `TDspecTransformer`)
  - `VersionManager.Targets.Lazarus.pas` (`TLpkTransformer`, `TLpiTransformer`)
- **Exit Criteria:**
  - Golden XML/DOM integration tests verify canonical target IDE separators (`\` for Delphi targets, `/` for Lazarus targets regardless of host OS), preserved multi-platform template blocks, and zero spurious diffs on repeated runs using `..\TaurusTLS` strictly as an external test fixture.

## Gate 5 — Control Plane LLD, Engine, CLI & End-to-End CI Verification (`VersionManager.Engine`, `VersionManager.Cli`)
- **Scope:**
  - CLI Low-Level Design (`VersionManager_CLI_LLD.md`) review and approval
  - `VersionManager.Engine.pas` (`TVersionManagerEngine`)
  - `VersionManager.Cli.pas` (`TCliCommand`, bootstrap composition root, console runner)
- **Exit Criteria:**
  - CLI LLD approved prior to CLI implementation.
  - Full Delphi test suite passes.
  - Generated test-fixture `TaurusTLS` packages compile cleanly with Delphi (`dcc32`/`dcc64`) and generated Lazarus `.lpk`/`.lpi` targets build cleanly with `lazbuild`.
