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
      const AVersion: TVersionInfo): string;
    procedure SetOrUpdateChildText(const AParent: IXMLNode;
      const ATagName, AValue: string);
    procedure UpdateVersionInfo(const ADoc: IXMLDocument;
      const AVersion: TVersionInfo);
    function FindUnitsItemGroup(const ARoot: IXMLNode): IXMLNode;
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
    /// <summary>Updates version metadata, unit references, and compiler condition properties on ADoc.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    /// <summary>Returns tkDproj.</summary>
    function GetKind: TTargetKind; override;
  end;

  /// <summary>Reserved XML transformer for Delphi .groupproj templates.</summary>
  TGroupProjTransformer = class(TXmlTargetTransformerBase)
  protected
    /// <summary>Preserves the loaded project-group XML structure without altering project entries.</summary>
    procedure TransformDocument(const ADoc: IXMLDocument;
      AContext: TTransformContext); override;
  public
    /// <summary>Returns tkGroupProj.</summary>
    function GetKind: TTargetKind; override;
  end;

  /// <summary>Transforms Delphi .dpk package source templates by updating contains and resource directives.</summary>
  TDpkTransformer = class(TCustomTargetTransformer)
  private
    function ReadValidatedTemplate(const ATemplatePath: string;
      AMaxBytes: Int64): string;
    function BuildContainsBlock(AContext: TTransformContext): string;
    function ReplaceOrInsertContains(const ASource,
      AContainsBlock: string): string;
    function InjectResourceDirectives(const ASource: string;
      AContext: TTransformContext): string;
  public
    /// <summary>Returns tkDpk.</summary>
    function GetKind: TTargetKind; override;
    /// <summary>Updates the .dpk contains section and resource directives, writing UTF-8 (no BOM) unless DryRun.</summary>
    procedure Transform(AContext: TTransformContext); override;
  end;

  /// <summary>Transforms Delphi Package Manager (.dspec) files in either YAML or JSON format.</summary>
  TDspecTransformer = class(TCustomTargetTransformer)
  private
    function ReadValidatedTemplate(const ATemplatePath: string;
      AMaxBytes: Int64): string;
    function UpdateJsonSpec(const ASource, AVersionStr,
      ATargetName: string): string;
    function UpdateYamlSpec(const ASource, AVersionStr,
      ATargetName: string): string;
  public
    /// <summary>Returns tkDspec.</summary>
    function GetKind: TTargetKind; override;
    /// <summary>Updates the package version in the .dspec template, writing UTF-8 (no BOM) unless DryRun.</summary>
    procedure Transform(AContext: TTransformContext); override;
  end;

implementation

{ TDprojTransformer }

function TDprojTransformer.GetKind: TTargetKind;
begin
  Result := tkDproj;
end;

function TDprojTransformer.UpdateVerInfoKeys(const AExistingKeys: string;
  const AVersion: TVersionInfo): string;
var
  LEntries: TArray<string>;
  LResult: TStringList;
  LEntry: string;
  LEqPos: Integer;
  LKey: string;
  LKeyLower: string;
  LDotVersion: string;
  LShortVersion: string;
begin
  LDotVersion := AVersion.AsDotString;
  LShortVersion := Format('%d.%d.%d', [AVersion.Major, AVersion.Minor, AVersion.Release]);

  LEntries := AExistingKeys.Split([';'], TStringSplitOptions.ExcludeEmpty);
  LResult := TStringList.Create;
  try
    LResult.StrictDelimiter := True;
    LResult.Delimiter := ';';
    for LEntry in LEntries do
    begin
      LEqPos := Pos('=', LEntry);
      if LEqPos <= 1 then
      begin
        LResult.Add(LEntry);
        Continue;
      end;

      LKey := Copy(LEntry, 1, LEqPos - 1);
      // Update Windows, Apple, and Android version keys while preserving all other platform entries.
      LKeyLower := LKey.Trim.ToLowerInvariant;
      if (LKeyLower = 'fileversion') or (LKeyLower = 'productversion') or
        (LKeyLower = 'cfbundleversion') then
        LResult.Add(LKey + '=' + LDotVersion)
      else if (LKeyLower = 'versionname') or (LKeyLower = 'cfbundleshortversionstring') then
        LResult.Add(LKey + '=' + LShortVersion)
      else if LKeyLower = 'versioncode' then
        LResult.Add(LKey + '=' + IntToStr(AVersion.Build))
      else
        LResult.Add(LEntry);
    end;
    Result := LResult.DelimitedText;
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

procedure TDprojTransformer.UpdateVersionInfo(const ADoc: IXMLDocument;
  const AVersion: TVersionInfo);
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
      if (LBaseGroup = nil) and
        (LCond.Contains('''$(Base)''!=''''') or
         TXmlNodeQuery.GetAttribute(LGroup, 'Label').Equals('Version')) then
        LBaseGroup := LGroup;

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_MajorVer');
      if LNode <> nil then
        LNode.Text := IntToStr(AVersion.Major);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_MinorVer');
      if LNode <> nil then
        LNode.Text := IntToStr(AVersion.Minor);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_Release');
      if LNode <> nil then
        LNode.Text := IntToStr(AVersion.Release);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_Build');
      if LNode <> nil then
        LNode.Text := IntToStr(AVersion.Build);

      LNode := TXmlNodeQuery.FindByPath(LGroup, 'VerInfo_Keys');
      if (LNode <> nil) and (not LNode.Text.Trim.IsEmpty) then
        LNode.Text := UpdateVerInfoKeys(LNode.Text, AVersion);
    end;
  finally
    LGroups.Free;
  end;

  if LBaseGroup = nil then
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

  LGroups := TXmlNodeQuery.FindAllByTag(ARoot, 'PropertyGroup', False);
  try
    for LGroup in LGroups do
    begin
      LCond := TXmlNodeQuery.GetAttribute(LGroup, 'Condition');
      if LCond.Contains(LToken) then
        Exit(LGroup);
    end;
  finally
    LGroups.Free;
  end;
end;

procedure TDprojTransformer.MergeSemicolonProperty(const AGroup: IXMLNode;
  const ATagName, AMacroName: string; AItems: TStrings);
var
  LValues: TStringList;
  LItem: string;
  LMacro: string;
begin
  if (AItems = nil) or (AItems.Count = 0) then
    Exit;

  LMacro := Format('$(%s)', [AMacroName]);
  LValues := TStringList.Create;
  try
    LValues.StrictDelimiter := True;
    LValues.Delimiter := ';';
    for LItem in AItems do
    begin
      if not LItem.Trim.IsEmpty then
        LValues.Add(LItem.Trim);
    end;
    if LValues.Count = 0 then
      Exit;

    LValues.Add(LMacro);
    SetOrUpdateChildText(AGroup, ATagName, LValues.DelimitedText);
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
begin
  UpdateVersionInfo(ADoc, AContext.VersionInfo);
  UpdateUnitReferences(ADoc, AContext);
  ApplyCompilerConditions(ADoc, AContext);
end;

{ TGroupProjTransformer }

function TGroupProjTransformer.GetKind: TTargetKind;
begin
  Result := tkGroupProj;
end;

procedure TGroupProjTransformer.TransformDocument(const ADoc: IXMLDocument;
  AContext: TTransformContext);
begin
  // Reserved for future project-group transformations; preserves template XML as-is.
  if (ADoc = nil) or (AContext = nil) then
    raise ETargetTransformError.Create('Project group transform received nil input');
end;

{ TDpkTransformer }

function TDpkTransformer.GetKind: TTargetKind;
begin
  Result := tkDpk;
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
  LTemplatePath := ResolveTemplatePath(AContext);
  LOutputPath := ResolveOutputPath(AContext);

  LContent := ReadValidatedTemplate(LTemplatePath,
    AContext.MasterConfig.MaxFileSizeBytes);
  LContent := InjectResourceDirectives(LContent, AContext);
  LContent := ReplaceOrInsertContains(LContent, BuildContainsBlock(AContext));

  if not AContext.DryRun then
    TFileHelper.WriteUtf8NoBom(LOutputPath, LContent);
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

function TDspecTransformer.UpdateJsonSpec(const ASource, AVersionStr,
  ATargetName: string): string;
var
  LValue: TJSONValue;
  LObj: TJSONObject;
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
    if LPair <> nil then
      LPair.JsonValue := TJSONString.Create(AVersionStr)
    else
      LObj.AddPair('version', AVersionStr);
    Result := LObj.Format(2) + sLineBreak;
  finally
    LObj.Free;
  end;
end;

function TDspecTransformer.UpdateYamlSpec(const ASource, AVersionStr,
  ATargetName: string): string;
var
  LLines: TStringList;
  I: Integer;
  LTrimmed: string;
  LInMetadata: Boolean;
  LUpdated: Boolean;
  LLeadingSpaces: string;
  LColonPos: Integer;
begin
  LLines := TStringList.Create;
  try
    LLines.Text := ASource;
    LInMetadata := False;
    LUpdated := False;

    for I := 0 to LLines.Count - 1 do
    begin
      LTrimmed := LLines[I].Trim;
      if LTrimmed.IsEmpty or LTrimmed.StartsWith('#') then
        Continue;

      // Top-level YAML keys have no leading indentation.
      if LLines[I][1] > #32 then
      begin
        LInMetadata := LTrimmed.ToLowerInvariant.StartsWith('metadata:');
        Continue;
      end;

      // Preserve original indentation and update version only inside the top-level metadata: block.
      if LInMetadata and LTrimmed.ToLowerInvariant.StartsWith('version:') then
      begin
        LColonPos := Pos(':', LLines[I]);
        LLeadingSpaces := Copy(LLines[I], 1, LColonPos);
        LLines[I] := LLeadingSpaces + ' ' + AVersionStr;
        LUpdated := True;
        Break;
      end;
    end;

    if not LUpdated then
      raise ETargetTransformError.Create(
        Format('Could not find metadata.version entry in .dspec template for target "%s"',
          [ATargetName]),
        ATargetName, '');

    Result := LLines.Text;
  finally
    LLines.Free;
  end;
end;

procedure TDspecTransformer.Transform(AContext: TTransformContext);
var
  LTemplatePath: string;
  LOutputPath: string;
  LContent: string;
  LVersionStr: string;
begin
  ValidateContext(AContext);
  LTemplatePath := ResolveTemplatePath(AContext);
  LOutputPath := ResolveOutputPath(AContext);

  LContent := ReadValidatedTemplate(LTemplatePath,
    AContext.MasterConfig.MaxFileSizeBytes);
  LVersionStr := AContext.VersionInfo.AsDotString;

  if LContent.TrimLeft.StartsWith('{') then
    LContent := UpdateJsonSpec(LContent, LVersionStr, AContext.TargetConfig.Name)
  else
    LContent := UpdateYamlSpec(LContent, LVersionStr, AContext.TargetConfig.Name);

  if not AContext.DryRun then
    TFileHelper.WriteUtf8NoBom(LOutputPath, LContent);
end;

end.
