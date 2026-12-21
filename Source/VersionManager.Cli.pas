unit VersionManager.Cli;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  VersionManager.Types,
  VersionManager.Logging,
  VersionManager.Targets,
  VersionManager.Engine;

const
  /// <summary>Human-readable VersionManager tool version banner.</summary>
  ToolVersionText = 'VersionManager 2.0.0';

type
  /// <summary>Raised when command-line syntax, flags, values, or option combinations are invalid.</summary>
  ECliArgumentError = class(EVersionManagerError)
  public
    /// <summary>Returns ExitCodeCliArgumentError (2).</summary>
    class function GetExitCode: Byte; override;
  end;

  /// <summary>Controls how a registered command-line option consumes and stores values.</summary>
  TOptionValueKind = (ovkFlag, ovkSingleValue, ovkListValue);

  /// <summary>Metadata describing a registered CLI command or subcommand.</summary>
  TCmdCommandDef = class
  private
    FName: string;
    FDescription: string;
    FAliases: TArray<string>;
    FAcceptsOptions: Boolean;
  public
    /// <summary>Creates a command definition with optional aliases.</summary>
    constructor Create(const AName, ADescription: string;
      const AAliases: TArray<string>; AAcceptsOptions: Boolean);
    /// <summary>Returns True if AToken matches the command Name or any alias (case-insensitive).</summary>
    function MatchesToken(const AToken: string): Boolean;
    property Name: string read FName;
    property Description: string read FDescription;
    property Aliases: TArray<string> read FAliases;
    property AcceptsOptions: Boolean read FAcceptsOptions;
  end;

  /// <summary>Owned list of registered command definitions.</summary>
  TCmdCommandDefList = TObjectList<TCmdCommandDef>;

  /// <summary>Metadata describing a registered CLI option/flag.</summary>
  TCmdOptionDef = class
  private
    FName: string;
    FLongFlag: string;
    FShortFlag: string;
    FValueKind: TOptionValueKind;
    FValuePlaceholder: string;
    FDescription: string;
    FAllowedCommands: TArray<string>;
  public
    /// <summary>Creates an option definition with optional short alias and command scope restrictions.</summary>
    constructor Create(const AName, ALongFlag, AShortFlag: string;
      AValueKind: TOptionValueKind; const AValuePlaceholder, ADescription: string;
      const AAllowedCommands: TArray<string>);
    /// <summary>Returns True if AFlag matches LongFlag or ShortFlag (case-insensitive).</summary>
    function MatchesFlag(const AFlag: string): Boolean;
    /// <summary>Returns True if this option is valid for ACommandName (or unrestricted when AllowedCommands is empty).</summary>
    function IsAllowedForCommand(const ACommandName: string): Boolean;
    property Name: string read FName;
    property LongFlag: string read FLongFlag;
    property ShortFlag: string read FShortFlag;
    property ValueKind: TOptionValueKind read FValueKind;
    property ValuePlaceholder: string read FValuePlaceholder;
    property Description: string read FDescription;
    property AllowedCommands: TArray<string> read FAllowedCommands;
  end;

  /// <summary>Owned list of registered option definitions.</summary>
  TCmdOptionDefList = TObjectList<TCmdOptionDef>;

  /// <summary>Owned case-insensitive map storing parsed values keyed by registered option name.</summary>
  TParsedOptionValues = TObjectDictionary<string, TStringList>;

  /// <summary>Immutable-style query result produced by TCmdLineParser.Parse.</summary>
  TParsedCmdLine = class
  private
    FCommandName: string;
    FOptions: TParsedOptionValues;
    FPositionals: TStringList;
    function ContainsIgnoreCase(AList: TStrings; const AValue: string): Boolean;
  public
    /// <summary>Creates an empty parsed command-line result.</summary>
    constructor Create;
    /// <summary>Releases stored option lists and positional arguments.</summary>
    destructor Destroy; override;
    /// <summary>Sets the resolved canonical command name.</summary>
    procedure SetCommandName(const ACommandName: string);
    /// <summary>Records presence of a boolean flag option.</summary>
    procedure AddOptionPresence(const AName: string);
    /// <summary>Appends a parsed value for AName, optionally deduplicating case-insensitively.</summary>
    procedure AddOptionValue(const AName, AValue: string;
      ADeduplicate: Boolean = False);
    /// <summary>Appends a positional argument token.</summary>
    procedure AddPositional(const AValue: string);
    /// <summary>Returns True if option AName was supplied on the command line.</summary>
    function HasOption(const AName: string): Boolean;
    /// <summary>Attempts to retrieve the first value supplied for option AName.</summary>
    function TryGetOptionValue(const AName: string; out AValue: string): Boolean;
    /// <summary>Returns the first value for option AName, or ADefault when absent.</summary>
    function GetOptionValue(const AName: string;
      const ADefault: string = ''): string;
    /// <summary>Returns all values supplied for option AName (empty array when absent).</summary>
    function GetOptionValues(const AName: string): TArray<string>;
    /// <summary>Returns all positional arguments captured during parsing.</summary>
    function GetPositionals: TArray<string>;
    property CommandName: string read FCommandName;
  end;

  /// <summary>Generic schema-driven command-line parser supporting registered commands, options, aliases, and usage generation.</summary>
  TCmdLineParser = class
  private
    FAllowPositionals: Boolean;
    FCommands: TCmdCommandDefList;
    FOptions: TCmdOptionDefList;
    FHelpCommandName: string;
    FHelpFlags: TArray<string>;
    function FindCommand(const AToken: string): TCmdCommandDef;
    function FindOptionByFlag(const AFlag: string): TCmdOptionDef;
    function IsHelpFlag(const AFlag: string): Boolean;
    procedure SplitFlagToken(const AToken: string;
      out AFlagName, AInlineValue: string; out AHasInlineValue: Boolean);
    function ConsumeValue(const AArgs: TArray<string>; var AIndex: Integer;
      const AFlagName, AInlineValue: string; AHasInlineValue: Boolean): string;
    procedure AppendListValues(AParsed: TParsedCmdLine; AOption: TCmdOptionDef;
      const ARawValue, AFlagName: string);
    function FormatOptionLabel(AOption: TCmdOptionDef): string;
  public
    /// <summary>Creates a generic parser; set AAllowPositionals to True to collect non-flag arguments.</summary>
    constructor Create(AAllowPositionals: Boolean = False);
    /// <summary>Releases registered command and option definitions.</summary>
    destructor Destroy; override;
    /// <summary>Registers a command name, description, optional aliases, and whether it accepts options.</summary>
    procedure RegisterCommand(const AName, ADescription: string;
      const AAliases: TArray<string> = nil; AAcceptsOptions: Boolean = True);
    /// <summary>Registers an option/flag with optional short flag, value cardinality, and command scope.</summary>
    procedure RegisterOption(const AName, ALongFlag, AShortFlag: string;
      AValueKind: TOptionValueKind; const AValuePlaceholder, ADescription: string;
      const AAllowedCommands: TArray<string> = nil);
    /// <summary>Configures the default help command name and inline help flags (e.g. --help, -h).</summary>
    procedure SetHelpCommand(const ACommandName: string;
      const AHelpFlags: TArray<string>);
    /// <summary>Parses AArgs against the registered schema and returns a caller-owned TParsedCmdLine.</summary>
    function Parse(const AArgs: TArray<string>): TParsedCmdLine;
    /// <summary>Generates formatted help text from the registered commands and options.</summary>
    function BuildUsageText(const AHeader, AUsageLine, AFooter: string): string;
  end;

  /// <summary>VersionManager-specific CLI schema adapter mapping TParsedCmdLine onto TEngineRequest.</summary>
  TCliArgParser = class
  private
    FParser: TCmdLineParser;
    procedure RegisterSchema;
    function NormalizeCliPath(const ARawValue, AFlagName: string): string;
    procedure CopySanitizedList(const AValues: TArray<string>;
      const AFlagName: string; AOutList: TStrings);
  public
    /// <summary>Creates the parser and registers all VersionManager commands and options.</summary>
    constructor Create;
    /// <summary>Releases the underlying generic TCmdLineParser instance.</summary>
    destructor Destroy; override;
    /// <summary>Parses AArgs and returns a caller-owned TEngineRequest, or sets AShowToolVersion=True for version banner.</summary>
    function Parse(const AArgs: TArray<string>;
      out AShowToolVersion: Boolean): TEngineRequest;
    /// <summary>Builds the command synopsis, options reference, and exit-code table.</summary>
    function BuildUsageText: string;
    /// <summary>Returns the tool version banner text.</summary>
    function BuildVersionBanner: string;
  end;

  /// <summary>Console front-end runner constructing requests/loggers, invoking VersionManager.Engine, and mapping exit codes.</summary>
  TCliApplication = class
  private
    FParser: TCliArgParser;
  protected
    /// <summary>Creates the CLI console logger, optionally wrapped with a file logger in TCompositeLogger.</summary>
    function CreateLogger(ARequest: TEngineRequest): TCustomLogger; virtual;
    /// <summary>Writes informational CLI output to stdout.</summary>
    procedure WriteStdOut(const AText: string); virtual;
    /// <summary>Writes error CLI output to stderr.</summary>
    procedure WriteStdErr(const AText: string); virtual;
  public
    /// <summary>Creates a CLI application runner owning its argument parser.</summary>
    constructor Create;
    /// <summary>Releases internal parser resources.</summary>
    destructor Destroy; override;
    /// <summary>Executes the CLI for AArgs and returns a deterministic process exit code.</summary>
    function Run(const AArgs: TArray<string>): Byte;
  end;

implementation

{ ECliArgumentError }

class function ECliArgumentError.GetExitCode: Byte;
begin
  Result := ExitCodeCliArgumentError;
end;

{ TCmdCommandDef }

constructor TCmdCommandDef.Create(const AName, ADescription: string;
  const AAliases: TArray<string>; AAcceptsOptions: Boolean);
begin
  inherited Create;
  FName := AName.Trim;
  FDescription := ADescription;
  FAliases := Copy(AAliases);
  FAcceptsOptions := AAcceptsOptions;
end;

function TCmdCommandDef.MatchesToken(const AToken: string): Boolean;
var
  LAlias: string;
begin
  if SameText(FName, AToken) then
    Exit(True);

  for LAlias in FAliases do
  begin
    if SameText(LAlias, AToken) then
      Exit(True);
  end;
  Result := False;
end;

{ TCmdOptionDef }

constructor TCmdOptionDef.Create(const AName, ALongFlag, AShortFlag: string;
  AValueKind: TOptionValueKind; const AValuePlaceholder, ADescription: string;
  const AAllowedCommands: TArray<string>);
begin
  inherited Create;
  FName := AName.Trim;
  FLongFlag := ALongFlag.Trim;
  FShortFlag := AShortFlag.Trim;
  FValueKind := AValueKind;
  FValuePlaceholder := AValuePlaceholder;
  FDescription := ADescription;
  FAllowedCommands := Copy(AAllowedCommands);
end;

function TCmdOptionDef.MatchesFlag(const AFlag: string): Boolean;
begin
  if not FLongFlag.IsEmpty and SameText(FLongFlag, AFlag) then
    Exit(True);
  if not FShortFlag.IsEmpty and SameText(FShortFlag, AFlag) then
    Exit(True);
  Result := False;
end;

function TCmdOptionDef.IsAllowedForCommand(const ACommandName: string): Boolean;
var
  LAllowed: string;
begin
  if Length(FAllowedCommands) = 0 then
    Exit(True);

  for LAllowed in FAllowedCommands do
  begin
    if SameText(LAllowed, ACommandName) then
      Exit(True);
  end;
  Result := False;
end;

{ TParsedCmdLine }

constructor TParsedCmdLine.Create;
begin
  inherited Create;
  FOptions := TParsedOptionValues.Create([doOwnsValues], TIStringComparer.Ordinal);
  FPositionals := TStringList.Create;
end;

destructor TParsedCmdLine.Destroy;
begin
  FreeAndNil(FPositionals);
  FreeAndNil(FOptions);
  inherited Destroy;
end;

function TParsedCmdLine.ContainsIgnoreCase(AList: TStrings;
  const AValue: string): Boolean;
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

procedure TParsedCmdLine.SetCommandName(const ACommandName: string);
begin
  FCommandName := ACommandName;
end;

procedure TParsedCmdLine.AddOptionPresence(const AName: string);
var
  LList: TStringList;
begin
  if not FOptions.TryGetValue(AName, LList) then
  begin
    LList := TStringList.Create;
    FOptions.Add(AName, LList);
  end;
end;

procedure TParsedCmdLine.AddOptionValue(const AName, AValue: string;
  ADeduplicate: Boolean);
var
  LList: TStringList;
begin
  if not FOptions.TryGetValue(AName, LList) then
  begin
    LList := TStringList.Create;
    FOptions.Add(AName, LList);
  end;

  if not ADeduplicate or not ContainsIgnoreCase(LList, AValue) then
    LList.Add(AValue);
end;

procedure TParsedCmdLine.AddPositional(const AValue: string);
begin
  FPositionals.Add(AValue);
end;

function TParsedCmdLine.HasOption(const AName: string): Boolean;
begin
  Result := FOptions.ContainsKey(AName);
end;

function TParsedCmdLine.TryGetOptionValue(const AName: string;
  out AValue: string): Boolean;
var
  LList: TStringList;
begin
  AValue := '';
  if FOptions.TryGetValue(AName, LList) and (LList.Count > 0) then
  begin
    AValue := LList[0];
    Exit(True);
  end;
  Result := False;
end;

function TParsedCmdLine.GetOptionValue(const AName, ADefault: string): string;
begin
  if not TryGetOptionValue(AName, Result) then
    Result := ADefault;
end;

function TParsedCmdLine.GetOptionValues(const AName: string): TArray<string>;
var
  LList: TStringList;
begin
  if FOptions.TryGetValue(AName, LList) then
    Result := LList.ToStringArray
  else
    Result := nil;
end;

function TParsedCmdLine.GetPositionals: TArray<string>;
begin
  Result := FPositionals.ToStringArray;
end;

{ TCmdLineParser }

constructor TCmdLineParser.Create(AAllowPositionals: Boolean);
begin
  inherited Create;
  FAllowPositionals := AAllowPositionals;
  FCommands := TCmdCommandDefList.Create(True);
  FOptions := TCmdOptionDefList.Create(True);
end;

destructor TCmdLineParser.Destroy;
begin
  FreeAndNil(FOptions);
  FreeAndNil(FCommands);
  inherited Destroy;
end;

procedure TCmdLineParser.RegisterCommand(const AName, ADescription: string;
  const AAliases: TArray<string>; AAcceptsOptions: Boolean);
begin
  if AName.Trim.IsEmpty then
    raise EArgumentException.Create('Command name cannot be empty');
  FCommands.Add(TCmdCommandDef.Create(AName, ADescription, AAliases,
    AAcceptsOptions));
end;

procedure TCmdLineParser.RegisterOption(const AName, ALongFlag,
  AShortFlag: string; AValueKind: TOptionValueKind;
  const AValuePlaceholder, ADescription: string;
  const AAllowedCommands: TArray<string>);
begin
  if AName.Trim.IsEmpty then
    raise EArgumentException.Create('Option name cannot be empty');
  if ALongFlag.Trim.IsEmpty and AShortFlag.Trim.IsEmpty then
    raise EArgumentException.CreateFmt(
      'Option "%s" must specify at least a long or short flag', [AName]);

  FOptions.Add(TCmdOptionDef.Create(AName, ALongFlag, AShortFlag, AValueKind,
    AValuePlaceholder, ADescription, AAllowedCommands));
end;

procedure TCmdLineParser.SetHelpCommand(const ACommandName: string;
  const AHelpFlags: TArray<string>);
begin
  FHelpCommandName := ACommandName.Trim;
  FHelpFlags := Copy(AHelpFlags);
end;

function TCmdLineParser.FindCommand(const AToken: string): TCmdCommandDef;
var
  LCmd: TCmdCommandDef;
begin
  for LCmd in FCommands do
  begin
    if LCmd.MatchesToken(AToken) then
      Exit(LCmd);
  end;
  Result := nil;
end;

function TCmdLineParser.FindOptionByFlag(const AFlag: string): TCmdOptionDef;
var
  LOpt: TCmdOptionDef;
begin
  for LOpt in FOptions do
  begin
    if LOpt.MatchesFlag(AFlag) then
      Exit(LOpt);
  end;
  Result := nil;
end;

function TCmdLineParser.IsHelpFlag(const AFlag: string): Boolean;
var
  LHelpFlag: string;
begin
  for LHelpFlag in FHelpFlags do
  begin
    if SameText(LHelpFlag, AFlag) then
      Exit(True);
  end;
  Result := False;
end;

procedure TCmdLineParser.SplitFlagToken(const AToken: string;
  out AFlagName, AInlineValue: string; out AHasInlineValue: Boolean);
var
  LEqPos: Integer;
begin
  LEqPos := Pos('=', AToken);
  if LEqPos > 0 then
  begin
    AFlagName := Copy(AToken, 1, LEqPos - 1);
    AInlineValue := Copy(AToken, LEqPos + 1, MaxInt);
    AHasInlineValue := True;
  end
  else
  begin
    AFlagName := AToken;
    AInlineValue := '';
    AHasInlineValue := False;
  end;
end;

function TCmdLineParser.ConsumeValue(const AArgs: TArray<string>;
  var AIndex: Integer; const AFlagName, AInlineValue: string;
  AHasInlineValue: Boolean): string;
begin
  if AHasInlineValue then
    Exit(AInlineValue);

  if AIndex >= High(AArgs) then
    raise ECliArgumentError.CreateFmt('Flag "%s" requires a value', [AFlagName]);

  Inc(AIndex);
  Result := AArgs[AIndex];
end;

procedure TCmdLineParser.AppendListValues(AParsed: TParsedCmdLine;
  AOption: TCmdOptionDef; const ARawValue, AFlagName: string);
var
  LParts: TArray<string>;
  LPart: string;
  LTrimmed: string;
begin
  // Preserve empty segments so trailing or doubled commas (e.g. --target A,) fail explicitly.
  LParts := ARawValue.Split([','], TStringSplitOptions.None);
  if Length(LParts) = 0 then
    raise ECliArgumentError.CreateFmt('Flag "%s" requires at least one value',
      [AFlagName]);

  for LPart in LParts do
  begin
    LTrimmed := LPart.Trim;
    if LTrimmed.IsEmpty then
      raise ECliArgumentError.CreateFmt(
        'Flag "%s" contains an empty list item', [AFlagName]);
    AParsed.AddOptionValue(AOption.Name, LTrimmed, True);
  end;
end;

function TCmdLineParser.Parse(const AArgs: TArray<string>): TParsedCmdLine;
var
  LCommand: TCmdCommandDef;
  LUsedOptions: TList<TCmdOptionDef>;
  LUsedFlags: TStringList;
  I: Integer;
  J: Integer;
  LToken: string;
  LFlagName: string;
  LInlineValue: string;
  LHasInlineValue: Boolean;
  LOption: TCmdOptionDef;
  LValue: string;
  LCommandNames: TArray<string>;
begin
  Result := TParsedCmdLine.Create;
  LUsedOptions := TList<TCmdOptionDef>.Create;
  LUsedFlags := TStringList.Create;
  try
    try
      if Length(AArgs) = 0 then
      begin
        if FHelpCommandName.IsEmpty then
          raise ECliArgumentError.Create('No command specified');
        Result.SetCommandName(FHelpCommandName);
        Exit;
      end;

      LCommand := nil;
      I := 0;
      while I <= High(AArgs) do
      begin
        LToken := AArgs[I];
        SplitFlagToken(LToken, LFlagName, LInlineValue, LHasInlineValue);

        if (not FHelpCommandName.IsEmpty) and IsHelpFlag(LFlagName) then
        begin
          if LHasInlineValue then
            raise ECliArgumentError.CreateFmt(
              'Flag "%s" does not accept a value', [LFlagName]);
          Result.SetCommandName(FHelpCommandName);
          Exit;
        end;

        if LToken.StartsWith('-') then
        begin
          LOption := FindOptionByFlag(LFlagName);
          if not Assigned(LOption) then
          begin
            // Allow flag-style command aliases (e.g. --version) before a command is selected.
            if (not Assigned(LCommand)) and (not LHasInlineValue) then
            begin
              LCommand := FindCommand(LToken.Trim);
              if Assigned(LCommand) then
              begin
                Result.SetCommandName(LCommand.Name);
                Inc(I);
                Continue;
              end;
            end;
            raise ECliArgumentError.CreateFmt('Unknown flag "%s"', [LFlagName]);
          end;

          case LOption.ValueKind of
            ovkFlag:
              begin
                if LHasInlineValue then
                  raise ECliArgumentError.CreateFmt(
                    'Flag "%s" does not accept a value', [LFlagName]);
                if Result.HasOption(LOption.Name) then
                  raise ECliArgumentError.CreateFmt(
                    'Flag "%s" was specified more than once', [LFlagName]);
                Result.AddOptionPresence(LOption.Name);
              end;
            ovkSingleValue:
              begin
                if Result.HasOption(LOption.Name) then
                  raise ECliArgumentError.CreateFmt(
                    'Flag "%s" was specified more than once', [LFlagName]);
                LValue := ConsumeValue(AArgs, I, LFlagName, LInlineValue,
                  LHasInlineValue);
                Result.AddOptionValue(LOption.Name, LValue, False);
              end;
            ovkListValue:
              begin
                LValue := ConsumeValue(AArgs, I, LFlagName, LInlineValue,
                  LHasInlineValue);
                AppendListValues(Result, LOption, LValue, LFlagName);
              end;
          end;

          LUsedOptions.Add(LOption);
          LUsedFlags.Add(LFlagName);
        end
        else if not Assigned(LCommand) then
        begin
          LCommand := FindCommand(LToken.Trim);
          if not Assigned(LCommand) then
            raise ECliArgumentError.CreateFmt('Unknown command "%s"',
              [LToken.Trim]);
          Result.SetCommandName(LCommand.Name);
        end
        else if not LCommand.AcceptsOptions then
          raise ECliArgumentError.CreateFmt(
            'Unexpected argument "%s" after "%s"', [LToken, LCommand.Name])
        else if FAllowPositionals then
          Result.AddPositional(LToken)
        else
          raise ECliArgumentError.CreateFmt(
            'Unexpected positional argument "%s"', [LToken]);

        Inc(I);
      end;

      if not Assigned(LCommand) then
      begin
        if FCommands.Count > 0 then
        begin
          SetLength(LCommandNames, FCommands.Count);
          for J := 0 to FCommands.Count - 1 do
            LCommandNames[J] := FCommands[J].Name;
          raise ECliArgumentError.CreateFmt('Missing command (expected: %s)',
            [string.Join(', ', LCommandNames)]);
        end;
        raise ECliArgumentError.Create('Missing command');
      end;

      // Validate option/command compatibility after all tokens are parsed so flags may precede the command.
      if not LCommand.AcceptsOptions then
      begin
        if LUsedOptions.Count > 0 then
          raise ECliArgumentError.CreateFmt(
            'Flag "%s" is not valid with command "%s"',
            [LUsedFlags[0], LCommand.Name]);
        if Length(Result.GetPositionals) > 0 then
          raise ECliArgumentError.CreateFmt(
            'Unexpected argument "%s" after "%s"',
            [Result.GetPositionals[0], LCommand.Name]);
      end
      else
      begin
        for J := 0 to LUsedOptions.Count - 1 do
        begin
          if not LUsedOptions[J].IsAllowedForCommand(LCommand.Name) then
            raise ECliArgumentError.CreateFmt(
              'Flag "%s" is not valid with command "%s"',
              [LUsedFlags[J], LCommand.Name]);
        end;
      end;
    finally
      LUsedFlags.Free;
      LUsedOptions.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TCmdLineParser.FormatOptionLabel(AOption: TCmdOptionDef): string;
begin
  if not AOption.ShortFlag.IsEmpty and not AOption.LongFlag.IsEmpty then
    Result := AOption.ShortFlag + ', ' + AOption.LongFlag
  else if not AOption.LongFlag.IsEmpty then
    Result := '    ' + AOption.LongFlag
  else
    Result := AOption.ShortFlag;

  if not AOption.ValuePlaceholder.IsEmpty then
    Result := Result + ' ' + AOption.ValuePlaceholder;
end;

function TCmdLineParser.BuildUsageText(const AHeader, AUsageLine,
  AFooter: string): string;
var
  LLines: TStringList;
  LCmd: TCmdCommandDef;
  LOpt: TCmdOptionDef;
  LLabel: string;
  LHelpFlagsText: string;
  LColWidth: Integer;
begin
  LLines := TStringList.Create;
  try
    if not AHeader.IsEmpty then
    begin
      LLines.Add(AHeader);
      LLines.Add('');
    end;

    if not AUsageLine.IsEmpty then
    begin
      LLines.Add('Usage:');
      LLines.Add('  ' + AUsageLine);
      LLines.Add('');
    end;

    if FCommands.Count > 0 then
    begin
      LLines.Add('Commands:');
      for LCmd in FCommands do
        LLines.Add(Format('  %-20s  %s', [LCmd.Name, LCmd.Description]));
      LLines.Add('');
    end;

    if (FOptions.Count > 0) or (Length(FHelpFlags) > 0) then
    begin
      // Expand option label column dynamically so longer typed placeholders stay aligned.
      LColWidth := 28;
      for LOpt in FOptions do
      begin
        LLabel := FormatOptionLabel(LOpt);
        if Length(LLabel) > LColWidth then
          LColWidth := Length(LLabel);
      end;
      if Length(FHelpFlags) > 0 then
      begin
        LHelpFlagsText := string.Join(', ', FHelpFlags);
        if Length(LHelpFlagsText) > LColWidth then
          LColWidth := Length(LHelpFlagsText);
      end
      else
        LHelpFlagsText := '';

      LLines.Add('Options:');
      for LOpt in FOptions do
      begin
        LLabel := FormatOptionLabel(LOpt);
        LLines.Add(Format('  %-*s  %s', [LColWidth, LLabel, LOpt.Description]));
      end;
      if not LHelpFlagsText.IsEmpty then
        LLines.Add(Format('  %-*s  %s', [LColWidth, LHelpFlagsText, 'Show help message']));
    end;

    if not AFooter.IsEmpty then
    begin
      LLines.Add('');
      LLines.Add(AFooter);
    end;

    Result := LLines.Text.TrimRight;
  finally
    LLines.Free;
  end;
end;

{ TCliArgParser }

constructor TCliArgParser.Create;
begin
  inherited Create;
  FParser := TCmdLineParser.Create(False);
  RegisterSchema;
end;

destructor TCliArgParser.Destroy;
begin
  FreeAndNil(FParser);
  inherited Destroy;
end;

procedure TCliArgParser.RegisterSchema;
begin
  FParser.RegisterCommand('generate',
    'Generate version files and target projects/packages');
  FParser.RegisterCommand('bump',
    'Increment version monotonically in version.ini');
  FParser.RegisterCommand('validate',
    'Validate configs, version, templates, and scanning (read-only)');
  FParser.RegisterCommand('help', 'Show this help message',
    ['--help', '-h', '/?'], False);
  FParser.RegisterCommand('version', 'Show tool version banner',
    ['--version'], False);

  FParser.SetHelpCommand('help', ['-h', '--help', '/?']);

  FParser.RegisterOption('workspace', '--workspace', '-w', ovkSingleValue,
    '<dir>', 'Repository root directory (default: current directory)');
  FParser.RegisterOption('config', '--config', '-c', ovkSingleValue,
    '<file>', 'Master INI config file path (default: <workspace>/versionmanager.ini)');
  FParser.RegisterOption('target', '--target', '-t', ovkListValue,
    '<name[,name...]>', 'Target [Target] Name values to include, not paths (comma-separated/repeatable)',
    ['generate', 'validate', 'bump']);
  FParser.RegisterOption('exclude-target', '--exclude-target', '-x',
    ovkListValue, '<name[,name...]>',
    'Target [Target] Name values to exclude (comma-separated/repeatable)',
    ['generate', 'validate', 'bump']);
  FParser.RegisterOption('include', '--include', '-i', ovkListValue,
    '<glob[,glob...]>', 'Extra unit include glob masks (e.g. Source/*.pas; comma-separated/repeatable)',
    ['generate', 'validate', 'bump']);
  FParser.RegisterOption('exclude', '--exclude', '-e', ovkListValue,
    '<glob[,glob...]>', 'Extra unit exclude glob masks (e.g. Source/Design/*.pas; comma-separated/repeatable)',
    ['generate', 'validate', 'bump']);
  FParser.RegisterOption('major', '--major', '', ovkFlag, '',
    'Increment Major version (bump only)', ['bump']);
  FParser.RegisterOption('minor', '--minor', '', ovkFlag, '',
    'Increment Minor version (bump only)', ['bump']);
  FParser.RegisterOption('generate', '--generate', '', ovkFlag, '',
    'Run target generation after bumping (bump only)', ['bump']);
  FParser.RegisterOption('dry-run', '--dry-run', '-n', ovkFlag, '',
    'Preview actions without writing any files', ['generate', 'bump']);
  FParser.RegisterOption('verbose', '--verbose', '-v', ovkFlag, '',
    'Enable debug logging');
  FParser.RegisterOption('quiet', '--quiet', '-q', ovkFlag, '',
    'Show warnings and errors only');
  FParser.RegisterOption('log-file', '--log-file', '-l', ovkSingleValue,
    '<file>', 'Log output file path for UTC ISO-8601 logs');
end;

function TCliArgParser.NormalizeCliPath(const ARawValue,
  AFlagName: string): string;
var
  LTrimmed: string;
begin
  LTrimmed := ARawValue.Trim;
  if LTrimmed.IsEmpty then
    raise ECliArgumentError.CreateFmt(
      'Flag "%s" requires a non-empty path value', [AFlagName]);

  try
    Result := TPathHelper.NormalizeHostPath(LTrimmed, AFlagName);
  except
    on E: EConfigError do
      raise ECliArgumentError.Create(E.Message);
  end;
end;

procedure TCliArgParser.CopySanitizedList(const AValues: TArray<string>;
  const AFlagName: string; AOutList: TStrings);
var
  LValue: string;
  LSanitized: string;
begin
  for LValue in AValues do
  begin
    try
      LSanitized := TSanitizer.SanitizeText(LValue,
        Format('CLI flag %s', [AFlagName]), '', '', AFlagName, False);
    except
      on E: EConfigError do
        raise ECliArgumentError.Create(E.Message);
    end;
    AOutList.Add(LSanitized);
  end;
end;

function TCliArgParser.Parse(const AArgs: TArray<string>;
  out AShowToolVersion: Boolean): TEngineRequest;
var
  LParsed: TParsedCmdLine;
  LHasMajor: Boolean;
  LHasMinor: Boolean;
  LHasGenerate: Boolean;
  LHasFilters: Boolean;
  LValue: string;
begin
  AShowToolVersion := False;
  LParsed := FParser.Parse(AArgs);
  try
    Result := TEngineRequest.Create;
    try
      if SameText(LParsed.CommandName, 'help') then
      begin
        Result.Action := caHelp;
        Exit;
      end;

      if SameText(LParsed.CommandName, 'version') then
      begin
        AShowToolVersion := True;
        Result.Action := caNone;
        Exit;
      end;

      if SameText(LParsed.CommandName, 'generate') then
        Result.Action := caGenerate
      else if SameText(LParsed.CommandName, 'bump') then
        Result.Action := caBump
      else if SameText(LParsed.CommandName, 'validate') then
        Result.Action := caValidate;

      LHasMajor := LParsed.HasOption('major');
      LHasMinor := LParsed.HasOption('minor');
      LHasGenerate := LParsed.HasOption('generate');
      LHasFilters :=
        LParsed.HasOption('target') or
        LParsed.HasOption('exclude-target') or
        LParsed.HasOption('include') or
        LParsed.HasOption('exclude');

      // Cross-option conflict rules remain domain-specific in this adapter.
      if LHasMajor and LHasMinor then
        raise ECliArgumentError.Create(
          'Flags "--major" and "--minor" cannot be combined');

      if LParsed.HasOption('verbose') and LParsed.HasOption('quiet') then
        raise ECliArgumentError.Create(
          'Flags "--verbose" and "--quiet" cannot be combined');

      if (Result.Action = caBump) and not LHasGenerate and LHasFilters then
        raise ECliArgumentError.Create(
          'Target and glob filter flags with "bump" require "--generate"');

      if LHasMajor then
        Result.BumpKind := bkMajor
      else if LHasMinor then
        Result.BumpKind := bkMinor
      else
        Result.BumpKind := bkBuild;

      Result.GenerateAfterBump := LHasGenerate;
      Result.DryRun := LParsed.HasOption('dry-run');
      Result.Verbose := LParsed.HasOption('verbose');
      Result.Quiet := LParsed.HasOption('quiet');

      if LParsed.TryGetOptionValue('workspace', LValue) then
        Result.WorkspaceDir := NormalizeCliPath(LValue, '--workspace')
      else
        Result.WorkspaceDir := GetCurrentDir;

      if LParsed.TryGetOptionValue('config', LValue) then
        Result.ConfigPath := TPathHelper.ResolvePath(Result.WorkspaceDir,
          NormalizeCliPath(LValue, '--config'))
      else
        Result.ConfigPath := TPathHelper.ResolvePath(Result.WorkspaceDir,
          'versionmanager.ini');

      if LParsed.TryGetOptionValue('log-file', LValue) then
        Result.LogFilePath := TPathHelper.ResolvePath(Result.WorkspaceDir,
          NormalizeCliPath(LValue, '--log-file'));

      CopySanitizedList(LParsed.GetOptionValues('target'), '--target',
        Result.Overrides.TargetFilter);
      CopySanitizedList(LParsed.GetOptionValues('exclude-target'),
        '--exclude-target', Result.Overrides.ExcludeTargets);
      CopySanitizedList(LParsed.GetOptionValues('include'), '--include',
        Result.Overrides.IncludeGlobs);
      CopySanitizedList(LParsed.GetOptionValues('exclude'), '--exclude',
        Result.Overrides.ExcludeGlobs);
    except
      Result.Free;
      raise;
    end;
  finally
    LParsed.Free;
  end;
end;

function TCliArgParser.BuildUsageText: string;
const
  CFooter =
    'Examples:' + sLineBreak +
    '  versionmanager generate -w . -c config/versionmanager.ini -t delphi_TaurusAll_groupproj' + sLineBreak +
    '  versionmanager generate -w . -c config/versionmanager.ini -t delphi_dseattle_TaurusAll_groupproj,delphi_drio_TaurusAll_groupproj' + sLineBreak +
    '  versionmanager bump --generate --dry-run -w . -c config/versionmanager.ini' + sLineBreak +
    sLineBreak +
    'Exit Codes:' + sLineBreak +
    '  0  Success' + sLineBreak +
    '  1  Unexpected error' + sLineBreak +
    '  2  CLI argument or usage error' + sLineBreak +
    '  3  Configuration error' + sLineBreak +
    '  4  Version format or overflow error' + sLineBreak +
    '  5  Source scanner error' + sLineBreak +
    '  6  XML or target transformation error';
begin
  Result := FParser.BuildUsageText(ToolVersionText,
    'versionmanager <command> [options]', CFooter);
end;

function TCliArgParser.BuildVersionBanner: string;
begin
  Result := ToolVersionText;
end;

{ TCliApplication }

constructor TCliApplication.Create;
begin
  inherited Create;
  FParser := TCliArgParser.Create;
end;

destructor TCliApplication.Destroy;
begin
  FreeAndNil(FParser);
  inherited Destroy;
end;

function TCliApplication.CreateLogger(ARequest: TEngineRequest): TCustomLogger;
var
  LConsoleLevel: TLogLevel;
  LConsoleLogger: TConsoleLogger;
  LComposite: TCompositeLogger;
  LFileLogger: TFileLogger;
begin
  if ARequest.Verbose then
    LConsoleLevel := llDebug
  else if ARequest.Quiet then
    LConsoleLevel := llWarning
  else
    LConsoleLevel := llInfo;

  LConsoleLogger := TConsoleLogger.Create(LConsoleLevel);
  if ARequest.LogFilePath.IsEmpty then
    Exit(LConsoleLogger);

  LComposite := TCompositeLogger.Create(True, llDebug);
  try
    LComposite.AddLogger(LConsoleLogger);
    // Transfer ownership of LConsoleLogger to LComposite before constructing LFileLogger.
    LConsoleLogger := nil;
    LFileLogger := TFileLogger.Create(ARequest.LogFilePath, llDebug, True);
    LComposite.AddLogger(LFileLogger);
    Result := LComposite;
  except
    LConsoleLogger.Free;
    LComposite.Free;
    raise;
  end;
end;

procedure TCliApplication.WriteStdOut(const AText: string);
begin
  Writeln(Output, AText);
end;

procedure TCliApplication.WriteStdErr(const AText: string);
begin
  Writeln(ErrOutput, AText);
end;

function TCliApplication.Run(const AArgs: TArray<string>): Byte;
var
  LShowVersion: Boolean;
  LRequest: TEngineRequest;
  LLogger: TCustomLogger;
  LRegistry: TTransformerRegistry;
  LEngine: TVersionManagerEngine;
  LResult: TEngineResult;
begin
  try
    LRequest := FParser.Parse(AArgs, LShowVersion);
    try
      if LShowVersion then
      begin
        WriteStdOut(FParser.BuildVersionBanner);
        Exit(ExitCodeSuccess);
      end;

      if LRequest.Action = caHelp then
      begin
        WriteStdOut(FParser.BuildUsageText);
        Exit(ExitCodeSuccess);
      end;

      LLogger := CreateLogger(LRequest);
      LRegistry := TVersionManagerFactory.CreateDefaultRegistry;
      LEngine := TVersionManagerFactory.CreateEngine(LLogger, LRegistry);
      try
        LResult := LEngine.Execute(LRequest);
        try
          Result := Byte(LResult.ExitCode);
        finally
          LResult.Free;
        end;
      finally
        LEngine.Free;
        LRegistry.Free;
        LLogger.Free;
      end;
    finally
      LRequest.Free;
    end;
  except
    on E: ECliArgumentError do
    begin
      WriteStdErr('Error: ' + E.Message);
      WriteStdErr('Run "versionmanager --help" for usage.');
      Result := E.ExitCode;
    end;
    on E: Exception do
    begin
      WriteStdErr('Error: ' + E.Message);
      Result := TVersionManagerEngine.MapExceptionToExitCode(E);
    end;
  end;
end;

end.
