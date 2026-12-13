unit ver_globals;

interface
uses
  System.Classes, System.SysUtils;

const
 DPK_DSGN =  '{$DPK_FILES_DT}';
 DPK_RTL = '{$DPK_FILES_RT}';
 DPROJ_DSGN = '{$DPROJ_FILES_DT}';
 DPROJ_RTL = '{$DPROJ_FILES_RT}';
 PAS_DSGN = '{$PAS_FILES_DT}';
 PAS_RTL = '{$PAS_FILES_RT}';
 LPK_DSGN = '{$LPK_FILES_DT}';
 LPK_RTL = '{$LPK_FILES_RT}';

 GTEMPLATETYPES : array [0..4] of string = ('.pas-template',
          '.lpk-template','.dpk-template','.dproj-template',
          '.dspec-template');

type
  TProjectFile = class(TObject)
  protected
    function ListUnits(AUnits : TStrings; const APath : String) : String; virtual; abstract;
    function ReplaceWithMetaData(const AFileContents : String) : String; virtual; abstract;
  public
    function ReplaceUnitsIn(AUnits : TStrings; const APath, AFileContents, APattern : String) : String; virtual;
    class procedure ReplaceInFile(const AFileName : String); virtual; abstract;
  end;

var
  GRT_Units, GDT_Units, GRegister, GExclude, GTemplateFiles : TStrings;
  GMajorVersion, GMinorVersion, GRelease, GBuild: Integer;
  GProductName, GCompanyName, GCopyright : String;
  GRootSrc, GTemplatesDir, GConfigDir : String;

function CalcOutputFile(const AInputFileName : String) : String;
procedure GetBuildNumber(const ABuild : String);
procedure FindFilesToRead(root:String);
procedure IterateThroughSourceDir(const ASrcRootDir : String);
procedure ReadConfig;
procedure UpdateIncFile;
procedure UpdateDsgnResourceStrings;
procedure WriteConfig;
procedure WriteVersions_txt;

implementation
uses IdGlobal, System.IOUtils, IniFiles, XML.OmniXMLDom, Xml.XMLDoc, Xml.XMLIntf, Xml.xmldom;

function CalcOutputFile(const AInputFileName : String) : String;
begin
  Result :=  StringReplace(
    ExpandFileName(
    StringReplace( AInputFileName,GTemplatesDir,System.IOUtils.TPath.Combine([GRootSrc, 'Packages']),[rfIgnoreCase]))
    ,'-template','',[rfReplaceAll]);
end;

procedure GetBuildNumber(const ABuild : String);
var LBuild : String;
begin
  LBuild := ABuild;
  GMajorVersion := StrToInt(Fetch(LBuild,'.'));
  GMinorVersion := StrToInt(Fetch(LBuild,'.'));
  GRelease := StrToInt(Fetch(LBuild,'.'));
  GBuild := StrToInt(LBuild);
end;

procedure FindFilesToRead(root:String);
var
  SR:TSearchRec;
  LFileToRead : String;
begin
  if FindFirst(System.IOUtils.TPath.Combine([ root,'*.*']),faAnyFile,SR) = 0 then
  begin
    repeat
      LFileToRead := System.IOUtils.TPath.Combine([root, SR.Name]);
      if ((SR.Attr and faDirectory) = SR.Attr ) and (pos('.',SR.Name)=0) then
      begin
        FindFilesToRead(LFileToRead);
      end
      else
      begin
        if IdGlobal.PosInStrArray(ExtractFileExt(SR.Name), GTEMPLATETYPES) >  -1 then
        begin
          GTemplateFiles.Add(LFileToRead);
        end;
      end;
    until FindNext(SR)<>0;
    FindClose(SR);
  end;
end;


procedure IterateThroughSourceDir(const ASrcRootDir : String);
var
  LCurFile: TSearchRec;
begin
  GRT_Units.Clear;
  GDT_Units.Clear;
  GRegister.Clear;
  if FindFirst(System.IOUtils.TPath.Combine([ASrcRootDir,'Source','*.pas']), faAnyFile, LCurFile) = 0 then
  begin
    repeat
      if (LCurFile.Attr and faDirectory) = 0 then
      begin
        if GExclude.IndexOf(LCurFile.Name) = -1 then
        begin
          GRT_Units.Add(LCurFile.Name);
        end;
      end;
    until FindNext(LCurFile) <> 0;
    FindClose(LCurFile);
  end;
  if FindFirst(System.IOUtils.TPath.Combine([ASrcRootDir,'Source','Design','*.pas']), faAnyFile, LCurFile) = 0 then
  begin
    repeat
      GDT_Units.Add(LCurFile.Name);
      if Pos('procedure Register;', System.IOUtils.TFile.ReadAllText(System.IOUtils.TPath.Combine([ASrcRootDir,'Source','Design',LCurFile.Name]))) > 0 then
      begin
        GRegister.Add(LCurFile.Name);
      end;
    until FindNext(LCurFile) <> 0;
    FindClose(LCurFile);
  end;
end;



procedure ReadConfig;
var
  LIni : TIniFile;
begin
   Lini := TIniFile.Create(
     System.IOUtils.TPath.Combine([ GConfigDir,
     ChangeFileExt(ExtractFileName(ParamStr(0)),'.ini')]));
   try
     GMajorVersion := Lini.ReadInteger('Version','major',1);
     GMinorVersion := Lini.ReadInteger('Version','minor', 0);
     GRelease := Lini.ReadInteger('Version','release', 0);
     GBuild := Lini.ReadInteger('Version','build', 4);
     GCompanyName := Lini.ReadString('Company','Name', '');
     GCopyright := LIni.ReadString('Copyright','Notice', '');
     GProductName := LIni.ReadString('Product','Name','');
   finally
     FreeAndNil(Lini);
   end;
end;

procedure UpdateIncFile;
var
  Lstr: TStringList;
begin
  Write('Creating TaurusTLS_Vers.inc...');
  Lstr := TStringList.Create;
  try
    Lstr.Add('const');
    Lstr.Add('  gsTaurusTLSVersionMajor = ' + IntToStr(GMajorVersion) + ';');
    Lstr.Add('  {$NODEFINE gsTaurusTLSVersionMajor}');
    Lstr.Add('  gsTaurusTLSVersionMinor = ' + IntToStr(GMinorVersion) + ';');
    Lstr.Add('  {$NODEFINE gsTaurusTLSVersionMinor}');
    Lstr.Add('  gsTaurusTLSVersionRelease = ' + IntToStr(GRelease) + ';');
    Lstr.Add('  {$NODEFINE gsTaurusTLSVersionRelease}');
    Lstr.Add('  gsTaurusTLSVersionBuild = ' + IntToStr(GBuild) + ';');
    Lstr.Add('  {$NODEFINE gsTaurusTLSVersionBuild}');
    Lstr.Add('');
    Lstr.Add('  (*$HPPEMIT ''#define gsTaurusTLSVersionMajor ' +
      IntToStr(GMajorVersion) + '''*)');
    Lstr.Add('  (*$HPPEMIT ''#define gsTaurusTLSVersionMinor ' +
      IntToStr(GMinorVersion) + '''*)');
    Lstr.Add('  (*$HPPEMIT ''#define gsTaurusTLSVersionRelease ' +
      IntToStr(GRelease) + '''*)');
    Lstr.Add('  (*$HPPEMIT ''#define gsTaurusTLSVersionBuild ' +
      IntToStr(GBuild) + '''*)');
    Lstr.Add('  (*$HPPEMIT ''''*)');
    Lstr.Add('');
    Lstr.Add('  gsTaurusTLSVersion = ''' + IntToStr(GMajorVersion) + '.' +
      IntToStr(GMinorVersion) + '.' + IntToStr(GRelease) + '.' +
      IntToStr(GBuild) + '''; {do not localize}');
    Lstr.Add('  gsTaurusTLSProductName = '''+GProductName+''';  {do not localize}');
    Lstr.Add('  gsTaurusTLSProductVersion = ''' + IntToStr(GMajorVersion) + '.'
      + IntToStr(GMinorVersion) + '.' + IntToStr(GRelease) + '.' +
      IntToStr(GBuild) + '''; {do not localize}');

    Lstr.SaveToFile(System.IOUtils.TPath.Combine([GRootSrc,'Source', 'TaurusTLS_Vers.inc']));
  finally
    FreeAndNil(Lstr);
  end;
  WriteLn('Done');
end;

procedure UpdateDsgnResourceStrings;
var
  Lstr: TStringList;
  i: Integer;
  LFileToUpdate : String;
begin
  Write('Updating TaurusTLS_Dsn_ResourceStrings.pas...');
  LFileToUpdate := System.IOUtils.TPath.Combine([GRootSrc,'Source', 'Design','TaurusTLS_Dsn_ResourceStrings.pas']);
  Lstr := TStringList.Create;
  try
    Lstr.LoadFromFile(LFileToUpdate);
    for i := 0 to Lstr.Count - 1 do
    begin
      if Pos(' RSCopyright = ', Lstr[i]) > 0 then
      begin
        Lstr[i] := '  RSCopyright = ''' + GCopyright + ''';';
      end;
      if Pos(' RSTaurusTLS = ', Lstr[i]) > 0  then
      begin
        Lstr[i] := '  RSTaurusTLS = ''' + GProductName + ''';';
      end;
  // Disabled this substitution as code now correclty render versions.
      if Pos(' RSAAboutMenuItemName = ', Lstr[i]) > 0 then
      begin
        Lstr[i] := '  RSAAboutMenuItemName = ''&About ' + GProductName + ' '';';
      end;
    end;
    Lstr.SaveToFile(LFileToUpdate);
  finally
    FreeAndNil(Lstr);
  end;
  WriteLn('Done');
end;

procedure WriteConfig;
var LIni : TIniFile;
begin
   Lini := TIniFile.Create(
     System.IOUtils.TPath.Combine([ GConfigDir,
     ChangeFileExt(ExtractFileName(ParamStr(0)),'.ini')]));
   try
     Lini.WriteInteger('Version','major', GMajorVersion);
     Lini.WriteInteger('Version','minor', GMinorVersion);
     Lini.WriteInteger('Version','release',GRelease);
     Lini.WriteInteger('Version','build',GBuild);
     LIni.WriteString('Product','Name',GProductName);
     Lini.WriteString('Company','Name',GCompanyName);
     LIni.WriteString('Copyright','Notice',GCopyright);
   finally
     FreeAndNil(Lini);
   end;
end;

procedure WriteVersions_txt;
var
  versions_txt : TextFile;
  LYear, LMonth, LDay : Word;
  LHour, LMin, LSec, LMSec : Word;
begin
  Write('Creating version.txt...');
  System.Assign(versions_txt,System.IOUtils.TPath.Combine([GRootSrc,'version.txt']));
  Rewrite(versions_txt);
  WriteLn(versions_txt,Format('%s: %d.%d.%d.%d',[ GProductName, GMajorVersion, GMinorVersion, GRelease, GBuild]));
  DecodeDate(Now,LYear,LMonth,LDay);
  DecodeTime(Now,LHour,LMin,LSec,LMSec);
  WriteLn(versions_txt,FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz',Now));
  Close(versions_txt);
  WriteLn('Done');
end;

{ TProjectFile }

function TProjectFile.ReplaceUnitsIn(AUnits: TStrings; const APath,
  AFileContents, APattern: String): String;
begin
  Result := System.SysUtils.StringReplace(AFileContents,APattern,ListUnits(AUnits,APath),[]);
  Result := ReplaceWithMetaData(Result);
end;

initialization
  DefaultDOMVendor := sOmniXmlVendor;
  GRT_Units := TStringList.Create;
  GDT_Units := TStringList.Create;
  GRegister := TStringList.Create;
  GExclude := TStringList.Create;
  GTemplateFiles := TStringList.Create;
finalization
  FreeAndNil(GTemplateFiles);
  FreeAndNil(GExclude);
  FreeAndNil(GRegister);
  FreeAndNil(GDT_Units);
  FreeAndNil(GRT_Units);
end.
