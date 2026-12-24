<#
.SYNOPSIS
  Packages already-built Win64 and Linux64 Release binaries, generates SHA256SUMS.txt,
  and publishes a GitHub Release via gh CLI.

.PARAMETER Tag
  Git tag for the GitHub release (e.g. "v2.0.0").

.PARAMETER Title
  Release title. Defaults to "VersionManager <tag without leading v>".

.PARAMETER Win64Bin
  Path to the built Win64 Release executable.
  Defaults to "Source\Win64\Release\versionmanager.exe".

.PARAMETER Linux64Bin
  Path to the built Linux64 Release binary.
  Defaults to "Source\Linux64\Release\versionmanager".

.PARAMETER OutputDir
  Staging directory for the release artifacts and SHA256SUMS.txt.
  Defaults to "%TEMP%\versionmanager".

.PARAMETER Draft
  Create the GitHub release as a draft.

.PARAMETER DryRun
  Stage artifacts and generate SHA256SUMS.txt without calling gh release create.

.PARAMETER KeepStaging
  Keep the staged OutputDir contents after execution for inspection.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$Tag,
  [string]$Title,
  [string]$Win64Bin = 'Source\Win64\Release\versionmanager.exe',
  [string]$Linux64Bin = 'Source\Linux64\Release\versionmanager',
  [string]$OutputDir = (Join-Path ([System.IO.Path]::GetTempPath()) 'versionmanager'),
  [switch]$Draft,
  [switch]$DryRun,
  [switch]$KeepStaging
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).ProviderPath

function Resolve-RepoPath([string]$PathValue) {
  if ([System.IO.Path]::IsPathRooted($PathValue)) {
    return [System.IO.Path]::GetFullPath($PathValue)
  }
  return [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $PathValue))
}

if ([string]::IsNullOrWhiteSpace($Title)) {
  $Title = "VersionManager $($Tag.TrimStart('v'))"
}

$ResolvedWin64 = Resolve-RepoPath $Win64Bin
$ResolvedLinux64 = Resolve-RepoPath $Linux64Bin
$ResolvedOut = Resolve-RepoPath $OutputDir

if (-not (Test-Path $ResolvedWin64)) {
  throw "Win64 Release binary not found: $ResolvedWin64"
}
if (-not (Test-Path $ResolvedLinux64)) {
  throw "Linux64 Release binary not found: $ResolvedLinux64"
}

$OutPrefix = $ResolvedOut.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
foreach ($Src in @($ResolvedWin64, $ResolvedLinux64)) {
  if ($Src.StartsWith($OutPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Source binary '$Src' cannot be inside OutputDir '$ResolvedOut' because OutputDir is cleaned before and after execution."
  }
}

if (Test-Path $ResolvedOut) {
  Remove-Item -Recurse -Force $ResolvedOut
}
New-Item -ItemType Directory -Force -Path $ResolvedOut | Out-Null

$StagedWin64 = Join-Path $ResolvedOut 'versionmanager.exe'
$StagedLinux64 = Join-Path $ResolvedOut 'versionmanager'

try {
  Copy-Item -Force $ResolvedWin64 $StagedWin64
  Copy-Item -Force $ResolvedLinux64 $StagedLinux64

  $Artifacts = @($StagedWin64, $StagedLinux64)
  $ChecksumLines = New-Object System.Collections.Generic.List[string]

  Write-Host 'Staged release artifacts:'
  foreach ($Artifact in $Artifacts) {
    $Hash = (Get-FileHash -Path $Artifact -Algorithm SHA256).Hash.ToLowerInvariant()
    $Name = Split-Path $Artifact -Leaf
    $Size = (Get-Item $Artifact).Length
    $ChecksumLines.Add("$Hash  $Name")
    Write-Host ("  {0,-20} {1,10:N0} bytes  sha256:{2}" -f $Name, $Size, $Hash)
  }

  $ChecksumsPath = Join-Path $ResolvedOut 'SHA256SUMS.txt'
  [System.IO.File]::WriteAllText($ChecksumsPath, ($ChecksumLines -join "`n") + "`n", (New-Object System.Text.ASCIIEncoding))
  Write-Host ("  {0,-20} {1,10:N0} bytes" -f 'SHA256SUMS.txt', (Get-Item $ChecksumsPath).Length)

  $GhArgs = @(
    'release', 'create', $Tag,
    $StagedWin64, $StagedLinux64, $ChecksumsPath,
    '--title', $Title,
    '--generate-notes'
  )
  if ($Draft) {
    $GhArgs += '--draft'
  }

  if ($DryRun) {
    Write-Host ''
    Write-Host 'Dry run - would execute:'
    $Formatted = ($GhArgs | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    Write-Host "  gh $Formatted"
    return
  }

  if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw 'GitHub CLI (gh) was not found in PATH. Install it or run with -DryRun.'
  }

  & gh @GhArgs
  if ($LASTEXITCODE -ne 0) {
    throw "gh release create failed with exit code $LASTEXITCODE"
  }
}
finally {
  if ((-not $KeepStaging) -and (Test-Path $ResolvedOut)) {
    Remove-Item -Recurse -Force $ResolvedOut
  }
}
