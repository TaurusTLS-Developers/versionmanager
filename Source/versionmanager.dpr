program versionmanager;

{$APPTYPE CONSOLE}

{$R *.res}

uses
  IdGlobal,
  System.SysUtils,
  System.IOUtils,
  ver_dproj in 'ver_dproj.pas',
  ver_dpk in 'ver_dpk.pas',
  ver_pas in 'ver_pas.pas',
  ver_lpk in 'ver_lpk.pas',
  ver_globals in 'ver_globals.pas',
  ver_dspec in 'ver_dspec.pas';

procedure ProcessPackages;
var i : Integer;
begin
  for i := 0 to GTemplateFiles.Count -1 do
  begin
    Write('Processing '+ExtractFileExt(GTemplateFiles[i])+'...');
    case IdGlobal.PosInStrArray(ExtractFileExt(GTemplateFiles[i]), GTEMPLATETYPES)  of
      0 : TPASProject.ReplaceInFile(GTemplateFiles[i]); //PAS
      1 : TLPKProject.ReplaceInFile(GTemplateFiles[i]); //LPK
      2 : TDPKProject.ReplaceInFile(GTemplateFiles[i]); //DPK
      3 : TDPROJProject.ReplaceInFile(GTemplateFiles[i]) ; //DPROJ
      4 : TDSPECProject.ReplaceInFile(GTemplateFiles[i]) ; //DSPEC
    end;
    WriteLn('Done');
  end;
end;

begin
  try
    { TODO -oUser -cConsole Main : Insert code here }
    if ParamCount < 3 then
    begin
      WriteLn('Version Manager');
      WriteLn('');
      WriteLn('Parameters:');
      WriteLn('');
      WriteLn('Root Source Directory');
      WriteLn('Templates Directory');
      WriteLn('Configuration Directory');
      WriteLn('[Version number (e.g. 1.1.0.62)]');
    end
    else
    begin
      GRootSrc := ParamStr(1);
      GTemplatesDir := ParamStr(2);
      GConfigDir := ParamStr(3);
      ReadConfig;
      GExclude.LoadFromFile(System.IOUtils.TPath.Combine([GConfigDir,'exclude.txt']));
      if ParamCount > 3 then
      begin
        GetBuildNumber(ParamStr(4));
      end
      else
      begin
        Inc(GBuild);
      end;
      IterateThroughSourceDir(GRootSrc);
      GTemplateFiles.Clear;
      FindFilesToRead(GTemplatesDir);
      ProcessPackages;
      WriteConfig;
      WriteVersions_txt;
      UpdateIncFile;
      UpdateDsgnResourceStrings;
    end;
  except
    on E: Exception do
      Writeln(E.ClassName, ': ', E.Message);
  end;
end.
