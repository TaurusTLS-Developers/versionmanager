unit VersionManager.Tests.Targets;

interface

uses
  System.SysUtils,
  System.IOUtils,
  Xml.XMLIntf,
  DUnitX.TestFramework,
  VersionManager.Types,
  VersionManager.Xml,
  VersionManager.Targets;

type
  /// <summary>Minimal concrete XML transformer used to test base pipeline and registry behavior.</summary>
  TMockXmlTransformer = class(TXmlTargetTransformerBase)
  private
    FKind: TTargetKind;
    FRequiredPrefix: string;
    FTransformCalls: Integer;
  protected
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    constructor Create(AKind: TTargetKind; const ARequiredPrefix: string = '');
    function GetKind: TTargetKind; override;
    function CanHandle(ATarget: TTargetConfig): Boolean; override;
    function RelativePathProbe(AContext: TTransformContext;
      const AWorkspaceRelPath: string): string;
    property TransformCalls: Integer read FTransformCalls;
  end;

  [TestFixture]
  TVersionManagerTargetsTests = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure TransformerBase_MakeRelativeToOutput_ComputesParentSameAndSubdirPathsForToolchains;

    [Test]
    procedure XmlTargetTransformerBase_Transform_LoadsMutatesAndSavesOrRespectsDryRun;

    [Test]
    procedure XmlTargetTransformerBase_Transform_RejectsInvalidContextAndMissingTemplate;

    [Test]
    procedure TransformerRegistry_RegisterResolveAndFallback_MatchesByKindAndCanHandle;
  end;

implementation

{ TMockXmlTransformer }

constructor TMockXmlTransformer.Create(AKind: TTargetKind;
  const ARequiredPrefix: string);
begin
  inherited Create;
  FKind := AKind;
  FRequiredPrefix := ARequiredPrefix;
end;

function TMockXmlTransformer.GetKind: TTargetKind;
begin
  Result := FKind;
end;

function TMockXmlTransformer.CanHandle(ATarget: TTargetConfig): Boolean;
begin
  Result := inherited CanHandle(ATarget) and
    ((FRequiredPrefix = '') or ATarget.Name.StartsWith(FRequiredPrefix, True));
end;

procedure TMockXmlTransformer.TransformDocument(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LNode: IXMLNode;
begin
  Inc(FTransformCalls);
  LNode := TXmlNodeEditor.EnsurePath(ADoc.DocumentElement, 'Version');
  TXmlNodeEditor.SetAttribute(LNode, 'Value', AContext.VersionInfo.AsDotString);
end;

function TMockXmlTransformer.RelativePathProbe(AContext: TTransformContext;
  const AWorkspaceRelPath: string): string;
begin
  Result := MakeRelativeToOutput(AContext, AWorkspaceRelPath);
end;

{ TVersionManagerTargetsTests }

procedure TVersionManagerTargetsTests.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'TargetsTest');
  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
  TDirectory.CreateDirectory(FTempDir);
end;

procedure TVersionManagerTargetsTests.TearDown;
begin
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure TVersionManagerTargetsTests.TransformerBase_MakeRelativeToOutput_ComputesParentSameAndSubdirPathsForToolchains;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LContext: TTransformContext;
  LTransformer: TMockXmlTransformer;
  LVersion: TVersionInfo;
begin
  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TMockXmlTransformer.Create(tkDproj);
  try
    LMaster.WorkspaceRoot := FTempDir;
    LVersion := TVersionInfo.CreateUTC('Sample', 1, 0, 0, 1, 1.0);

    LTarget.Name := 'Pkg_Delphi';
    LTarget.Kind := tkDproj;
    LTarget.Toolchain := tcDelphi;
    LTarget.OutputPath := 'Packages/Delphi/Pkg.dproj';

    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      Assert.AreEqual('..\..\Source\Core\Unit.pas',
        LTransformer.RelativePathProbe(LContext, 'Source/Core/Unit.pas'));
      Assert.AreEqual('Sibling.pas',
        LTransformer.RelativePathProbe(LContext, 'Packages/Delphi/Sibling.pas'));
      Assert.AreEqual('Sub\Helper.pas',
        LTransformer.RelativePathProbe(LContext, 'Packages/Delphi/Sub/Helper.pas'));
    finally
      LContext.Free;
    end;

    LTarget.Toolchain := tcLazarus;
    LTarget.OutputPath := 'Packages/Lazarus/pkg.lpk';
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      Assert.AreEqual('../../Source/Core/Unit.pas',
        LTransformer.RelativePathProbe(LContext, 'Source/Core/Unit.pas'));
    finally
      LContext.Free;
    end;
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerTargetsTests.XmlTargetTransformerBase_Transform_LoadsMutatesAndSavesOrRespectsDryRun;
var
  LTemplatePath: string;
  LOutputPath: string;
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LContext: TTransformContext;
  LTransformer: TMockXmlTransformer;
  LVersion: TVersionInfo;
  LXmlIO: TXmlDocumentIO;
  LDoc: IXMLDocument;
begin
  LTemplatePath := TPath.Combine(FTempDir, 'template.dproj');
  LOutputPath := TPath.Combine(TPath.Combine(FTempDir, 'out'), 'generated.dproj');
  TFile.WriteAllText(LTemplatePath, '<Project><Name>Demo</Name></Project>', TEncoding.UTF8);

  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TMockXmlTransformer.Create(tkDproj);
  LXmlIO := TXmlDocumentIO.Create;
  try
    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'Demo';
    LTarget.Kind := tkDproj;
    LTarget.TemplatePath := 'template.dproj';
    LTarget.OutputPath := 'out/generated.dproj';
    LVersion := TVersionInfo.CreateUTC('Demo', 2, 3, 4, 5, 1.0);

    // DryRun invokes TransformDocument without writing the output file.
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, True);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    Assert.AreEqual(1, LTransformer.TransformCalls);
    Assert.IsFalse(TFile.Exists(LOutputPath));

    // Normal run writes mutated XML output.
    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      LTransformer.Transform(LContext);
    finally
      LContext.Free;
    end;
    Assert.AreEqual(2, LTransformer.TransformCalls);
    Assert.IsTrue(TFile.Exists(LOutputPath));

    LDoc := LXmlIO.LoadFromFile(LOutputPath);
    Assert.AreEqual('2.3.4.5',
      TXmlNodeQuery.GetAttribute(
        TXmlNodeQuery.FindByPath(LDoc.DocumentElement, 'Version'),
        'Value'));
  finally
    LXmlIO.Free;
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerTargetsTests.XmlTargetTransformerBase_Transform_RejectsInvalidContextAndMissingTemplate;
var
  LMaster: TMasterConfig;
  LTarget: TTargetConfig;
  LFiles: TResolvedTargetFiles;
  LContext: TTransformContext;
  LTransformer: TMockXmlTransformer;
  LVersion: TVersionInfo;
begin
  LMaster := TMasterConfig.Create;
  LTarget := TTargetConfig.Create;
  LFiles := TResolvedTargetFiles.Create;
  LTransformer := TMockXmlTransformer.Create(tkDproj);
  try
    Assert.WillRaise(
      procedure
      begin
        LTransformer.Transform(nil);
      end,
      ETargetTransformError);

    LMaster.WorkspaceRoot := FTempDir;
    LTarget.Name := 'NoTpl';
    LTarget.Kind := tkDproj;
    LTarget.OutputPath := 'out.dproj';
    LVersion := TVersionInfo.CreateUTC('Demo', 1, 0, 0, 0, 1.0);

    LContext := TTransformContext.Create(LMaster, LTarget, LVersion, LFiles, False);
    try
      Assert.WillRaise(
        procedure
        begin
          LTransformer.Transform(LContext);
        end,
        ETargetTransformError);
    finally
      LContext.Free;
    end;
  finally
    LTransformer.Free;
    LFiles.Free;
    LTarget.Free;
    LMaster.Free;
  end;
end;

procedure TVersionManagerTargetsTests.TransformerRegistry_RegisterResolveAndFallback_MatchesByKindAndCanHandle;
var
  LRegistry: TTransformerRegistry;
  LSpecial: TMockXmlTransformer;
  LDefault: TMockXmlTransformer;
  LTarget: TTargetConfig;
  LResolved: TCustomTargetTransformer;
begin
  LRegistry := TTransformerRegistry.Create;
  LTarget := TTargetConfig.Create;
  try
    Assert.WillRaise(
      procedure
      begin
        LRegistry.RegisterTransformer(nil);
      end,
      EArgumentNilException);

    LSpecial := TMockXmlTransformer.Create(tkDproj, 'Special');
    LDefault := TMockXmlTransformer.Create(tkDproj);
    LRegistry.RegisterTransformer(LSpecial);
    LRegistry.RegisterTransformer(LDefault);

    Assert.IsTrue(LRegistry.HasTransformerFor(tkDproj));
    Assert.IsFalse(LRegistry.HasTransformerFor(tkLpk));

    LTarget.Name := 'Special_RT';
    LTarget.Kind := tkDproj;
    LResolved := LRegistry.ResolveForTarget(LTarget);
    Assert.AreSame(LSpecial, LResolved);

    LTarget.Name := 'General_RT';
    LResolved := LRegistry.ResolveForTarget(LTarget);
    Assert.AreSame(LDefault, LResolved);

    LTarget.Kind := tkLpk;
    Assert.IsFalse(LRegistry.TryResolveForTarget(LTarget, LResolved));
    Assert.WillRaise(
      procedure
      begin
        LRegistry.ResolveForTarget(LTarget);
      end,
      ETargetTransformError);
  finally
    LTarget.Free;
    LRegistry.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TVersionManagerTargetsTests);

end.
