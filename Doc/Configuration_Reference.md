# VersionManager INI Configuration Reference

This document describes all INI configuration files read by `versionmanager`, including mandatory vs. optional keys, defaults, valid values, validation rules, and supported placeholders.

---

## Overview

`versionmanager` uses three UTF-8 encoded INI file types:

| File | Default Location | Purpose |
| --- | --- | --- |
| **Master config** | `versionmanager.ini` (or `-c` / `--config`) | Repository paths, product name, version include settings, author/copyright strings, scanner exclusions, and file-size limit. |
| **Version file** | `version.ini` (configured by `[Repository] VersionFile`) | Current 4-part numeric version and UTC timestamp. |
| **Target configs** | `<TargetsConfigDir>/**/*.ini` | Per-target generation rules for Delphi (`.dproj` + paired `.dpk`, `.groupproj`, `.dspec`) and Lazarus (`.lpk`, `.lpi`). |

### Common Rules

- **Encoding:** All INI files are read as UTF-8 (`TMemIniFile`).
- **List syntax:** Multi-value keys use semicolons (`;`) as separators. Empty entries and surrounding whitespace are trimmed and ignored.
- **File-size limit:** Files larger than `MaxFileSizeBytes` (default `16777216` bytes / 16 MiB) are rejected.
- **Character sanitization:** Values are checked via `TSanitizer.SanitizeText`, rejecting ASCII/Unicode control, format (e.g., BiDi/zero-width), and separator characters.
- **Path resolution:**
  - `VersionFile`, `VersionCompatFile`, `VersionIncludeFile`, and target `Output` are always resolved relative to `WorkspaceRoot` (unless absolute).
  - `TargetsConfigDir`, `VersionIncludeTemplate`, and target `Template` are resolved relative to `WorkspaceRoot` first. When `-c` / `--config` points to a file outside `--workspace`, lookup falls back to the master INI's directory and then that directory's parent.
  - Both `/` and `\` are accepted and normalized to the host OS path separator; target outputs are formatted for the target toolchain (`\` for Delphi, `/` for Lazarus).
- **Boolean syntax:** Strict case-insensitive parsing:
  - True: `true`, `1`, `yes`
  - False: `false`, `0`, `no`
  - Empty string: uses the documented default; any other value raises a configuration error.
- **Unknown keys:** `versionmanager` validates mandatory keys and key values rather than rejecting extra/unknown keys or sections.

---

## 1. Master Configuration (`versionmanager.ini`)

Loaded by `TConfigRepository.LoadMasterConfig`.

### `[Repository]`

| Key | Requirement | Default | Description & Validation |
| --- | --- | --- | --- |
| `WorkspaceRoot` | Optional | Directory containing the master INI | Root directory of the target repository. Overridden by CLI `--workspace` / `-w`. Relative paths resolve against the master INI's directory. |
| `VersionFile` | Optional | `version.ini` | Path to the version INI file (resolved relative to `WorkspaceRoot`). |
| `VersionCompatFile` | Optional | *(empty — disabled)* | Output path for the read-only compatibility `version.txt` file. |
| `VersionIncludeFile` | Optional (paired) | *(empty — disabled)* | Output path for the generated Pascal version include (`.inc`) file. **Must** be set together with `VersionIncludeTemplate`. |
| `VersionIncludeTemplate` | Optional (paired) | *(empty — disabled)* | Source template for the Pascal version include file. **Must** be set together with `VersionIncludeFile`. |
| `Product` | **Mandatory** | — | Product name (e.g., `TaurusTLS`). Must be non-empty and **must not** contain `;` (delimiter conflict with Delphi `VerInfo_Keys`). Applied to `version.txt`, version include `.inc` (`$(PRODUCT)`), and `Copyright` (`$(PRODUCT)`). |
| `Author` | Optional | *(empty — disabled)* | Author/company name applied to version include `.inc` (`$(AUTHOR)`), `Copyright` (`$(AUTHOR)`), Delphi `.dproj` (`VerInfo_Keys` `CompanyName`), Delphi `.dspec` (`metadata.authors`), and Lazarus `.lpk` (`<Author Value="..."/>`). **Must not** contain `;` (delimiter conflict with Delphi `VerInfo_Keys`). When omitted/empty, existing template author values are preserved. |
| `Copyright` | Optional | *(empty — disabled)* | Copyright template string applied to version include `.inc` (`$(COPYRIGHT)`), Delphi `.dproj` (`VerInfo_Keys` `LegalCopyright`), and Delphi `.dspec` (`metadata.copyright`). Supports `$(YEAR)`, `$(PRODUCT)`, and `$(AUTHOR)` placeholders. **Must not** contain `;` (delimiter conflict with Delphi `VerInfo_Keys`). Raises `EConfigError` when `$(AUTHOR)` is referenced while `Author` is empty. When omitted/empty, existing template copyright values are preserved. |
| `TemplatesDir` | Optional | `templates` | Base templates directory path. |
| `TargetsConfigDir` | Optional | `targets` | Directory recursively scanned for `*.ini` target configuration files (fallback-resolved for external `-c`). |
| `MaxFileSizeBytes` | Optional | `16777216` (16 MiB) | Maximum allowed size in bytes for INI, template, and source files. Must be a positive 64-bit integer. |

> **Paired include rule:** Setting only `VersionIncludeFile` or only `VersionIncludeTemplate` raises a configuration error (`EConfigError`).

### `[Scanner]`

| Key | Requirement | Default | Description & Validation |
| --- | --- | --- | --- |
| `ExcludedDirs` | Optional | *(empty)* | Semicolon-separated list of directory names skipped during recursive source scanning. |

### Example (`config/versionmanager.ini`)

```ini
[Repository]
VersionFile=version.ini
VersionCompatFile=version.txt
VersionIncludeFile=Source/TaurusTLS_Vers.inc
VersionIncludeTemplate=templates/TaurusTLS_Vers.inc.template
TemplatesDir=templates
TargetsConfigDir=config/targets
Product=TaurusTLS
Author=TaurusTLS Developers
Copyright=Copyright (c) $(YEAR) $(AUTHOR).  All Rights Reserved.

[Scanner]
ExcludedDirs=.git;.svn;__history;__recovery;Temp;backup;lib;bin;Win32;Win64;WinARM64EC;Linux64;MacOS64;MacOSARM64;iOSDevice64;iOSSimARM64;Android;Android64
```

---

## 2. Version File (`version.ini`)

Loaded and saved by `TVersionStore`. The `[Version]` section **must** exist and all 5 keys below are **mandatory**.

### `[Version]`

| Key | Requirement | Type / Range | Description & Validation |
| --- | --- | --- | --- |
| `Major` | **Mandatory** | Word (`0`–`65535`) | Major version component. |
| `Minor` | **Mandatory** | Word (`0`–`65535`) | Minor version component. |
| `Release` | **Mandatory** | Word (`0`–`65535`) | Release/patch version component. |
| `Build` | **Mandatory** | Word (`0`–`65535`) | Build version component. |
| `LastChange` | **Mandatory** | ISO-8601 UTC timestamp | Must include an explicit timezone suffix (`Z` or `+HH:MM` / `-HH:MM`). Naive timestamps are rejected. Normalized and saved as `YYYY-MM-DDTHH:NN:SSZ`. |

#### Version Formatting Notes

- **4-part version** (`.dproj`, `.lpk`, `.lpi`, `version.txt`, `$(VERSION)`): `Major.Minor.Release.Build` (e.g., `1.1.0.61`).
- **3-part SemVer** (`.dspec`): `Major.Minor.SemVerPatch`, where `SemVerPatch` packs 16-bit `Release` and `Build` into a 32-bit unsigned integer: `(Cardinal(Release) shl 16) or Cardinal(Build)` (e.g., `1.1.1.62` → `1.1.65598`).

### Example (`version.ini`)

```ini
[Version]
Major=1
Minor=1
Release=0
Build=61
LastChange=2026-12-03T18:23:43Z
```

---

## 3. Target Configuration Files (`<TargetsConfigDir>/**/*.ini`)

Discovered recursively by `TConfigRepository.LoadTargetConfigs` (matching `*.ini`, sorted ordinally). Every target file **must** have a globally unique `Name` (case-insensitive); duplicate names raise `EConfigError`.

### `[Target]`

| Key | Requirement | Default | Valid Values & Description |
| --- | --- | --- | --- |
| `Name` | **Mandatory** | — | Unique identifier for the target (used by `--target` / `--exclude-target` and `[Group] Members`). |
| `Kind` | **Mandatory** | — | Output format (case-insensitive): `dproj`, `groupproj`, `lpk`, `lpi`, `dspec`. For `dproj` with `PackageType=RunTime` or `DesignTime`, the paired `.dpk` template and output (same directory and basename) are automatically validated and transformed alongside `.dproj`. `PackageType=Application` transforms `.dproj` only. |
| `Output` | **Mandatory** | — | Destination file path relative to `WorkspaceRoot`. |
| `Template` | Optional in parser, **required at transform time** | *(empty)* | Source template path (resolved via `WorkspaceRoot`, then external `-c` fallback). Missing file fails fast during generation/validation. |
| `Toolchain` | Optional | Derived from `Kind` | `delphi` (default for `dproj`, `groupproj`, `dspec`) or `lazarus` (default for `lpk`, `lpi`). |
| `PackageType` | Optional | `RunTime` | `runtime`, `designtime`, or `application` (case-insensitive). |
| `LibSuffix` | Optional | *(empty)* | Delphi packages (`Kind=dproj` with `RunTime`/`DesignTime`, applied to both `.dproj` and paired `.dpk`):<br>• **Unset / empty:** removes `{$LIBSUFFIX}` / `<DllSuffix>`.<br>• `auto`: emits `{$LIBSUFFIX AUTO}` / `<DllSuffix>$(Auto)</DllSuffix>`.<br>• `<version>` (e.g. `230`): emits `{$LIBSUFFIX '230'}` / `<DllSuffix>230</DllSuffix>`. |

### `[Units]`

| Key | Requirement | Default | Description |
| --- | --- | --- | --- |
| `Include` | Optional | *(empty)* | Semicolon-separated file paths or glob patterns (e.g., `Source/*.pas`). |
| `Exclude` | Optional | *(empty)* | Semicolon-separated file paths or glob patterns to exclude. |
| `AutoDetectForms` | Optional | `true` | Strict boolean. Automatically pairs matching `.dfm` / `.lfm` form files with discovered Pascal units. |

### `[Forms]`

| Key | Requirement | Default | Description |
| --- | --- | --- | --- |
| `Include` | Optional | *(empty)* | Semicolon-separated form file paths or glob patterns to include. |
| `Exclude` | Optional | *(empty)* | Semicolon-separated form file paths or glob patterns to exclude. |

### `[Resources]`

| Key | Requirement | Default | Description |
| --- | --- | --- | --- |
| `Delphi.Include` | Optional | *(empty)* | Semicolon-separated Delphi resource paths/globs (e.g., `.dcr`, `.dres`, `.res`). |
| `Delphi.Exclude` | Optional | *(empty)* | Semicolon-separated Delphi resource paths/globs to exclude. |
| `Lazarus.Include` | Optional | *(empty)* | Semicolon-separated Lazarus resource paths/globs (e.g., `.lrs`). |
| `Lazarus.Exclude` | Optional | *(empty)* | Semicolon-separated Lazarus resource paths/globs to exclude. |

### `[Dependencies]`

| Key | Requirement | Default | Description |
| --- | --- | --- | --- |
| `Items` | Optional | *(empty)* | Semicolon-separated package/dependency names. When empty, template-defined dependencies are preserved. For Delphi targets, `.dcp` extensions are normalized automatically (added in `.dproj` `<DCCReference>`, stripped in `.dpk` `requires`). |

### `[Group]`

Used by `Kind=groupproj` targets to dynamically rebuild member projects and MSBuild targets from the target catalog.

| Key | Requirement | Default | Description |
| --- | --- | --- | --- |
| `Members` | Optional | *(empty)* | Semicolon-separated entries of the form `TargetName` or `TargetName(Dep1,Dep2)`. Empty entries or malformed parentheses raise `EConfigError`. Every referenced target name and dependency must exist in the loaded target catalog. When empty, the template `.groupproj` XML is preserved. |

When a `.groupproj` target is selected, its member targets are automatically included and generated before the `.groupproj`.

### `[Compiler.<Condition>]`

Any number of sections whose name starts with `Compiler.` (case-insensitive) define per-condition compiler settings:

| Key | Requirement | Default | Description |
| --- | --- | --- | --- |
| `Defines` | Optional | *(empty)* | Semicolon-separated conditional defines (merged without duplicates; existing `-d`/`-D` prefixes are stripped for Lazarus before re-adding `-d`). |
| `SearchPaths` | Optional | *(empty)* | Semicolon-separated search paths. Relative paths are rewritten relative to the target `Output` directory; paths starting with `$(` (e.g., `$(INDY_PATH)\Lib\System`) are preserved verbatim as IDE/MSBuild macros. |

Condition mapping by toolchain:
- **Delphi (`.dproj`):** `Common` → `Base`, `Release` → `Cfg_1`, `Debug` → `Cfg_2`; any other name matches its exact MSBuild condition key.
- **Lazarus (`.lpk`):** only empty or `Common` applies (under `<Package><CompilerOptions>`).
- **Lazarus (`.lpi`):** empty or `Common` applies to root `<CompilerOptions>` and any build mode that already has local `<CompilerOptions>`; other names match `<BuildModes><Item Name="<Condition>">`.

### Examples

#### Delphi Runtime `.dproj` (`ForIndy`)

```ini
[Target]
Name=d13_TaurusTLS_RTForIndy370_dproj
Kind=dproj
Template=templates/delphi/TaurusTLS_RT.dproj
Output=Packages/d13/TaurusTLS_RTForIndy370.dproj
PackageType=RunTime

[Units]
Include=Source/*.pas
Exclude=Source/Design/*.pas
AutoDetectForms=true

[Dependencies]
Items=rtl;IndySystem370;IndyCore370;IndyProtocols370

[Compiler.Common]
SearchPaths=$(INDY_PATH)\Lib\System;$(INDY_PATH)\Lib\Core;$(INDY_PATH)\Lib\Protocols;
```

#### Delphi Project Group (`.groupproj`)

```ini
[Target]
Name=d13_TaurusTLSForIndy370All.groupproj
Kind=groupproj
Template=templates/delphi/TaurusTLSAll.groupproj
Output=Packages/d13/TaurusForIndy370All.groupproj
PackageType=RunTime

[Group]
Members=d13_TaurusTLS_RTForIndy370_dproj;d13_TaurusTLS_DTForIndy370_dproj(d13_TaurusTLS_RTForIndy370_dproj)
```

#### Lazarus Package (`.lpk`)

```ini
[Target]
Name=lazarus_taurustlsrt
Kind=lpk
Template=templates/lazarus/taurustlsrt.lpk
Output=Packages/lazarus/taurustlsrt.lpk
PackageType=RunTime

[Units]
Include=Source/*.pas
Exclude=Source/Design/*.pas
AutoDetectForms=true
```

#### Delphi Package Spec (`.dspec`)

```ini
[Target]
Name=TaurusTLS_dspec
Kind=dspec
Template=templates/TaurusTLS_Developers.TaurusTLS.dspec
Output=TaurusTLS_Developers.TaurusTLS.dspec
PackageType=RunTime
```

---

## 4. Template Placeholders

All placeholders are matched case-insensitively.

### `[Repository] Author` (`versionmanager.ini`)

Applied when non-empty:
- **`.inc`:** expanded via `$(AUTHOR)` (single quotes escaped as `''`) and inside `$(COPYRIGHT)`.
- **`.dproj`:** updates `CompanyName=` in `VerInfo_Keys`.
- **`.dspec` (YAML):** replaces existing `metadata.authors` list items (or inserts `metadata.authors` right after `metadata.version`) with a single entry formatted as a YAML scalar.
- **`.dspec` (JSON):** updates or inserts `metadata.authors` (as a single-element JSON array) when a `metadata` object exists, otherwise top-level `authors`.
- **Lazarus (`.lpk`):** sets `<Author Value="..."/>` on `<Package>`.

### `[Repository] Copyright` (`versionmanager.ini`)

| Placeholder | Value |
| --- | --- |
| `$(YEAR)` | 4-digit year from `LastChange` (UTC) in `version.ini`. |
| `$(PRODUCT)` | `Product` from `versionmanager.ini`. |
| `$(AUTHOR)` | `Author` from `config/versionmanager.ini` (required if referenced). |

Applied to:
- **`.inc`:** expanded via `$(COPYRIGHT)` (single quotes escaped as `''`).
- **`.dproj`:** updates `LegalCopyright=` in `VerInfo_Keys`.
- **`.dspec` (YAML):** updates existing `metadata.copyright` or inserts it right after `metadata.version`; single-quotes values containing YAML-significant syntax (`: `, `#`, `'`, `"`, trailing `:`, leading/trailing space, or leading YAML indicator characters).
- **`.dspec` (JSON):** updates or inserts `metadata.copyright` when a `metadata` object exists, otherwise top-level `copyright`.
- **Lazarus (`.lpk` / `.lpi`):** not applied.

### Version Include Template (`VersionIncludeTemplate`)

| Placeholder | Value |
| --- | --- |
| `$(COPYRIGHT)` | Resolved `Copyright` string with `'` escaped as `''` (expanded before `$(PRODUCT)`, `$(AUTHOR)`, and `$(YEAR)`). |
| `$(PRODUCT)` | `Product` from `versionmanager.ini` with `'` escaped as `''`. |
| `$(AUTHOR)` | `Author` from `config/versionmanager.ini` with `'` escaped as `''`. |
| `$(MAJOR)` | Major version number. |
| `$(MINOR)` | Minor version number. |
| `$(RELEASE)` | Release version number. |
| `$(BUILD)` | Build version number. |
| `$(VERSION)` | 4-part dotted version (`Major.Minor.Release.Build`). |
| `$(LAST_CHANGE)` | ISO-8601 UTC timestamp (`YYYY-MM-DDTHH:NN:SSZ`). |
| `$(YEAR)` | 4-digit year from `LastChange` (UTC). |
