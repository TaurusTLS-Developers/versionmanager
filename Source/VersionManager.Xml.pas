unit VersionManager.Xml;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Variants,
  System.Generics.Collections,
  Xml.XMLIntf,
  Xml.XMLDoc,
  Xml.xmldom,
  Xml.omnixmldom,
  VersionManager.Types,
  VersionManager.Config;

type
  /// <summary>Ordered list of XML DOM node interfaces returned by query operations.</summary>
  TXmlNodeList = TList<IXMLNode>;

  /// <summary>Loads, validates, formats, and persists XML documents using pure-Pascal OmniXMLDom.</summary>
  TXmlDocumentIO = class
  private
    class function CreateOmniDocument: IXMLDocument; static;
  public
    class constructor Create;
    /// <summary>Validates file existence/size and loads an XML file using OmniXMLDom.</summary>
    class function LoadFromFile(const AFilePath: string;
      AMaxFileSizeBytes: Int64 = DefaultMaxTextFileBytes): IXMLDocument; static;
    /// <summary>Parses XML text using OmniXMLDom, wrapping parse failures in EXmlTransformError.</summary>
    class function LoadFromString(const AXml: string;
      const ASourcePath: string = ''): IXMLDocument; static;
    /// <summary>Serializes ADoc to UTF-8 XML text, optionally pretty-printed.</summary>
    class function FormatXml(const ADoc: IXMLDocument;
      APrettyPrint: Boolean = True): string; static;
    /// <summary>Writes ADoc to AFilePath as UTF-8 without BOM, creating parent directories if needed.</summary>
    class procedure SaveToFile(const ADoc: IXMLDocument;
      const AFilePath: string; APrettyPrint: Boolean = True); static;
  end;

  /// <summary>Read-only XML DOM query operations.</summary>
  TXmlNodeQuery = class
  private
    class procedure CollectElementsByTag(const AParent: IXMLNode;
      const ATagName: string; ARecursive: Boolean; AOutList: TXmlNodeList); static;
    class function FindElementByAttrRecursive(const AParent: IXMLNode;
      const ATagName, AAttrName, AAttrValue: string;
      ARecursive: Boolean): IXMLNode; static;
  public
    /// <summary>Resolves a '/'-delimited child element path relative to ARoot (case-sensitive).</summary>
    class function FindByPath(const ARoot: IXMLNode;
      const AXmlPath: string): IXMLNode; static;
    /// <summary>Finds the first element matching ATagName (or any tag if empty) and attribute value.</summary>
    class function FindByAttribute(const ARoot: IXMLNode;
      const ATagName, AAttrName, AAttrValue: string;
      ARecursive: Boolean = True): IXMLNode; static;
    /// <summary>Returns a caller-owned TXmlNodeList of elements matching ATagName (or all if empty).</summary>
    class function FindAllByTag(const ARoot: IXMLNode;
      const ATagName: string; ARecursive: Boolean = True): TXmlNodeList; static;
    /// <summary>Reads an attribute value, returning ADefault if missing or null.</summary>
    class function GetAttribute(const ANode: IXMLNode;
      const AAttrName: string; const ADefault: string = ''): string; static;
  end;

  /// <summary>In-place XML DOM mutation operations.</summary>
  TXmlNodeEditor = class
  public
    /// <summary>Finds or creates all elements along a '/'-delimited path under ARoot.</summary>
    class function EnsurePath(const ARoot: IXMLNode;
      const AXmlPath: string): IXMLNode; static;
    /// <summary>Sets or replaces an attribute value on ANode.</summary>
    class procedure SetAttribute(const ANode: IXMLNode;
      const AAttrName, AValue: string); static;
    /// <summary>Removes child element nodes matching ATagName (or all element children if empty).</summary>
    class procedure RemoveChildElements(const AParent: IXMLNode;
      const ATagName: string = ''); static;
  end;

implementation

{ TXmlDocumentIO }

class constructor TXmlDocumentIO.Create;
begin
  // Default to pure-Pascal OmniXMLDom across all target platforms.
  DefaultDOMVendor := sOmniXmlVendor;
end;

class function TXmlDocumentIO.CreateOmniDocument: IXMLDocument;
var
  LDoc: TXMLDocument;
  LVendor: TDOMVendor;
begin
  LVendor := GetDOMVendor(sOmniXmlVendor);
  if LVendor = nil then
    raise EXmlTransformError.Create(
      Format('DOM vendor "%s" is not registered', [sOmniXmlVendor]));

  // Owner is nil so Delphi interface refcounting manages lifetime automatically.
  LDoc := TXMLDocument.Create(nil);
  LDoc.DOMVendor := LVendor;
  Result := LDoc;
end;

class function TXmlDocumentIO.LoadFromFile(const AFilePath: string;
  AMaxFileSizeBytes: Int64): IXMLDocument;
var
  LNormalizedPath: string;
  LContent: string;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath);
  TSanitizer.ValidateFileSize(LNormalizedPath, AMaxFileSizeBytes);

  LContent := TFile.ReadAllText(LNormalizedPath, TEncoding.UTF8);
  Result := LoadFromString(LContent, LNormalizedPath);
end;

class function TXmlDocumentIO.LoadFromString(const AXml,
  ASourcePath: string): IXMLDocument;
var
  LBytes: TBytes;
  LStream: TBytesStream;
begin
  if Trim(AXml) = '' then
    raise EXmlTransformError.Create('XML content cannot be empty', ASourcePath);

  if Pos(#0, AXml) > 0 then
    raise EXmlTransformError.Create(
      'XML content contains null bytes and cannot be parsed as text',
      ASourcePath);

  Result := CreateOmniDocument;
  LBytes := TEncoding.UTF8.GetBytes(AXml);
  LStream := TBytesStream.Create(LBytes);
  try
    try
      Result.LoadFromStream(LStream, xetUTF_8);
      Result.Active := True;
      if Result.DocumentElement = nil then
        raise EXmlTransformError.Create(
          'XML document has no root element', ASourcePath);
    except
      on E: EXmlTransformError do
        raise;
      on E: Exception do
        raise EXmlTransformError.Create(
          Format('Failed to parse XML: %s', [E.Message]), ASourcePath);
    end;
  finally
    LStream.Free;
  end;
end;

class function TXmlDocumentIO.FormatXml(const ADoc: IXMLDocument;
  APrettyPrint: Boolean): string;
var
  LStream: TBytesStream;
  LBytes: TBytes;
begin
  if ADoc = nil then
    raise EXmlTransformError.Create('Cannot serialize a nil XML document');

  if APrettyPrint then
  begin
    ADoc.Options := ADoc.Options + [doNodeAutoIndent];
    ADoc.NodeIndentStr := '  ';
  end
  else
    ADoc.Options := ADoc.Options - [doNodeAutoIndent];

  ADoc.Encoding := 'UTF-8';
  LStream := TBytesStream.Create;
  try
    ADoc.SaveToStream(LStream);
    LBytes := Copy(LStream.Bytes, 0, LStream.Size);
    Result := TEncoding.UTF8.GetString(LBytes);
    // Strip leading UTF-8 BOM if emitted by the DOM serializer.
    if (Length(Result) > 0) and (Result[1] = #$FEFF) then
      Delete(Result, 1, 1);
  finally
    LStream.Free;
  end;
end;

class procedure TXmlDocumentIO.SaveToFile(const ADoc: IXMLDocument;
  const AFilePath: string; APrettyPrint: Boolean);
var
  LNormalizedPath: string;
begin
  LNormalizedPath := TPathHelper.NormalizeHostPath(AFilePath, AFilePath);
  if LNormalizedPath = '' then
    raise EXmlTransformError.Create('Target XML file path cannot be empty');

  TFileHelper.WriteUtf8NoBom(LNormalizedPath, FormatXml(ADoc, APrettyPrint));
end;

{ TXmlNodeQuery }

class function TXmlNodeQuery.FindByPath(const ARoot: IXMLNode;
  const AXmlPath: string): IXMLNode;
var
  LSegments: TArray<string>;
  LSegment: string;
  LCurrent: IXMLNode;
  LChild: IXMLNode;
  LFound: Boolean;
  I: Integer;
begin
  if ARoot = nil then
    Exit(nil);

  LCurrent := ARoot;
  LSegments := AXmlPath.Split(['/'], TStringSplitOptions.ExcludeEmpty);
  for LSegment in LSegments do
  begin
    LFound := False;
    for I := 0 to LCurrent.ChildNodes.Count - 1 do
    begin
      LChild := LCurrent.ChildNodes[I];
      if (LChild.NodeType = ntElement) and (LChild.NodeName = LSegment) then
      begin
        LCurrent := LChild;
        LFound := True;
        Break;
      end;
    end;
    if not LFound then
      Exit(nil);
  end;

  Result := LCurrent;
end;

class function TXmlNodeQuery.FindElementByAttrRecursive(const AParent: IXMLNode;
  const ATagName, AAttrName, AAttrValue: string;
  ARecursive: Boolean): IXMLNode;
var
  I: Integer;
  LChild: IXMLNode;
begin
  for I := 0 to AParent.ChildNodes.Count - 1 do
  begin
    LChild := AParent.ChildNodes[I];
    if LChild.NodeType <> ntElement then
      Continue;

    if ((ATagName = '') or (LChild.NodeName = ATagName)) and
      LChild.HasAttribute(AAttrName) and
      (GetAttribute(LChild, AAttrName) = AAttrValue) then
      Exit(LChild);

    if ARecursive then
    begin
      Result := FindElementByAttrRecursive(LChild, ATagName, AAttrName,
        AAttrValue, True);
      if Result <> nil then
        Exit;
    end;
  end;

  Result := nil;
end;

class function TXmlNodeQuery.FindByAttribute(const ARoot: IXMLNode;
  const ATagName, AAttrName, AAttrValue: string;
  ARecursive: Boolean): IXMLNode;
begin
  if (ARoot = nil) or (AAttrName = '') then
    Exit(nil);

  if (ARoot.NodeType = ntElement) and
    ((ATagName = '') or (ARoot.NodeName = ATagName)) and
    ARoot.HasAttribute(AAttrName) and
    (GetAttribute(ARoot, AAttrName) = AAttrValue) then
    Exit(ARoot);

  Result := FindElementByAttrRecursive(ARoot, ATagName, AAttrName,
    AAttrValue, ARecursive);
end;

class procedure TXmlNodeQuery.CollectElementsByTag(const AParent: IXMLNode;
  const ATagName: string; ARecursive: Boolean; AOutList: TXmlNodeList);
var
  I: Integer;
  LChild: IXMLNode;
begin
  for I := 0 to AParent.ChildNodes.Count - 1 do
  begin
    LChild := AParent.ChildNodes[I];
    if LChild.NodeType <> ntElement then
      Continue;

    if (ATagName = '') or (LChild.NodeName = ATagName) then
      AOutList.Add(LChild);

    if ARecursive then
      CollectElementsByTag(LChild, ATagName, True, AOutList);
  end;
end;

class function TXmlNodeQuery.FindAllByTag(const ARoot: IXMLNode;
  const ATagName: string; ARecursive: Boolean): TXmlNodeList;
begin
  Result := TXmlNodeList.Create;
  try
    if ARoot <> nil then
      CollectElementsByTag(ARoot, ATagName, ARecursive, Result);
  except
    Result.Free;
    raise;
  end;
end;

class function TXmlNodeQuery.GetAttribute(const ANode: IXMLNode;
  const AAttrName, ADefault: string): string;
var
  LVal: OleVariant;
begin
  if (ANode = nil) or (AAttrName = '') or (not ANode.HasAttribute(AAttrName)) then
    Exit(ADefault);

  LVal := ANode.Attributes[AAttrName];
  if VarIsNull(LVal) or VarIsEmpty(LVal) then
    Result := ADefault
  else
    Result := VarToStr(LVal);
end;

{ TXmlNodeEditor }

class function TXmlNodeEditor.EnsurePath(const ARoot: IXMLNode;
  const AXmlPath: string): IXMLNode;
var
  LSegments: TArray<string>;
  LSegment: string;
  LCurrent: IXMLNode;
  LChild: IXMLNode;
  LNext: IXMLNode;
  I: Integer;
begin
  if ARoot = nil then
    raise EXmlTransformError.Create(
      'Cannot ensure XML path on a nil root node', '', AXmlPath);

  LCurrent := ARoot;
  LSegments := AXmlPath.Split(['/'], TStringSplitOptions.ExcludeEmpty);
  for LSegment in LSegments do
  begin
    LNext := nil;
    for I := 0 to LCurrent.ChildNodes.Count - 1 do
    begin
      LChild := LCurrent.ChildNodes[I];
      if (LChild.NodeType = ntElement) and (LChild.NodeName = LSegment) then
      begin
        LNext := LChild;
        Break;
      end;
    end;

    if LNext = nil then
      LNext := LCurrent.AddChild(LSegment);
    LCurrent := LNext;
  end;

  Result := LCurrent;
end;

class procedure TXmlNodeEditor.SetAttribute(const ANode: IXMLNode;
  const AAttrName, AValue: string);
begin
  if ANode = nil then
    raise EXmlTransformError.Create('Cannot set attribute on a nil XML node');
  if Trim(AAttrName) = '' then
    raise EXmlTransformError.Create('XML attribute name cannot be empty');

  ANode.Attributes[AAttrName] := AValue;
end;

class procedure TXmlNodeEditor.RemoveChildElements(const AParent: IXMLNode;
  const ATagName: string);
var
  I: Integer;
  LChild: IXMLNode;
begin
  if AParent = nil then
    raise EXmlTransformError.Create('Cannot remove children from a nil XML node');

  for I := AParent.ChildNodes.Count - 1 downto 0 do
  begin
    LChild := AParent.ChildNodes[I];
    if (LChild.NodeType = ntElement) and
      ((ATagName = '') or (LChild.NodeName = ATagName)) then
      AParent.ChildNodes.Delete(I);
  end;
end;

end.
