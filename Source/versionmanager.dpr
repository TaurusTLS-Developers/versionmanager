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
  VersionManager.Engine in 'VersionManager.Engine.pas';

begin
  try
    { Entry point wired in Gate 5 (VersionManager.Cli) }
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      Halt(1);
    end;
  end;
end.
