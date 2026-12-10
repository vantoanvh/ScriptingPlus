--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Maintains incremental source-derived imports, definitions, scope state, and code-line metadata.
        Does not own raw document text or generate completion edits.

    Invariants:
        - Unchanged regions retain their cached structure.
        - Scope and definition indexes remain aligned with source line indexes.
        - An index updated through ApplyChange equals the index Build produces from the same text.

    Owned State:
        Owns structure arrays and buffers derived from the associated document text. A fork shares the definition
        and import records with its index until either changes them.

    Design Notes:
        Build and ApplyChange share the per-line readers (depths, declarations, definitions, imports).
        ApplyChange owns the decision about whether imports, definitions, or both
        need refreshing after a single text change.
        An import reads as a definition when its name and expression match one in the definition catalog the
        index was built with; a changed catalog needs a new index.
        Fork copies the buffers, which are small, and shares the definitions and imports, the bulk of the index:
        an index whose records a fork may share replaces a record, list or map rather than changing it, and owns
        them all again once a change has replaced every record.
        The hot loops read and write the per-line buffers in place rather than through the helpers, as they run
        for every line.
]]

const SpliceBuffer = require("./SpliceBuffer")
const Buffer = require("./Buffer")
const Lexer = require("./Lexer")
const Dictionary = require("@Shared/Dictionary")
const NamePolicy = require("@Shared/NamePolicy")
const SettingsDefinitions = require("@Settings/Definitions")

const RootServiceNames = {
	ReplicatedStorage = true,
	ReplicatedFirst = true,
	ServerScriptService = true,
	ServerStorage = true,
	StarterPlayer = true,
	StarterPack = true,
	StarterGui = true,
	Workspace = true,
}

const ImportRanks = {
	["Definitions Early"] = {Service = 1, Definition = 2, Reference = 3, Module = 4},
	["References Early"] = {Service = 1, Reference = 2, Definition = 3, Module = 4},
	["Modules Early"] = {Service = 1, Module = 2, Reference = 3, Definition = 4},
}
const DefaultImportRanks = {Service = 1, Reference = 2, Module = 3, Definition = 4}
-- The global names an import root can name an instance through.
const GlobalRootNames = {"game", "workspace"}

const DoubleQuoteByte = string.byte('"')
const SingleQuoteByte = string.byte("'")
const BacktickByte = string.byte("`")
const EscapeByte = string.byte("\\")
const EqualsByte = string.byte("=")
const TildeByte = string.byte("~")
const LeftBraceByte = string.byte("{")
const RightBraceByte = string.byte("}")
const LeftBracketByte = string.byte("[")
const RightBracketByte = string.byte("]")
const LeftParenthesisByte = string.byte("(")
const RightParenthesisByte = string.byte(")")
const LessThanByte = string.byte("<")
const GreaterThanByte = string.byte(">")
const ColonByte = string.byte(":")

-- Line state flags, carried from one line to the next. Bit 0 is set when the line ends expecting an operand (after an
-- operator, or a keyword such as `return`). The bits above hold a stack of open contexts, two bits a frame with the
-- innermost lowest: a header waiting for the `then` or `do` that opens its block (`if`, `elseif`, `while`, `for`), an
-- if-expression waiting for its `else`, and a block opened inside either (a function literal in a condition), whose
-- `then`, `else` and `end` are its own. A block opened with no context open is not stacked.
const OperandFlag = 1
const HeaderFrame = 1
const ExpressionFrame = 2
const BlockFrame = 3
-- A stack this large holds the most frames kept; deeper frames are dropped.
const FullStack = 4 ^ 14
const SpaceByte = string.byte(" ")
const TabByte = string.byte("\t")
const ReturnByte = string.byte("\r")
-- The characters that leave an operand to follow when they end the code before it.
const OperatorBytes: {[number]: true} = {}

for Index = 1, #"=([{,+-*/%^<>~#." do
	OperatorBytes[string.byte("=([{,+-*/%^<>~#.", Index)] = true
end

-- The characters of names, keywords and numbers.
const WordBytes: {[number]: true} = {}

for Byte = 0, 255 do
	if string.find(string.char(Byte), "[%w_]") then
		WordBytes[Byte] = true
	end
end

-- Keywords after which an operand follows.
const OperandKeywords = {
	["and"] = true,
	["or"] = true,
	["not"] = true,
	["return"] = true,
	["in"] = true,
	["while"] = true,
	["until"] = true,
	["if"] = true,
	["elseif"] = true,
}
-- A whole word of lowercase letters that starts like a keyword the depth scan reads; other words are operands.
const KeywordPattern = "%f[%w_][adefinortuw]%l*%f[^%w_]"
-- Words that continue the expression of the line before when they start a line.
const ContinuationKeywords = {
	["then"] = true,
	["else"] = true,
	["elseif"] = true,
	["and"] = true,
	["or"] = true,
}

-- The sources import records make their names stand for, by declaring line, and every name that has one.
type AliasSources = {
	ByLine: {[number]: {[string]: string}},
	Names: {[string]: true},
}

const NoAliases: {[string]: string} = {}
-- What a statement that declares nothing reads as; shared, so never changed.
const NoDeclarations: {Declaration} = {}

-- Definition templates of the last catalog read; documents share the store's one catalog.
local TemplateCatalog: SettingsDefinitions.Catalog? = nil
local CatalogTemplates: {[string]: DefinitionTemplate} = {}

export type ImportKind = "Service" | "Module" | "Reference" | "Definition"

export type ImportRecord = {
	Kind: ImportKind,
	Name: string,
	Identity: string,
	Source: string,
	Position: vector,
	ScopeEndLine: number,
}

type DefinitionRecord = {
	Name: string,
	Line: number,
	ScopeEndLine: number,
}

type DefinitionTemplate = {
	Identity: string,
	Pattern: string,
}

type Declaration = {
	Name: string,
	Character: number,
	Value: string,
}

type ImportBlock = {
	CodeStartLine: number,
	StartLine: number,
	EndLine: number,
}

type ScopeState = {
	Depths: buffer,
	EndDepths: buffer,
	-- The parser state each line starts and ends in (see the line state flags).
	Flags: buffer,
	FlagsAfter: buffer,
}

export type Index = {
	DefinitionCatalog: SettingsDefinitions.Catalog,
	GetImportBounds: (Index) -> (number, number),
	GetCodeStartLine: (Index) -> number,
	GetStatementEndLine: (Index, {string}, number) -> number,
	ForEachImports: (Index, ImportKind?, (ImportRecord) -> boolean) -> (),
	IsCodeLine: (Index, number) -> boolean,
	IsCodeAt: (Index, number, string) -> boolean,
	GetVisibleImportBySource: (Index, ImportKind, string, number) -> ImportRecord?,
	GetVisibleImportByIdentity: (Index, string, number) -> ImportRecord?,
	HasVisibleImportKind: (Index, ImportKind, number) -> boolean,
	HasVisibleBinding: (Index, string, number) -> boolean,
	GetVisibleBindingLine: (Index, string, number) -> number?,
	GetImportInsertionLine: (Index, ImportKind, string?) -> number,
	ApplyChange: (Index, Buffer.Text, Buffer.Change, number, string) -> (),
	Fork: (Index) -> Index,
}

type IndexData = Index & {
	ImportBlock: ImportBlock,
	Imports: {ImportRecord},
	ImportLines: {[number]: {ImportRecord}},
	ImportsByName: {[string]: {ImportRecord}},
	ImportsByIdentity: {[string]: {ImportRecord}},
	ImportsByKind: {[ImportKind]: {ImportRecord}},
	DefinitionsByName: {[string]: {DefinitionRecord}},
	DefinitionLines: {[number]: {DefinitionRecord}},
	-- Whether DefinitionLines and DefinitionsByName are tables a fork shares; the first change copies them.
	SharesDefinitionMaps: boolean,
	-- Whether the by-name lists and the records may be ones a fork shares: a list is copied before it changes, and
	-- records are replaced rather than changed.
	SharesDefinitionRecords: boolean,
	-- Whether the import records may be ones a fork shares; they are replaced rather than changed. The import
	-- lists and maps are only ever replaced, so they are shared as they are.
	SharesImportRecords: boolean,
	ScopeState: ScopeState,
	ScopeEndLines: buffer,
	LineMeta: Lexer.LineMeta,
}

const function Trim(Text: string): string
	return string.match(Text, "^%s*(.-)%s*$") or ""
end

const function IsBlank(Text: string): boolean
	return string.find(Text, "^%s*$") ~= nil
end

const function CountLines(Text: string): number
	local Count = 1
	local LineEnd = string.find(Text, "\n", 1, true)

	while LineEnd do
		Count += 1
		LineEnd = string.find(Text, "\n", LineEnd + 1, true)
	end

	return Count
end

-- Depths and line state flags are per-line u32 buffers.
const function ReadLineValue(Values: buffer, Line: number): number
	return buffer.readu32(Values, (Line - 1) * 4)
end

const function WriteLineValue(Values: buffer, Line: number, Value: number)
	buffer.writeu32(Values, (Line - 1) * 4, Value)
end

const function ReadScopeEndLine(ScopeEnds: buffer, Line: number): number
	return Line + buffer.readu32(ScopeEnds, (Line - 1) * 4)
end

const function WriteScopeEndLine(ScopeEnds: buffer, Line: number, Value: number)
	buffer.writeu32(ScopeEnds, (Line - 1) * 4, Value - Line)
end

const function WriteLineScope(
	Scope: ScopeState,
	Line: number,
	Depth: number,
	EndDepth: number,
	Flags: number,
	FlagsAfter: number
)
	const Offset = (Line - 1) * 4

	buffer.writeu32(Scope.Depths, Offset, Depth)
	buffer.writeu32(Scope.EndDepths, Offset, EndDepth)
	buffer.writeu32(Scope.Flags, Offset, Flags)
	buffer.writeu32(Scope.FlagsAfter, Offset, FlagsAfter)
end

-- Where the attribute (`@native`, `@[checked]`) that starts Text ends, if one does.
const function FindAttributeEnd(Text: string): number?
	return select(2, string.find(Text, "^%s*@[%a_][%w_]*")) or select(2, string.find(Text, "^%s*@%b[]"))
end

-- Text with its leading function attributes blanked, keeping character positions.
const function BlankAttributes(Text: string): string
	const Finish = if string.find(Text, "@", 1, true) then FindAttributeEnd(Text) else nil

	if not Finish then
		return Text
	end

	return BlankAttributes(`{string.rep(" ", Finish)}{string.sub(Text, Finish + 1)}`)
end

-- The text of a line with comments blanked, strings replaced by a placeholder, and leading attributes blanked.
const function ReadCodeText(Lines: {string}, LineMeta: Lexer.LineMeta, Line: number): string
	if Lexer.IsPlainLine(LineMeta, Line) then
		return BlankAttributes(Lines[Line])
	end

	const StartState, StartLongEquals = Lexer.ReadStartState(LineMeta, Line)

	return BlankAttributes(Lexer.ReadCodeText(Lines[Line], StartState, StartLongEquals))
end

-- The code text of a line, or nil when the line holds no code.
const function ReadCodeLine(Lines: {string}, LineMeta: Lexer.LineMeta, Line: number): string?
	return if Lexer.HasCode(LineMeta, Line) then ReadCodeText(Lines, LineMeta, Line) else nil
end

const function ReadServiceName(Expression: string): string?
	const Method, Argument = string.match(Expression, "^game%s*:%s*(%a+)%s*(.-)$")
	const Called = if Argument and (Method == "GetService" or Method == "FindService")
		then string.match(Argument, "^%(%s*[\"'`]([^\"'`]+)[\"'`]%s*%)$") or string.match(Argument, "^[\"'`]([^\"'`]+)[\"'`]$")
		else nil

	if Called then
		return Called
	end

	-- Indexing the DataModel reaches a service whose name is its class name.
	const Indexed = string.match(Expression, "^game%s*%.%s*([%a_][%w_]*)$")
		or string.match(Expression, "^game%s*%[%s*[\"'`]([^\"'`]+)[\"'`]%s*%]$")

	return if Indexed and RootServiceNames[Indexed] then Indexed else nil
end

-- Whether the Target byte found at Index is the operator being searched for rather than part of another token.
const function IsOperatorAt(Text: string, Index: number, Target: number): boolean
	if Target == EqualsByte then
		const Before = string.byte(Text, Index - 1)

		return Before ~= EqualsByte
			and Before ~= TildeByte
			and Before ~= LessThanByte
			and Before ~= GreaterThanByte
			and string.byte(Text, Index + 1) ~= EqualsByte
	elseif Target == ColonByte then
		return string.byte(Text, Index + 1) == ColonByte and string.find(Text, "%S", Index + 2) ~= nil
	end

	return true
end

-- Returns the first index in StartAt..Limit holding the one-character Target outside quotes and brackets.
-- Targets: "," separates values, "=" assigns, ":" starts a "::" type assertion.
const function FindTopLevel(Text: string, Target: string, StartAt: number, Limit: number, TrackAngles: boolean): number?
	if not string.find(Text, Target, StartAt, true) then
		return nil
	end

	const TargetByte = string.byte(Target)
	local BraceDepth = 0
	local BracketDepth = 0
	local ParenthesisDepth = 0
	local AngleDepth = 0
	local Index = StartAt

	while Index <= Limit do
		const Byte = string.byte(Text, Index)

		if Byte == SingleQuoteByte or Byte == DoubleQuoteByte or Byte == BacktickByte then
			Index += 1

			while Index <= Limit do
				const CurrentByte = string.byte(Text, Index)

				if CurrentByte == EscapeByte then
					Index += 2
				elseif CurrentByte == Byte then
					break
				else
					Index += 1
				end
			end
		elseif Byte == LeftBraceByte then
			BraceDepth += 1
		elseif Byte == RightBraceByte and BraceDepth > 0 then
			BraceDepth -= 1
		elseif Byte == LeftBracketByte then
			BracketDepth += 1
		elseif Byte == RightBracketByte and BracketDepth > 0 then
			BracketDepth -= 1
		elseif Byte == LeftParenthesisByte then
			ParenthesisDepth += 1
		elseif Byte == RightParenthesisByte and ParenthesisDepth > 0 then
			ParenthesisDepth -= 1
		elseif TrackAngles and Byte == LessThanByte then
			AngleDepth += 1
		elseif TrackAngles and Byte == GreaterThanByte and AngleDepth > 0 then
			AngleDepth -= 1
		elseif Byte == TargetByte
			and BraceDepth == 0
			and BracketDepth == 0
			and ParenthesisDepth == 0
			and AngleDepth == 0
			and IsOperatorAt(Text, Index, TargetByte)
		then
			return Index
		end

		Index += 1
	end

	return nil
end

const function StripTypeAssertion(Text: string): string
	const AssertionAt = if string.find(Text, "::", 1, true) then FindTopLevel(Text, ":", 1, #Text - 1, true) else nil

	return Trim(if AssertionAt then string.sub(Text, 1, AssertionAt - 1) else Text)
end

-- Rewrites quoted strings with single quotes and removes whitespace, except one space between two words.
const function CompactSource(Text: string): string
	const Output: {string} = {}
	local Index = 1

	while Index <= #Text do
		const SpecialAt = string.find(Text, "[%s\"'`]", Index)

		if not SpecialAt then
			Output[#Output + 1] = string.sub(Text, Index)

			break
		end

		if SpecialAt > Index then
			Output[#Output + 1] = string.sub(Text, Index, SpecialAt - 1)
		end

		const QuoteByte = string.byte(Text, SpecialAt)

		if QuoteByte == DoubleQuoteByte or QuoteByte == SingleQuoteByte or QuoteByte == BacktickByte then
			local CloseAt = SpecialAt + 1

			while CloseAt <= #Text and string.byte(Text, CloseAt) ~= QuoteByte do
				CloseAt += if string.byte(Text, CloseAt) == EscapeByte then 2 else 1
			end

			Output[#Output + 1] = `'{string.sub(Text, SpecialAt + 1, math.min(CloseAt - 1, #Text))}'`
			Index = CloseAt + 1
		else
			const NextStart = string.find(Text, "%S", SpecialAt) or #Text + 1

			if string.find(Output[#Output] or "", "[%w_]$") and string.find(Text, "^[%w_]", NextStart) then
				Output[#Output + 1] = " "
			end

			Index = NextStart
		end
	end

	return table.concat(Output)
end

-- The canonical child step for Name: `.Name` where that indexes the child, `['Name']` otherwise.
const function WriteChildStep(Name: string): string
	return if NamePolicy.IsDotName(Name) then `.{Name}` else `['{Name}']`
end

const function NormalizeSource(Kind: ImportKind, Source: string): string
	const Trimmed = Trim(Source)

	if Kind == "Service" then
		return ReadServiceName(Trimmed) or Trimmed
	end

	if Kind == "Module" then
		if const Literal = string.match(Trimmed, "^[\"'`](.-)[\"'`]$") then
			return `string:{Literal}`
		end
	end

	local Normalized = if string.find(Trimmed, "[%s\"'`]") then CompactSource(Trimmed) else Trimmed

	Normalized = string.gsub(Normalized, "game:GetService%([\"'`]([^\"'`]+)[\"'`]%)", "game:GetService'%1'")
	Normalized = string.gsub(Normalized, "game:GetService[\"'`]([^\"'`]+)[\"'`]", "game:GetService'%1'")
	Normalized = string.gsub(Normalized, ":WaitForChild%([\"'`]([^\"'`]+)[\"'`]%)", ":WaitForChild'%1'")
	Normalized = string.gsub(Normalized, ":WaitForChild[\"'`]([^\"'`]+)[\"'`]", ":WaitForChild'%1'")
	Normalized = string.gsub(Normalized, ":FindFirstChild%([\"'`]([^\"'`]+)[\"'`]%)", ":FindFirstChild'%1'")
	Normalized = string.gsub(Normalized, ":FindFirstChild[\"'`]([^\"'`]+)[\"'`]", ":FindFirstChild'%1'")
	Normalized = string.gsub(Normalized, "game:FindService%([\"'`]([^\"'`]+)[\"'`]%)", "game:GetService'%1'")
	Normalized = string.gsub(Normalized, "game:FindService[\"'`]([^\"'`]+)[\"'`]", "game:GetService'%1'")
	-- Every child step reads the same whatever the indexing mode writes.
	Normalized = string.gsub(Normalized, ":WaitForChild'([^']*)'", WriteChildStep)
	Normalized = string.gsub(Normalized, ":FindFirstChild'([^']*)'", WriteChildStep)
	Normalized = string.gsub(Normalized, "%[[\"'`]([^\"'`]*)[\"'`]%]", WriteChildStep)

	if string.find(Normalized, "^workspace%f[^%w_]") then
		return `game:GetService'Workspace'{string.sub(Normalized, 10)}`
	end

	if const DotRoot = string.match(Normalized, "^game%.([%a_][%w_]*)") then
		if RootServiceNames[DotRoot] then
			return `game:GetService'{DotRoot}'{string.sub(Normalized, 6 + #DotRoot)}`
		end
	elseif const BracketRoot = string.match(Normalized, "^game%['([^']+)'%]") then
		if RootServiceNames[BracketRoot] then
			return `game:GetService'{BracketRoot}'{string.sub(Normalized, #BracketRoot + 9)}`
		end
	end

	return Normalized
end

-- The line of the declaration of a name that is visible at Line, if any.
const function FindBindingLine(Definitions: {DefinitionRecord}?, Line: number): number?
	local BindingLine: number? = nil

	if Definitions then
		for _, Record in Definitions do
			if Record.Line < Line and Line <= Record.ScopeEndLine and Record.Line > (BindingLine or 0) then
				BindingLine = Record.Line
			end
		end
	end

	return BindingLine
end

-- Resolves a root no declaration binds: `game`, `workspace`, and the service globals name instances.
-- Returns the resolved source and whether its root names an instance.
const function ResolveGlobalRoot(Normalized: string, Root: string, Tail: string): (string, boolean)
	if Root == "game" then
		return Normalized, true
	elseif Root == "workspace" then
		return `game:GetService'Workspace'{Tail}`, true
	elseif RootServiceNames[Root] then
		return `game:GetService'{Root}'{Tail}`, true
	end

	return Normalized, false
end

-- Resolves the root of Source as seen from Line: through the import alias the visible declaration of the root
-- introduces, or, when no declaration binds it, as a global instance root. Returns the resolved source and whether
-- its root names an instance.
const function ResolveSourceAlias(
	Source: string,
	Definitions: {[string]: {DefinitionRecord}},
	Aliases: AliasSources,
	Line: number
): (string, boolean)
	const Normalized = NormalizeSource("Reference", Source)
	const Root, Tail = string.match(Normalized, "^([%a_][%w_]*)(.*)$")

	if not Root or not Tail then
		return Normalized, false
	end

	if const BindingLine = FindBindingLine(Definitions[Root], Line) then
		const LineAliases = Aliases.ByLine[BindingLine]
		const Alias = if LineAliases then LineAliases[Root] else nil

		return if Alias then `{Alias}{Tail}` else Normalized, Alias ~= nil
	end

	return ResolveGlobalRoot(Normalized, Root, Tail)
end

-- Resolves the root of Source through a flat map from names to the sources they stand for, as generated import
-- lines, which all share one scope, use; roots the map lacks resolve as global instance roots.
const function ResolveGeneratedSource(Source: string, Aliases: {[string]: string}): string
	const Normalized = NormalizeSource("Reference", Source)
	const Root, Tail = string.match(Normalized, "^([%a_][%w_]*)(.*)$")

	if not Root or not Tail then
		return Normalized
	elseif const Alias = Aliases[Root] then
		return `{Alias}{Tail}`
	end

	return (ResolveGlobalRoot(Normalized, Root, Tail))
end

const function BuildSourceIdentity(Kind: ImportKind, Source: string): string
	const Resolved = if Kind == "Service" then Source else ResolveGeneratedSource(Source, NoAliases)

	return `{Kind}:{NormalizeSource(Kind, Resolved)}`
end

const function IsGeneratedReferenceSource(Source: string): boolean
	const ServiceName = string.match(Source, "^game:GetService'([^']+)'")

	return ServiceName ~= nil and Dictionary.Services[ServiceName] ~= nil
end

-- The source a later declaration reaches through the record's name, for instance roots only.
-- A definition counts when it is a plain property chain such as `Players.LocalPlayer`.
const function ReadRecordAlias(Record: ImportRecord): string?
	if Record.Kind == "Service" then
		return `game:GetService'{Record.Source}'`
	elseif Record.Kind == "Reference" then
		return Record.Source
	elseif Record.Kind == "Definition"
		and IsGeneratedReferenceSource(Record.Source)
		and string.find(Record.Source, "^game:GetService'[^']+'[%w_%.]*$")
	then
		return Record.Source
	end

	return nil
end

const function NewAliasSources(): AliasSources
	return {ByLine = {}, Names = {}}
end

const function AddRecordAlias(Aliases: AliasSources, Record: ImportRecord)
	if const Alias = ReadRecordAlias(Record) then
		const Line = Record.Position.x
		const LineAliases = Aliases.ByLine[Line]

		if LineAliases then
			LineAliases[Record.Name] = Alias
		else
			Aliases.ByLine[Line] = {[Record.Name] = Alias}
		end

		Aliases.Names[Record.Name] = true
	end
end

const function MatchesDefinition(Template: DefinitionTemplate, Expression: string): boolean
	local Normalized = string.gsub(Expression, "[\"'`]([^\"'`]*)[\"'`]", "'%1'")

	Normalized = string.gsub(Normalized, "%s", "")

	return string.find(Normalized, Template.Pattern) ~= nil
end

-- Each definition name and alias (lowercased) mapped to the pattern its expression is recognized by, with the
-- imports' placeholders standing for any name.
const function ReadTemplates(Catalog: SettingsDefinitions.Catalog): {[string]: DefinitionTemplate}
	if TemplateCatalog == Catalog then
		return CatalogTemplates
	end

	const Templates: {[string]: DefinitionTemplate} = {}

	for _, Definition in Catalog.Usable do
		local Pattern = string.gsub(Definition.Expression, "<%$%d+>", "__SPLUS_DEPENDENCY__")

		Pattern = string.gsub(Pattern, "[\"'`]([^\"'`]*)[\"'`]", "'%1'")
		Pattern = string.gsub(Pattern, "%s", "")
		Pattern = string.gsub(Pattern, "([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
		Pattern = string.gsub(Pattern, "__SPLUS_DEPENDENCY__", "[%%a_][%%w_]*")

		const Template = {
			Identity = Definition.Identity,
			Pattern = `^{Pattern}$`,
		}

		Templates[string.lower(Definition.Name)] = Template

		for _, Alias in Definition.Aliases do
			Templates[string.lower(Alias)] = Template
		end
	end

	TemplateCatalog = Catalog
	CatalogTemplates = Templates

	return Templates
end

-- Returns the newest record that is bound before CursorLine and whose scope still covers it.
const function FindVisibleImport(Records: {ImportRecord}?, CursorLine: number): ImportRecord?
	if not Records then
		return nil
	end

	for Index = #Records, 1, -1 do
		const Record = Records[Index]

		if Record.Position.x < CursorLine and CursorLine <= Record.ScopeEndLine then
			return Record
		end
	end

	return nil
end

-- Returns the line of the nearest declaration of Name visible at CursorLine.
const function GetVisibleBindingLine(self: IndexData, Name: string, CursorLine: number): number?
	const Import = FindVisibleImport(self.ImportsByName[Name], CursorLine)
	const ImportLine = if Import then Import.Position.x else nil
	const DefinitionLine = FindBindingLine(self.DefinitionsByName[Name], CursorLine)

	return if ImportLine and DefinitionLine then math.max(ImportLine, DefinitionLine) else ImportLine or DefinitionLine
end

const function HasVisibleBinding(self: IndexData, Name: string, CursorLine: number): boolean
	return GetVisibleBindingLine(self, Name, CursorLine) ~= nil
end

const function GetVisibleImportByIdentity(self: IndexData, Identity: string, CursorLine: number): ImportRecord?
	return FindVisibleImport(self.ImportsByIdentity[Identity], CursorLine)
end

const function GetVisibleImportBySource(
	self: IndexData,
	Kind: ImportKind,
	Source: string,
	CursorLine: number
): ImportRecord?
	return GetVisibleImportByIdentity(self, BuildSourceIdentity(Kind, Source), CursorLine)
end

const function HasVisibleImportKind(self: IndexData, Kind: ImportKind, CursorLine: number): boolean
	return FindVisibleImport(self.ImportsByKind[Kind], CursorLine) ~= nil
end

const function ForEachImports(self: IndexData, Kind: ImportKind?, Visit: (ImportRecord) -> boolean)
	const Records = if Kind then self.ImportsByKind[Kind] else self.Imports

	if not Records then
		return
	end

	for _, Record in Records do
		if Visit(Record) then
			return
		end
	end
end

const function GetImportBounds(self: IndexData): (number, number)
	return self.ImportBlock.StartLine, self.ImportBlock.EndLine
end

const function GetCodeStartLine(self: IndexData): number
	return self.ImportBlock.CodeStartLine
end

const function IsCodeLine(self: IndexData, Line: number): boolean
	return Lexer.IsCodeStart(self.LineMeta, Line)
end

-- Whether a cursor after Prefix on Line is in code rather than in a comment or string.
const function IsCodeAt(self: IndexData, Line: number, Prefix: string): boolean
	if Line < 1 or Line > self.LineMeta.LineCount then
		return Lexer.IsCodeAfter(Prefix)
	end

	return Lexer.IsCodeAfter(Prefix, Lexer.ReadStartState(self.LineMeta, Line))
end

-- Returns the line a new import of Kind goes on: before the first import ranked after it, else after the block.
const function GetImportInsertionLine(self: IndexData, Kind: ImportKind, Preset: string?): number
	const Ranks: {[string]: number} = if Preset then ImportRanks[Preset] or DefaultImportRanks else DefaultImportRanks
	const Rank = Ranks[Kind]
	const StartLine = self.ImportBlock.StartLine
	const EndLine = self.ImportBlock.EndLine
	local NextLine = StartLine

	for _, Record in self.Imports do
		const Line = Record.Position.x

		if Line < StartLine or Line > EndLine then
			continue
		end

		if Ranks[Record.Kind] > Rank then
			return Line
		end

		NextLine = math.max(NextLine, Line + 1)
	end

	return NextLine
end

-- Whether an operand follows the code from From to To, given whether one follows the word before From: the last
-- token there decides, an operator or an operand keyword such as `return` leaving one to follow.
const function ExpectsOperandAfter(Text: string, From: number, To: number, AfterWord: boolean): boolean
	for Index = To, From, -1 do
		const Byte = string.byte(Text, Index)

		if Byte == SpaceByte or Byte == TabByte or Byte == ReturnByte then
			continue
		elseif not WordBytes[Byte] then
			return OperatorBytes[Byte] == true
		end

		local WordStart = Index

		while WordStart > From and WordBytes[string.byte(Text, WordStart - 1)] do
			WordStart -= 1
		end

		return OperandKeywords[string.sub(Text, WordStart, Index)] == true
	end

	return AfterWord
end

-- Whether a line starts a new statement rather than continuing the expression of the line before.
const function StartsStatement(Text: string): boolean
	const Word = string.match(Text, "^%s*([%a_][%w_]*)")

	return Word ~= nil and not ContinuationKeywords[Word]
end

const function PushFrame(Stack: number, Frame: number): number
	return if Stack < FullStack then Stack * 4 + Frame else Stack
end

-- Drops the if headers and if-expressions open above the innermost block.
const function DropOpenExpressions(Stack: number): number
	local Rest = Stack

	while Rest % 4 == HeaderFrame or Rest % 4 == ExpressionFrame do
		Rest //= 4
	end

	return Rest
end

-- Returns the depth a line starts and ends at, and the line state flags after it. A line starts one level lower when
-- it starts by closing a block; its end depth counts every block it opens and closes.
-- CodeText is nil for lines without code, which keep the running depth and flags.
const function ReadLineDepths(CodeText: string?, Depth: number, Flags: number): (number, number, number)
	if not CodeText then
		return Depth, Depth, Flags
	end

	local Start, Finish = string.find(CodeText, KeywordPattern)

	-- With no context open and no keyword on the line, only the operand flag can change.
	if not Start and Flags <= OperandFlag then
		return Depth, Depth, if ExpectsOperandAfter(CodeText, 1, #CodeText, Flags == OperandFlag) then OperandFlag else 0
	end

	local ExpectsOperand = Flags % 2 == OperandFlag
	local Stack = Flags // 2

	-- A header or if-expression left open ends where a complete line is followed by a new statement.
	if Stack ~= 0 and not ExpectsOperand and StartsStatement(CodeText) then
		Stack = DropOpenExpressions(Stack)
	end

	local StartDepth = Depth
	local Opens = 0
	local Closes = 0
	-- Where the code after the last word read starts.
	local WordEnd = 1

	while Start and Finish do
		const Word = string.sub(CodeText, Start, Finish)
		const Top = Stack % 4
		local Closing = false
		local Operand = OperandKeywords[Word] == true

		if Word == "while" or Word == "for" then
			Stack = PushFrame(Stack, HeaderFrame)
		elseif Word == "if" then
			const IsExpression = ExpectsOperandAfter(CodeText, WordEnd, Start - 1, ExpectsOperand)

			Stack = PushFrame(Stack, if IsExpression then ExpressionFrame else HeaderFrame)
		elseif Word == "then" then
			if Top == ExpressionFrame then
				Operand = true
			elseif Top == HeaderFrame then
				Stack //= 4
				Opens += 1

				if Stack ~= 0 then
					Stack = PushFrame(Stack, BlockFrame)
				end
			end
		elseif Word == "elseif" then
			if Top ~= ExpressionFrame then
				Closing = true
				Stack = PushFrame(if Top == 0 then Stack else Stack // 4, HeaderFrame)
			end
		elseif Word == "else" then
			if Top == ExpressionFrame then
				Stack //= 4
				Operand = true
			else
				Closing = true
				Opens += 1
			end
		elseif Word == "end" or Word == "until" then
			Closing = true
			Stack = DropOpenExpressions(Stack)

			if Stack % 4 == BlockFrame then
				Stack //= 4
			end
		elseif Word == "do" or Word == "function" or Word == "repeat" then
			if Word == "do" and Top == HeaderFrame then
				Stack //= 4
			end

			Opens += 1

			if Stack ~= 0 then
				Stack = PushFrame(Stack, BlockFrame)
			end
		end

		if Closing then
			Closes += 1

			if string.find(CodeText, "%S") == Start then
				StartDepth = math.max(0, Depth - 1)
			end
		end

		ExpectsOperand = Operand
		WordEnd = Finish + 1
		Start, Finish = string.find(CodeText, KeywordPattern, WordEnd)
	end

	ExpectsOperand = ExpectsOperandAfter(CodeText, WordEnd, #CodeText, ExpectsOperand)

	return StartDepth, math.max(0, Depth + Opens - Closes), Stack * 2 + (if ExpectsOperand then OperandFlag else 0)
end

-- Recomputes every scope end from the depths: a line's scope ends above the first later line of a lower depth.
-- Lines whose end is not found yet wait on a stack, their depths rising towards its top. Buffers are read in place
-- here, as this runs for every line of a new document.
const function RefreshScopeEndLines(ScopeEnds: buffer, Depths: buffer, LineCount: number)
	const OpenLines: {number} = {}
	const OpenDepths: {number} = {}
	local OpenCount = 0

	for Line = 1, LineCount do
		const Depth = buffer.readu32(Depths, (Line - 1) * 4)

		while OpenCount > 0 and OpenDepths[OpenCount] > Depth do
			const OpenLine = OpenLines[OpenCount]

			buffer.writeu32(ScopeEnds, (OpenLine - 1) * 4, Line - 1 - OpenLine)
			OpenCount -= 1
		end

		OpenCount += 1
		OpenLines[OpenCount] = Line
		OpenDepths[OpenCount] = Depth
	end

	for Index = 1, OpenCount do
		const OpenLine = OpenLines[Index]

		buffer.writeu32(ScopeEnds, (OpenLine - 1) * 4, LineCount - OpenLine)
	end
end

-- The last line of a scope at Depth that continues at From, jumping over nested scopes whose ends are known.
const function FindScopeEnd(ScopeEnds: buffer, Depths: buffer, LineCount: number, From: number, Depth: number): number
	local NextLine = From

	while NextLine <= LineCount and ReadLineValue(Depths, NextLine) >= Depth do
		NextLine = ReadScopeEndLine(ScopeEnds, NextLine) + 1
	end

	return if NextLine > LineCount then LineCount else NextLine - 1
end

-- Recomputes the scope ends of lines FromLine down to ToLine from their depths.
const function RecomputeScopeEnds(ScopeEnds: buffer, Depths: buffer, LineCount: number, FromLine: number, ToLine: number)
	for Line = FromLine, ToLine, -1 do
		WriteScopeEndLine(ScopeEnds, Line, FindScopeEnd(ScopeEnds, Depths, LineCount, Line + 1, ReadLineValue(Depths, Line)))
	end
end

-- Lines StartLine..EndLine kept their depths relative to each other, so a scope that closes among them keeps its
-- end. A scope that reaches EndLine holds depths at least its own up to it, so its end only depends on its depth.
-- The lines inside a scope that closes among them hold scopes that close there too, so the scan jumps over it.
const function UpdateReachingScopeEnds(ScopeEnds: buffer, Depths: buffer, LineCount: number, StartLine: number, EndLine: number)
	const EndsByDepth: {[number]: number} = {}
	local Line = StartLine

	while Line <= EndLine do
		const Offset = (Line - 1) * 4
		const ScopeEndLine = Line + buffer.readu32(ScopeEnds, Offset)

		if ScopeEndLine < EndLine then
			Line = ScopeEndLine + 1

			continue
		end

		const Depth = buffer.readu32(Depths, Offset)
		local End = EndsByDepth[Depth]

		if not End then
			End = FindScopeEnd(ScopeEnds, Depths, LineCount, EndLine + 1, Depth)
			EndsByDepth[Depth] = End
		end

		buffer.writeu32(ScopeEnds, Offset, End - Line)
		Line += 1
	end
end

-- Updates scope ends after lines FirstLine..SettledLine - 1 were rescanned, except the shifted runs (start and end
-- line pairs, in order) whose depths all moved by one amount; lines from SettledLine on kept their depths. Ends are
-- stored relative to their line, so moved lines keep theirs. Rescanned lines are recomputed; in a shifted run and
-- before the edit, only the lines whose scope reaches past them.
const function UpdateScopeEndLines(
	ScopeEnds: buffer,
	Depths: buffer,
	LineCount: number,
	FirstLine: number,
	SettledLine: number,
	ShiftedRuns: {number}
)
	local Line = SettledLine - 1

	for Index = #ShiftedRuns - 1, 1, -2 do
		const RunStart = ShiftedRuns[Index]
		const RunEnd = ShiftedRuns[Index + 1]

		RecomputeScopeEnds(ScopeEnds, Depths, LineCount, Line, RunEnd + 1)
		UpdateReachingScopeEnds(ScopeEnds, Depths, LineCount, RunStart, RunEnd)
		Line = RunStart - 1
	end

	RecomputeScopeEnds(ScopeEnds, Depths, LineCount, Line, FirstLine)
	UpdateReachingScopeEnds(ScopeEnds, Depths, LineCount, 1, FirstLine - 1)
end

-- Adds Shift to the depths of the lines from Line on, stopping before one where the clamp at zero could apply
-- before or after the shift. Returns the last line shifted, Line - 1 when none was.
const function ShiftDepths(Scope: ScopeState, Line: number, LineCount: number, Shift: number): number
	const Depths = Scope.Depths
	const EndDepths = Scope.EndDepths
	const Lowest = math.max(1, -Shift)

	for Next = Line, LineCount do
		const Depth = ReadLineValue(Depths, Next)
		const EndDepth = ReadLineValue(EndDepths, Next)

		if Depth < Lowest or EndDepth < Lowest then
			return Next - 1
		end

		WriteLineValue(Depths, Next, Depth + Shift)
		WriteLineValue(EndDepths, Next, EndDepth + Shift)
	end

	return LineCount
end

-- Whether code text ends with an operator or a keyword that an operand follows, so the statement continues on the
-- next line. `return` may end its statement with no value; an if-expression's `then` leaves its context open instead.
const function EndsWithOperator(CodeText: string): boolean
	const Trimmed = string.match(CodeText, "^(.-)%s*$") or ""
	const Word = string.match(Trimmed, "[%a_][%w_]*$")

	return string.find(Trimmed, "[%+%-%*/%%^,=~<>#%.:]$") ~= nil
		or (Word ~= nil and Word ~= "return" and (OperandKeywords[Word] or Word == "else"))
end

-- Whether code text starts with a binary operator or member access, continuing the previous line.
const function StartsWithOperator(CodeText: string): boolean
	const Trimmed = string.match(CodeText, "^%s*(.-)$") or ""

	return string.find(Trimmed, "^[%.:%+%-%*/%%^=<>~]") ~= nil
		or string.find(Trimmed, "^and%f[^%w_]") ~= nil
		or string.find(Trimmed, "^or%f[^%w_]") ~= nil
end

-- Returns the last line of the statement starting on Line: brackets are balanced, blocks are closed,
-- no if header or if-expression it opened is left open, no operator joins it to the next line, and the next line
-- starts in code.
const function GetStatementEndLine(self: IndexData, Lines: {string}, Line: number): number
	const Depth = ReadLineValue(self.ScopeState.Depths, Line)
	-- The contexts the statement starts in; one inside a function literal in a condition starts with that open.
	const Contexts = DropOpenExpressions(ReadLineValue(self.ScopeState.Flags, Line) // 2)
	local Balance = 0

	for Current = Line, #Lines - 1 do
		const CodeText = ReadCodeText(Lines, self.LineMeta, Current)

		Balance += select(2, string.gsub(CodeText, "[%(%[{]", "")) - select(2, string.gsub(CodeText, "[%)%]}]", ""))

		if Balance <= 0
			and ReadLineValue(self.ScopeState.EndDepths, Current) <= Depth
			and ReadLineValue(self.ScopeState.FlagsAfter, Current) // 2 <= Contexts
			and Lexer.IsCodeStart(self.LineMeta, Current + 1)
			and not EndsWithOperator(CodeText)
			and not StartsWithOperator(ReadCodeText(Lines, self.LineMeta, Current + 1))
		then
			return Current
		end
	end

	return #Lines
end

const function ReadDefinitionNames(Text: string): {string}?
	const FunctionName = string.match(Text, "^%s*local%s+function%s+([%a_][%w_]*)")
		or string.match(Text, "^%s*const%s+function%s+([%a_][%w_]*)")

	if FunctionName then
		return {FunctionName}
	end

	const Values = string.match(Text, "^%s*local%s+(.+)$") or string.match(Text, "^%s*const%s+(.+)$")

	if not Values or string.find(Values, "^function%f[^%w_]") then
		return nil
	end

	const NamesText = string.match(Values, "^(.-)%s*=") or Values
	const Names: {string} = {}

	for Segment in string.gmatch(NamesText, "[^,]+") do
		if const Name = string.match(Segment, "^%s*([%a_][%w_]*)") then
			Names[#Names + 1] = Name
		end
	end

	return if #Names > 0 then Names else nil
end

-- Returns the const and local bindings that StatementText (comments already removed) declares, with their values.
const function ParseDeclarations(StatementText: string): {Declaration}
	if not string.find(StatementText, "^%s*local%f[^%w_]") and not string.find(StatementText, "^%s*const%f[^%w_]")
		or string.find(StatementText, "^%s*%a+%s+function%f[^%w_]")
	then
		return NoDeclarations
	end

	-- A statement's trailing semicolon is no part of its last value.
	const CleanText = if string.find(StatementText, ";", 1, true) then string.gsub(StatementText, "%s*;%s*$", "") else StatementText
	const Prefix, SimpleName, SimpleValue = string.match(CleanText, "^(%s*%a+%s+)([%a_][%w_]*)%s*=%s*(.*)$")

	if Prefix and SimpleName and SimpleValue then
		return {
			{
				Name = SimpleName,
				Character = #Prefix + 1,
				Value = SimpleValue,
			},
		}
	end

	const NamesStart = string.match(CleanText, "^%s*%a+%s+()")
	const EqualsAt = if NamesStart then FindTopLevel(CleanText, "=", NamesStart, #CleanText, true) else nil

	if not NamesStart or not EqualsAt then
		return NoDeclarations
	end

	const Declarations: {Declaration} = {}
	local Index = NamesStart

	while true do
		const NameStart, NameEnd = string.find(CleanText, "[%a_][%w_]*", Index)

		if not NameStart or not NameEnd or NameStart >= EqualsAt then
			break
		end

		Declarations[#Declarations + 1] = {
			Name = string.sub(CleanText, NameStart, NameEnd),
			Character = NameStart,
			Value = "",
		}

		const CommaAt = FindTopLevel(CleanText, ",", NameEnd + 1, EqualsAt - 1, true)

		if not CommaAt then
			break
		end

		Index = CommaAt + 1
	end

	local ValueStart = EqualsAt + 1

	for _, Declaration in Declarations do
		const CommaAt = FindTopLevel(CleanText, ",", ValueStart, #CleanText, false)

		Declaration.Value = string.sub(CleanText, ValueStart, if CommaAt then CommaAt - 1 else #CleanText)
		ValueStart = if CommaAt then CommaAt + 1 else #CleanText + 1
	end

	return Declarations
end

const function ReadDeclarations(Text: string, LineMeta: Lexer.LineMeta, Line: number): {Declaration}
	if Lexer.IsPlainLine(LineMeta, Line) then
		return ParseDeclarations(Text)
	end

	const StartState, StartLongEquals = Lexer.ReadStartState(LineMeta, Line)

	return ParseDeclarations(Lexer.StripComments(Text, StartState, StartLongEquals))
end

-- Returns the name and type-stripped value of the first declaration in Text.
const function ReadDeclaration(Text: string): (string?, string?)
	const Declaration = ParseDeclarations(Lexer.StripComments(Text, 0, 0))[1]

	if not Declaration then
		return nil, nil
	end

	return Declaration.Name, StripTypeAssertion(Declaration.Value)
end

-- Returns the names a declaration's value reads; strings, member names and type assertions are skipped.
const function ReadValueNames(Text: string): {[string]: boolean}
	const Names: {[string]: boolean} = {}
	const Expression = select(2, ReadDeclaration(Text))

	if not Expression then
		return Names
	end

	local Value = string.gsub(Expression, "\"[^\"]*\"", "")

	Value = string.gsub(Value, "'[^']*'", "")
	Value = string.gsub(Value, "`[^`]*`", "")

	for Start, Name in string.gmatch(Value, "()([%a_][%w_]*)") do
		const Previous = string.sub(Value, Start - 1, Start - 1)

		if Previous ~= "." and Previous ~= ":" then
			Names[Name :: string] = true
		end
	end

	return Names
end

-- Names come from the declarations; functions and names declared without a value come from the code text.
const function ReadLineDefinitions(
	Line: number,
	ScopeEndLine: number,
	CodeText: string,
	Declarations: {Declaration}
): {DefinitionRecord}?
	if #Declarations > 0 then
		const Definitions = table.create(#Declarations) :: {DefinitionRecord}

		for Index, Declaration in Declarations do
			Definitions[Index] = {
				Name = Declaration.Name,
				Line = Line,
				ScopeEndLine = ScopeEndLine,
			}
		end

		return Definitions
	end

	const Names = ReadDefinitionNames(CodeText)

	if not Names then
		return nil
	end

	const Definitions = table.create(#Names) :: {DefinitionRecord}

	for Index, Name in Names do
		Definitions[Index] = {
			Name = Name,
			Line = Line,
			ScopeEndLine = ScopeEndLine,
		}
	end

	return Definitions
end

-- Replaces the definitions on Line, keeping the by-name index in step.
const function SetLineDefinitions(Data: IndexData, Line: number, Definitions: {DefinitionRecord}?)
	const CopyLists = Data.SharesDefinitionRecords

	if const Previous = Data.DefinitionLines[Line] then
		for _, Record in Previous do
			local ByName = Data.DefinitionsByName[Record.Name]

			if ByName then
				if CopyLists then
					ByName = table.clone(ByName)
					Data.DefinitionsByName[Record.Name] = ByName
				end

				const At = table.find(ByName, Record)

				if At then
					table.remove(ByName, At)
				end

				if #ByName == 0 then
					Data.DefinitionsByName[Record.Name] = nil
				end
			end
		end
	end

	Data.DefinitionLines[Line] = Definitions

	if not Definitions then
		return
	end

	for _, Record in Definitions do
		const ByName = Data.DefinitionsByName[Record.Name]

		if ByName and CopyLists then
			const Copy = table.clone(ByName)

			Copy[#Copy + 1] = Record
			Data.DefinitionsByName[Record.Name] = Copy
		elseif ByName then
			ByName[#ByName + 1] = Record
		else
			Data.DefinitionsByName[Record.Name] = {Record}
		end
	end
end

-- Sets each definition's line and scope end from its place in DefinitionLines. Records a fork may share are
-- replaced by new ones, and the by-name index is rebuilt from them.
const function RefreshDefinitionRecords(Data: IndexData)
	const DefinitionLines = Data.DefinitionLines
	const ScopeEndLines = Data.ScopeEndLines
	const CopyRecords = Data.SharesDefinitionRecords

	for DefinitionLine, Records in DefinitionLines do
		const ScopeEndLine = DefinitionLine + buffer.readu32(ScopeEndLines, (DefinitionLine - 1) * 4)

		if CopyRecords then
			const Copies = table.create(#Records) :: {DefinitionRecord}

			for Index, Record in Records do
				Copies[Index] = {
					Name = Record.Name,
					Line = DefinitionLine,
					ScopeEndLine = ScopeEndLine,
				}
			end

			DefinitionLines[DefinitionLine] = Copies
		else
			for _, Record in Records do
				Record.Line = DefinitionLine
				Record.ScopeEndLine = ScopeEndLine
			end
		end
	end

	if not CopyRecords then
		return
	end

	const DefinitionsByName: {[string]: {DefinitionRecord}} = {}

	for _, Records in DefinitionLines do
		for _, Record in Records do
			const ByName = DefinitionsByName[Record.Name]

			if ByName then
				ByName[#ByName + 1] = Record
			else
				DefinitionsByName[Record.Name] = {Record}
			end
		end
	end

	Data.DefinitionsByName = DefinitionsByName
	Data.SharesDefinitionRecords = false
end

const function AppendDefinitions(Target: {DefinitionRecord}, Definitions: {DefinitionRecord}?)
	if Definitions then
		table.move(Definitions, 1, #Definitions, #Target + 1, Target)
	end
end

-- Moves the definition lines after the edited range to their new positions; Record.Line is refreshed by the caller.
const function ShiftDefinitionLines(
	DefinitionLines: {[number]: {DefinitionRecord}},
	FirstLine: number,
	OldEndLine: number,
	LineDelta: number,
	OldLineCount: number,
	InsertedLineCount: number
)
	if LineDelta == 0 then
		return
	end

	const DestinationStart = FirstLine + InsertedLineCount

	table.move(DefinitionLines, OldEndLine + 1, OldLineCount, DestinationStart, DefinitionLines)

	for Line = FirstLine, DestinationStart - 1 do
		DefinitionLines[Line] = nil
	end

	for Line = OldLineCount + LineDelta + 1, OldLineCount do
		DefinitionLines[Line] = nil
	end
end

const function HasImportSyntax(Text: string): boolean
	return string.find(Text, "%f[%w_]const%f[^%w_]") ~= nil
		or string.find(Text, "%f[%w_]local%f[^%w_]") ~= nil
end

const function BuildImportRecord(
	Declaration: Declaration,
	Line: number,
	ScopeEndLine: number,
	Definitions: {[string]: {DefinitionRecord}},
	Templates: {[string]: DefinitionTemplate},
	Aliases: AliasSources
): ImportRecord?
	const Expression = Declaration.Value
	const Root = string.match(Expression, "^%s*([%a_][%w_]*)")
	const Template = Templates[string.lower(Declaration.Name)]
	const MayRootReference = Root ~= nil
		and (Root == "game" or Root == "workspace" or RootServiceNames[Root] ~= nil or Aliases.Names[Root] ~= nil)

	if not Template and Root ~= "require" and not MayRootReference then
		return nil
	end

	const Value = StripTypeAssertion(Expression)
	local Kind: ImportKind
	local Identity: string
	local Source: string

	if const ServiceName = ReadServiceName(Value) then
		Kind = "Service"
		Identity = BuildSourceIdentity("Service", ServiceName)
		Source = ServiceName
	elseif const RequireSource = string.match(Value, "^require%s*%(%s*(.-)%s*%)$") or string.match(Value, "^require%s+(.+)$") then
		const Module = if string.match(RequireSource, "^[\"'`](.-)[\"'`]$")
			then RequireSource
			else ResolveSourceAlias(RequireSource, Definitions, Aliases, Line)

		Kind = "Module"
		Identity = BuildSourceIdentity("Module", Module)
		Source = NormalizeSource("Module", Module)
	elseif Template and MatchesDefinition(Template, Value) then
		Kind = "Definition"
		Identity = `Definition:{Template.Identity}`
		Source = NormalizeSource("Reference", (ResolveSourceAlias(Value, Definitions, Aliases, Line)))
	elseif MayRootReference then
		const Reference, Rooted = ResolveSourceAlias(Value, Definitions, Aliases, Line)

		if not Rooted or not IsGeneratedReferenceSource(Reference) then
			return nil
		end

		Kind = "Reference"
		Identity = BuildSourceIdentity("Reference", Reference)
		Source = NormalizeSource("Reference", Reference)
	else
		return nil
	end

	return {
		Kind = Kind,
		Name = Declaration.Name,
		Identity = Identity,
		Source = Source,
		Position = vector.create(Line, Declaration.Character, 0),
		ScopeEndLine = ScopeEndLine,
	}
end

-- Appends the imports a line declares to Imports and records the aliases they introduce.
const function ReadLineImports(
	Declarations: {Declaration},
	Line: number,
	ScopeEndLine: number,
	Definitions: {[string]: {DefinitionRecord}},
	Templates: {[string]: DefinitionTemplate},
	Aliases: AliasSources,
	Imports: {ImportRecord}
)
	for _, Declaration in Declarations do
		if const Record = BuildImportRecord(Declaration, Line, ScopeEndLine, Definitions, Templates, Aliases) then
			Imports[#Imports + 1] = Record
			AddRecordAlias(Aliases, Record)
		end
	end
end

-- Returns the line where the first statement can be preceded: the first line with code, moved up to a line
-- that starts in code when it starts inside a comment or string; after the last comment when there is no code.
const function ReadCodeStartLine(Lines: {string}, LineMeta: Lexer.LineMeta): number
	local LastCommentLine = 0

	for Line = 1, #Lines do
		if Lexer.HasCode(LineMeta, Line) then
			local StartLine = Line

			while StartLine > 1 and not Lexer.IsCodeStart(LineMeta, StartLine) do
				StartLine -= 1
			end

			return StartLine
		elseif not IsBlank(Lines[Line]) then
			LastCommentLine = Line
		end
	end

	return LastCommentLine + 1
end

-- Block import lines start and end in code at top level and leave no block open.
const function IsBlockImportLine(Data: IndexData, Line: number): boolean
	return Data.ImportLines[Line] ~= nil
		and Lexer.IsCodeStart(Data.LineMeta, Line)
		and Lexer.IsCodeEnd(Data.LineMeta, Line)
		and ReadLineValue(Data.ScopeState.Depths, Line) == 0
		and ReadLineValue(Data.ScopeState.EndDepths, Line) == 0
end

-- The import block starts at the first block import line and extends over following import lines,
-- blank lines and comments. Without imports it is empty and starts where code starts.
const function ReadImportBlock(Data: IndexData, Lines: {string}): ImportBlock
	const CodeStartLine = ReadCodeStartLine(Lines, Data.LineMeta)
	local StartLine = 0

	-- Import lines are sparse; scanning them beats scanning every document line.
	for Line in Data.ImportLines do
		if (StartLine == 0 or Line < StartLine) and IsBlockImportLine(Data, Line) then
			StartLine = Line
		end
	end

	if StartLine == 0 then
		return {
			CodeStartLine = CodeStartLine,
			StartLine = CodeStartLine,
			EndLine = 0,
		}
	end

	local EndLine = StartLine

	for Line = StartLine + 1, #Lines do
		if IsBlockImportLine(Data, Line) or IsBlank(Lines[Line]) or not Lexer.HasCode(Data.LineMeta, Line) then
			EndLine = Line
		else
			break
		end
	end

	return {
		CodeStartLine = CodeStartLine,
		StartLine = StartLine,
		EndLine = EndLine,
	}
end

-- Replaces the import records and every index derived from them, including the import block.
-- Imports must be ordered by line.
const function SetImports(Data: IndexData, Lines: {string}, Imports: {ImportRecord})
	const ImportsByName: {[string]: {ImportRecord}} = {}
	const ImportsByIdentity: {[string]: {ImportRecord}} = {}
	const ImportsByKind = {
		Service = {},
		Module = {},
		Reference = {},
		Definition = {},
	}
	const ImportLines: {[number]: {ImportRecord}} = {}

	for _, Record in Imports do
		const Line = Record.Position.x
		const ByName = ImportsByName[Record.Name]
		const ByIdentity = ImportsByIdentity[Record.Identity]
		const ByLine = ImportLines[Line]

		if ByName then
			ByName[#ByName + 1] = Record
		else
			ImportsByName[Record.Name] = {Record}
		end

		if ByIdentity then
			ByIdentity[#ByIdentity + 1] = Record
		else
			ImportsByIdentity[Record.Identity] = {Record}
		end

		if ByLine then
			ByLine[#ByLine + 1] = Record
		else
			ImportLines[Line] = {Record}
		end

		table.insert(ImportsByKind[Record.Kind], Record)
	end

	Data.Imports = Imports
	Data.ImportLines = ImportLines
	Data.ImportsByName = ImportsByName
	Data.ImportsByIdentity = ImportsByIdentity
	Data.ImportsByKind = ImportsByKind
	Data.ImportBlock = ReadImportBlock(Data, Lines)
end

-- Reads the imports of every line that declares names, threading the aliases earlier imports introduce.
const function ReadImports(Data: IndexData, Lines: {string}): {ImportRecord}
	const Imports: {ImportRecord} = {}
	const Aliases = NewAliasSources()

	for Line = 1, #Lines do
		if Data.DefinitionLines[Line] then
			ReadLineImports(
				ReadDeclarations(Lines[Line], Data.LineMeta, Line),
				Line,
				ReadScopeEndLine(Data.ScopeEndLines, Line),
				Data.DefinitionsByName,
				ReadTemplates(Data.DefinitionCatalog),
				Aliases,
				Imports
			)
		end
	end

	return Imports
end

-- Whether a declaring line after Line mentions Name as an identifier. Only declarations resolve names into imports,
-- so the other lines are skipped; declaring lines are sparse, so their map is walked rather than every line.
const function IsNameReadAfter(Data: IndexData, Lines: {string}, Line: number, Name: string): boolean
	const NamePattern = `%f[%w_]{Name}%f[^%w_]`

	for DeclaringLine in Data.DefinitionLines do
		if DeclaringLine > Line then
			const Source = Lines[DeclaringLine]

			if string.find(Source, Name, 1, true) and string.find(Source, NamePattern) then
				return true
			end
		end
	end

	return false
end

-- Adds what each declaration binds its name to, in line order: the import alias it introduces, or nothing.
const function AddBindings(Bindings: {[string]: string}, Definitions: {DefinitionRecord}, Aliases: AliasSources)
	for _, Record in Definitions do
		const LineAliases = Aliases.ByLine[Record.Line]

		Bindings[Record.Name] = `{Bindings[Record.Name] or ""}{if LineAliases then LineAliases[Record.Name] or "" else ""};`
	end
end

-- The names an import root can resolve through: the global instance roots and the names of alias imports.
const function ReadRootNames(OldImports: {ImportRecord}, NextImports: {ImportRecord}): {[string]: true}
	const Names: {[string]: true} = {}

	for _, Name in GlobalRootNames do
		Names[Name] = true
	end

	for Name in RootServiceNames do
		Names[Name] = true
	end

	for _, Imports in {OldImports, NextImports} do
		for _, Record in Imports do
			if ReadRecordAlias(Record) then
				Names[Record.Name] = true
			end
		end
	end

	return Names
end

-- The root names whose bindings differ between the maps: later lines that use them can resolve differently.
const function ReadChangedNames(RootNames: {[string]: true}, Previous: {[string]: string}, Next: {[string]: string}): {[string]: true}
	const Changed: {[string]: true} = {}

	for Name, Bindings in Previous do
		if RootNames[Name] and Next[Name] ~= Bindings then
			Changed[Name] = true
		end
	end

	for Name in Next do
		if RootNames[Name] and Previous[Name] == nil then
			Changed[Name] = true
		end
	end

	return Changed
end

-- Whether Text mentions any of Names as an identifier.
const function MentionsAny(Text: string, Names: {[string]: true}): boolean
	for Name in Names do
		if string.find(Text, Name, 1, true) and string.find(Text, `%f[%w_]{Name}%f[^%w_]`) then
			return true
		end
	end

	return false
end

-- Adds to Names every name a line aliases differently in its new records, New[NewFirst..], than in its old ones,
-- Old[OldFirst..OldLast].
const function AddChangedAliases(
	Names: {[string]: true},
	Old: {ImportRecord},
	OldFirst: number,
	OldLast: number,
	New: {ImportRecord},
	NewFirst: number
)
	const OldAliases: {[string]: string} = {}

	for Index = OldFirst, OldLast do
		const Record = Old[Index]

		if const Alias = ReadRecordAlias(Record) then
			OldAliases[Record.Name] = Alias
		end
	end

	for Index = NewFirst, #New do
		const Record = New[Index]

		if ReadRecordAlias(Record) ~= OldAliases[Record.Name] then
			Names[Record.Name] = true
		end

		OldAliases[Record.Name] = nil
	end

	for Name in OldAliases do
		Names[Name] = true
	end
end

-- The record moved down by LineDelta lines: a copy when the record may be shared with a fork.
const function MoveImportRecord(Record: ImportRecord, LineDelta: number, Copy: boolean): ImportRecord
	if LineDelta == 0 then
		return Record
	end

	const Moved = if Copy then table.clone(Record) else Record

	Moved.Position = vector.create(Record.Position.x + LineDelta, Record.Position.y, 0)

	return Moved
end

-- Carries the imports after LastLine, Old[AfterIndex..], over to NextImports, renumbered by LineDelta. A later
-- declaring line that mentions a name in ChangedNames is re-read instead, and the names it now aliases differently
-- join them, so the lines that use those are re-read in turn.
const function CarryLaterImports(
	Data: IndexData,
	Lines: {string},
	LastLine: number,
	LineDelta: number,
	Old: {ImportRecord},
	AfterIndex: number,
	ChangedNames: {[string]: true},
	Aliases: AliasSources,
	NextImports: {ImportRecord}
)
	const CopyRecords = Data.SharesImportRecords
	local IsUsedAfter = false

	for Name in ChangedNames do
		IsUsedAfter = IsUsedAfter or IsNameReadAfter(Data, Lines, LastLine, Name)
	end

	if not IsUsedAfter then
		for Index = AfterIndex, #Old do
			NextImports[#NextImports + 1] = MoveImportRecord(Old[Index], LineDelta, CopyRecords)
		end

		return
	end

	local Index = AfterIndex

	for Line = LastLine + 1, #Lines do
		const First = Index

		while Index <= #Old and Old[Index].Position.x == Line - LineDelta do
			Index += 1
		end

		if Data.DefinitionLines[Line] and MentionsAny(Lines[Line], ChangedNames) then
			const NewFirst = #NextImports + 1

			ReadLineImports(
				ReadDeclarations(Lines[Line], Data.LineMeta, Line),
				Line,
				ReadScopeEndLine(Data.ScopeEndLines, Line),
				Data.DefinitionsByName,
				ReadTemplates(Data.DefinitionCatalog),
				Aliases,
				NextImports
			)
			AddChangedAliases(ChangedNames, Old, First, Index - 1, NextImports, NewFirst)
		else
			for Kept = First, Index - 1 do
				const Record = MoveImportRecord(Old[Kept], LineDelta, CopyRecords)

				NextImports[#NextImports + 1] = Record
				AddRecordAlias(Aliases, Record)
			end
		end
	end
end

-- Whether a root name used from FirstLine on has a declaration whose visibility there can follow changed depths:
-- one inside a block that reaches FirstLine, or one at or after FirstLine.
const function HasScopedRootBinding(Data: IndexData, Lines: {string}, FirstLine: number, RootNames: {[string]: true}): boolean
	for Name in RootNames do
		const Definitions = Data.DefinitionsByName[Name]

		if not Definitions then
			continue
		end

		for _, Record in Definitions do
			-- A scope before the range can only change if it reached the range: then it now ends at FirstLine - 1
			-- (the range closed it) or later.
			if Record.Line >= FirstLine
				or ReadLineValue(Data.ScopeState.Depths, Record.Line) > 0 and Record.ScopeEndLine >= FirstLine - 1
			then
				if IsNameReadAfter(Data, Lines, FirstLine - 1, Name) then
					return true
				end

				break
			end
		end
	end

	return false
end

-- Re-reads the imports of FirstLine..LastLine, which replaced the old lines FirstLine..LastLine - LineDelta, and
-- renumbers the imports after them, re-reading the later lines that use a root name the range binds differently.
-- RemovedDefinitions are the declarations the old lines held. Returns false, leaving imports untouched, when
-- changed depths can change which declaration of a root name later lines see. Imports must then be re-read in full.
const function RefreshImports(
	Data: IndexData,
	Lines: {string},
	FirstLine: number,
	LastLine: number,
	LineDelta: number,
	ScopeChanged: boolean,
	DepthsChanged: boolean,
	RemovedDefinitions: {DefinitionRecord}
): boolean
	const OldImports = Data.Imports
	const OldLastLine = LastLine - LineDelta
	const NextImports: {ImportRecord} = {}
	const Aliases = NewAliasSources()
	const PreviousAliases = NewAliasSources()
	local AfterIndex = #OldImports + 1

	for Index, Record in OldImports do
		const Line = Record.Position.x

		if Line < FirstLine then
			NextImports[#NextImports + 1] = Record
			AddRecordAlias(Aliases, Record)
		elseif Line <= OldLastLine then
			AddRecordAlias(PreviousAliases, Record)
		else
			AfterIndex = Index

			break
		end
	end

	const NextDefinitions: {DefinitionRecord} = {}

	for Line = FirstLine, LastLine do
		if const Definitions = Data.DefinitionLines[Line] then
			AppendDefinitions(NextDefinitions, Definitions)
			ReadLineImports(
				ReadDeclarations(Lines[Line], Data.LineMeta, Line),
				Line,
				ReadScopeEndLine(Data.ScopeEndLines, Line),
				Data.DefinitionsByName,
				ReadTemplates(Data.DefinitionCatalog),
				Aliases,
				NextImports
			)
		end
	end

	const PreviousBindings: {[string]: string} = {}
	const NextBindings: {[string]: string} = {}
	const RootNames = ReadRootNames(OldImports, NextImports)

	AddBindings(PreviousBindings, RemovedDefinitions, PreviousAliases)
	AddBindings(NextBindings, NextDefinitions, Aliases)

	if DepthsChanged and HasScopedRootBinding(Data, Lines, FirstLine, RootNames) then
		return false
	end

	CarryLaterImports(
		Data,
		Lines,
		LastLine,
		LineDelta,
		OldImports,
		AfterIndex,
		ReadChangedNames(RootNames, PreviousBindings, NextBindings),
		Aliases,
		NextImports
	)

	if ScopeChanged then
		const CopyRecords = Data.SharesImportRecords

		for Index, Record in NextImports do
			const Updated = if CopyRecords then table.clone(Record) else Record

			Updated.ScopeEndLine = ReadScopeEndLine(Data.ScopeEndLines, Record.Position.x)
			NextImports[Index] = Updated
		end

		-- Every record is now this index's own.
		Data.SharesImportRecords = false
	end

	SetImports(Data, Lines, NextImports)

	return true
end

-- Re-lexes and rescopes the lines a change touched, until their state settles, and re-reads the definitions of
-- the lines whose text or lexer state changed. Returns whether any line moved or changed depth, whether a line past
-- the inserted text changed depth, the last line whose lexer state may have changed, the last line whose
-- definitions were re-read, and the definitions those lines held before, in line order.
const function RefreshLineState(
	Data: IndexData,
	Text: Buffer.Text,
	Change: Buffer.Change,
	OldLineCount: number
): (boolean, boolean, number, number, {DefinitionRecord})
	const Lines = Text.Lines
	const Scope = Data.ScopeState
	const FirstLine = math.max(1, Change.range.start.line)
	const OldEndLine = Change.range["end"].line
	const InsertedLineCount = CountLines(Change.text)
	const LineDelta = #Lines - OldLineCount
	const LineMeta, LexerEndLine = Lexer.Update(Data.LineMeta, Lines, FirstLine, OldEndLine, OldLineCount)

	Data.LineMeta = LineMeta

	if LineDelta ~= 0 then
		const RemoveCount = OldEndLine - FirstLine + 1

		Scope.Depths = SpliceBuffer(Scope.Depths, 4, FirstLine, RemoveCount, InsertedLineCount)
		Scope.EndDepths = SpliceBuffer(Scope.EndDepths, 4, FirstLine, RemoveCount, InsertedLineCount)
		Scope.Flags = SpliceBuffer(Scope.Flags, 4, FirstLine, RemoveCount, InsertedLineCount)
		Scope.FlagsAfter = SpliceBuffer(Scope.FlagsAfter, 4, FirstLine, RemoveCount, InsertedLineCount)
		Data.ScopeEndLines = SpliceBuffer(Data.ScopeEndLines, 4, FirstLine, RemoveCount, InsertedLineCount)
	end

	if Data.SharesDefinitionMaps then
		Data.DefinitionLines = table.clone(Data.DefinitionLines)
		Data.DefinitionsByName = table.clone(Data.DefinitionsByName)
		Data.SharesDefinitionMaps = false
	end

	const RemovedDefinitions: {DefinitionRecord} = {}

	for Line = FirstLine, OldEndLine do
		AppendDefinitions(RemovedDefinitions, Data.DefinitionLines[Line])
		SetLineDefinitions(Data, Line, nil)
	end

	ShiftDefinitionLines(Data.DefinitionLines, FirstLine, OldEndLine, LineDelta, OldLineCount, InsertedLineCount)

	const AffectedEndLine = math.max(FirstLine + InsertedLineCount - 1, LexerEndLine)
	local Depth = if FirstLine > 1 then ReadLineValue(Scope.EndDepths, FirstLine - 1) else 0
	local LineFlags = if FirstLine > 1 then ReadLineValue(Scope.FlagsAfter, FirstLine - 1) else 0
	local ScopeChanged = LineDelta ~= 0
	local DepthsChanged = false
	-- The cached end depth of the previous line, which is the depth that line handed on before the change.
	local OldDepth = 0
	-- Scope ends from SettledLine on are unchanged: the lines there kept their depths.
	local SettledLine = #Lines + 1
	-- Runs of lines whose depths all moved by one amount, as start and end line pairs.
	const ShiftedRuns: {number} = {}
	local Line = FirstLine

	while Line <= #Lines do
		-- Past the edit a line's text and lexer state are unchanged, so its depths only depend on the depth it
		-- receives, by a fixed offset unless the clamp at zero applies. Its line flags follow the previous
		-- line's as before, so a run of shifted lines keeps them all.
		if Line > AffectedEndLine + 1 and ReadLineValue(Scope.Flags, Line) == LineFlags then
			const Shift = Depth - OldDepth

			if Shift == 0 then
				SettledLine = Line

				break
			end

			const RunEnd = ShiftDepths(Scope, Line, #Lines, Shift)

			if RunEnd >= Line then
				ShiftedRuns[#ShiftedRuns + 1] = Line
				ShiftedRuns[#ShiftedRuns + 1] = RunEnd
				ScopeChanged = true
				DepthsChanged = true
				Depth = ReadLineValue(Scope.EndDepths, RunEnd)
				OldDepth = Depth - Shift
				LineFlags = ReadLineValue(Scope.FlagsAfter, RunEnd)
				Line = RunEnd + 1

				continue
			end
		end

		const CachedDepth = ReadLineValue(Scope.Depths, Line)
		const CachedEndDepth = ReadLineValue(Scope.EndDepths, Line)
		const CodeText = ReadCodeLine(Lines, LineMeta, Line)
		const LineDepth, EndDepth, FlagsAfter = ReadLineDepths(CodeText, Depth, LineFlags)

		if CachedDepth ~= LineDepth then
			ScopeChanged = true
			DepthsChanged = DepthsChanged or Line >= FirstLine + InsertedLineCount
		end

		if Line > AffectedEndLine
			and CachedDepth == LineDepth
			and CachedEndDepth == EndDepth
			and ReadLineValue(Scope.Flags, Line) == LineFlags
			and ReadLineValue(Scope.FlagsAfter, Line) == FlagsAfter
		then
			SettledLine = Line

			break
		end

		WriteLineScope(Scope, Line, LineDepth, EndDepth, LineFlags, FlagsAfter)

		-- Past the edit only depths can differ: the text, and so the definitions, are unchanged.
		if Line <= AffectedEndLine then
			AppendDefinitions(RemovedDefinitions, Data.DefinitionLines[Line])
			SetLineDefinitions(
				Data,
				Line,
				if CodeText
					then ReadLineDefinitions(
						Line,
						ReadScopeEndLine(Data.ScopeEndLines, Line),
						CodeText,
						ReadDeclarations(Lines[Line], LineMeta, Line)
					)
					else nil
			)
		end

		OldDepth = CachedEndDepth
		Depth = EndDepth
		LineFlags = FlagsAfter
		Line += 1
	end

	if ScopeChanged then
		UpdateScopeEndLines(Data.ScopeEndLines, Scope.Depths, #Lines, FirstLine, SettledLine, ShiftedRuns)
		RefreshDefinitionRecords(Data)
	end

	return ScopeChanged, DepthsChanged, LexerEndLine, math.min(AffectedEndLine, #Lines), RemovedDefinitions
end

-- Imports are re-read for the lines the change re-scanned and renumbered after them, or re-read in full when
-- the change altered aliases later lines use. The import block always follows the current first code line.
const function ApplyChange(
	self: IndexData,
	NextText: Buffer.Text,
	Change: Buffer.Change,
	OldLineCount: number,
	OldLineText: string
)
	const ScopeChanged, DepthsChanged, LexerEndLine, RescanEndLine, RemovedDefinitions =
		RefreshLineState(self, NextText, Change, OldLineCount)
	const Lines = NextText.Lines
	const ChangedLine = math.max(1, Change.range.start.line)
	const StaysOnLine = #Lines == OldLineCount
		and ChangedLine == Change.range["end"].line
		and not string.find(Change.text, "\n", 1, true)
		and LexerEndLine <= ChangedLine
		and not ScopeChanged

	if StaysOnLine and not HasImportSyntax(OldLineText) and not HasImportSyntax(Lines[ChangedLine]) then
		self.ImportBlock = ReadImportBlock(self, Lines)
	elseif not RefreshImports(
			self,
			Lines,
			ChangedLine,
			RescanEndLine,
			#Lines - OldLineCount,
			ScopeChanged,
			DepthsChanged,
			RemovedDefinitions
		)
	then
		SetImports(self, Lines, ReadImports(self, Lines))
		self.SharesImportRecords = false
	end
end

-- Copies Value's tables and buffers so that changes to the copy never reach Value; a table reached twice is copied
-- once. Keys are strings and numbers, kept as they are.
const function CopyState(Value: unknown, Copies: {[unknown]: unknown}): unknown
	if type(Value) == "buffer" then
		const Copy = buffer.create(buffer.len(Value))

		buffer.copy(Copy, 0, Value)

		return Copy
	elseif type(Value) ~= "table" then
		return Value
	elseif const Existing = Copies[Value] then
		return Existing
	end

	const Copy = table.clone(Value :: {[unknown]: unknown})

	Copies[Value] = Copy

	for Key, Item in Copy do
		if type(Item) == "table" or type(Item) == "buffer" then
			Copy[Key] = CopyState(Item, Copies)
		end
	end

	return Copy
end

-- An independent copy that changes apply to without touching this index. The definitions, the bulk of the index,
-- are shared until either index changes them; the rest is small and copied now.
const function Fork(self: IndexData): Index
	const Copy = table.clone(self)

	Copy.ScopeState = CopyState(self.ScopeState, {}) :: ScopeState
	Copy.ScopeEndLines = CopyState(self.ScopeEndLines, {}) :: buffer
	Copy.LineMeta = CopyState(self.LineMeta, {}) :: Lexer.LineMeta
	self.SharesDefinitionMaps = true
	self.SharesDefinitionRecords = true
	self.SharesImportRecords = true
	Copy.SharesDefinitionMaps = true
	Copy.SharesDefinitionRecords = true
	Copy.SharesImportRecords = true

	return Copy
end

const function Build(Text: Buffer.Text, DefinitionCatalog: SettingsDefinitions.Catalog): Index
	const Lines = Text.Lines
	const LineMeta = Lexer.Build(Lines)
	const Scope = {
		Depths = buffer.create(#Lines * 4),
		EndDepths = buffer.create(#Lines * 4),
		Flags = buffer.create(#Lines * 4),
		FlagsAfter = buffer.create(#Lines * 4),
	}
	const DeclaringLines: {number} = {}
	const DeclaringTexts: {string} = {}
	local Depth = 0
	local LineFlags = 0

	for Line = 1, #Lines do
		const CodeText = ReadCodeLine(Lines, LineMeta, Line)
		const LineDepth, EndDepth, FlagsAfter = ReadLineDepths(CodeText, Depth, LineFlags)

		WriteLineScope(Scope, Line, LineDepth, EndDepth, LineFlags, FlagsAfter)

		-- Only lines that start with local or const can declare names.
		if CodeText and string.find(CodeText, "^%s*[lc]") then
			table.insert(DeclaringLines, Line)
			table.insert(DeclaringTexts, CodeText)
		end

		Depth = EndDepth
		LineFlags = FlagsAfter
	end

	const ScopeEndLines = buffer.create(#Lines * 4)

	RefreshScopeEndLines(ScopeEndLines, Scope.Depths, #Lines)

	const Data = {
		DefinitionCatalog = DefinitionCatalog,
		ImportBlock = {CodeStartLine = 1, StartLine = 1, EndLine = 0},
		Imports = {},
		ImportLines = {},
		ImportsByName = {},
		ImportsByIdentity = {},
		ImportsByKind = {},
		DefinitionsByName = {},
		DefinitionLines = {},
		SharesDefinitionMaps = false,
		SharesDefinitionRecords = false,
		SharesImportRecords = false,
		ScopeState = Scope,
		ScopeEndLines = ScopeEndLines,
		LineMeta = LineMeta,
		GetImportBounds = GetImportBounds,
		GetCodeStartLine = GetCodeStartLine,
		GetStatementEndLine = GetStatementEndLine,
		ForEachImports = ForEachImports,
		IsCodeLine = IsCodeLine,
		IsCodeAt = IsCodeAt,
		GetVisibleImportBySource = GetVisibleImportBySource,
		GetVisibleImportByIdentity = GetVisibleImportByIdentity,
		HasVisibleImportKind = HasVisibleImportKind,
		HasVisibleBinding = HasVisibleBinding,
		GetVisibleBindingLine = GetVisibleBindingLine,
		GetImportInsertionLine = GetImportInsertionLine,
		ApplyChange = ApplyChange,
		Fork = Fork,
	} :: IndexData
	const Imports: {ImportRecord} = {}
	const Aliases = NewAliasSources()
	const Templates = ReadTemplates(DefinitionCatalog)

	for Index, Line in DeclaringLines do
		const ScopeEndLine = ReadScopeEndLine(ScopeEndLines, Line)
		const Declarations = ReadDeclarations(Lines[Line], LineMeta, Line)

		SetLineDefinitions(Data, Line, ReadLineDefinitions(Line, ScopeEndLine, DeclaringTexts[Index], Declarations))
		ReadLineImports(Declarations, Line, ScopeEndLine, Data.DefinitionsByName, Templates, Aliases, Imports)
	end

	SetImports(Data, Lines, Imports)

	return Data
end

return {
	Build = Build,
	GetSourceIdentity = BuildSourceIdentity,
	ReadDeclaration = ReadDeclaration,
	ReadValueNames = ReadValueNames,
	ResolveSource = ResolveGeneratedSource,
	StripTypeAssertion = StripTypeAssertion,
}
