unit VersionManager.Targets.Delphi;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  Xml.XMLIntf,
  VersionManager.Types,
  VersionManager.Xml,
  VersionManager.Targets;

type
  /// <summary>Transforms Delphi .dproj XML templates with version info, unit references, and compiler settings.</summary>
  TDprojTransformer = class(TXmlTargetTransformerBase)
  private
    function UpdateVerInfoKeys(const AExistingKeys: string;
      const AVersion: TVersionInfo; const AOldBaseName: string = '';
      const ANewBaseName: string = ''; const ACopyright: string = '';
      const AAuthor: string = ''): string;
    procedure SetOrUpdateChildText(const AParent: IXMLNode;
      const ATagName, AValue: string);
    procedure SyncProjectIdentity(const ADoc: IXMLDocument;
      AContext: TTransformContext; out AOldBaseName, ANewBaseName: string);
    procedure UpdateVersionInfo(const ADoc: IXMLDocument;
      const AVersion: TVersionInfo; const AOldBaseName: string = '';
      const ANewBaseName: string = ''; const ACopyright: string = '';
      const AAuthor: string = '');
    procedure UpdateDllSuffix(const ADoc: IXMLDocument;
      const ALibSuffix: string);
    function FindUnitsItemGroup(const ARoot: IXMLNode): IXMLNode;
    procedure UpdateDependencies(const AItemGroup: IXMLNode;
      AContext: TTransformContext);
    procedure UpdateUnitReferences(const ADoc: IXMLDocument;
      AContext: TTransformContext);
    function ResolvePropertyGroupConditionKey(const ACondName: string): string;
    function FindPropertyGroupByKey(const ARoot: IXMLNode;
      const AConditionKey: string): IXMLNode;
    procedure MergeSemicolonProperty(const AGroup: IXMLNode;
      const ATagName, AMacroName: string; AItems: TStrings);
    procedure ApplyCompilerConditions(const ADoc: IXMLDocument;
      AContext: TTransformContext);
  protected
    /// <summary>Omits the XML declaration prolog to match RAD Studio .dproj formatting.</summary>
    function OmitXmlDeclaration: Boolean; override;
    /// <summary>Uses 4-space indentation to match RAD Studio .dproj formatting.</summary>
    function XmlIndentSize: Integer; override;
    /// <summary>Updates identity, version metadata, dependencies, unit references, and compiler settings on ADoc.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    /// <summary>Returns tkDproj.</summary>
    function GetKind: TTargetKind; override;
    /// <summary>Transforms the .dproj template and, for RunTime/DesignTime packages, its paired .dpk template.</summary>
    procedure Transform(AContext: TTransformContext); override;
  end;

  /// <summary>Transforms Delphi .groupproj XML templates, preserving template XML when [Group] Members is empty.</summary>
  TGroupProjTransformer = class(TXmlTargetTransformerBase)
  private
    function FindProjectsItemGroup(const ARoot: IXMLNode): IXMLNode;
    procedure AddProjectTarget(const ARoot: IXMLNode; const AName,
      ADependsOn, AProjectPath, ASubTarget: string; AInsertIndex: Integer);
    procedure AddAggregateTarget(const ARoot: IXMLNode; const AName,
      ACallTargets: string; AInsertIndex: Integer);
  protected
    /// <summary>Omits the XML declaration prolog to match RAD Studio .groupproj formatting.</summary>
    function OmitXmlDeclaration: Boolean; override;
    /// <summary>Uses 4-space indentation to match RAD Studio .groupproj formatting.</summary>
    function XmlIndentSize: Integer; override;
    /// <summary>Rebuilds groupproj member projects and MSBuild targets when [Group] Members is populated.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    /// <summary>Returns tkGroupProj.</summary>
    function GetKind: TTargetKind; override;
  end;

  /// <summary>Transforms Delphi .dpk package source templates by updating package name, requires, contains, and resource directives.</summary>
  TDpkTransformer = class(TCustomTargetTransformer)
  private
    function ReadValidatedTemplate(const ATemplatePath: string;
      AMaxBytes: Int64): string;
    function UpdatePackageName(const ASource, AOutputPath,
      ATargetName: string): string;
    function UpdateLibSuffix(const ASource, ALibSuffix: string): string;
    function UpdateRequires(const ASource: string;
      AContext: TTransformContext): string;
    function BuildContainsBlock(AContext: TTransformContext): string;
    function ReplaceOrInsertContains(const ASource,
      AContainsBlock: string): string;
    function InjectResourceDirectives(const ASource: string;
      AContext: TTransformContext): string;
  public
    /// <summary>Returns tkDproj because .dpk files are paired with Delphi package .dproj targets.</summary>
    function GetKind: TTargetKind; override;
    /// <summary>Resolves and verifies the paired .dpk template derived from AContext.TargetConfig.TemplatePath.</summary>
    function ResolvePairedDpkTemplatePath(AContext: TTransformContext): string;
    /// <summary>Updates paired .dpk package identity, requires, contains, and resource directives, writing UTF-8 (no BOM) unless DryRun.</summary>
    procedure Transform(AContext: TTransformContext); override;
  end;

  /// <summary>Transforms Delphi Package Manager (.dspec) files in either YAML or JSON format.</summary>
  TDspecTransformer = class(TCustomTargetTransformer)
  private
    function ReadValidatedTemplate(const ATemplatePath: string;
      AMaxBytes: Int64): string;
    function FormatYamlScalar(const AValue: string): string;
    function UpdateJsonSpec(const ASource, AVersionStr,
      ATargetName: string; const ACopyright: string = '';
      const AAuthor: string = ''): string;
    function UpdateYamlSpec(const ASource, AVersionStr,
      ATargetName: string; const ACopyright: string = '';
      const AAuthor: string = ''): string;
  public
    /// <summary>Returns tkDspec.</summary>
    function GetKind: TTargetKind; override;
    /// <summary>Updates package version and optional copyright in the .dspec template, writing UTF-8 (no BOM) unless DryRun.</summary>
    procedure Transform(AContext: TTransformContext); override;
  end;

implementation

{ TDprojTransformer }

function TDprojTransformer.GetKind: TTargetKind;
begin
  Result := tkDproj;
end;

function TDprojTransformer.OmitXmlDeclaration: Boolean;
begin
  Result := True;
end;

function TDprojTransformer.XmlIndentSize: Integer;
begin
  Result := 4;
end;

function TDprojTransformer.UpdateVerInfoKeys(const AExistingKeys: string;
  const AVersion: TVersionInfo; const AOldBaseName,
  ANewBaseName, ACopyright, AAuthor: string): string;
var
  LEntries: TArray<string>;
  LResult: TStringList;
  LEntry: string;
  LEqPos: Integer;
  LKey: string;
  LKeyLower: string;
  LVal: string;
  LDotVersion: string;
  LShortVersion: string;
  LRenameActive: Boolean;
begin
  LDotVersion := AVersion.AsDotString;
  LShortVersion := Format('%d.%d.%d', [AVersion.Major, AVersion.Minor, AVersion.Release]);
  LRenameActive := (not AOldBaseName.IsEmpty) and (not ANewBaseName.IsEmpty) and
    (not SameText(AOldBaseName, ANewBaseName));

  LEntries := AExistingKeys.Split([';'], TStringSplitOptions.ExcludeEmpty);
  LResult := TStringList.Create;
  try
    for LEntry in LEntries do
    begin
      LEqPos := Pos('=', LEntry);
      if LEqPos <= 1 then
      begin
        LResult.Add(LEntry);
        Continue;
      end;

      LKey := Copy(LEntry, 1, LEqPos - 1);
      LVal := Copy(LEntry, LEqPos + 1, MaxInt);
      // Update Windows, Apple, and Android version keys while preserving all other platform entries.
      LKeyLower := LKey.Trim.ToLower;
      if (LKeyLower = 'fileversion') or (LKeyLower = 'productversion') or
        (LKeyLower = 'cfbundleversion') then
        LResult.Add(LKey + '=' + LDotVersion)
      else if (LKeyLower = 'versionname') or (LKeyLower = 'cfbundleshortversionstring') then
        LResult.Add(LKey + '=' + LShortVersion)
      else if (LKeyLower = 'versioncode') then
        LResult.Add(LKey + '=' + IntToStr(AVersion.Build))
      else if (not ACopyright.IsEmpty) and (LKeyLower = 'legalcopyright') then
        LResult.Add(LKey + '=' + ACopyright)
      else if (not AAuthor.IsEmpty) and (LKeyLower = 'companyname') then
        LResult.Add(LKey + '=' + AAuthor)
      else if LRenameActive and
        ((LKeyLower = 'internalname') or (LKeyLower = 'originalfilename')) and
        LVal.StartsWith(AOldBaseName + '.', True) then
        LResult.Add(LKey + '=' + ANewBaseName +
          Copy(LVal, Length(AOldBaseName) + 1, MaxInt))
      else
        LResult.Add(LEntry);
    end;
    Result := string.Join(';', LResult.ToStringArray);
  finally
    LResult.Free;
  end;
end;

procedure TDprojTransformer.SetOrUpdateChildText(const AParent: IXMLNode;
  const ATagName, AValue: string);
var
  LNode: IXMLNode;
begin
  LNode := TXmlNodeQuery.FindByPath(AParent, ATagName);
  if LNode = nil then
    LNode := AParent.AddChild(ATagName);
  LNode.Text := AValue;
end;

procedure TDprojTransformer.SyncProjectIdentity(const ADoc: IXMLDocument;
  AContext: TTransformContext; out AOldBaseName, ANewBaseName: string);
var
  LGroups: TXmlNodeList;
  LGroup: IXMLNode;
  LNode: IXMLNode;
  LMainExt: string;
  LSourceNode: IXMLNode;
begin
  AOldBaseName := '';
  ANewBaseName := TPath.GetFileNameWithoutExtension(
    AContext.TargetConfig.OutputPath.Trim);
  if ANewBaseName.IsEmpty then
    Exit;

  LGroups := TXmlNodeQuery.FindAllByTag(ADoc.DocumentElement, 'PropertyGroup', False);
  try
    // Discover template's original basename from <MainSource> before renaming.
    for LGroup in LGroups do
    begin
      LNode := TXmlNodeQuery.FindByPath(LGroup, 'MainSource');
      if Assigned(LNode) and not LNode.Text.Trim.IsEmpty then
      begin
        AOldBaseName := TPath.GetFileNameWithoutExtension(LNode.Text.Trim);
        LMainExt := TPath.GetExtension(LNode.Text.Trim);
        if not SameText(AOldBaseName, ANewBaseName) then
          LNode.Text := ANewBaseName + LMainExt;
        Break;
      end;
    end;

    if AOldBaseName.IsEmpty or SameText(AOldBaseName, ANewBaseName) then
      Exit;

    for LGroup in LGroups do
    begin
      LNode := TXmlNodeQuery.FindByPath(LGroup, 'ProjectName');
      if Assigned(LNode) and SameText(LNode.Text.Trim, AOldBaseName) then
        LNode.Text := ANewBaseName;

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'SanitizedProjectName');
      if Assigned(LNode) and SameText(LNode.Text.Trim, AOldBaseName) then
        LNode.Text := ANewBaseName;
    end;
  finally
    LGroups.Free;
  end;

  LSourceNode := TXmlNodeQuery.FindByAttribute(ADoc.DocumentElement,
    'Source', 'Name', 'MainSource', True);
  if Assigned(LSourceNode) and not LSourceNode.Text.Trim.IsEmpty then
    LSourceNode.Text := ANewBaseName + TPath.GetExtension(LSourceNode.Text.Trim);
end;

procedure TDprojTransformer.UpdateVersionInfo(const ADoc: IXMLDocument;
  const AVersion: TVersionInfo; const AOldBaseName, ANewBaseName,
  ACopyright, AAuthor: string);
var
  LGroups: TXmlNodeList;
  LGroup: IXMLNode;
  LBaseGroup: IXMLNode;
  LCond: string;
  LNode: IXMLNode;
begin
  LBaseGroup := nil;
  LGroups := TXmlNodeQuery.FindAllByTag(ADoc.DocumentElement, 'PropertyGroup', False);
  try
    for LGroup in LGroups do
    begin
      LCond := TXmlNodeQuery.GetAttribute(LGroup, 'Condition');
      // Track the Base group (or explicit Label="Version" group) so missing VerInfo_* nodes are created once.
      if (not Assigned(LBaseGroup)) and
        (LCond.Contains('''$(Base)''!=''''') or
         TXmlNodeQuery.GetAttribute(LGroup, 'Label').Equals('Version')) then
        LBaseGroup := LGroup;

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_MajorVer');
      if Assigned(LNode) then
        LNode.Text := IntToStr(AVersion.Major);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_MinorVer');
      if Assigned(LNode) then
        LNode.Text := IntToStr(AVersion.Minor);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_Release');
      if Assigned(LNode) then
        LNode.Text := IntToStr(AVersion.Release);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_Build');
      if Assigned(LNode) then
        LNode.Text := IntToStr(AVersion.Build);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_Keys');
      if Assigned(LNode) and (not LNode.Text.Trim.IsEmpty) then
        LNode.Text := UpdateVerInfoKeys(LNode.Text, AVersion,
          AOldBaseName, ANewBaseName, ACopyright, AAuthor);
    end;
  finally
    LGroups.Free;
  end;

  if not Assigned(LBaseGroup) then
    LBaseGroup := TXmlNodeEditor.EnsurePath(ADoc.DocumentElement, 'PropertyGroup');

  SetOrUpdateChildText(LBaseGroup, 'VerInfo_MajorVer', IntToStr(AVersion.Major));
  SetOrUpdateChildText(LBaseGroup, 'VerInfo_MinorVer', IntToStr(AVersion.Minor));
  SetOrUpdateChildText(LBaseGroup, 'VerInfo_Release', IntToStr(AVersion.Release));
  SetOrUpdateChildText(LBaseGroup, 'VerInfo_Build', IntToStr(AVersion.Build));
end;

function TDprojTransformer.FindUnitsItemGroup(const ARoot: IXMLNode): IXMLNode;
var
  LGroups: TXmlNodeList;
  LGroup: IXMLNode;
begin
  Result := TXmlNodeQuery.FindByAttribute(ARoot, 'ItemGroup', 'Label', 'Units', False);
  if Result <> nil then
    Exit;

  LGroups := TXmlNodeQuery.FindAllByTag(ARoot, 'ItemGroup', False);
  try
    for LGroup in LGroups do
    begin
      if TXmlNodeQuery.FindByPath(LGroup, 'DelphiCompile') <> nil then
        Exit(LGroup);
    end;
    if LGroups.Count > 0 then
      Result := LGroups[0]
    else
      Result := ARoot.AddChild('ItemGroup');
  finally
    LGroups.Free;
  end;
end;

procedure TDprojTransformer.UpdateDependencies(const AItemGroup: IXMLNode;
  AContext: TTransformContext);
var
  I: Integer;
  LChild: IXMLNode;
  LInclude: string;
  LInsertIndex: Integer;
  LDep: string;
  LDepFile: string;
  LRefNode: IXMLNode;
begin
  // Preserve template .dcp dependencies when [Dependencies] is empty.
  if AContext.TargetConfig.Dependencies.Count = 0 then
    Exit;

  for I := AItemGroup.ChildNodes.Count - 1 downto 0 do
  begin
    LChild := AItemGroup.ChildNodes[I];
    if (LChild.NodeType = ntElement) and (LChild.NodeName = 'DCCReference') then
    begin
      LInclude := TXmlNodeQuery.GetAttribute(LChild, 'Include');
      if SameText(TPath.GetExtension(LInclude), '.dcp') then
        AItemGroup.ChildNodes.Delete(I);
    end;
  end;

  // Insert .dcp references immediately after <DelphiCompile> (or at index 0).
  LInsertIndex := 0;
  for I := 0 to AItemGroup.ChildNodes.Count - 1 do
  begin
    LChild := AItemGroup.ChildNodes[I];
    if (LChild.NodeType = ntElement) and (LChild.NodeName = 'DelphiCompile') then
    begin
      LInsertIndex := I + 1;
      Break;
    end;
  end;

  for LDep in AContext.TargetConfig.Dependencies do
  begin
    LDepFile := LDep.Trim;
    if LDepFile.IsEmpty then
      Continue;
    if not SameText(TPath.GetExtension(LDepFile), '.dcp') then
      LDepFile := LDepFile + '.dcp';

    LRefNode := AItemGroup.AddChild('DCCReference', LInsertIndex);
    Inc(LInsertIndex);
    TXmlNodeEditor.SetAttribute(LRefNode, 'Include', LDepFile);
  end;
end;

procedure TDprojTransformer.UpdateUnitReferences(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LItemGroup: IXMLNode;
  I: Integer;
  LChild: IXMLNode;
  LInclude: string;
  LInsertIndex: Integer;
  LUnit: TUnitFileEntry;
  LRefNode: IXMLNode;
  LFormNode: IXMLNode;
begin
  LItemGroup := FindUnitsItemGroup(ADoc.DocumentElement);
  UpdateDependencies(LItemGroup, AContext);

  // Remove only Pascal unit references; preserve .dcp dependencies and BuildConfiguration nodes.
  for I := LItemGroup.ChildNodes.Count - 1 downto 0 do
  begin
    LChild := LItemGroup.ChildNodes[I];
    if (LChild.NodeType = ntElement) and (LChild.NodeName = 'DCCReference') then
    begin
      LInclude := TXmlNodeQuery.GetAttribute(LChild, 'Include');
      if SameText(TPath.GetExtension(LInclude), '.pas') then
        LItemGroup.ChildNodes.Delete(I);
    end;
  end;

  // Insert new unit references before BuildConfiguration to match RAD Studio MSBuild ordering.
  LInsertIndex := LItemGroup.ChildNodes.Count;
  for I := 0 to LItemGroup.ChildNodes.Count - 1 do
  begin
    LChild := LItemGroup.ChildNodes[I];
    if (LChild.NodeType = ntElement) and (LChild.NodeName = 'BuildConfiguration') then
    begin
      LInsertIndex := I;
      Break;
    end;
  end;

  for LUnit in AContext.ResolvedFiles.Units do
  begin
    LRefNode := LItemGroup.AddChild('DCCReference', LInsertIndex);
    Inc(LInsertIndex);
    TXmlNodeEditor.SetAttribute(LRefNode, 'Include',
      MakeRelativeToOutput(AContext, LUnit.SourcePath));

    if not LUnit.FormName.Trim.IsEmpty then
    begin
      LFormNode := LRefNode.AddChild('Form');
      LFormNode.Text := LUnit.FormName.Trim;
    end;
  end;
end;

function TDprojTransformer.ResolvePropertyGroupConditionKey(
  const ACondName: string): string;
var
  LTrimmed: string;
begin
  // Map ASCII INI [Compiler.*] names to RAD Studio MSBuild configuration keys without case-folding allocation.
  LTrimmed := ACondName.Trim;
  if SameText(LTrimmed, 'common') then
    Result := 'Base'
  else if SameText(LTrimmed, 'release') then
    Result := 'Cfg_1'
  else if SameText(LTrimmed, 'debug') then
    Result := 'Cfg_2'
  else
    Result := LTrimmed;
end;

function TDprojTransformer.FindPropertyGroupByKey(const ARoot: IXMLNode;
  const AConditionKey: string): IXMLNode;
var
  LGroups: TXmlNodeList;
  LGroup: IXMLNode;
  LCond: string;
  LToken: string;
begin
  Result := nil;
  LToken := Format('''$(%s)''!=''''', [AConditionKey]);

  // RAD Studio .dproj files contain both a configuration-declaration group
  // ("'$(Config)'=='Base' or '$(Base)'!=''") and a properties group ("'$(Base)'!=''").
  // Prefer the exact properties group match so MSBuild settings are not shadowed.
  LGroups := TXmlNodeQuery.FindAllByTag(ARoot, 'PropertyGroup', False);
  try
    for LGroup in LGroups do
    begin
      LCond := TXmlNodeQuery.GetAttribute(LGroup, 'Condition').Trim;
      if SameText(LCond, LToken) then
        Exit(LGroup);
      if (not Assigned(Result)) and LCond.Contains(LToken) then
        Result := LGroup;
    end;
  finally
    LGroups.Free;
  end;
end;

procedure TDprojTransformer.MergeSemicolonProperty(const AGroup: IXMLNode;
  const ATagName, AMacroName: string; AItems: TStrings);

  function ContainsIgnoreCase(AList: TStrings; const AValue: string): Boolean;
  var
    LExisting: string;
  begin
    for LExisting in AList do
    begin
      if SameText(LExisting, AValue) then
        Exit(True);
    end;
    Result := False;
  end;

var
  LValues: TStringList;
  LItem: string;
  LMacro: string;
  LExistingNode: IXMLNode;
  LExistingParts: TArray<string>;
begin
  if (not Assigned(AItems)) or (AItems.Count = 0) then
    Exit;

  LMacro := Format('$(%s)', [AMacroName]);
  LValues := TStringList.Create;
  try
    // Prepend new items (e.g. $(INDY)) before existing template entries so overrides take precedence.
    for LItem in AItems do
    begin
      if (not LItem.Trim.IsEmpty) and (not SameText(LItem.Trim, LMacro)) and
        (not ContainsIgnoreCase(LValues, LItem.Trim)) then
        LValues.Add(LItem.Trim);
    end;
    if LValues.Count = 0 then
      Exit;

    LExistingNode := TXmlNodeQuery.FindByPath(AGroup, ATagName);
    if Assigned(LExistingNode) and (not LExistingNode.Text.Trim.IsEmpty) then
    begin
      LExistingParts := LExistingNode.Text.Split([';'],
        TStringSplitOptions.ExcludeEmpty);
      for LItem in LExistingParts do
      begin
        if (not LItem.Trim.IsEmpty) and (not SameText(LItem.Trim, LMacro)) and
          (not ContainsIgnoreCase(LValues, LItem.Trim)) then
          LValues.Add(LItem.Trim);
      end;
    end;

    LValues.Add(LMacro);
    SetOrUpdateChildText(AGroup, ATagName,
      string.Join(';', LValues.ToStringArray));
  finally
    LValues.Free;
  end;
end;

procedure TDprojTransformer.ApplyCompilerConditions(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LCond: TCompilerConditionConfig;
  LCondKey: string;
  LGroup: IXMLNode;
  LPaths: TStringList;
  LPath: string;
begin
  for LCond in AContext.TargetConfig.CompilerConditions do
  begin
    // Match each [Compiler.*] section to its MSBuild PropertyGroup and append $(...) inheritance.
    LCondKey := ResolvePropertyGroupConditionKey(LCond.ConditionName);
    LGroup := FindPropertyGroupByKey(ADoc.DocumentElement, LCondKey);
    if LGroup = nil then
      Continue;

    MergeSemicolonProperty(LGroup, 'DCC_Define', 'DCC_Define', LCond.Defines);

    if LCond.SearchPaths.Count > 0 then
    begin
      LPaths := TStringList.Create;
      try
        for LPath in LCond.SearchPaths do
        begin
          if not LPath.Trim.IsEmpty then
            LPaths.Add(MakeRelativeToOutput(AContext, LPath.Trim));
        end;
        MergeSemicolonProperty(LGroup, 'DCC_UnitSearchPath',
          'DCC_UnitSearchPath', LPaths);
      finally
        LPaths.Free;
      end;
    end;
  end;
end;

procedure TDprojTransformer.TransformDocument(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LOldBaseName: string;
  LNewBaseName: string;
begin
  SyncProjectIdentity(ADoc, AContext, LOldBaseName, LNewBaseName);
  UpdateVersionInfo(ADoc, AContext.VersionInfo, LOldBaseName, LNewBaseName,
    AContext.MasterConfig.ResolveCopyright(AContext.VersionInfo),
    AContext.MasterConfig.Author);
  UpdateDllSuffix(ADoc, AContext.TargetConfig.LibSuffix);
  UpdateUnitReferences(ADoc, AContext);
  ApplyCompilerConditions(ADoc, AContext);
end;

procedure TDprojTransformer.Transform(AContext: TTransformContext);
var
  LDpkTransformer: TDpkTransformer;
begin
  ValidateContext(AContext);
  // Check the .dproj template first so missing .dproj errors are reported before paired .dpk checks.
  ResolveTemplatePath(AContext);
  if AContext.TargetConfig.IsDelphiPackage then
  begin
    LDpkTransformer := TDpkTransformer.Create;
    try
      // Verify the paired .dpk template exists before writing the .dproj output.
      LDpkTransformer.ResolvePairedDpkTemplatePath(AContext);
      inherited Transform(AContext);
      LDpkTransformer.Transform(AContext);
    finally
      LDpkTransformer.Free;
    end;
  end
  else
    inherited Transform(AContext);
end;

procedure TDprojTransformer.UpdateDllSuffix(const ADoc: IXMLDocument;
  const ALibSuffix: string);
var
  LBaseGroup: IXMLNode;
  LExistingNode: IXMLNode;
  LTrimmed: string;
begin
  LTrimmed := ALibSuffix.Trim;
  LBaseGroup := FindPropertyGroupByKey(ADoc.DocumentElement, 'Base');

  if LTrimmed.IsEmpty then
  begin
    if Assigned(LBaseGroup) then
    begin
      LExistingNode := TXmlNodeQuery.FindByPath(LBaseGroup, 'DllSuffix');
      if Assigned(LExistingNode) then
        LBaseGroup.ChildNodes.Remove(LExistingNode);
    end;
    Exit;
  end;

  if not Assigned(LBaseGroup) then
    LBaseGroup := TXmlNodeEditor.EnsurePath(ADoc.DocumentElement, 'PropertyGroup');

  if SameText(LTrimmed, 'auto') then
    SetOrUpdateChildText(LBaseGroup, 'DllSuffix', '$(Auto)')
  else
    SetOrUpdateChildText(LBaseGroup, 'DllSuffix', LTrimmed);
end;

{ TGroupProjTransformer }

function TGroupProjTransformer.GetKind: TTargetKind;
begin
  Result := tkGroupProj;
end;

function TGroupProjTransformer.OmitXmlDeclaration: Boolean;
begin
  Result := True;
end;

function TGroupProjTransformer.XmlIndentSize: Integer;
begin
  Result := 4;
end;

function TGroupProjTransformer.FindProjectsItemGroup(
  const ARoot: IXMLNode): IXMLNode;
var
  LGroups: TXmlNodeList;
  LGroup: IXMLNode;
begin
  LGroups := TXmlNodeQuery.FindAllByTag(ARoot, 'ItemGroup', False);
  try
    for LGroup in LGroups do
    begin
      if Assigned(TXmlNodeQuery.FindByPath(LGroup, 'Projects')) then
        Exit(LGroup);
    end;
    if LGroups.Count > 0 then
      Result := LGroups[0]
    else
      Result := ARoot.AddChild('ItemGroup');
  finally
    LGroups.Free;
  end;
end;

procedure TGroupProjTransformer.AddProjectTarget(const ARoot: IXMLNode;
  const AName, ADependsOn, AProjectPath, ASubTarget: string;
  AInsertIndex: Integer);
var
  LTargetNode: IXMLNode;
  LBuildNode: IXMLNode;
begin
  LTargetNode := ARoot.AddChild('Target', AInsertIndex);
  TXmlNodeEditor.SetAttribute(LTargetNode, 'Name', AName);
  if not ADependsOn.IsEmpty then
    TXmlNodeEditor.SetAttribute(LTargetNode, 'DependsOnTargets', ADependsOn);

  LBuildNode := LTargetNode.AddChild('MSBuild');
  TXmlNodeEditor.SetAttribute(LBuildNode, 'Projects', AProjectPath);
  if not ASubTarget.IsEmpty then
    TXmlNodeEditor.SetAttribute(LBuildNode, 'Targets', ASubTarget);
end;

procedure TGroupProjTransformer.AddAggregateTarget(const ARoot: IXMLNode;
  const AName, ACallTargets: string; AInsertIndex: Integer);
var
  LTargetNode: IXMLNode;
  LCallNode: IXMLNode;
begin
  LTargetNode := ARoot.AddChild('Target', AInsertIndex);
  TXmlNodeEditor.SetAttribute(LTargetNode, 'Name', AName);
  LCallNode := LTargetNode.AddChild('CallTarget');
  TXmlNodeEditor.SetAttribute(LCallNode, 'Targets', ACallTargets);
end;

procedure TGroupProjTransformer.TransformDocument(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LRoot: IXMLNode;
  LItemGroup: IXMLNode;
  LMember: TGroupMemberEntry;
  LMemberTarget: TTargetConfig;
  LDepTargetName: string;
  LDepTarget: TTargetConfig;
  LDprojMembers: TGroupMemberList;
  LProjectNode: IXMLNode;
  LDepsNode: IXMLNode;
  LDepRelPaths: TStringList;
  LDepBaseNames: TStringList;
  LDepCleanNames: TStringList;
  LDepMakeNames: TStringList;
  LAllBuild: TStringList;
  LAllClean: TStringList;
  LAllMake: TStringList;
  I: Integer;
  LChild: IXMLNode;
  LInsertIndex: Integer;
  LBaseName: string;
  LRelPath: string;
begin
  if (not Assigned(ADoc)) or (not Assigned(AContext)) then
    raise ETargetTransformError.Create('Project group transform received nil input');

  // Preserve template XML when [Group] Members is empty.
  if AContext.TargetConfig.GroupMembers.Count = 0 then
    Exit;

  if not Assigned(AContext.TargetCatalog) then
    raise ETargetTransformError.Create(
      Format('Target catalog is required to transform project group "%s"',
        [AContext.TargetConfig.Name]),
      AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);

  LRoot := ADoc.DocumentElement;
  LItemGroup := FindProjectsItemGroup(LRoot);
  TXmlNodeEditor.RemoveChildElements(LItemGroup, 'Projects');

  // Non-owning list referencing entries owned by AContext.TargetConfig.GroupMembers.
  LDprojMembers := TGroupMemberList.Create(False);
  LAllBuild := TStringList.Create;
  LAllClean := TStringList.Create;
  LAllMake := TStringList.Create;
  try
    for LMember in AContext.TargetConfig.GroupMembers do
    begin
      if not AContext.TargetCatalog.TryGetValue(LMember.TargetName, LMemberTarget) then
        raise ETargetTransformError.Create(
          Format('Group "%s" references unknown member target "%s"',
            [AContext.TargetConfig.Name, LMember.TargetName]),
          AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);

      // Include only .dproj targets inside <Projects>; paired .dpk targets are built by the engine.
      if LMemberTarget.Kind = tkDproj then
        LDprojMembers.Add(LMember);
    end;

    // Rebuild <Projects> entries in <ItemGroup>.
    for LMember in LDprojMembers do
    begin
      LMemberTarget := AContext.TargetCatalog[LMember.TargetName];
      LRelPath := MakeRelativeToOutput(AContext, LMemberTarget.OutputPath);
      LProjectNode := LItemGroup.AddChild('Projects');
      TXmlNodeEditor.SetAttribute(LProjectNode, 'Include', LRelPath);

      LDepRelPaths := TStringList.Create;
      try
        for LDepTargetName in LMember.DependsOn do
        begin
          if AContext.TargetCatalog.TryGetValue(LDepTargetName, LDepTarget) and
            (LDepTarget.Kind = tkDproj) then
            LDepRelPaths.Add(MakeRelativeToOutput(AContext, LDepTarget.OutputPath));
        end;
        LDepsNode := LProjectNode.AddChild('Dependencies');
        if LDepRelPaths.Count > 0 then
          LDepsNode.Text := string.Join(';', LDepRelPaths.ToStringArray);
      finally
        LDepRelPaths.Free;
      end;
    end;

    // Remove existing <Target> nodes and insert rebuilt targets before <Import>.
    TXmlNodeEditor.RemoveChildElements(LRoot, 'Target');
    LInsertIndex := LRoot.ChildNodes.Count;
    for I := 0 to LRoot.ChildNodes.Count - 1 do
    begin
      LChild := LRoot.ChildNodes[I];
      if (LChild.NodeType = ntElement) and (LChild.NodeName = 'Import') then
      begin
        LInsertIndex := I;
        Break;
      end;
    end;

    for LMember in LDprojMembers do
    begin
      LMemberTarget := AContext.TargetCatalog[LMember.TargetName];
      LRelPath := MakeRelativeToOutput(AContext, LMemberTarget.OutputPath);
      LBaseName := TPath.GetFileNameWithoutExtension(LMemberTarget.OutputPath);

      LDepBaseNames := TStringList.Create;
      LDepCleanNames := TStringList.Create;
      LDepMakeNames := TStringList.Create;
      try
        for LDepTargetName in LMember.DependsOn do
        begin
          if AContext.TargetCatalog.TryGetValue(LDepTargetName, LDepTarget) and
            (LDepTarget.Kind = tkDproj) then
          begin
            LDepBaseNames.Add(TPath.GetFileNameWithoutExtension(LDepTarget.OutputPath));
            LDepCleanNames.Add(TPath.GetFileNameWithoutExtension(LDepTarget.OutputPath) + ':Clean');
            LDepMakeNames.Add(TPath.GetFileNameWithoutExtension(LDepTarget.OutputPath) + ':Make');
          end;
        end;

        AddProjectTarget(LRoot, LBaseName,
          string.Join(';', LDepBaseNames.ToStringArray), LRelPath, '', LInsertIndex);
        Inc(LInsertIndex);
        AddProjectTarget(LRoot, LBaseName + ':Clean',
          string.Join(';', LDepCleanNames.ToStringArray), LRelPath, 'Clean', LInsertIndex);
        Inc(LInsertIndex);
        AddProjectTarget(LRoot, LBaseName + ':Make',
          string.Join(';', LDepMakeNames.ToStringArray), LRelPath, 'Make', LInsertIndex);
        Inc(LInsertIndex);
      finally
        LDepMakeNames.Free;
        LDepCleanNames.Free;
        LDepBaseNames.Free;
      end;

      LAllBuild.Add(LBaseName);
      LAllClean.Add(LBaseName + ':Clean');
      LAllMake.Add(LBaseName + ':Make');
    end;

    if LAllBuild.Count > 0 then
    begin
      AddAggregateTarget(LRoot, 'Build',
        string.Join(';', LAllBuild.ToStringArray), LInsertIndex);
      Inc(LInsertIndex);
      AddAggregateTarget(LRoot, 'Clean',
        string.Join(';', LAllClean.ToStringArray), LInsertIndex);
      Inc(LInsertIndex);
      AddAggregateTarget(LRoot, 'Make',
        string.Join(';', LAllMake.ToStringArray), LInsertIndex);
    end;
  finally
    LAllMake.Free;
    LAllClean.Free;
    LAllBuild.Free;
    LDprojMembers.Free;
  end;
end;

{ TDpkTransformer }

function TDpkTransformer.GetKind: TTargetKind;
begin
  Result := tkDproj;
end;

function TDpkTransformer.ResolvePairedDpkTemplatePath(
  AContext: TTransformContext): string;
var
  LRaw: string;
  LDpkTemplate: string;
begin
  LRaw := AContext.TargetConfig.TemplatePath.Trim;
  if LRaw.IsEmpty then
    raise ETargetTransformError.Create(
      Format('Target "%s" does not specify a template path', [AContext.TargetConfig.Name]),
      AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);

  LDpkTemplate := ChangeFileExt(LRaw, '.dpk');
  Result := AContext.MasterConfig.ResolveConfigFile(LDpkTemplate);
  if not TFile.Exists(Result) then
    raise ETargetTransformError.Create(
      Format('Paired .dpk template file not found for target "%s": %s',
        [AContext.TargetConfig.Name, Result]),
      AContext.TargetConfig.Name, Result);
end;

function TDpkTransformer.ReadValidatedTemplate(const ATemplatePath: string;
  AMaxBytes: Int64): string;
begin
  TSanitizer.ValidateFileSize(ATemplatePath, AMaxBytes);
  Result := TFile.ReadAllText(ATemplatePath, TEncoding.UTF8);
  if Pos(#0, Result) > 0 then
    raise ETargetTransformError.Create(
      Format('Package template "%s" contains null bytes and cannot be treated as text',
        [ATemplatePath]),
      '', ATemplatePath);
end;

function TDpkTransformer.UpdatePackageName(const ASource, AOutputPath,
  ATargetName: string): string;
var
  LNewBaseName: string;
  LLower: string;
  LStartPos: Integer;
  LSemiPos: Integer;
begin
  Result := ASource;
  LNewBaseName := TPath.GetFileNameWithoutExtension(AOutputPath.Trim);
  if LNewBaseName.IsEmpty then
    Exit;

  if not IsValidIdent(LNewBaseName, False) then
    raise ETargetTransformError.Create(
      Format('Output basename "%s" is not a valid Pascal package identifier',
        [LNewBaseName]),
      ATargetName, AOutputPath);

  LLower := ASource.ToLower;
  LStartPos := Pos(#10'package ', LLower);
  if LStartPos > 0 then
    Inc(LStartPos)
  else if SameText(Copy(ASource, 1, 8), 'package ') then
    LStartPos := 1
  else
    Exit;

  LSemiPos := Pos(';', ASource, LStartPos);
  if LSemiPos > LStartPos then
    Result := Copy(ASource, 1, LStartPos - 1) +
      Format('package %s;', [LNewBaseName]) +
      Copy(ASource, LSemiPos + 1, MaxInt);
end;

function TDpkTransformer.UpdateRequires(const ASource: string;
  AContext: TTransformContext): string;
var
  LDeps: TStringList;
  I: Integer;
  LDepName: string;
  LTerminator: string;
  LBlock: string;
  LLower: string;
  LStartPos: Integer;
  LSemiPos: Integer;
  LEndPos: Integer;
begin
  // Preserve template requires clause when [Dependencies] is empty.
  if AContext.TargetConfig.Dependencies.Count = 0 then
    Exit(ASource);

  LDeps := TStringList.Create;
  try
    for I := 0 to AContext.TargetConfig.Dependencies.Count - 1 do
    begin
      LDepName := AContext.TargetConfig.Dependencies[I].Trim;
      if LDepName.IsEmpty then
        Continue;
      if SameText(TPath.GetExtension(LDepName), '.dcp') then
        LDepName := TPath.GetFileNameWithoutExtension(LDepName);
      if not IsValidIdent(LDepName, True) then
        raise ETargetTransformError.Create(
          Format('Invalid dependency identifier "%s" in target "%s"',
            [LDepName, AContext.TargetConfig.Name]),
          AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);
      LDeps.Add(LDepName);
    end;

    if LDeps.Count = 0 then
      Exit(ASource);

    LBlock := 'requires' + sLineBreak;
    for I := 0 to LDeps.Count - 1 do
    begin
      if I < LDeps.Count - 1 then
        LTerminator := ','
      else
        LTerminator := ';';
      LBlock := LBlock + Format('  %s%s', [LDeps[I], LTerminator]) + sLineBreak;
    end;
  finally
    LDeps.Free;
  end;

  LLower := ASource.ToLower;
  LStartPos := Pos(#10'requires', LLower);
  if LStartPos > 0 then
    Inc(LStartPos)
  else
  begin
    LStartPos := Pos('requires', LLower);
    if (LStartPos > 1) and (LLower[LStartPos - 1] > #32) then
      LStartPos := 0;
  end;

  if LStartPos > 0 then
  begin
    LSemiPos := Pos(';', ASource, LStartPos);
    if LSemiPos > LStartPos then
      Exit(Copy(ASource, 1, LStartPos - 1) + LBlock +
        Copy(ASource, LSemiPos + 1, MaxInt));
  end;

  // Insert before 'contains' if present, otherwise before final 'end.'.
  LStartPos := Pos(#10'contains', LLower);
  if LStartPos > 0 then
    Exit(Copy(ASource, 1, LStartPos) + LBlock + sLineBreak +
      Copy(ASource, LStartPos + 1, MaxInt));

  LEndPos := LLower.LastIndexOf('end.');
  if LEndPos >= 0 then
    Result := Copy(ASource, 1, LEndPos) + LBlock + sLineBreak +
      Copy(ASource, LEndPos + 1, MaxInt)
  else
    Result := ASource + sLineBreak + LBlock;
end;

function TDpkTransformer.BuildContainsBlock(
  AContext: TTransformContext): string;
var
  LUnits: TUnitFileEntryList;
  LLines: TStringList;
  I: Integer;
  LUnit: TUnitFileEntry;
  LRelPath: string;
  LEntry: string;
  LTerminator: string;
begin
  LUnits := AContext.ResolvedFiles.Units;
  if LUnits.Count = 0 then
    Exit('');

  LLines := TStringList.Create;
  try
    LLines.Add('contains');
    for I := 0 to LUnits.Count - 1 do
    begin
      LUnit := LUnits[I];
      LRelPath := MakeRelativeToOutput(AContext, LUnit.SourcePath);
      LEntry := Format('  %s in ''%s''', [LUnit.UnitIdentifier, LRelPath]);
      if not LUnit.FormName.Trim.IsEmpty then
        LEntry := Format('%s {%s}', [LEntry, LUnit.FormName.Trim]);

      if I < LUnits.Count - 1 then
        LTerminator := ','
      else
        LTerminator := ';';
      LLines.Add(LEntry + LTerminator);
    end;
    Result := LLines.Text;
  finally
    LLines.Free;
  end;
end;

function TDpkTransformer.ReplaceOrInsertContains(const ASource,
  AContainsBlock: string): string;
var
  LLower: string;
  LStartPos: Integer;
  LSemiPos: Integer;
  LEndPos: Integer;
begin
  if AContainsBlock.IsEmpty then
    Exit(ASource);

  // Prefer 'contains' starting on a new line; otherwise ensure a word/whitespace boundary.
  LLower := ASource.ToLowerInvariant;
  LStartPos := Pos(#10'contains', LLower);
  if LStartPos > 0 then
    Inc(LStartPos)
  else
  begin
    LStartPos := Pos('contains', LLower);
    if (LStartPos > 1) and (LLower[LStartPos - 1] > #32) then
      LStartPos := 0;
  end;

  if LStartPos > 0 then
  begin
    // Replace existing contains clause through its terminating semicolon.
    LSemiPos := Pos(';', ASource, LStartPos);
    if LSemiPos > LStartPos then
    begin
      Result := Copy(ASource, 1, LStartPos - 1) + AContainsBlock +
        Copy(ASource, LSemiPos + 1, MaxInt);
      Exit;
    end;
  end;

  // Insert a new contains clause immediately before the final 'end.' when absent.
  LEndPos := LLower.LastIndexOf('end.');
  if LEndPos >= 0 then
    Result := Copy(ASource, 1, LEndPos) + AContainsBlock + sLineBreak +
      Copy(ASource, LEndPos + 1, MaxInt)
  else
    Result := ASource + sLineBreak + AContainsBlock;
end;

function TDpkTransformer.InjectResourceDirectives(const ASource: string;
  AContext: TTransformContext): string;
var
  LResPath: string;
  LRelPath: string;
  LDirective: string;
  LInsertAfter: Integer;
  LToInsert: TStringList;
begin
  Result := ASource;
  if AContext.ResolvedFiles.Resources.Count = 0 then
    Exit;

  LToInsert := TStringList.Create;
  try
    for LResPath in AContext.ResolvedFiles.Resources do
    begin
      LRelPath := MakeRelativeToOutput(AContext, LResPath);
      LDirective := Format('{$R ''%s''}', [LRelPath]);
      if not Result.ToLowerInvariant.Contains(LDirective.ToLowerInvariant) then
        LToInsert.Add(LDirective);
    end;

    if LToInsert.Count = 0 then
      Exit;

    // Place missing {$R '...'} directives right after {$R *.res} (or at top if absent) without duplicates.
    LInsertAfter := Pos('{$R *.res}', Result);
    if LInsertAfter > 0 then
    begin
      LInsertAfter := LInsertAfter + Length('{$R *.res}') - 1;
      Result := Copy(Result, 1, LInsertAfter) + sLineBreak +
        LToInsert.Text.TrimRight + Copy(Result, LInsertAfter + 1, MaxInt);
    end
    else
      Result := LToInsert.Text + Result;
  finally
    LToInsert.Free;
  end;
end;

procedure TDpkTransformer.Transform(AContext: TTransformContext);
var
  LTemplatePath: string;
  LOutputPath: string;
  LContent: string;
begin
  ValidateContext(AContext);
  LTemplatePath := ResolvePairedDpkTemplatePath(AContext);
  LOutputPath := ChangeFileExt(ResolveOutputPath(AContext), '.dpk');

  LContent := ReadValidatedTemplate(LTemplatePath,
    AContext.MasterConfig.MaxFileSizeBytes);
  LContent := UpdatePackageName(LContent, LOutputPath,
    AContext.TargetConfig.Name);
  LContent := UpdateLibSuffix(LContent, AContext.TargetConfig.LibSuffix);
  LContent := InjectResourceDirectives(LContent, AContext);
  LContent := UpdateRequires(LContent, AContext);
  LContent := ReplaceOrInsertContains(LContent, BuildContainsBlock(AContext));
  if (LContent <> '') and (not LContent.EndsWith(sLineBreak)) then
    LContent := LContent + sLineBreak;

  if not AContext.DryRun then
    TFileHelper.WriteUtf8NoBom(LOutputPath, LContent);
end;

function TDpkTransformer.UpdateLibSuffix(const ASource,
  ALibSuffix: string): string;
var
  LTrimmed: string;
  LDirective: string;
  LLines: TStringList;
  I: Integer;
  LReplaced: Boolean;
  LInsertIndex: Integer;
  LFallbackIndex: Integer;
  LLineTrimmed: string;
  LEndsWithNewLine: Boolean;
begin
  LTrimmed := ALibSuffix.Trim;
  if LTrimmed.IsEmpty then
    LDirective := ''
  else if SameText(LTrimmed, 'auto') then
    LDirective := '{$LIBSUFFIX AUTO}'
  else
    LDirective := Format('{$LIBSUFFIX ''%s''}', [LTrimmed]);

  LEndsWithNewLine := ASource.EndsWith(#10) or ASource.EndsWith(#13);
  LLines := TStringList.Create;
  try
    LLines.LineBreak := sLineBreak;
    LLines.Text := ASource;

    // Scan forward so the first {$LIBSUFFIX ...} line keeps its original position.
    LReplaced := False;
    I := 0;
    while I < LLines.Count do
    begin
      if LLines[I].Trim.StartsWith('{$LIBSUFFIX', True) then
      begin
        if LDirective.IsEmpty then
        begin
          LLines.Delete(I);
          Continue;
        end
        else if not LReplaced then
        begin
          LLines[I] := LDirective;
          LReplaced := True;
        end
        else
        begin
          LLines.Delete(I);
          Continue;
        end;
      end;
      Inc(I);
    end;

    if (not LDirective.IsEmpty) and (not LReplaced) then
    begin
      LInsertIndex := -1;
      LFallbackIndex := -1;
      for I := 0 to LLines.Count - 1 do
      begin
        LLineTrimmed := LLines[I].Trim;
        if (LInsertIndex < 0) and
          (LLineTrimmed.StartsWith('{$RUNONLY}', True) or
           LLineTrimmed.StartsWith('{$DESIGNONLY}', True) or
           LLineTrimmed.StartsWith('{$IMPLICITBUILD', True) or
           LLineTrimmed.StartsWith('requires', True)) then
          LInsertIndex := I;

        if LLineTrimmed.StartsWith('{$DESCRIPTION', True) or
          LLineTrimmed.StartsWith('package ', True) then
          LFallbackIndex := I + 1;
      end;

      if LInsertIndex >= 0 then
        LLines.Insert(LInsertIndex, LDirective)
      else if LFallbackIndex >= 0 then
        LLines.Insert(LFallbackIndex, LDirective)
      else
        LLines.Add(LDirective);
    end;

    Result := LLines.Text;
    if (not LEndsWithNewLine) and Result.EndsWith(sLineBreak) then
      Result := Result.Substring(0, Result.Length - Length(sLineBreak));
  finally
    LLines.Free;
  end;
end;

{ TDspecTransformer }

function TDspecTransformer.GetKind: TTargetKind;
begin
  Result := tkDspec;
end;

function TDspecTransformer.ReadValidatedTemplate(const ATemplatePath: string;
  AMaxBytes: Int64): string;
begin
  TSanitizer.ValidateFileSize(ATemplatePath, AMaxBytes);
  Result := TFile.ReadAllText(ATemplatePath, TEncoding.UTF8);
  if Pos(#0, Result) > 0 then
    raise ETargetTransformError.Create(
      Format('Package spec template "%s" contains null bytes and cannot be treated as text',
        [ATemplatePath]),
      '', ATemplatePath);
end;

function TDspecTransformer.FormatYamlScalar(const AValue: string): string;
const
  CYamlIndicatorChars = ['-', '?', ':', ',', '[', ']', '{', '}', '&', '*',
    '!', '|', '>', '%', '@', '`'];
var
  LNeedsQuotes: Boolean;
begin
  // Single-quote values containing YAML-significant syntax so line-based updates stay valid YAML.
  LNeedsQuotes := AValue.IsEmpty or
    AValue.StartsWith(' ') or AValue.EndsWith(' ') or
    AValue.Contains(': ') or AValue.Contains('#') or
    AValue.Contains('''') or AValue.Contains('"') or
    AValue.EndsWith(':') or
    CharInSet(AValue[1], CYamlIndicatorChars);

  if LNeedsQuotes then
    Result := '''' + AValue.Replace('''', '''''') + ''''
  else
    Result := AValue;
end;

function TDspecTransformer.UpdateJsonSpec(const ASource, AVersionStr,
  ATargetName, ACopyright, AAuthor: string): string;
var
  LValue: TJSONValue;
  LObj: TJSONObject;
  LMetadataVal: TJSONValue;
  LTargetObj: TJSONObject;
  LAuthorsArr: TJSONArray;
  LPair: TJSONPair;
begin
  LValue := TJSONObject.ParseJSONValue(ASource);
  if not (LValue is TJSONObject) then
  begin
    LValue.Free;
    raise ETargetTransformError.Create(
      Format('Invalid JSON package spec for target "%s"', [ATargetName]),
      ATargetName, '');
  end;

  LObj := TJSONObject(LValue);
  try
    LPair := LObj.Get('version');
    if Assigned(LPair) then
      LPair.JsonValue := TJSONString.Create(AVersionStr)
    else
      LObj.AddPair('version', AVersionStr);

    if (not ACopyright.IsEmpty) or (not AAuthor.IsEmpty) then
    begin
      // Update metadata.* when a metadata object exists; otherwise use top-level fields.
      LMetadataVal := LObj.GetValue('metadata');
      if Assigned(LMetadataVal) and (LMetadataVal is TJSONObject) then
        LTargetObj := TJSONObject(LMetadataVal)
      else
        LTargetObj := LObj;

      if not ACopyright.IsEmpty then
      begin
        LPair := LTargetObj.Get('copyright');
        if Assigned(LPair) then
          LPair.JsonValue := TJSONString.Create(ACopyright)
        else
          LTargetObj.AddPair('copyright', ACopyright);
      end;

      if not AAuthor.IsEmpty then
      begin
        LAuthorsArr := TJSONArray.Create;
        LAuthorsArr.Add(AAuthor);
        LPair := LTargetObj.Get('authors');
        if Assigned(LPair) then
          LPair.JsonValue := LAuthorsArr
        else
          LTargetObj.AddPair('authors', LAuthorsArr);
      end;
    end;

    Result := LObj.Format(2) + sLineBreak;
  finally
    LObj.Free;
  end;
end;

function TDspecTransformer.UpdateYamlSpec(const ASource, AVersionStr,
  ATargetName, ACopyright, AAuthor: string): string;
var
  LLines: TStringList;
  LOutLines: TStringList;
  I: Integer;
  LTrimmed: string;
  LTrimmedLower: string;
  LInMetadata: Boolean;
  LInAuthors: Boolean;
  LAuthorsIndent: string;
  LLineIndent: string;
  LUpdated: Boolean;
  LCopyrightUpdated: Boolean;
  LAuthorsUpdated: Boolean;
  LVersionLineIdx: Integer;
  LVersionIndent: string;
  LLeadingSpaces: string;
  LColonPos: Integer;
begin
  LLines := TStringList.Create;
  LOutLines := TStringList.Create;
  try
    LLines.Text := ASource;
    LInMetadata := False;
    LInAuthors := False;
    LAuthorsIndent := '';
    LUpdated := False;
    LCopyrightUpdated := False;
    LAuthorsUpdated := False;
    LVersionLineIdx := -1;
    LVersionIndent := '  ';

    for I := 0 to LLines.Count - 1 do
    begin
      LTrimmed := LLines[I].Trim;

      // Skip existing YAML list items under metadata.authors when replacing with AAuthor.
      if LInAuthors then
      begin
        if LTrimmed.IsEmpty or LTrimmed.StartsWith('#') then
        begin
          LOutLines.Add(LLines[I]);
          Continue;
        end;
        LLineIndent := Copy(LLines[I], 1, Length(LLines[I]) - Length(LLines[I].TrimLeft));
        if (Length(LLineIndent) > Length(LAuthorsIndent)) or
          ((Length(LLineIndent) = Length(LAuthorsIndent)) and LTrimmed.StartsWith('-')) then
          Continue;
        LInAuthors := False;
      end;

      if LTrimmed.IsEmpty or LTrimmed.StartsWith('#') then
      begin
        LOutLines.Add(LLines[I]);
        Continue;
      end;

      LTrimmedLower := LTrimmed.ToLower;

      // Top-level YAML keys have no leading indentation.
      if LLines[I][1] > #32 then
      begin
        LInMetadata := LTrimmedLower.StartsWith('metadata:');
        LOutLines.Add(LLines[I]);
        Continue;
      end;

      if not LInMetadata then
      begin
        LOutLines.Add(LLines[I]);
        Continue;
      end;

      // Preserve original indentation and scan the full metadata: block so version, authors, and copyright are handled.
      if LTrimmedLower.StartsWith('version:') then
      begin
        LColonPos := Pos(':', LLines[I]);
        LLeadingSpaces := Copy(LLines[I], 1, LColonPos);
        LOutLines.Add(LLeadingSpaces + ' ' + AVersionStr);
        LVersionLineIdx := LOutLines.Count - 1;
        LVersionIndent := Copy(LLines[I], 1, Length(LLines[I]) - Length(LLines[I].TrimLeft));
        LUpdated := True;
      end
      else if (not ACopyright.IsEmpty) and LTrimmedLower.StartsWith('copyright:') then
      begin
        LColonPos := Pos(':', LLines[I]);
        LLeadingSpaces := Copy(LLines[I], 1, LColonPos);
        LOutLines.Add(LLeadingSpaces + ' ' + FormatYamlScalar(ACopyright));
        LCopyrightUpdated := True;
      end
      else if (not AAuthor.IsEmpty) and LTrimmedLower.StartsWith('authors:') then
      begin
        LAuthorsIndent := Copy(LLines[I], 1, Length(LLines[I]) - Length(LLines[I].TrimLeft));
        LOutLines.Add(LAuthorsIndent + 'authors:');
        LOutLines.Add(LAuthorsIndent + '  - ' + FormatYamlScalar(AAuthor));
        LAuthorsUpdated := True;
        LInAuthors := True;
      end
      else
        LOutLines.Add(LLines[I]);
    end;

    if not LUpdated then
      raise ETargetTransformError.Create(
        Format('Could not find metadata.version entry in .dspec template for target "%s"',
          [ATargetName]),
        ATargetName, '');

    if (not ACopyright.IsEmpty) and (not LCopyrightUpdated) then
      LOutLines.Insert(LVersionLineIdx + 1,
        LVersionIndent + 'copyright: ' + FormatYamlScalar(ACopyright));

    if (not AAuthor.IsEmpty) and (not LAuthorsUpdated) then
    begin
      LOutLines.Insert(LVersionLineIdx + 1,
        LVersionIndent + '  - ' + FormatYamlScalar(AAuthor));
      LOutLines.Insert(LVersionLineIdx + 1,
        LVersionIndent + 'authors:');
    end;

    Result := LOutLines.Text;
  finally
    LOutLines.Free;
    LLines.Free;
  end;
end;

procedure TDspecTransformer.Transform(AContext: TTransformContext);
var
  LTemplatePath: string;
  LOutputPath: string;
  LContent: string;
  LVersionStr: string;
  LCopyright: string;
  LAuthor: string;
begin
  ValidateContext(AContext);
  LTemplatePath := ResolveTemplatePath(AContext);
  LOutputPath := ResolveOutputPath(AContext);

  LContent := ReadValidatedTemplate(LTemplatePath,
    AContext.MasterConfig.MaxFileSizeBytes);
  LVersionStr := AContext.VersionInfo.AsSemVerString;
  LCopyright := AContext.MasterConfig.ResolveCopyright(AContext.VersionInfo);
  LAuthor := AContext.MasterConfig.Author.Trim;

  if LContent.TrimLeft.StartsWith('{') then
    LContent := UpdateJsonSpec(LContent, LVersionStr,
      AContext.TargetConfig.Name, LCopyright, LAuthor)
  else
    LContent := UpdateYamlSpec(LContent, LVersionStr,
      AContext.TargetConfig.Name, LCopyright, LAuthor);

  if (LContent <> '') and (not LContent.EndsWith(sLineBreak)) then
    LContent := LContent + sLineBreak;

  if not AContext.DryRun then
    TFileHelper.WriteUtf8NoBom(LOutputPath, LContent);
end;

end.
