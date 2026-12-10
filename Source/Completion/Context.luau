--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Derives cursor-local context, provider routing, search text, and safety flags from a request.
        Does not scan documents, index project descendants, or generate edits.

    Invariants:
        - Explicit prefixes determine provider routing.
        - Unsafe or non-code contexts can suppress custom completion before providers run.

    Design Notes:
        Request contains only cursor-local host data. Runtime options are supplied
        separately so providers receive only the option subset they consume.
]]

const DocumentRegistry = require("@Documents/Registry")
const Lexer = require("@Documents/Lexer")
const ConfigAliases = require("@Project/ConfigAliases")
const SettingsStore = require("@Settings/Store")
const SettingsSnapshot = require("@Settings/Snapshot")
const NamePolicy = require("@Shared/NamePolicy")
const ScriptContext = require("@Shared/ScriptContext")

type Position = {
	Line: number,
	Character: number,
}

export type ProviderKind = "Static" | "Service" | "Module" | "Reference" | "Definition"

export type StaticKind = "Directive" | "Lint" | "Attribute"

export type SourceOptions = {
	RequireMode: string,
	RelativeRequireByString: boolean,
	AbsoluteRequireByString: boolean,
	IndexMode: string,
	QuoteType: string,
	ParenthesesEnabled: boolean,
	SpaceInsideCallParens: boolean,
	SpaceInsideIndexBrackets: boolean,
	StarterGuiPlayerGui: boolean,
	ConfigAliasRequires: boolean,
}

-- Keyed by Service, Module, Reference, Definition, ServiceInline, ServiceInlineDeclaration, ReferenceInlineDeclaration.
export type Prefixes = {[string]: string?}

export type ProviderOptions = {
	Prefixes: Prefixes,
	DefinitionEnabled: boolean,
	DefinitionCase: NamePolicy.CaseMode,
	QuickAccessEnabled: boolean,
	ServiceSort: string,
}

export type Options = ProviderOptions & {
	SourceOptions: {
		Client: SourceOptions,
		Server: SourceOptions,
	},
	ServiceEnabled: boolean,
	ModuleEnabled: boolean,
	InstanceEnabled: boolean,
	ModuleTypeAutocomplete: boolean,
}

export type TextRange = {
	start: {
		line: number,
		character: number,
	},
	["end"]: {
		line: number,
		character: number,
	},
}

export type TextEdit = {
	newText: string,
	replace: TextRange,
}

export type ResponseItem = {
	label: string,
	kind: Enum.CompletionItemKind?,
	tags: {Enum.CompletionItemTag}?,
	detail: string?,
	documentation: {value: string}?,
	overloads: number?,
	learnMoreLink: string?,
	codeSample: string?,
	preselect: boolean?,
	textEdit: TextEdit?,
}

export type Request = {
	Position: Position,
	LineText: string,
	ResponseItems: {ResponseItem}?,
}

export type Result = {
	Position: Position,
	LineText: string,
	Word: string,
	SearchText: string,
	SearchKey: string,
	Options: ProviderOptions,
	SourceOptions: SourceOptions,
	RequireAliases: {ConfigAliases.Alias}?,
	ReplaceRange: TextRange?,
	ProviderMask: number,
	IsExplicit: boolean,
	StaticKind: StaticKind?,
	ReplaceLength: number,
	IsTypeContext: boolean,
	IsUnsafeIndexing: boolean,
	IsGeneratedDeclaration: boolean,
	ServiceInline: boolean,
	ServiceInlineDeclaration: boolean,
	ReferenceInlineDeclaration: boolean,
}

const ProviderBits = {
	Static = 1,
	Service = 2,
	Module = 4,
	Reference = 8,
	Definition = 16,
}

-- Explicit routes tie by union; inline routes only replace a strictly shorter match.
const Routes = {
	{Prefix = "Definition", Bit = ProviderBits.Definition, IsInline = false},
	{Prefix = "Reference", Bit = ProviderBits.Reference, IsInline = false},
	{Prefix = "Service", Bit = ProviderBits.Service, IsInline = false},
	{Prefix = "Module", Bit = ProviderBits.Module, IsInline = false},
	{Prefix = "ServiceInline", Bit = ProviderBits.Service, IsInline = true},
	{Prefix = "ServiceInlineDeclaration", Bit = ProviderBits.Service, IsInline = true},
	{Prefix = "ReferenceInlineDeclaration", Bit = ProviderBits.Reference, IsInline = true},
}

const BoundaryBytes = {
	[9] = true, -- \t
	[11] = true, -- \v
	[12] = true, -- \f
	[13] = true, -- \r
	[32] = true, -- space
	[35] = true, -- #
	[37] = true, -- %
	[38] = true, -- &
	[40] = true, -- (
	[41] = true, -- )
	[42] = true, -- *
	[43] = true, -- +
	[44] = true, -- ,
	[45] = true, -- -
	[47] = true, -- /
	[59] = true, -- ;
	[60] = true, -- <
	[61] = true, -- =
	[62] = true, -- >
	[91] = true, -- [
	[93] = true, -- ]
	[94] = true, -- ^
	[123] = true, -- {
	[124] = true, -- |
	[125] = true, -- }
	[126] = true, -- ~
}

const SpaceByte = 32
const TabByte = 9
const DashByte = 45
const DotByte = 46
const ColonByte = 58
const UnderscoreByte = 95
const CloseParenthesisByte = 41
const CloseBracketByte = 93
const CloseBraceByte = 125

const function IsBoundaryByte(Byte: number?): boolean
	return Byte == nil or BoundaryBytes[Byte] == true
end

const function IsMemberReceiverByte(Byte: number?): boolean
	if not Byte then
		return false
	end

	return (Byte >= 48 and Byte <= 57)
		or (Byte >= 65 and Byte <= 90)
		or (Byte >= 97 and Byte <= 122)
		or Byte == UnderscoreByte
		or Byte == CloseParenthesisByte
		or Byte == CloseBracketByte
		or Byte == CloseBraceByte
end

const function ReadWord(Token: string): string
	return string.match(Token, "([%w_]+)$") or ""
end

-- Whether the text before StartIndex, past spaces and tabs, ends in an expression that `:` or `.` at StartIndex would index.
const function HasMemberReceiver(Prefix: string, StartIndex: number): boolean
	local Index = StartIndex - 1

	while Index >= 1 do
		const Byte = string.byte(Prefix, Index)

		if Byte ~= SpaceByte and Byte ~= TabByte then
			return IsMemberReceiverByte(Byte) and not NamePolicy.IsKeyword(ReadWord(string.sub(Prefix, 1, Index)))
		end

		Index -= 1
	end

	return false
end

const function HasTypeParameter(Items: {ResponseItem}?): boolean
	if not Items then
		return false
	end

	for _, Item in Items do
		if Item.kind == Enum.CompletionItemKind.TypeParameter then
			return true
		end
	end

	return false
end

const function HasTypeSyntax(Prefix: string): boolean
	return string.find(Prefix, "^%s*type%s+[%a_][%w_]*.-=") ~= nil
		or string.find(Prefix, "^%s*export%s+type%s+[%a_][%w_]*.-=") ~= nil
		or string.find(Prefix, "::", 1, true) ~= nil
		or string.find(Prefix, "^%s*local%s+.-:") ~= nil
		or string.find(Prefix, "^%s*const%s+.-:") ~= nil
		or (string.find(Prefix, "^%s*function%f[^%w_]") ~= nil and string.find(Prefix, ":", 1, true) ~= nil)
		or string.find(Prefix, "^%s*[%a_][%w_]*%s*:%s+") ~= nil
end

-- Whether a cursor after Text on Line is in code; Structure-less caches assume the line starts in code.
const function IsCodeAfter(Cache: DocumentRegistry.Cache, Line: number, Text: string): boolean
	return if Cache.Structure then Cache.Structure:IsCodeAt(Line, Text) else Lexer.IsCodeAfter(Text)
end

-- Whether the word ending Prefix is indexed by a `.` or `:` before it, across whitespace and blank lines.
-- The `..` operator is no index, and a type context reads `:` as an annotation.
const function HasUnsafeIndexing(
	Cache: DocumentRegistry.Cache,
	Line: number,
	Prefix: string,
	WordLength: number,
	IsTypeContext: boolean
): boolean
	local Text = string.sub(Prefix, 1, #Prefix - WordLength)
	local TextLine = Line
	local LastIndex = string.find(Text, "%S%s*$")

	while not LastIndex and TextLine > 1 do
		TextLine -= 1
		Text = Cache.Text.Lines[TextLine] or ""
		LastIndex = string.find(Text, "%S%s*$")
	end

	if not LastIndex or (TextLine ~= Line and not IsCodeAfter(Cache, TextLine, string.sub(Text, 1, LastIndex))) then
		return false
	end

	const Byte = string.byte(Text, LastIndex)

	if Byte == ColonByte then
		return not IsTypeContext
	end

	return Byte == DotByte and (LastIndex == 1 or string.byte(Text, LastIndex - 1) ~= DotByte)
end

-- Prefix is the line text before the replaced token.
const function IsGeneratedDeclaration(Prefix: string): boolean
	return not string.find(Prefix, "=", 1, true)
		and (string.find(Prefix, "^%s*local%f[^%w_]") ~= nil or string.find(Prefix, "^%s*const%f[^%w_]") ~= nil)
end

-- Returns the text from the last occurrence of PrefixValue inside the whitespace-free token ending at the cursor.
const function FindPrefixedToken(Prefix: string, PrefixValue: string): string?
	if PrefixValue == "" then
		return nil
	end

	const PrefixValueLength = #PrefixValue
	local TokenStart = #Prefix

	while TokenStart >= 1 do
		const Byte = string.byte(Prefix, TokenStart)

		if Byte == SpaceByte or (Byte >= 9 and Byte <= 13) then
			break
		end

		TokenStart -= 1
	end

	TokenStart += 1

	const FirstPrefixByte = string.byte(PrefixValue, 1)

	for StartIndex = #Prefix - PrefixValueLength + 1, TokenStart, -1 do
		if string.byte(Prefix, StartIndex) ~= FirstPrefixByte
			or string.sub(Prefix, StartIndex, StartIndex + PrefixValueLength - 1) ~= PrefixValue
		then
			continue
		end

		const PreviousByte = if StartIndex > 1 then string.byte(Prefix, StartIndex - 1) else nil
		const FollowsConcatenation = PreviousByte == DotByte and StartIndex > 2 and string.byte(Prefix, StartIndex - 2) == DotByte

		if (IsBoundaryByte(PreviousByte) or FollowsConcatenation)
			and not ((FirstPrefixByte == ColonByte or FirstPrefixByte == DotByte) and HasMemberReceiver(Prefix, StartIndex))
		then
			return string.sub(Prefix, StartIndex)
		end
	end

	return nil
end

-- Returns the winning provider mask, its token and prefix length, and the winning prefix.
const function ReadRoute(Prefixes: Prefixes, Prefix: string): (number, string?, number, string?)
	local Mask = 0
	local Token: string? = nil
	local Length = 0
	local Winner: string? = nil

	for _, Route in Routes do
		const Value = Prefixes[Route.Prefix]

		if not Value or #Value < Length then
			continue
		end

		const Candidate = FindPrefixedToken(Prefix, Value)

		if not Candidate then
			continue
		elseif #Value > Length then
			Mask = Route.Bit
			Token = Candidate
			Length = #Value
			Winner = Route.Prefix
		elseif not Route.IsInline then
			Mask = bit32.bor(Mask, Route.Bit)
			Token = Candidate
		end
	end

	return Mask, Token, Length, Winner
end

const function ReadDefaultProviders(Options: Options, IsTypeContext: boolean): number
	if IsTypeContext then
		return if Options.ModuleEnabled and Options.ModuleTypeAutocomplete then ProviderBits.Module else 0
	end

	local Mask = ProviderBits.Static

	if Options.ServiceEnabled and not Options.Prefixes.Service then
		Mask = bit32.bor(Mask, ProviderBits.Service)
	end

	if Options.ModuleEnabled and not Options.Prefixes.Module then
		Mask = bit32.bor(Mask, ProviderBits.Module)
	end

	if Options.InstanceEnabled and not Options.Prefixes.Reference then
		Mask = bit32.bor(Mask, ProviderBits.Reference)
	end

	if Options.DefinitionEnabled and not Options.Prefixes.Definition then
		Mask = bit32.bor(Mask, ProviderBits.Definition)
	end

	return Mask
end

const function BuildResult(
	Request: Request,
	Options: ProviderOptions,
	SourceOptions: SourceOptions,
	Word: string,
	SearchText: string,
	ReplaceLength: number,
	ProviderMask: number,
	IsExplicit: boolean,
	IsTypeContext: boolean
): Result
	return {
		Position = Request.Position,
		LineText = Request.LineText,
		Word = Word,
		SearchText = SearchText,
		SearchKey = string.lower(SearchText),
		Options = Options,
		SourceOptions = SourceOptions,
		ProviderMask = ProviderMask,
		IsExplicit = IsExplicit,
		ReplaceLength = ReplaceLength,
		IsTypeContext = IsTypeContext,
		IsUnsafeIndexing = false,
		IsGeneratedDeclaration = false,
		ServiceInline = false,
		ServiceInlineDeclaration = false,
		ReferenceInlineDeclaration = false,
	}
end

-- Token is a directive, a nolint argument list, or an attribute that starts the line.
const function BuildStaticResult(
	Token: string,
	Request: Request,
	Options: ProviderOptions,
	SourceOptions: SourceOptions,
	IsTypeContext: boolean
): Result
	local Kind: StaticKind = "Attribute"
	local SearchText = string.sub(Token, 2)

	if string.byte(Token, 1) == DashByte then
		Kind = "Directive"
		SearchText = string.sub(Token, 4)

		if const LintArguments = string.match(Token, "^%-%-!nolint[ \t]+(.*)") then
			Kind = "Lint"
			SearchText = LintArguments
		elseif Token == "--!nolint" then
			Kind = "Lint"
			SearchText = ""
		end
	end

	const Result = BuildResult(
		Request,
		Options,
		SourceOptions,
		ReadWord(Token),
		SearchText,
		#Token,
		ProviderBits.Static,
		true,
		IsTypeContext
	)

	Result.StaticKind = Kind

	return Result
end

const function BuildSourceOptions(Settings: SettingsStore.Store, ScriptKind: ScriptContext.Kind): SourceOptions
	const IsClient = ScriptKind == "Client"

	return {
		RequireMode = SettingsSnapshot.GetString(Settings, if IsClient then "ClientRequires" else "ServerRequires", "Dynamic"),
		RelativeRequireByString = SettingsSnapshot.GetBoolean(Settings, "RelativeRequireByString", true),
		AbsoluteRequireByString = SettingsSnapshot.GetBoolean(Settings, "AbsoluteRequireByString", false),
		IndexMode = SettingsSnapshot.GetString(
			Settings,
			if IsClient then "ClientIndexing" else "ServerIndexing",
			if IsClient then "WaitForChild" else "Direct"
		),
		QuoteType = SettingsSnapshot.GetString(Settings, "QuoteType", "Double"),
		ParenthesesEnabled = SettingsSnapshot.GetBoolean(Settings, "ParenthesesEnabled", true),
		SpaceInsideCallParens = SettingsSnapshot.GetBoolean(Settings, "SpaceInsideCallParens", false),
		SpaceInsideIndexBrackets = SettingsSnapshot.GetBoolean(Settings, "SpaceInsideIndexBrackets", false),
		StarterGuiPlayerGui = IsClient and SettingsSnapshot.GetBoolean(Settings, "StarterGuiPlayerGui", true),
		ConfigAliasRequires = SettingsSnapshot.GetBoolean(Settings, "ConfigAliasRequires", true),
	}
end

const function BuildOptions(Settings: SettingsStore.Store): Options
	return {
		Prefixes = {
			Service = SettingsSnapshot.GetOptionalString(Settings, "ServicePrefix"),
			Module = SettingsSnapshot.GetOptionalString(Settings, "ModuleType"),
			Reference = SettingsSnapshot.GetOptionalString(Settings, "InstancePrefix"),
			Definition = SettingsSnapshot.GetOptionalString(Settings, "DefinitionPrefix"),
			ServiceInline = SettingsSnapshot.GetOptionalString(Settings, "ServiceInlinePrefix"),
			ServiceInlineDeclaration = SettingsSnapshot.GetOptionalString(Settings, "ServiceInlineDeclarationPrefix"),
			ReferenceInlineDeclaration = SettingsSnapshot.GetOptionalString(Settings, "InstanceInlineDeclarationPrefix"),
		},
		SourceOptions = {
			Client = BuildSourceOptions(Settings, "Client"),
			Server = BuildSourceOptions(Settings, "Server"),
		},
		ServiceEnabled = SettingsSnapshot.GetBoolean(Settings, "ServiceEnabled", true),
		ModuleEnabled = SettingsSnapshot.GetBoolean(Settings, "ModuleEnabled", true),
		InstanceEnabled = SettingsSnapshot.GetBoolean(Settings, "InstanceEnabled", true),
		ModuleTypeAutocomplete = SettingsSnapshot.GetBoolean(Settings, "ModuleTypeAutocomplete", true),
		DefinitionEnabled = SettingsSnapshot.GetBoolean(Settings, "DefinitionEnabled", true),
		DefinitionCase = NamePolicy.NormalizeCaseMode(SettingsSnapshot.GetOptionalString(Settings, "DefinitionCase")),
		QuickAccessEnabled = SettingsSnapshot.GetBoolean(Settings, "QuickAccessEnabled", true),
		ServiceSort = SettingsSnapshot.GetOptionalString(Settings, "ServiceSort") or "Descending",
	}
end

const function Build(
	Settings: SettingsStore.Store,
	Cache: DocumentRegistry.Cache,
	Request: Request,
	ProvidedOptions: Options?
): Result?
	if Cache.Text.Size.Oversized then
		return nil
	end

	const Cursor = Request.Position
	const Prefix = string.sub(Request.LineText, 1, Cursor.Character - 1)
	const Options = ProvidedOptions or BuildOptions(Settings)
	const SourceOptions = if ScriptContext.Read(Cache.Script) == "Client"
		then Options.SourceOptions.Client
		else Options.SourceOptions.Server
	const IsTypeContext = HasTypeSyntax(Prefix) and HasTypeParameter(Request.ResponseItems)
	const StaticStart = string.match(Prefix, "^%s*()@") or string.match(Prefix, "^%s*()%-%-!")

	-- A static token starts the line in code; it is a comment itself when it is a directive.
	if not IsCodeAfter(Cache, Cursor.Line, if StaticStart then string.sub(Prefix, 1, StaticStart - 1) else Prefix) then
		return nil
	elseif StaticStart then
		return BuildStaticResult(string.sub(Prefix, StaticStart), Request, Options, SourceOptions, IsTypeContext)
	end

	const RouteMask, Token, TokenPrefixLength, RoutePrefix = ReadRoute(Options.Prefixes, Prefix)
	const IsExplicit = Token ~= nil
	const ProviderMask = if IsExplicit then RouteMask else ReadDefaultProviders(Options, IsTypeContext)

	if ProviderMask == 0 then
		return nil
	end

	const Word = ReadWord(Prefix)
	const ReplaceLength = if Token then #Token else #Word
	const Result = BuildResult(
		Request,
		Options,
		SourceOptions,
		Word,
		if Token then string.sub(Token, TokenPrefixLength + 1) else Word,
		ReplaceLength,
		ProviderMask,
		IsExplicit,
		IsTypeContext
	)

	Result.IsUnsafeIndexing = not IsExplicit and HasUnsafeIndexing(Cache, Cursor.Line, Prefix, #Word, IsTypeContext)
	Result.IsGeneratedDeclaration = IsGeneratedDeclaration(string.sub(Prefix, 1, Cursor.Character - ReplaceLength - 1))
	Result.ServiceInline = RoutePrefix == "ServiceInline"
	Result.ServiceInlineDeclaration = RoutePrefix == "ServiceInlineDeclaration"
	Result.ReferenceInlineDeclaration = RoutePrefix == "ReferenceInlineDeclaration"

	if SourceOptions.ConfigAliasRequires and Cache.Script then
		Result.RequireAliases = ConfigAliases.Read(Cache.Script)
	end

	return Result
end

const function HasProvider(Mask: number, Kind: ProviderKind): boolean
	return bit32.btest(Mask, ProviderBits[Kind])
end

return {
	BuildOptions = BuildOptions,
	BuildSourceOptions = BuildSourceOptions,
	Build = Build,
	HasProvider = HasProvider,
}
