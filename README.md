# VersionManager

`VersionManager` (`2.0.0`) is a standalone **Delphi** CLI and shared engine utility for managing **versioning and project/package file consistency in [TaurusTLS](https://github.com/TaurusTLS-Developers/TaurusTLS)**. It deterministically generates **Delphi** (`.dproj` with paired `.dpk`, `.groupproj`, `.dspec`) and **Lazarus** (`.lpk`, `.lpi`) project/package files, Pascal version include (`.inc`) files, and optional read-only `version.txt` compatibility files from XML/text templates and INI configurations.

It uses only the Delphi RTL and pure-Pascal `Xml.omnixmldom` (no third-party packages), supports `Win32`, `Win64`, and `Linux64` (with optional `OSX64`/`OSXARM64`), and carries no hardcoded repository paths so it can also be reused with other Delphi/Lazarus projects.

## Documentation

- **INI Configuration Reference:** [Doc/Configuration_Reference.md](Doc/Configuration_Reference.md) *(mandatory/optional keys, defaults, validation rules, compiler condition mapping, and placeholders)*
- Software Design documents are located in [Doc/Design/](Doc/Design/).

## Building & Testing

### Application (`Source/versionmanager.dproj`)
Open and build `Source/versionmanager.dproj` in RAD Studio / Delphi (`Win32`, `Win64`, or `Linux64`; Linux64 requires the corresponding platform SDK). Built exclusively with Delphi (no FPC/Lazarus tool build).

### Automated Tests (`Tests/VersionManagerTests.dproj`)
Open and build `Tests/VersionManagerTests.dproj` in RAD Studio / Delphi. Requires **DUnitX 2.0.x**, configured via the `$(DUNITX)` environment variable or the IDE library/search path.

### Publishing Releases (`Scripts/publish-release.ps1`)
After building `Win64` and `Linux64` in **Release** configuration (`Source\Win64\Release\versionmanager.exe` and `Source\Linux64\Release\versionmanager`), package `SHA256SUMS.txt` and publish the GitHub Release via `gh` CLI:

```powershell
# Preview staged artifacts and gh command without publishing
.\Scripts\publish-release.ps1 -Tag v2.0.0 -DryRun

# Publish release (add -Draft to create a draft release)
.\Scripts\publish-release.ps1 -Tag v2.0.0
```

## CLI Usage

```text
versionmanager [options] <command> [options]
```

Options may be placed before or after the command (`generate`, `bump`, or `validate`).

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
| `--config` | `-c` | `<file>` | `generate`, `bump`, `validate` | `<workspace>/versionmanager.ini`. May point outside `--workspace`; templates and `TargetsConfigDir` fall back to the config directory and its parent. |
| `--target` | `-t` | `<names>` | `generate`, `validate`, `bump --generate` | All discovered targets. Selecting a `.groupproj` target automatically includes its `[Group] Members`. |
| `--exclude-target` | `-x` | `<names>` | `generate`, `validate`, `bump --generate` | None |
| `--include` | `-i` | `<globs>` | `generate`, `validate`, `bump --generate` | Extra unit include globs |
| `--exclude` | `-e` | `<globs>` | `generate`, `validate`, `bump --generate` | Extra unit exclude globs |
| `--major` | *(none)* | *(flag)* | `bump` | Increment `Major`, reset `Minor := 0`, advance `Release.Build` |
| `--minor` | *(none)* | *(flag)* | `bump` | Increment `Minor`, advance `Release.Build` |
| `--generate` | *(none)* | *(flag)* | `bump` | Run target generation immediately after bumping |
| `--dry-run` | `-n` | *(flag)* | `generate`, `bump` | Preview actions without writing any files |
| `--verbose` | `-v` | *(flag)* | `generate`, `bump`, `validate` | Enable `DEBUG` console logging |
| `--quiet` | `-q` | *(flag)* | `generate`, `bump`, `validate` | Show `WARN` and `ERROR` console logs only |
| `--log-file` | `-l` | `<file>` | `generate`, `bump`, `validate` | Write timestamped log output to file (in addition to console) |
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
versionmanager validate -w . -c config/versionmanager.ini --verbose

# Generate all configured targets at once
versionmanager generate -w . -c config/versionmanager.ini

# Generate using a master config stored outside the workspace
versionmanager generate -w ..\TaurusTLS -c config/versionmanager.ini --log-file Temp/generate.log

# Generate a single Delphi version (project group expands its RT/DT member packages)
versionmanager generate -w . -c config/versionmanager.ini -t d13_TaurusTLSAll.groupproj

# Generate multiple Delphi versions and Lazarus packages together
versionmanager generate -w . -c config/versionmanager.ini -t d12_TaurusTLSAll.groupproj,d13_TaurusTLSAll.groupproj,lazarus_taurustlsrt,lazarus_taurustlsldsgn

# Preview generation with an extra exclusion glob (dry run)
versionmanager generate -w . -c config/versionmanager.ini -e "Source/Experimental/*.pas" --dry-run

# Bump build number and regenerate all targets in one step
versionmanager bump -w . -c config/versionmanager.ini --generate

# Bump minor version without regenerating project files yet
versionmanager bump --minor -w . -c config/versionmanager.ini
```

## Configuration & Version Schemas

For the complete list of mandatory and optional keys, defaults, validation rules, compiler condition mapping, and template placeholders, see the [INI Configuration Reference](Doc/Configuration_Reference.md).

Paths accept both `/` and `\` (normalized to the host OS separator at runtime) and spaces do not require quoting in INI files. Generated target paths use canonical IDE separators (`\` for Delphi, `/` for Lazarus). Source scanning uses UTF-8 with BOM detection and falls back cleanly to ASCII for legacy ANSI Pascal/form files. All generated files end with a trailing line break: Delphi `.dproj`/`.groupproj` files omit the `<?xml?>` prolog with 4-space indentation, while Lazarus `.lpk`/`.lpi` files keep the UTF-8 prolog followed by a line break and 2-space indentation.

### Master Configuration (`versionmanager.ini`)

```ini
[Repository]
VersionFile=version.ini
VersionCompatFile=version.txt
VersionIncludeFile=Source/Product_Vers.inc
VersionIncludeTemplate=templates/Product_Vers.inc.template
TemplatesDir=templates
TargetsConfigDir=config/targets
Product=TaurusTLS
Author=TaurusTLS Developers
Copyright=Copyright (c) $(YEAR) $(AUTHOR).  All Rights Reserved.

[Scanner]
ExcludedDirs=.git;.svn;__history;__recovery;Temp;backup;lib;bin;DCU;dcu
```

`Product` is mandatory, rejects `;`, and is applied to `version.txt`, `.inc` (`$(PRODUCT)`), and `Copyright` (`$(PRODUCT)`). `VersionIncludeFile` and `VersionIncludeTemplate` must be configured together (or both omitted). `Author` is optional, rejects `;`, and updates `.inc` (`$(AUTHOR)`), `Copyright` (`$(AUTHOR)`), `.dproj` (`CompanyName`), `.dspec` (`metadata.authors`), and Lazarus `.lpk` (`<Author>`). `Copyright` is optional, supports `$(YEAR)`, `$(PRODUCT)`, and `$(AUTHOR)`, rejects `;`, and updates `.inc` (`$(COPYRIGHT)`), `.dproj` (`LegalCopyright`), and `.dspec` (`metadata.copyright`).

### Master Version Source (`version.ini`) & Compatibility Output (`version.txt`)

`version.ini` is the **master version source** (`LastChange` is stored in UTC ISO-8601 format). The legacy `version.txt` file is generated read-only for backward compatibility only and is never read back by `versionmanager`:

- Committing `version.ini` and running `versionmanager generate` always uses the exact values defined in `version.ini` without modifying it.
- Running `versionmanager bump` always updates `version.ini` (along with configured version artifacts, and targets when `--generate` is specified).

```ini
[Version]
Major=1
Minor=1
Release=0
Build=61
LastChange=2026-12-19T00:00:00Z
```

When `VersionCompatFile` is configured, a read-only `version.txt` is generated automatically (`# Auto-generated file, do not edit`). For `.dspec` packages, versions are emitted as 3-part SemVer (`Major.Minor.SemVerPatch`), where `SemVerPatch = (Release shl 16) or Build`.

### Unified Per-Target Configuration (`targets/**/*.ini`)

```ini
[Target]
Name=MyPackage_RT
Kind=dproj                ; dproj (with paired .dpk for packages) | groupproj | lpk | lpi | dspec
Template=templates/MyPackage_RT.dproj
Output=Packages/Delphi/MyPackage_RT.dproj
PackageType=RunTime       ; RunTime | DesignTime | Application
LibSuffix=auto            ; Optional (Delphi packages): omitted | auto | <version>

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
SearchPaths=Source;Source/Core;$(INDY_PATH)\Lib\System

[Compiler.Debug]
Defines=DEBUG

[Compiler.Release]
Defines=RELEASE
```

Project group (`Kind=groupproj`) targets use `[Group]` to rebuild member projects and dependencies dynamically:

```ini
[Target]
Name=d13_TaurusTLSAll.groupproj
Kind=groupproj
Template=templates/delphi/TaurusTLSAll.groupproj
Output=Packages/d13/TaurusAll.groupproj
PackageType=RunTime

[Group]
Members=d13_TaurusTLS_RT_dproj;d13_TaurusTLS_DT_dproj(d13_TaurusTLS_RT_dproj)
```
