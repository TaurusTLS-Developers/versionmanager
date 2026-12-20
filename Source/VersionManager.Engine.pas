unit VersionManager.Engine;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  VersionManager.Types,
  VersionManager.Logging,
  VersionManager.Config,
  VersionManager.Version,
  VersionManager.Scanner,
  VersionManager.Targets,
  VersionManager.Targets.Delphi,
  VersionManager.Targets.Lazarus;

type
  TVersionManagerEngine = class;

  /// <summary>Shared factory constructing default transformer registries and engine instances for any front-end (CLI or GUI).</summary>
  TVersionManagerFactory = class
  public
    /// <summary>Creates a TTransformerRegistry populated with all Delphi and Lazarus transformers.</summary>
    class function CreateDefaultRegistry: TTransformerRegistry; static;
    /// <summary>Creates a TVersionManagerEngine wired with optional ALogger (may be nil) and ARegistry (non-owning).</summary>
    class function CreateEngine(ALogger: TCustomLogger;
      ARegistry: TTransformerRegistry): TVersionManagerEngine; static;
  end;

  /// <summary>Coordinates configuration loading, versioning, scanning, and target transformation.</summary>
  TVersionManagerEngine = class
  private
    FLogger: TCustomLogger;
    FRegistry: TTransformerRegistry;
    procedure LogDebug(const AFormat: string; const AArgs: array of const);
    procedure LogInfo(const AFormat: string; const AArgs: array of const);
    procedure LogError(const AMessage: string);
    function ResolveConfigPath(ARequest: TEngineRequest): string;
    function LoadMasterConfig(ARequest: TEngineRequest): TMasterConfig;
    function LoadFilteredTargets(ARequest: TEngineRequest;
      AMaster: TMasterConfig): TTargetConfigMap;
    function GetSortedTargetNames(ATargets: TTargetConfigMap): TArray<string>;
    function LoadVersionInfo(AMaster: TMasterConfig): TVersionInfo;
    procedure WriteVersionArtifacts(ARequest: TEngineRequest;
      AMaster: TMasterConfig; const AVersion: TVersionInfo;
      AResult: TEngineResult);
    procedure RunGenerationPipeline(ARequest: TEngineRequest;
      AMaster: TMasterConfig; ATargets: TTargetConfigMap;
      const AVersion: TVersionInfo; AResult: TEngineResult);
    function ExecuteValidate(ARequest: TEngineRequest;
      AResult: TEngineResult): Byte;
    function ExecuteBump(ARequest: TEngineRequest;
      AResult: TEngineResult): Byte;
    function ExecuteGenerate(ARequest: TEngineRequest;
      AResult: TEngineResult): Byte;
  public
    /// <summary>Creates an engine using non-owned optional logger (nil disables logging) and transformer registry.</summary>
    constructor Create(ALogger: TCustomLogger; ARegistry: TTransformerRegistry);
    /// <summary>Maps a domain or runtime exception to its deterministic process exit code.</summary>
    class function MapExceptionToExitCode(AException: Exception): Byte; static;
    /// <summary>Executes ARequest and returns a caller-owned TEngineResult.</summary>
    function Execute(ARequest: TEngineRequest): TEngineResult;
  end;

implementation

{ TVersionManagerFactory }

class function TVersionManagerFactory.CreateDefaultRegistry: TTransformerRegistry;
var
  LRegistry: TTransformerRegistry;
begin
  LRegistry := TTransformerRegistry.Create;
  try
    LRegistry.RegisterTransformer(TDprojTransformer.Create);
    LRegistry.RegisterTransformer(TGroupProjTransformer.Create);
    LRegistry.RegisterTransformer(TDpkTransformer.Create);
    LRegistry.RegisterTransformer(TDspecTransformer.Create);
    LRegistry.RegisterTransformer(TLpkTransformer.Create);
    LRegistry.RegisterTransformer(TLpiTransformer.Create);
    Result := LRegistry;
  except
    LRegistry.Free;
    raise;
  end;
end;

class function TVersionManagerFactory.CreateEngine(ALogger: TCustomLogger;
  ARegistry: TTransformerRegistry): TVersionManagerEngine;
begin
  Result := TVersionManagerEngine.Create(ALogger, ARegistry);
end;

{ TVersionManagerEngine }

constructor TVersionManagerEngine.Create(ALogger: TCustomLogger;
  ARegistry: TTransformerRegistry);
begin
  inherited Create;
  if not Assigned(ARegistry) then
    raise EArgumentNilException.Create('ARegistry');
  FLogger := ALogger;
  FRegistry := ARegistry;
end;

procedure TVersionManagerEngine.LogDebug(const AFormat: string;
  const AArgs: array of const);
begin
  if Assigned(FLogger) then
    FLogger.Debug(AFormat, AArgs);
end;

procedure TVersionManagerEngine.LogInfo(const AFormat: string;
  const AArgs: array of const);
begin
  if Assigned(FLogger) then
    FLogger.Info(AFormat, AArgs);
end;

procedure TVersionManagerEngine.LogError(const AMessage: string);
begin
  if Assigned(FLogger) then
    FLogger.Error(AMessage);
end;

class function TVersionManagerEngine.MapExceptionToExitCode(
  AException: Exception): Byte;
begin
  if AException is EVersionManagerError then
    Result := EVersionManagerError(AException).ExitCode
  else
    Result := ExitCodeUnexpectedError;
end;

function TVersionManagerEngine.ResolveConfigPath(
  ARequest: TEngineRequest): string;
var
  LWorkspace: string;
begin
  LWorkspace := ARequest.WorkspaceDir.Trim;
  if LWorkspace.IsEmpty then
    LWorkspace := GetCurrentDir;

  if ARequest.ConfigPath.Trim.IsEmpty then
    Result := TPathHelper.ResolvePath(LWorkspace, 'versionmanager.ini')
  else
    Result := TPathHelper.ResolvePath(LWorkspace, ARequest.ConfigPath.Trim);
end;

function TVersionManagerEngine.LoadMasterConfig(
  ARequest: TEngineRequest): TMasterConfig;
var
  LConfigPath: string;
  LRepo: TConfigRepository;
begin
  LConfigPath := ResolveConfigPath(ARequest);
  LogDebug('Loading master config: %s', [LConfigPath]);

  LRepo := TConfigRepository.Create;
  try
    Result := LRepo.LoadMasterConfig(LConfigPath, ARequest.WorkspaceDir.Trim);
  finally
    LRepo.Free;
  end;
end;

function TVersionManagerEngine.LoadFilteredTargets(ARequest: TEngineRequest;
  AMaster: TMasterConfig): TTargetConfigMap;
var
  LTargetsDir: string;
  LFilter: TStrings;
  LRepo: TConfigRepository;
  LNames: TArray<string>;
  LName: string;
  LExcluded: string;
begin
  LTargetsDir := TPathHelper.ResolvePath(AMaster.WorkspaceRoot,
    AMaster.TargetsConfigDir);
  if ARequest.Overrides.TargetFilter.Count > 0 then
    LFilter := ARequest.Overrides.TargetFilter
  else
    LFilter := nil;

  LRepo := TConfigRepository.Create(AMaster.MaxFileSizeBytes);
  try
    Result := LRepo.LoadTargetConfigs(LTargetsDir, LFilter);
  finally
    LRepo.Free;
  end;

  if ARequest.Overrides.ExcludeTargets.Count = 0 then
    Exit;

  // Snapshot keys without sorting; order does not matter when removing excluded targets.
  LNames := Result.Keys.ToArray;
  for LName in LNames do
  begin
    for LExcluded in ARequest.Overrides.ExcludeTargets do
    begin
      if SameText(LName, LExcluded.Trim) then
      begin
        LogDebug('Excluding target "%s" by CLI override', [LName]);
        Result.Remove(LName);
        Break;
      end;
    end;
  end;
end;

function TVersionManagerEngine.GetSortedTargetNames(
  ATargets: TTargetConfigMap): TArray<string>;
begin
  Result := ATargets.Keys.ToArray;
  TArray.Sort<string>(Result, TStringComparer.Ordinal);
end;

function TVersionManagerEngine.LoadVersionInfo(
  AMaster: TMasterConfig): TVersionInfo;
var
  LVersionPath: string;
  LStore: TVersionStore;
begin
  LVersionPath := TPathHelper.ResolvePath(AMaster.WorkspaceRoot,
    AMaster.VersionFile);
  LogDebug('Loading version file: %s', [LVersionPath]);

  LStore := TVersionStore.Create(LVersionPath, AMaster.MaxFileSizeBytes);
  try
    Result := LStore.Load;
  finally
    LStore.Free;
  end;
end;

procedure TVersionManagerEngine.WriteVersionArtifacts(ARequest: TEngineRequest;
  AMaster: TMasterConfig; const AVersion: TVersionInfo; AResult: TEngineResult);
var
  LCompatPath: string;
  LCompatWriter: TVersionCompatWriter;
  LIncludePath: string;
  LTemplatePath: string;
  LIncludeWriter: TVersionIncludeWriter;
begin
  if ARequest.DryRun then
    Exit;

  if not AMaster.VersionCompatFile.Trim.IsEmpty then
  begin
    LCompatPath := TPathHelper.ResolvePath(AMaster.WorkspaceRoot,
      AMaster.VersionCompatFile);
    LCompatWriter := TVersionCompatWriter.Create(LCompatPath);
    try
      LCompatWriter.Write(AVersion);
      AResult.UpdatedFiles.Add(LCompatPath);
      LogInfo('Updated version compat file: %s', [LCompatPath]);
    finally
      LCompatWriter.Free;
    end;
  end;

  if not AMaster.VersionIncludeFile.Trim.IsEmpty and
    not AMaster.VersionIncludeTemplate.Trim.IsEmpty then
  begin
    LIncludePath := TPathHelper.ResolvePath(AMaster.WorkspaceRoot,
      AMaster.VersionIncludeFile);
    LTemplatePath := TPathHelper.ResolvePath(AMaster.WorkspaceRoot,
      AMaster.VersionIncludeTemplate);
    LIncludeWriter := TVersionIncludeWriter.Create(LTemplatePath,
      AMaster.MaxFileSizeBytes);
    try
      LIncludeWriter.Write(LIncludePath, AVersion);
      AResult.UpdatedFiles.Add(LIncludePath);
      LogInfo('Updated version include file: %s', [LIncludePath]);
    finally
      LIncludeWriter.Free;
    end;
  end;
end;

procedure TVersionManagerEngine.RunGenerationPipeline(ARequest: TEngineRequest;
  AMaster: TMasterConfig; ATargets: TTargetConfigMap;
  const AVersion: TVersionInfo; AResult: TEngineResult);
var
  LScanner: TSourceScanner;
  LSortedNames: TArray<string>;
  LTargetName: string;
  LTarget: TTargetConfig;
  LTransformer: TCustomTargetTransformer;
  LResolvedFiles: TResolvedTargetFiles;
  LContext: TTransformContext;
  LOutputPath: string;
begin
  // Reuse one scanner instance across targets so the workspace is indexed only once.
  LScanner := TSourceScanner.Create(AMaster);
  try
    LSortedNames := GetSortedTargetNames(ATargets);
    for LTargetName in LSortedNames do
    begin
      LTarget := ATargets[LTargetName];
      LTransformer := FRegistry.ResolveForTarget(LTarget);
      LResolvedFiles := LScanner.ResolveFiles(LTarget, ARequest.Overrides);
      try
        LContext := TTransformContext.Create(AMaster, LTarget, AVersion,
          LResolvedFiles, ARequest.DryRun);
        try
          LogInfo('Transforming target "%s" (dry-run=%s)',
            [LTarget.Name, BoolToStr(ARequest.DryRun, True)]);
          LTransformer.Transform(LContext);
        finally
          LContext.Free;
        end;
      finally
        LResolvedFiles.Free;
      end;

      AResult.ProcessedTargets.Add(LTarget.Name);
      if not ARequest.DryRun then
      begin
        LOutputPath := TPathHelper.ResolvePath(AMaster.WorkspaceRoot,
          LTarget.OutputPath);
        AResult.UpdatedFiles.Add(LOutputPath);
      end;
    end;
  finally
    LScanner.Free;
  end;
end;

function TVersionManagerEngine.ExecuteValidate(ARequest: TEngineRequest;
  AResult: TEngineResult): Byte;
var
  LMaster: TMasterConfig;
  LTargets: TTargetConfigMap;
  LVersion: TVersionInfo;
  LScanner: TSourceScanner;
  LSortedNames: TArray<string>;
  LTargetName: string;
  LTarget: TTargetConfig;
  LTemplatePath: string;
  LResolvedFiles: TResolvedTargetFiles;
begin
  LMaster := LoadMasterConfig(ARequest);
  try
    LTargets := LoadFilteredTargets(ARequest, LMaster);
    try
      LVersion := LoadVersionInfo(LMaster);
      AResult.Version := LVersion;

      LScanner := TSourceScanner.Create(LMaster);
      try
        LSortedNames := GetSortedTargetNames(LTargets);
        for LTargetName in LSortedNames do
        begin
          LTarget := LTargets[LTargetName];
          FRegistry.ResolveForTarget(LTarget);
          LTemplatePath := TPathHelper.ResolvePath(LMaster.WorkspaceRoot,
            LTarget.TemplatePath);
          TSanitizer.ValidateFileSize(LTemplatePath, LMaster.MaxFileSizeBytes);

          LResolvedFiles := LScanner.ResolveFiles(LTarget, ARequest.Overrides);
          try
            LogDebug('Validated target "%s" (%d units, %d forms, %d resources)',
              [LTarget.Name, LResolvedFiles.Units.Count,
               LResolvedFiles.ExplicitForms.Count,
               LResolvedFiles.Resources.Count]);
          finally
            LResolvedFiles.Free;
          end;

          AResult.ProcessedTargets.Add(LTarget.Name);
        end;
      finally
        LScanner.Free;
      end;
    finally
      LTargets.Free;
    end;
  finally
    LMaster.Free;
  end;

  LogInfo('Validation succeeded for %d target(s) (version %s)',
    [AResult.ProcessedTargets.Count, AResult.Version.AsDotString]);
  Result := ExitCodeSuccess;
end;

function TVersionManagerEngine.ExecuteBump(ARequest: TEngineRequest;
  AResult: TEngineResult): Byte;
var
  LMaster: TMasterConfig;
  LTargets: TTargetConfigMap;
  LOldVersion: TVersionInfo;
  LNewVersion: TVersionInfo;
  LVersionPath: string;
  LStore: TVersionStore;
begin
  LMaster := LoadMasterConfig(ARequest);
  try
    LOldVersion := LoadVersionInfo(LMaster);
    LNewVersion := LOldVersion.BumpVersion(ARequest.BumpKind);
    AResult.Version := LNewVersion;

    LogInfo('Bumping version %s -> %s (dry-run=%s)',
      [LOldVersion.AsDotString, LNewVersion.AsDotString,
       BoolToStr(ARequest.DryRun, True)]);

    if not ARequest.DryRun then
    begin
      LVersionPath := TPathHelper.ResolvePath(LMaster.WorkspaceRoot,
        LMaster.VersionFile);
      LStore := TVersionStore.Create(LVersionPath, LMaster.MaxFileSizeBytes);
      try
        LStore.Save(LNewVersion);
        AResult.UpdatedFiles.Add(LVersionPath);
      finally
        LStore.Free;
      end;
    end;

    WriteVersionArtifacts(ARequest, LMaster, LNewVersion, AResult);

    if ARequest.GenerateAfterBump then
    begin
      LTargets := LoadFilteredTargets(ARequest, LMaster);
      try
        RunGenerationPipeline(ARequest, LMaster, LTargets, LNewVersion, AResult);
      finally
        LTargets.Free;
      end;
    end;
  finally
    LMaster.Free;
  end;

  Result := ExitCodeSuccess;
end;

function TVersionManagerEngine.ExecuteGenerate(ARequest: TEngineRequest;
  AResult: TEngineResult): Byte;
var
  LMaster: TMasterConfig;
  LTargets: TTargetConfigMap;
  LVersion: TVersionInfo;
begin
  LMaster := LoadMasterConfig(ARequest);
  try
    LTargets := LoadFilteredTargets(ARequest, LMaster);
    try
      LVersion := LoadVersionInfo(LMaster);
      AResult.Version := LVersion;

      WriteVersionArtifacts(ARequest, LMaster, LVersion, AResult);
      RunGenerationPipeline(ARequest, LMaster, LTargets, LVersion, AResult);
    finally
      LTargets.Free;
    end;
  finally
    LMaster.Free;
  end;

  LogInfo('Generation completed for %d target(s) (version %s)',
    [AResult.ProcessedTargets.Count, AResult.Version.AsDotString]);
  Result := ExitCodeSuccess;
end;

function TVersionManagerEngine.Execute(ARequest: TEngineRequest): TEngineResult;
begin
  Result := TEngineResult.Create;
  if not Assigned(ARequest) then
  begin
    Result.Success := False;
    Result.ExitCode := ExitCodeCliArgumentError;
    Result.Errors.Add('Engine request cannot be nil');
    LogError('Engine request cannot be nil');
    Exit;
  end;

  try
    case ARequest.Action of
      caHelp:
        Result.ExitCode := ExitCodeSuccess;
      caValidate:
        Result.ExitCode := ExecuteValidate(ARequest, Result);
      caBump:
        Result.ExitCode := ExecuteBump(ARequest, Result);
      caGenerate:
        Result.ExitCode := ExecuteGenerate(ARequest, Result);
    else
      begin
        Result.ExitCode := ExitCodeCliArgumentError;
        Result.Errors.Add('No engine action specified');
        LogError('No engine action specified');
      end;
    end;
    Result.Success := (Result.ExitCode = ExitCodeSuccess);
  except
    on E: Exception do
    begin
      Result.Success := False;
      Result.ExitCode := MapExceptionToExitCode(E);
      Result.Errors.Add(E.Message);
      LogError(E.Message);
    end;
  end;
end;

end.
