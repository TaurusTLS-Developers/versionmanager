unit VersionManager.Targets.Lazarus;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Xml.XMLIntf,
  VersionManager.Types,
  VersionManager.Xml,
  VersionManager.Targets;

type
  /// <summary>Shared XML helper base class for Lazarus package (.lpk) and project (.lpi) transformers.</summary>
  TLazarusXmlTransformerBase = class abstract(TXmlTargetTransformerBase)
  protected
    /// <summary>Ensures child element ATagName exists under AParent and sets its Value attribute.</summary>
    procedure SetValueChild(const AParent: IXMLNode;
      const ATagName, AValue: string);
    /// <summary>Validates that AUnitIdent is a safe Pascal (optionally dotted) identifier.</summary>
    procedure ValidateUnitIdentifier(const AUnitIdent: string;
      AContext: TTransformContext);
    /// <summary>Replaces required package entries under AContainerTag when Dependencies is non-empty.</summary>
    procedure UpdateRequiredPackageList(const AParentNode: IXMLNode;
      const AContainerTag: string; AContext: TTransformContext);
    /// <summary>Merges search paths and -d defines from ACondition into a Lazarus CompilerOptions node.</summary>
    procedure ApplyConditionToCompilerOptions(const ACompilerOptsNode: IXMLNode;
      ACondition: TCompilerConditionConfig; AContext: TTransformContext);
  end;

  /// <summary>Transforms Lazarus package (.lpk) XML templates with version, files, dependencies, and compiler options.</summary>
  TLpkTransformer = class(TLazarusXmlTransformerBase)
  private
    procedure UpdatePackageVersion(const APackageNode: IXMLNode;
      const AVersion: TVersionInfo);
    procedure UpdatePackageFiles(const APackageNode: IXMLNode;
      AContext: TTransformContext);
    procedure ApplyCommonCompilerOptions(const APackageNode: IXMLNode;
      AContext: TTransformContext);
  protected
    /// <summary>Updates Package version, Files, RequiredPkgs, and common CompilerOptions on ADoc.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    /// <summary>Returns tkLpk.</summary>
    function GetKind: TTargetKind; override;
  end;

  /// <summary>Transforms Lazarus project (.lpi) XML templates with version info, units, dependencies, and build-mode options.</summary>
  TLpiTransformer = class(TLazarusXmlTransformerBase)
  private
    procedure UpdateProjectVersionInfo(const AProjectOptsNode: IXMLNode;
      const AVersion: TVersionInfo);
    procedure UpdateProjectUnits(const AProjectOptsNode: IXMLNode;
      AContext: TTransformContext);
    procedure ApplyProjectCompilerConditions(const ARootNode,
      AProjectOptsNode: IXMLNode; AContext: TTransformContext);
  protected
    /// <summary>Updates VersionInfo, Units (preserving .lpr), RequiredPackages, and CompilerOptions on ADoc.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    /// <summary>Returns tkLpi.</summary>
    function GetKind: TTargetKind; override;
  end;

implementation

{ TLazarusXmlTransformerBase }

procedure TLazarusXmlTransformerBase.SetValueChild(const AParent: IXMLNode;
  const ATagName, AValue: string);
var
  LChild: IXMLNode;
begin
  LChild := TXmlNodeEditor.EnsurePath(AParent, ATagName);
  TXmlNodeEditor.SetAttribute(LChild, 'Value', AValue);
end;

procedure TLazarusXmlTransformerBase.ValidateUnitIdentifier(
  const AUnitIdent: string; AContext: TTransformContext);
var
  LTrimmed: string;
begin
  LTrimmed := AUnitIdent.Trim;
  // Allow dots to support namespaced Pascal unit identifiers (e.g. Foo.Bar).
  if LTrimmed.IsEmpty or not IsValidIdent(LTrimmed, True) then
    raise ETargetTransformError.Create(
      Format('Invalid Pascal unit identifier "%s" in target "%s"',
        [AUnitIdent, AContext.TargetConfig.Name]),
      AContext.TargetConfig.Name, AContext.TargetConfig.OutputPath);
end;

procedure TLazarusXmlTransformerBase.UpdateRequiredPackageList(
  const AParentNode: IXMLNode; const AContainerTag: string;
  AContext: TTransformContext);
var
  LContainer: IXMLNode;
  LItemNode: IXMLNode;
  LDep: string;
  LTrimmed: string;
  LCount: Integer;
begin
  // Preserve template-defined dependencies when the target config leaves Dependencies empty.
  if AContext.TargetConfig.Dependencies.Count = 0 then
    Exit;

  LContainer := TXmlNodeEditor.EnsurePath(AParentNode, AContainerTag);
  TXmlNodeEditor.RemoveChildElements(LContainer);

  LCount := 0;
  for LDep in AContext.TargetConfig.Dependencies do
  begin
    LTrimmed := LDep.Trim;
    if LTrimmed.IsEmpty then
      Continue;

    LItemNode := LContainer.AddChild('Item');
    SetValueChild(LItemNode, 'PackageName', LTrimmed);
    Inc(LCount);
  end;

  // Keep Count attribute synchronized for older Lazarus XML schemas that declare it.
  if LContainer.HasAttribute('Count') then
    TXmlNodeEditor.SetAttribute(LContainer, 'Count', IntToStr(LCount));
end;

procedure TLazarusXmlTransformerBase.ApplyConditionToCompilerOptions(
  const ACompilerOptsNode: IXMLNode; ACondition: TCompilerConditionConfig;
  AContext: TTransformContext);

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
  LNode: IXMLNode;
  LExisting: string;
  LParts: TArray<string>;
  LPart: string;
  LMerged: TStringList;
  LRawItem: string;
  LRelPath: string;
  LDefine: string;
  LFlag: string;
begin
  if (ACompilerOptsNode = nil) or (ACondition = nil) then
    Exit;

  if ACondition.SearchPaths.Count > 0 then
  begin
    LNode := TXmlNodeEditor.EnsurePath(ACompilerOptsNode, 'SearchPaths/OtherUnitFiles');
    LExisting := TXmlNodeQuery.GetAttribute(LNode, 'Value');
    LMerged := TStringList.Create;
    try
      LParts := LExisting.Split([';'], TStringSplitOptions.ExcludeEmpty);
      for LPart in LParts do
      begin
        LRawItem := LPart.Trim;
        if not LRawItem.IsEmpty and not ContainsIgnoreCase(LMerged, LRawItem) then
          LMerged.Add(LRawItem);
      end;

      for LRawItem in ACondition.SearchPaths do
      begin
        if LRawItem.Trim.IsEmpty then
          Continue;
        LRelPath := MakeRelativeToOutput(AContext, LRawItem.Trim);
        if not LRelPath.IsEmpty and not ContainsIgnoreCase(LMerged, LRelPath) then
          LMerged.Add(LRelPath);
      end;

      // Join explicitly to avoid TStringList.DelimitedText adding quotes around paths with spaces.
      TXmlNodeEditor.SetAttribute(LNode, 'Value',
        string.Join(';', LMerged.ToStringArray));
    finally
      LMerged.Free;
    end;
  end;

  if ACondition.Defines.Count > 0 then
  begin
    LNode := TXmlNodeEditor.EnsurePath(ACompilerOptsNode, 'Other/CustomOptions');
    LExisting := TXmlNodeQuery.GetAttribute(LNode, 'Value');
    LMerged := TStringList.Create;
    try
      LParts := LExisting.Split([' ', #9, #13, #10], TStringSplitOptions.ExcludeEmpty);
      for LPart in LParts do
      begin
        LRawItem := LPart.Trim;
        if not LRawItem.IsEmpty and not ContainsIgnoreCase(LMerged, LRawItem) then
          LMerged.Add(LRawItem);
      end;

      for LRawItem in ACondition.Defines do
      begin
        LDefine := LRawItem.Trim;
        if LDefine.IsEmpty then
          Continue;
        // Strip an existing -d/-D prefix so defines are never emitted as -d-dFOO.
        if (Length(LDefine) > 2) and SameText(Copy(LDefine, 1, 2), '-d') then
          Delete(LDefine, 1, 2);
        LFlag := '-d' + LDefine;
        if not ContainsIgnoreCase(LMerged, LFlag) then
          LMerged.Add(LFlag);
      end;

      TXmlNodeEditor.SetAttribute(LNode, 'Value',
        string.Join(' ', LMerged.ToStringArray));
    finally
      LMerged.Free;
    end;
  end;
end;

{ TLpkTransformer }

function TLpkTransformer.GetKind: TTargetKind;
begin
  Result := tkLpk;
end;

procedure TLpkTransformer.UpdatePackageVersion(const APackageNode: IXMLNode;
  const AVersion: TVersionInfo);
var
  LVersionNode: IXMLNode;
begin
  LVersionNode := TXmlNodeEditor.EnsurePath(APackageNode, 'Version');
  TXmlNodeEditor.SetAttribute(LVersionNode, 'Major', IntToStr(AVersion.Major));
  TXmlNodeEditor.SetAttribute(LVersionNode, 'Minor', IntToStr(AVersion.Minor));
  TXmlNodeEditor.SetAttribute(LVersionNode, 'Release', IntToStr(AVersion.Release));
  TXmlNodeEditor.SetAttribute(LVersionNode, 'Build', IntToStr(AVersion.Build));
end;

procedure TLpkTransformer.UpdatePackageFiles(const APackageNode: IXMLNode;
  AContext: TTransformContext);
var
  LFilesNode: IXMLNode;
  LUnit: TUnitFileEntry;
  LItemNode: IXMLNode;
  LPath: string;
  LResType: string;
  LCount: Integer;
begin
  LFilesNode := TXmlNodeEditor.EnsurePath(APackageNode, 'Files');
  TXmlNodeEditor.RemoveChildElements(LFilesNode);

  LCount := 0;
  for LUnit in AContext.ResolvedFiles.Units do
  begin
    ValidateUnitIdentifier(LUnit.UnitIdentifier, AContext);

    LItemNode := LFilesNode.AddChild('Item');
    SetValueChild(LItemNode, 'Filename',
      MakeRelativeToOutput(AContext, LUnit.SourcePath));
    // Lazarus registers palette components only for units marked HasRegisterProc in designtime packages.
    if (AContext.TargetConfig.PackageType = ptDesignTime) and
      LUnit.HasRegisterProc then
      SetValueChild(LItemNode, 'HasRegisterProc', 'True');
    SetValueChild(LItemNode, 'UnitName', LUnit.UnitIdentifier.Trim);
    Inc(LCount);

    if not LUnit.FormPath.Trim.IsEmpty then
    begin
      LItemNode := LFilesNode.AddChild('Item');
      SetValueChild(LItemNode, 'Filename',
        MakeRelativeToOutput(AContext, LUnit.FormPath));
      SetValueChild(LItemNode, 'Type', 'LFM');
      Inc(LCount);
    end;
  end;

  for LPath in AContext.ResolvedFiles.ExplicitForms do
  begin
    if LPath.Trim.IsEmpty then
      Continue;
    LItemNode := LFilesNode.AddChild('Item');
    SetValueChild(LItemNode, 'Filename',
      MakeRelativeToOutput(AContext, LPath));
    SetValueChild(LItemNode, 'Type', 'LFM');
    Inc(LCount);
  end;

  for LPath in AContext.ResolvedFiles.Resources do
  begin
    if LPath.Trim.IsEmpty then
      Continue;
    if SameText(TPath.GetExtension(LPath.Trim), '.lrs') then
      LResType := 'LRS'
    else
      LResType := 'Binary';

    LItemNode := LFilesNode.AddChild('Item');
    SetValueChild(LItemNode, 'Filename',
      MakeRelativeToOutput(AContext, LPath));
    SetValueChild(LItemNode, 'Type', LResType);
    Inc(LCount);
  end;

  if LFilesNode.HasAttribute('Count') then
    TXmlNodeEditor.SetAttribute(LFilesNode, 'Count', IntToStr(LCount));
end;

procedure TLpkTransformer.ApplyCommonCompilerOptions(
  const APackageNode: IXMLNode; AContext: TTransformContext);
var
  LCond: TCompilerConditionConfig;
  LCondName: string;
  LCompilerOpts: IXMLNode;
begin
  LCompilerOpts := nil;
  for LCond in AContext.TargetConfig.CompilerConditions do
  begin
    LCondName := LCond.ConditionName.Trim;
    if LCondName.IsEmpty or SameText(LCondName, 'Common') then
    begin
      if LCompilerOpts = nil then
        LCompilerOpts := TXmlNodeEditor.EnsurePath(APackageNode, 'CompilerOptions');
      ApplyConditionToCompilerOptions(LCompilerOpts, LCond, AContext);
    end;
  end;
end;

procedure TLpkTransformer.TransformDocument(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LRoot: IXMLNode;
  LPackageNode: IXMLNode;
begin
  LRoot := ADoc.DocumentElement;
  LPackageNode := TXmlNodeQuery.FindByPath(LRoot, 'Package');
  if LPackageNode = nil then
    raise EXmlTransformError.Create(
      Format('Missing <Package> element in Lazarus package template for target "%s"',
        [AContext.TargetConfig.Name]),
      AContext.TargetConfig.TemplatePath, 'Package');

  UpdatePackageVersion(LPackageNode, AContext.VersionInfo);
  if not AContext.MasterConfig.Author.Trim.IsEmpty then
    SetValueChild(LPackageNode, 'Author', AContext.MasterConfig.Author.Trim);
  UpdatePackageFiles(LPackageNode, AContext);
  UpdateRequiredPackageList(LPackageNode, 'RequiredPkgs', AContext);
  ApplyCommonCompilerOptions(LPackageNode, AContext);
end;

{ TLpiTransformer }

function TLpiTransformer.GetKind: TTargetKind;
begin
  Result := tkLpi;
end;

procedure TLpiTransformer.UpdateProjectVersionInfo(
  const AProjectOptsNode: IXMLNode; const AVersion: TVersionInfo);
var
  LVersionInfoNode: IXMLNode;
  LStringTableNode: IXMLNode;
  LDotVersion: string;
begin
  LVersionInfoNode := TXmlNodeEditor.EnsurePath(AProjectOptsNode, 'VersionInfo');
  SetValueChild(LVersionInfoNode, 'UseVersionInfo', 'True');
  SetValueChild(LVersionInfoNode, 'MajorVersionNr', IntToStr(AVersion.Major));
  SetValueChild(LVersionInfoNode, 'MinorVersionNr', IntToStr(AVersion.Minor));
  SetValueChild(LVersionInfoNode, 'RevisionNr', IntToStr(AVersion.Release));
  SetValueChild(LVersionInfoNode, 'BuildNr', IntToStr(AVersion.Build));

  // Only update StringTable if the template already defines one to avoid inventing empty keys.
  LStringTableNode := TXmlNodeQuery.FindByPath(LVersionInfoNode, 'StringTable');
  if LStringTableNode <> nil then
  begin
    LDotVersion := AVersion.AsDotString;
    TXmlNodeEditor.SetAttribute(LStringTableNode, 'FileVersion', LDotVersion);
    TXmlNodeEditor.SetAttribute(LStringTableNode, 'ProductVersion', LDotVersion);
  end;
end;

procedure TLpiTransformer.UpdateProjectUnits(const AProjectOptsNode: IXMLNode;
  AContext: TTransformContext);
var
  LUnitsNode: IXMLNode;
  I: Integer;
  LChild: IXMLNode;
  LFilenameNode: IXMLNode;
  LFilename: string;
  LCount: Integer;
  LUnit: TUnitFileEntry;
  LUnitNode: IXMLNode;
begin
  LUnitsNode := TXmlNodeEditor.EnsurePath(AProjectOptsNode, 'Units');

  // Preserve the main .lpr program unit entry while replacing generated .pas unit entries.
  LCount := 0;
  for I := LUnitsNode.ChildNodes.Count - 1 downto 0 do
  begin
    LChild := LUnitsNode.ChildNodes[I];
    if LChild.NodeType <> ntElement then
      Continue;

    LFilenameNode := TXmlNodeQuery.FindByPath(LChild, 'Filename');
    LFilename := TXmlNodeQuery.GetAttribute(LFilenameNode, 'Value');
    if SameText(TPath.GetExtension(LFilename), '.lpr') then
      Inc(LCount)
    else
      LUnitsNode.ChildNodes.Delete(I);
  end;

  for LUnit in AContext.ResolvedFiles.Units do
  begin
    ValidateUnitIdentifier(LUnit.UnitIdentifier, AContext);

    LUnitNode := LUnitsNode.AddChild('Unit');
    SetValueChild(LUnitNode, 'Filename',
      MakeRelativeToOutput(AContext, LUnit.SourcePath));
    SetValueChild(LUnitNode, 'IsPartOfProject', 'True');
    if not LUnit.FormName.Trim.IsEmpty then
    begin
      SetValueChild(LUnitNode, 'ComponentName', LUnit.FormName.Trim);
      SetValueChild(LUnitNode, 'HasResources', 'True');
      SetValueChild(LUnitNode, 'ResourceBaseClass', 'Form');
    end;
    SetValueChild(LUnitNode, 'UnitName', LUnit.UnitIdentifier.Trim);
    Inc(LCount);
  end;

  if LUnitsNode.HasAttribute('Count') then
    TXmlNodeEditor.SetAttribute(LUnitsNode, 'Count', IntToStr(LCount));
end;

procedure TLpiTransformer.ApplyProjectCompilerConditions(const ARootNode,
  AProjectOptsNode: IXMLNode; AContext: TTransformContext);
var
  LBuildModesNode: IXMLNode;
  LModeItems: TXmlNodeList;
  LCond: TCompilerConditionConfig;
  LCondName: string;
  LRootCompilerOpts: IXMLNode;
  LModeItem: IXMLNode;
  LModeCompilerOpts: IXMLNode;
  LMatchedMode: IXMLNode;
begin
  if AContext.TargetConfig.CompilerConditions.Count = 0 then
    Exit;

  LBuildModesNode := TXmlNodeQuery.FindByPath(AProjectOptsNode, 'BuildModes');
  if LBuildModesNode <> nil then
    LModeItems := TXmlNodeQuery.FindAllByTag(LBuildModesNode, 'Item', False)
  else
    LModeItems := nil;
  try
    for LCond in AContext.TargetConfig.CompilerConditions do
    begin
      LCondName := LCond.ConditionName.Trim;
      if LCondName.IsEmpty or SameText(LCondName, 'Common') then
      begin
        LRootCompilerOpts := TXmlNodeEditor.EnsurePath(ARootNode, 'CompilerOptions');
        ApplyConditionToCompilerOptions(LRootCompilerOpts, LCond, AContext);

        // Also propagate common options to build modes that already declare local CompilerOptions.
        if LModeItems <> nil then
        begin
          for LModeItem in LModeItems do
          begin
            LModeCompilerOpts := TXmlNodeQuery.FindByPath(LModeItem, 'CompilerOptions');
            if LModeCompilerOpts <> nil then
              ApplyConditionToCompilerOptions(LModeCompilerOpts, LCond, AContext);
          end;
        end;
      end
      else if LModeItems <> nil then
      begin
        LMatchedMode := nil;
        for LModeItem in LModeItems do
        begin
          if SameText(TXmlNodeQuery.GetAttribute(LModeItem, 'Name'), LCondName) then
          begin
            LMatchedMode := LModeItem;
            Break;
          end;
        end;

        if LMatchedMode <> nil then
        begin
          LModeCompilerOpts := TXmlNodeEditor.EnsurePath(LMatchedMode, 'CompilerOptions');
          ApplyConditionToCompilerOptions(LModeCompilerOpts, LCond, AContext);
        end;
      end;
    end;
  finally
    LModeItems.Free;
  end;
end;

procedure TLpiTransformer.TransformDocument(const ADoc: IXMLDocument;
  AContext: TTransformContext);
var
  LRoot: IXMLNode;
  LProjectOptsNode: IXMLNode;
begin
  LRoot := ADoc.DocumentElement;
  LProjectOptsNode := TXmlNodeQuery.FindByPath(LRoot, 'ProjectOptions');
  if LProjectOptsNode = nil then
    raise EXmlTransformError.Create(
      Format('Missing <ProjectOptions> element in Lazarus project template for target "%s"',
        [AContext.TargetConfig.Name]),
      AContext.TargetConfig.TemplatePath, 'ProjectOptions');

  UpdateProjectVersionInfo(LProjectOptsNode, AContext.VersionInfo);
  UpdateProjectUnits(LProjectOptsNode, AContext);
  UpdateRequiredPackageList(LProjectOptsNode, 'RequiredPackages', AContext);
  ApplyProjectCompilerConditions(LRoot, LProjectOptsNode, AContext);
end;

end.
