# VersionManager

`VersionManager` (`2.0.0`) is a standalone **Delphi** CLI and shared engine utility that deterministically generates **Delphi** (`.dproj`, `.groupproj`, `.dpk`, `.dspec`) and **Lazarus** (`.lpk`, `.lpi`) project/package files, Pascal version include (`.inc`) files, and optional read-only `version.txt` compatibility files from XML/text templates and INI configurations.

It uses only the Delphi RTL and pure-Pascal `Xml.omnixmldom` (no third-party packages), supports `Win32`, `Win64`, and `Linux64` (with optional `OSX64`/`OSXARM64`), and carries no hardcoded dependencies on any consumer repository.

## Design & Tracking Documentation

- High-Level Design: [Doc/Design/VersionManager_HLD.md](Doc/Design/VersionManager_HLD.md)
- Detailed Design: [Doc/Design/VersionManager_DDD.md](Doc/Design/VersionManager_DDD.md)
- CLI & Engine Detailed Design: [Doc/Design/VersionManager_CLI_DDD.md](Doc/Design/VersionManager_CLI_DDD.md)
- Gate Exit Criteria: [Doc/Design/Exit_Criteria.md](Doc/Design/Exit_Criteria.md)
- Project Tracker: [Doc/Design/Project_Tracker.md](Doc/Design/Project_Tracker.md)

## Building & Testing

### Application (`Source/versionmanager.dpr` / `Source/versionmanager.dproj`)
Compiled exclusively with Delphi (no FPC/Lazarus tool build):

```text
# Win32
dcc32.exe -B -Q -W+ -H+ -E"Temp\Bin\Win32" -N0"Temp\DCU\Win32" Source\versionmanager.dpr

# Win64
dcc64.exe -B -Q -W+ -H+ -E"Temp\Bin\Win64" -N0"Temp\DCU\Win64" Source\versionmanager.dpr

# Linux64 (requires installed Linux64 SDK)
dcclinux64.exe -B -Q -W+ -H+ --syslibroot:"<ubuntu-sdk>" --libpath:"<bds>\lib\linux64\release;<sdk-lib-paths>" -E"Temp\Bin\Linux64" -N0"Temp\DCU\Linux64" Source\versionmanager.dpr
```

### Automated Tests (`Tests/VersionManagerTests.dpr` / `Tests/VersionManagerTests.dproj`)
Uses **DUnitX 2.0.1** (via `$(DUNITX)` or `-U"<path-to-DUnitX>\Source;Source"`). Verified on **Win32**, **Win64**, and **Linux64 (`wsl -d CI`)** with zero warnings, zero hints, and zero memory leaks.

## CLI Usage

```text
versionmanager <command> [options]
```

### Commands

| Command | Aliases | Behavior |
| :--- | :--- | :--- |
| `generate` | *(none)* | Loads config and version, scans units/forms/resources per target, writes version `.inc` / `version.txt` artifacts, and transforms matching targets. |
| `bump` | *(none)* | Increments the version monotonically in `version.ini` (`Build` by default; `High(Word)` / `65535` overflows into `Release`), updates configured version artifacts, and optionally regenerates targets (`--generate`). |
| `validate` | *(none)* | Read-only check of master/target INIs, `version.ini`, template existence/size limits, transformer resolution, and source scanning without writing files. |
| `help` | `--help`, `-h`, `/?` | Displays usage text, options, and exit codes (`0`). Passing no arguments also shows help. |
| `version` | `--version` | Displays the tool version banner (`VersionManager 2.0.0`) and exits `0`. |

### Options

Long flags accept `--flag value` or `--flag=value`; short flags accept `-f value` or `-f=value`. List flags accept comma-separated and/or repeated values (empty segments such as `--target A,` are rejected; duplicates are deduplicated case-insensitively).

| Long Flag | Short | Value | Commands | Default / Notes |
| :--- | :--- | :--- | :--- | :--- |
| `--workspace` | `-w` | `<dir>` | `generate`, `bump`, `validate` | Current working directory |
| `--config` | `-c` | `<file>` | `generate`, `bump`, `validate` | `<workspace>/versionmanager.ini` |
| `--target` | `-t` | `<list>` | `generate`, `validate`, `bump --generate` | All discovered targets |
| `--exclude-target` | `-x` | `<list>` | `generate`, `validate`, `bump --generate` | None |
| `--include` | `-i` | `<list>` | `generate`, `validate`, `bump --generate` | Extra unit include globs |
| `--exclude` | `-e` | `<list>` | `generate`, `validate`, `bump --generate` | Extra unit exclude globs |
| `--major` | *(none)* | *(flag)* | `bump` | Increment `Major`, reset `Minor := 0`, advance `Release.Build` |
| `--minor` | *(none)* | *(flag)* | `bump` | Increment `Minor`, advance `Release.Build` |
| `--generate` | *(none)* | *(flag)* | `bump` | Run target generation immediately after bumping |
| `--dry-run` | `-n` | *(flag)* | `generate`, `bump` | Preview actions without writing any files |
| `--verbose` | `-v` | *(flag)* | `generate`, `bump`, `validate` | Enable `DEBUG` console logging |
| `--quiet` | `-q` | *(flag)* | `generate`, `bump`, `validate` | Show `WARN` and `ERROR` console logs only |
| `--log-file` | `-l` | `<file>` | `generate`, `bump`, `validate` | Write UTF-8 ISO-8601 UTC logs to file (in addition to console) |
| `--help` | `-h`, `/?` | *(flag)* | any | Show help message |
| `--version` | *(none)* | *(flag)* | standalone | Show tool version banner |

Conflict rules: `--major` and `--minor` cannot be combined; `--verbose` and `--quiet` cannot be combined; `--major`, `--minor`, and `--generate` apply only to `bump`; `--dry-run` is rejected on `validate`; filter flags on `bump` require `--generate`.

### Exit Codes

| Code | Meaning |
| :---: | :--- |
| `0` | Success |
| `1` | Unexpected / unhandled error |
| `2` | CLI argument or usage error |
| `3` | Configuration error |
| `4` | Version format, timestamp, or overflow error |
| `5` | Source scanner error |
| `6` | XML or target transformation error |

### Examples

```text
# Validate configs, templates, and source scanning without writing files
versionmanager validate --workspace . --config versionmanager.ini --verbose

# Generate all targets in CI or locally
versionmanager generate -w . -c versionmanager.ini --log-file Temp/generate.log

# Generate selected targets with an extra exclusion glob (dry run)
versionmanager generate -w . -t Pkg_RT,Pkg_DT -e "Source/Experimental/*.pas" --dry-run

# Bump build number and regenerate all targets in one step
versionmanager bump -w . -c versionmanager.ini --generate

# Bump minor version without regenerating project files yet
versionmanager bump --minor -w . -c versionmanager.ini
```

## Configuration & Version Schemas

Paths accept both `/` and `\` (normalized to the host OS separator at runtime) and spaces do not require quoting in INI files. Generated target paths use canonical IDE separators (`\` for Delphi, `/` for Lazarus). Source scanning uses UTF-8 with BOM detection and falls back cleanly to ASCII for legacy ANSI Pascal/form files.

### Master Configuration (`versionmanager.ini`)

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

### Authoritative Version Source (`version.ini`) & Compatibility Output (`version.txt`)

`version.ini` is the authoritative source of truth (`LastChange` is stored in UTC ISO-8601 format):

```ini
[Version]
Product=TaurusTLS
Major=1
Minor=1
Release=0
Build=61
LastChange=2026-12-19T00:00:00Z
```

When `VersionCompatFile` is configured, a read-only `version.txt` is generated automatically (`# Auto-generated file, do not edit`).

### Unified Per-Target Configuration (`targets/*.ini`)

```ini
[Target]
Name=MyPackage_RT
Kind=dproj                ; dproj | groupproj | dpk | lpk | lpi | dspec
Template=templates/MyPackage_RT.dproj
Output=Packages/Delphi/MyPackage_RT.dproj
PackageType=RunTime       ; RunTime | DesignTime | Application

[Units]
Include=Source/*.pas;Source/Core/*.pas
Exclude=Source/Design/*.pas
AutoDetectForms=true

[Forms]
Include=
Exclude=

[Resources]
Delphi.Include=Source/Design/*.dcr
Delphi.Exclude=
Lazarus.Include=Source/Design/*.lrs
Lazarus.Exclude=

[Dependencies]
Items=rtl;inet

[Compiler.Common]
Defines=PROJECT_DEFINE
SearchPaths=Source;Source/Core

[Compiler.Debug]
Defines=DEBUG

[Compiler.Release]
Defines=RELEASE
```
