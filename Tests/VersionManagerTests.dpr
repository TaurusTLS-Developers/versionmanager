program VersionManagerTests;

{$IFNDEF TESTINSIGHT}
{$IFDEF MSWINDOWS}
  {$APPTYPE CONSOLE}
{$ENDIF}
{$ENDIF}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX,
  {$ELSE}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  {$ENDIF}
  DUnitX.TestFramework,
  VersionManager.Types in '..\Source\VersionManager.Types.pas',
  VersionManager.Logging in '..\Source\VersionManager.Logging.pas',
  VersionManager.Config in '..\Source\VersionManager.Config.pas',
  VersionManager.Version in '..\Source\VersionManager.Version.pas',
  VersionManager.Xml in '..\Source\VersionManager.Xml.pas',
  VersionManager.Scanner in '..\Source\VersionManager.Scanner.pas',
  VersionManager.Targets in '..\Source\VersionManager.Targets.pas',
  VersionManager.Targets.Delphi in '..\Source\VersionManager.Targets.Delphi.pas',
  VersionManager.Targets.Lazarus in '..\Source\VersionManager.Targets.Lazarus.pas',
  VersionManager.Engine in '..\Source\VersionManager.Engine.pas',
  VersionManager.Cli in '..\Source\VersionManager.Cli.pas',
  VersionManager.Tests.Types in 'VersionManager.Tests.Types.pas',
  VersionManager.Tests.Logging in 'VersionManager.Tests.Logging.pas',
  VersionManager.Tests.Config in 'VersionManager.Tests.Config.pas',
  VersionManager.Tests.Version in 'VersionManager.Tests.Version.pas',
  VersionManager.Tests.Xml in 'VersionManager.Tests.Xml.pas',
  VersionManager.Tests.Scanner in 'VersionManager.Tests.Scanner.pas',
  VersionManager.Tests.Targets in 'VersionManager.Tests.Targets.pas',
  VersionManager.Tests.Targets.Delphi in 'VersionManager.Tests.Targets.Delphi.pas',
  VersionManager.Tests.Targets.Lazarus in 'VersionManager.Tests.Targets.Lazarus.pas',
  VersionManager.Tests.Engine in 'VersionManager.Tests.Engine.pas',
  VersionManager.Tests.Cli in 'VersionManager.Tests.Cli.pas';

{$IFNDEF TESTINSIGHT}
var
  LRunner: ITestRunner;
  LResults: IRunResults;
  LLogger: ITestLogger;
  LNUnitLogger: ITestLogger;
{$ENDIF}
begin
  ReportMemoryLeaksOnShutdown := True;
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX.RunRegisteredTests;
  {$ELSE}
  try
    TDUnitX.Options.ExitBehavior := TDUnitXExitBehavior.Continue;
    TDUnitX.CheckCommandLine;

    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;
    LRunner.FailsOnNoAsserts := False;

    if TDUnitX.Options.ConsoleMode <> TDUnitXConsoleMode.Off then
    begin
      LLogger := TDUnitXConsoleLogger.Create(
        TDUnitX.Options.ConsoleMode = TDUnitXConsoleMode.Quiet);
      LRunner.AddLogger(LLogger);
    end;

    if TDUnitX.Options.XMLOutputFile <> '' then
    begin
      LNUnitLogger := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
      LRunner.AddLogger(LNUnitLogger);
    end;

    LResults := LRunner.Execute;
    if not LResults.AllPassed then
      System.ExitCode := EXIT_ERRORS;

    if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then
    begin
      System.Writeln;
      System.Write('Done.. press <Enter> key to quit.');
      System.Readln;
    end;
  except
    on E: Exception do
    begin
      System.Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      System.ExitCode := EXIT_ERRORS;
    end;
  end;
  {$ENDIF}
end.
