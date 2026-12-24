program versionmanager;

{$IFDEF MSWINDOWS}
  {$APPTYPE CONSOLE}
{$ENDIF}

{$R *.res}

uses
  System.SysUtils,
  VersionManager.Types in 'VersionManager.Types.pas',
  VersionManager.Logging in 'VersionManager.Logging.pas',
  VersionManager.Config in 'VersionManager.Config.pas',
  VersionManager.Version in 'VersionManager.Version.pas',
  VersionManager.Xml in 'VersionManager.Xml.pas',
  VersionManager.Scanner in 'VersionManager.Scanner.pas',
  VersionManager.Targets in 'VersionManager.Targets.pas',
  VersionManager.Targets.Delphi in 'VersionManager.Targets.Delphi.pas',
  VersionManager.Targets.Lazarus in 'VersionManager.Targets.Lazarus.pas',
  VersionManager.Engine in 'VersionManager.Engine.pas',
  VersionManager.Cli in 'VersionManager.Cli.pas';

var
  LArgs: TArray<string>;
  I: Integer;
  LApp: TCliApplication;
begin
  try
    SetLength(LArgs, ParamCount);
    for I := 1 to ParamCount do
      LArgs[I - 1] := ParamStr(I);

    LApp := TCliApplication.Create;
    try
      ExitCode := LApp.Run(LArgs);
    finally
      LApp.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := ExitCodeUnexpectedError;
    end;
  end;
end.
