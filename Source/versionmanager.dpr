program versionmanager;

{$IFDEF MSWINDOWS}
  {$APPTYPE CONSOLE}
{$ENDIF}

{$R *.res}

uses
  System.SysUtils;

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
