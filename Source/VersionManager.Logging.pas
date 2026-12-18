unit VersionManager.Logging;

interface

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.IOUtils,
  System.SyncObjs,
  System.Generics.Collections,
  VersionManager.Types;

type
  /// <summary>Abstract logging contract using Template Method filtering and sanitization.</summary>
  TCustomLogger = class abstract
  private
    FMinLevel: TLogLevel;
  protected
    /// <summary>Writes a pre-filtered, control-character-sanitized message to the concrete sink.</summary>
    procedure DoLog(ALevel: TLogLevel; const ASanitizedMessage: string); virtual; abstract;
  public
    constructor Create(AMinLevel: TLogLevel = llInfo);
    /// <summary>Filters by MinLevel, sanitizes control characters, and dispatches to DoLog.</summary>
    procedure Log(ALevel: TLogLevel; const AMessage: string);
    procedure Debug(const AMessage: string); overload;
    procedure Debug(const AFormat: string; const AArgs: array of const); overload;
    procedure Info(const AMessage: string); overload;
    procedure Info(const AFormat: string; const AArgs: array of const); overload;
    procedure Warn(const AMessage: string); overload;
    procedure Warn(const AFormat: string; const AArgs: array of const); overload;
    procedure Error(const AMessage: string); overload;
    procedure Error(const AFormat: string; const AArgs: array of const); overload;
    /// <summary>Returns canonical uppercase text label for a TLogLevel value.</summary>
    class function LevelToText(ALevel: TLogLevel): string; static;
    /// <summary>Replaces ASCII control characters (#0..#31) with spaces to keep log lines single-line.</summary>
    class function SanitizeMessage(const AMessage: string): string; static;
    /// <summary>Formats a log entry as YYYY-MM-DDTHH:MM:SSZ [LEVEL] message.</summary>
    class function FormatUtcLine(ALevel: TLogLevel; const AMessage: string;
      ATimestampUtc: TDateTime = 0): string; static;
    property MinLevel: TLogLevel read FMinLevel write FMinLevel;
  end;

  /// <summary>List of TCustomLogger sinks used by composite loggers.</summary>
  TLoggerList = TObjectList<TCustomLogger>;

  /// <summary>No-op logger sink used in automated unit tests or quiet runs.</summary>
  TNullLogger = class(TCustomLogger)
  protected
    procedure DoLog(ALevel: TLogLevel; const ASanitizedMessage: string); override;
  end;

  /// <summary>Thread-safe console logger routing Debug/Info to stdout and Warning/Error to stderr.</summary>
  TConsoleLogger = class(TCustomLogger)
  private
    FLock: TMemBarrier;
  protected
    procedure DoLog(ALevel: TLogLevel; const ASanitizedMessage: string); override;
  public
    constructor Create(AMinLevel: TLogLevel = llInfo);
    destructor Destroy; override;
  end;

  /// <summary>Thread-safe UTF-8 (no-BOM) file logger writing ISO-8601 UTC log lines.</summary>
  TFileLogger = class(TCustomLogger)
  private
    FFilePath: string;
    FLock: TMemBarrier;
    FEncoding: TUTF8Encoding;
    FWriter: TStreamWriter;
    class function ValidateAndNormalizeLogPath(const AFilePath: string): string; static;
  protected
    procedure DoLog(ALevel: TLogLevel; const ASanitizedMessage: string); override;
  public
    constructor Create(const AFilePath: string; AMinLevel: TLogLevel = llDebug;
      AAppend: Boolean = True);
    destructor Destroy; override;
    property FilePath: string read FFilePath;
  end;

  /// <summary>Fan-out logger forwarding events to multiple child TCustomLogger sinks.</summary>
  TCompositeLogger = class(TCustomLogger)
  private
    FLoggers: TLoggerList;
    function GetCount: Integer;
  protected
    procedure DoLog(ALevel: TLogLevel; const ASanitizedMessage: string); override;
  public
    constructor Create(AOwnsLoggers: Boolean = True; AMinLevel: TLogLevel = llDebug);
    destructor Destroy; override;
    procedure AddLogger(ALogger: TCustomLogger);
    property Count: Integer read GetCount;
  end;

implementation

{ TCustomLogger }

constructor TCustomLogger.Create(AMinLevel: TLogLevel);
begin
  inherited Create;
  FMinLevel := AMinLevel;
end;

class function TCustomLogger.LevelToText(ALevel: TLogLevel): string;
const
  CLevelLabels: array[TLogLevel] of string = ('DEBUG', 'INFO', 'WARN', 'ERROR');
begin
  Result := CLevelLabels[ALevel];
end;

class function TCustomLogger.SanitizeMessage(const AMessage: string): string;
var
  I: Integer;
  LChars: TCharArray;
begin
  if AMessage = '' then
    Exit('');

  LChars := AMessage.ToCharArray;
  for I := 0 to High(LChars) do
  begin
    if Ord(LChars[I]) < 32 then
      LChars[I] := ' ';
  end;
  Result := string.Create(LChars);
end;

class function TCustomLogger.FormatUtcLine(ALevel: TLogLevel; const AMessage: string;
  ATimestampUtc: TDateTime): string;
var
  LUtc: TDateTime;
begin
  if ATimestampUtc <= 0 then
    LUtc := TTimeZone.Local.ToUniversalTime(Now)
  else
    LUtc := ATimestampUtc;

  Result := Format('%s [%s] %s', [
    FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', LUtc),
    LevelToText(ALevel),
    SanitizeMessage(AMessage)
  ]);
end;

procedure TCustomLogger.Log(ALevel: TLogLevel; const AMessage: string);
begin
  if Ord(ALevel) < Ord(FMinLevel) then
    Exit;
  DoLog(ALevel, SanitizeMessage(AMessage));
end;

procedure TCustomLogger.Debug(const AMessage: string);
begin
  Log(llDebug, AMessage);
end;

procedure TCustomLogger.Debug(const AFormat: string; const AArgs: array of const);
begin
  Log(llDebug, Format(AFormat, AArgs));
end;

procedure TCustomLogger.Info(const AMessage: string);
begin
  Log(llInfo, AMessage);
end;

procedure TCustomLogger.Info(const AFormat: string; const AArgs: array of const);
begin
  Log(llInfo, Format(AFormat, AArgs));
end;

procedure TCustomLogger.Warn(const AMessage: string);
begin
  Log(llWarning, AMessage);
end;

procedure TCustomLogger.Warn(const AFormat: string; const AArgs: array of const);
begin
  Log(llWarning, Format(AFormat, AArgs));
end;

procedure TCustomLogger.Error(const AMessage: string);
begin
  Log(llError, AMessage);
end;

procedure TCustomLogger.Error(const AFormat: string; const AArgs: array of const);
begin
  Log(llError, Format(AFormat, AArgs));
end;

{ TNullLogger }

procedure TNullLogger.DoLog(ALevel: TLogLevel; const ASanitizedMessage: string);
begin
  { Intentionally suppressed }
end;

{ TConsoleLogger }

constructor TConsoleLogger.Create(AMinLevel: TLogLevel);
begin
  inherited Create(AMinLevel);
  FLock := TMemBarrier.Create;
end;

destructor TConsoleLogger.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TConsoleLogger.DoLog(ALevel: TLogLevel; const ASanitizedMessage: string);
var
  LLine: string;
begin
  LLine := Format('[%s] %s', [LevelToText(ALevel), ASanitizedMessage]);
  FLock.Lock;
  try
    if ALevel in [llWarning, llError] then
      Writeln(ErrOutput, LLine)
    else
      Writeln(Output, LLine);
  finally
    FLock.Unlock;
  end;
end;

{ TFileLogger }

class function TFileLogger.ValidateAndNormalizeLogPath(const AFilePath: string): string;
var
  LTrimmed: string;
  C: Char;
begin
  LTrimmed := Trim(AFilePath);
  if LTrimmed = '' then
    raise EConfigError.Create('Log file path cannot be empty', '', 'CLI', 'log-file');

  for C in LTrimmed do
  begin
    if Ord(C) < 32 then
      raise EConfigError.Create('Log file path contains invalid control characters',
        LTrimmed, 'CLI', 'log-file');
  end;

  Result := LTrimmed.Replace('/', TPath.DirectorySeparatorChar).Replace(
    '\', TPath.DirectorySeparatorChar);

  if not TPath.HasValidPathChars(Result, False) then
    raise EConfigError.Create(
      Format('Log file path contains invalid path characters: %s', [Result]),
      Result, 'CLI', 'log-file');
end;

constructor TFileLogger.Create(const AFilePath: string; AMinLevel: TLogLevel; AAppend: Boolean);
var
  LParentDir: string;
begin
  inherited Create(AMinLevel);
  FFilePath := ValidateAndNormalizeLogPath(AFilePath);
  LParentDir := TPath.GetDirectoryName(FFilePath);
  if LParentDir <> '' then
    TDirectory.CreateDirectory(LParentDir);

  FLock := TMemBarrier.Create;
  FEncoding := TUTF8Encoding.Create(False);
  FWriter := TStreamWriter.Create(FFilePath, AAppend, FEncoding);
  FWriter.AutoFlush := True;
end;

destructor TFileLogger.Destroy;
begin
  FreeAndNil(FWriter);
  FreeAndNil(FEncoding);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TFileLogger.DoLog(ALevel: TLogLevel; const ASanitizedMessage: string);
var
  LLine: string;
begin
  LLine := FormatUtcLine(ALevel, ASanitizedMessage);
  FLock.Lock;
  try
    FWriter.WriteLine(LLine);
  finally
    FLock.Unlock;
  end;
end;

{ TCompositeLogger }

constructor TCompositeLogger.Create(AOwnsLoggers: Boolean; AMinLevel: TLogLevel);
begin
  inherited Create(AMinLevel);
  FLoggers := TLoggerList.Create(AOwnsLoggers);
end;

destructor TCompositeLogger.Destroy;
begin
  FreeAndNil(FLoggers);
  inherited Destroy;
end;

function TCompositeLogger.GetCount: Integer;
begin
  Result := FLoggers.Count;
end;

procedure TCompositeLogger.AddLogger(ALogger: TCustomLogger);
begin
  if ALogger = nil then
    raise EArgumentNilException.Create('Child logger cannot be nil');
  FLoggers.Add(ALogger);
end;

procedure TCompositeLogger.DoLog(ALevel: TLogLevel; const ASanitizedMessage: string);
var
  LLogger: TCustomLogger;
begin
  for LLogger in FLoggers do
    LLogger.Log(ALevel, ASanitizedMessage);
end;

end.
