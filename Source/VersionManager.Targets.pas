unit VersionManager.Targets;

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Xml.XMLIntf,
  VersionManager.Types,
  VersionManager.Xml;

type
  /// <summary>Abstract base contract for all target project/package artifact transformers.</summary>
  TCustomTargetTransformer = class abstract
  protected
    /// <summary>Validates that AContext, its configs, and resolved files are assigned.</summary>
    procedure ValidateContext(AContext: TTransformContext); virtual;
    /// <summary>Resolves the target template path against WorkspaceRoot, raising if empty.</summary>
    function ResolveTemplatePath(AContext: TTransformContext): string; virtual;
    /// <summary>Resolves the target output path against WorkspaceRoot, raising if empty.</summary>
    function ResolveOutputPath(AContext: TTransformContext): string; virtual;
    /// <summary>Computes a toolchain-formatted relative path from the output directory to AWorkspaceRelPath.</summary>
    function MakeRelativeToOutput(AContext: TTransformContext;
      const AWorkspaceRelPath: string): string; virtual;
  public
    /// <summary>Returns the primary TTargetKind handled by this transformer.</summary>
    function GetKind: TTargetKind; virtual; abstract;
    /// <summary>Returns True if this transformer can generate the given target configuration.</summary>
    function CanHandle(ATarget: TTargetConfig): Boolean; virtual;
    /// <summary>Transforms and writes the target artifact described by AContext.</summary>
    procedure Transform(AContext: TTransformContext); virtual; abstract;
  end;

  /// <summary>Template-method base class for XML-backed target transformers using OmniXMLDom.</summary>
  TXmlTargetTransformerBase = class abstract(TCustomTargetTransformer)
  protected
    /// <summary>Controls whether saved XML output is auto-indented.</summary>
    function PrettyPrintOutput: Boolean; virtual;
    /// <summary>Controls whether the leading XML declaration prolog is omitted from serialized output.</summary>
    function OmitXmlDeclaration: Boolean; virtual;
    /// <summary>Returns the number of spaces per nesting level when PrettyPrintOutput is True.</summary>
    function XmlIndentSize: Integer; virtual;
    /// <summary>Mutates the loaded template XML DOM in-place for the target described by AContext.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); virtual; abstract;
  public
    /// <summary>Loads the XML template, delegates mutation to TransformDocument, and saves unless DryRun.</summary>
    procedure Transform(AContext: TTransformContext); override;
  end;

  /// <summary>Owned list of transformers registered for a single TTargetKind.</summary>
  TTargetTransformerList = TObjectList<TCustomTargetTransformer>;

  /// <summary>Owned lookup table mapping target kinds to ordered transformer lists.</summary>
  TTargetTransformerMap = TObjectDictionary<TTargetKind, TTargetTransformerList>;

  /// <summary>Owns and resolves registered target transformers by kind and CanHandle predicate.</summary>
  TTransformerRegistry = class
  private
    FMap: TTargetTransformerMap;
  public
    /// <summary>Creates an empty registry owning all registered transformer instances.</summary>
    constructor Create;
    /// <summary>Releases all registered transformer instances and internal lookup storage.</summary>
    destructor Destroy; override;
    /// <summary>Registers ATransformer under its GetKind key and transfers ownership to the registry.</summary>
    procedure RegisterTransformer(ATransformer: TCustomTargetTransformer);
    /// <summary>Attempts to find the first registered transformer matching ATarget.</summary>
    function TryResolveForTarget(ATarget: TTargetConfig;
      out ATransformer: TCustomTargetTransformer): Boolean;
    /// <summary>Resolves the matching transformer for ATarget or raises ETargetTransformError.</summary>
    function ResolveForTarget(ATarget: TTargetConfig): TCustomTargetTransformer;
    /// <summary>Returns True if at least one transformer is registered for AKind.</summary>
    function HasTransformerFor(AKind: TTargetKind): Boolean;
  end;

implementation

{ TCustomTargetTransformer }

procedure TCustomTargetTransformer.ValidateContext(AContext: TTransformContext);
begin
  if AContext = nil then
    raise ETargetTransformError.Create('Transform context cannot be nil');
  if AContext.MasterConfig = nil then
    raise ETargetTransformError.Create('Master configuration cannot be nil');
  if AContext.TargetConfig = nil then
    raise ETargetTransformError.Create('Target configuration cannot be nil');
  if AContext.ResolvedFiles = nil then
    raise ETargetTransformError.Create('Resolved target files cannot be nil',
      AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);
end;

function TCustomTargetTransformer.ResolveTemplatePath(
  AContext: TTransformContext): string;
var
  LRaw: string;
begin
  LRaw := AContext.TargetConfig.TemplatePath.Trim;
  if LRaw.IsEmpty then
    raise ETargetTransformError.Create(
      Format('Target "%s" does not specify a template path', [AContext.TargetConfig.Name]),
      AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);

  Result := AContext.MasterConfig.ResolveConfigFile(LRaw);
  if not TFile.Exists(Result) then
    raise ETargetTransformError.Create(
      Format('Template file not found for target "%s": %s',
        [AContext.TargetConfig.Name, Result]),
      AContext.TargetConfig.Name, Result);
end;

function TCustomTargetTransformer.ResolveOutputPath(
  AContext: TTransformContext): string;
var
  LRaw: string;
begin
  LRaw := AContext.TargetConfig.OutputPath.Trim;
  if LRaw.IsEmpty then
    raise ETargetTransformError.Create(
      Format('Target "%s" does not specify an output path', [AContext.TargetConfig.Name]),
      AContext.TargetConfig.Name, '');

  Result := TPathHelper.ResolvePath(AContext.MasterConfig.WorkspaceRoot, LRaw);
end;

function TCustomTargetTransformer.MakeRelativeToOutput(AContext: TTransformContext;
  const AWorkspaceRelPath: string): string;
var
  LOutputDir: string;
  LTargetFull: string;
  LBaseSegs: TArray<string>;
  LTargetSegs: TArray<string>;
  LCommonCount: Integer;
  LMaxCommon: Integer;
  LParts: TStringList;
  I: Integer;
begin
  if AWorkspaceRelPath.Trim.IsEmpty then
    Exit('');

  // Preserve MSBuild/IDE macro paths (e.g. $(INDY)) verbatim instead of resolving against WorkspaceRoot.
  if AWorkspaceRelPath.Trim.StartsWith('$(') then
    Exit(TPathHelper.FormatTargetPath(AWorkspaceRelPath.Trim,
      AContext.TargetConfig.Toolchain));

  LOutputDir := TPath.GetDirectoryName(ResolveOutputPath(AContext));
  LTargetFull := TPathHelper.ResolvePath(AContext.MasterConfig.WorkspaceRoot,
    AWorkspaceRelPath);

  LBaseSegs := LOutputDir.Replace('\', '/').Split(['/'], TStringSplitOptions.ExcludeEmpty);
  LTargetSegs := LTargetFull.Replace('\', '/').Split(['/'], TStringSplitOptions.ExcludeEmpty);

  LMaxCommon := Length(LBaseSegs);
  if Length(LTargetSegs) < LMaxCommon then
    LMaxCommon := Length(LTargetSegs);

  LCommonCount := 0;
  while (LCommonCount < LMaxCommon) and
    SameText(LBaseSegs[LCommonCount], LTargetSegs[LCommonCount]) do
    Inc(LCommonCount);

  if LCommonCount = 0 then
    Exit(TPathHelper.FormatTargetPath(LTargetFull, AContext.TargetConfig.Toolchain));

  LParts := TStringList.Create;
  try
    LParts.StrictDelimiter := True;
    LParts.Delimiter := '/';
    for I := LCommonCount to High(LBaseSegs) do
      LParts.Add('..');
    for I := LCommonCount to High(LTargetSegs) do
      LParts.Add(LTargetSegs[I]);
    Result := TPathHelper.FormatTargetPath(LParts.DelimitedText,
      AContext.TargetConfig.Toolchain);
  finally
    LParts.Free;
  end;
end;

function TCustomTargetTransformer.CanHandle(ATarget: TTargetConfig): Boolean;
begin
  Result := (ATarget <> nil) and (ATarget.Kind = GetKind);
end;

{ TXmlTargetTransformerBase }

function TXmlTargetTransformerBase.PrettyPrintOutput: Boolean;
begin
  Result := True;
end;

function TXmlTargetTransformerBase.OmitXmlDeclaration: Boolean;
begin
  Result := False;
end;

function TXmlTargetTransformerBase.XmlIndentSize: Integer;
begin
  Result := 2;
end;

procedure TXmlTargetTransformerBase.Transform(AContext: TTransformContext);
var
  LTemplatePath: string;
  LOutputPath: string;
  LXmlIO: TXmlDocumentIO;
  LDoc: IXMLDocument;
begin
  ValidateContext(AContext);
  LTemplatePath := ResolveTemplatePath(AContext);
  LOutputPath := ResolveOutputPath(AContext);

  LXmlIO := TXmlDocumentIO.Create(AContext.MasterConfig.MaxFileSizeBytes,
    PrettyPrintOutput);
  try
    LXmlIO.OmitXmlDeclaration := OmitXmlDeclaration;
    LXmlIO.IndentSize := XmlIndentSize;
    LDoc := LXmlIO.LoadFromFile(LTemplatePath);
    TransformDocument(LDoc, AContext);
    if not AContext.DryRun then
      LXmlIO.SaveToFile(LDoc, LOutputPath);
  finally
    LXmlIO.Free;
  end;
end;

{ TTransformerRegistry }

constructor TTransformerRegistry.Create;
begin
  inherited Create;
  FMap := TTargetTransformerMap.Create([doOwnsValues]);
end;

destructor TTransformerRegistry.Destroy;
begin
  FreeAndNil(FMap);
  inherited Destroy;
end;

procedure TTransformerRegistry.RegisterTransformer(
  ATransformer: TCustomTargetTransformer);
var
  LKind: TTargetKind;
  LList: TTargetTransformerList;
begin
  if ATransformer = nil then
    raise EArgumentNilException.Create('ATransformer');

  LKind := ATransformer.GetKind;
  if not FMap.TryGetValue(LKind, LList) then
  begin
    LList := TTargetTransformerList.Create(True);
    FMap.Add(LKind, LList);
  end;
  LList.Add(ATransformer);
end;

function TTransformerRegistry.TryResolveForTarget(ATarget: TTargetConfig;
  out ATransformer: TCustomTargetTransformer): Boolean;
var
  LList: TTargetTransformerList;
  LCandidate: TCustomTargetTransformer;
begin
  ATransformer := nil;
  if ATarget = nil then
    Exit(False);

  if not FMap.TryGetValue(ATarget.Kind, LList) then
    Exit(False);

  for LCandidate in LList do
  begin
    if LCandidate.CanHandle(ATarget) then
    begin
      ATransformer := LCandidate;
      Exit(True);
    end;
  end;
  Result := False;
end;

function TTransformerRegistry.ResolveForTarget(
  ATarget: TTargetConfig): TCustomTargetTransformer;
begin
  if not TryResolveForTarget(ATarget, Result) then
  begin
    if ATarget = nil then
      raise ETargetTransformError.Create('Cannot resolve transformer for a nil target')
    else
      raise ETargetTransformError.Create(
        Format('No transformer registered for target "%s"', [ATarget.Name]),
        ATarget.Name, ATarget.OutputPath);
  end;
end;

function TTransformerRegistry.HasTransformerFor(AKind: TTargetKind): Boolean;
var
  LList: TTargetTransformerList;
begin
  Result := FMap.TryGetValue(AKind, LList) and (LList.Count > 0);
end;

end.
