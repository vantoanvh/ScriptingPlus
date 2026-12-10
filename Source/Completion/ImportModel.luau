--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Reads the import block of a document into sections of entries and adds the entries of
        pending import lines, so a renderer can write the block back as a whole.
        Owns how entries compare within a section.

    Invariants:
        - Only exact repeats of an import (same kind, source and name) collapse into one entry.
        - A pending entry never repeats an import the model already holds.
        - A pending line falls in the section the document structure reads it back in.
]]

const Buffer = require("@Documents/Buffer")
const DocumentStructure = require("@Documents/Structure")
const SettingsDefinitions = require("@Settings/Definitions")

export type Kind = "Service" | "Reference" | "Module" | "Definition"

export type Entry = {
	Kind: Kind,
	Name: string,
	Line: string,
	Source: string,
	Group: string?,
	Order: number,
	Identity: string,
	-- Document line of an entry read from the import block; nil for pending entries.
	DocumentLine: number?,
}

export type Model = {
	Services: {Entry},
	References: {Entry},
	Modules: {Entry},
	Definitions: {Entry},
}

-- Modules sort by how they are required before they sort by name; unknown groups come last.
const ModuleGroupRanks = {
	DirectAbsolute = 1,
	DirectRelative = 2,
	StringAbsolute = 3,
	StringRelative = 4,
}

const UnknownModuleRank = 100
const UnknownDefinitionOrder = 1000

const function GetSection(Model: Model, Kind: Kind): {Entry}
	if Kind == "Service" then
		return Model.Services
	elseif Kind == "Reference" then
		return Model.References
	elseif Kind == "Module" then
		return Model.Modules
	end

	return Model.Definitions
end

-- Shorter names first when ascending, longer first when descending, then alphabetical.
const function IsNameBefore(Sort: string, Left: Entry, Right: Entry): boolean
	if Sort == "Ascending" and #Left.Name ~= #Right.Name then
		return #Left.Name < #Right.Name
	elseif Sort == "Descending" and #Left.Name ~= #Right.Name then
		return #Left.Name > #Right.Name
	end

	return Left.Name < Right.Name
end

const function IsModuleBefore(Sort: string, Left: Entry, Right: Entry): boolean
	const LeftRank = if Left.Group then ModuleGroupRanks[Left.Group] or UnknownModuleRank else UnknownModuleRank
	const RightRank = if Right.Group then ModuleGroupRanks[Right.Group] or UnknownModuleRank else UnknownModuleRank

	if LeftRank ~= RightRank then
		return LeftRank < RightRank
	end

	return IsNameBefore(Sort, Left, Right)
end

const function GetServiceName(Source: string): string?
	return string.match(Source, "^game:GetService'([^']+)'$")
end

const function GetModuleGroup(Source: string): string
	if string.sub(Source, 1, 7) == "string:" then
		const Path = string.sub(Source, 8)

		return if string.sub(Path, 1, 1) == "." or string.sub(Path, 1, 5) == "@self" then "StringRelative" else "StringAbsolute"
	end

	return if string.sub(Source, 1, 6) == "script" then "DirectRelative" else "DirectAbsolute"
end

const function GetReferenceGroup(Source: string): string
	const Root = string.match(Source, "^([%a_][%w_]*)")

	if Root == "game" then
		return string.match(Source, "^game%s*:%s*GetService%s*%(%s*[\"'`]([^\"'`]+)[\"'`]")
			or string.match(Source, "^game:GetService'([^']+)'")
			or Root
	elseif Root == "workspace" then
		return "Workspace"
	end

	return Root or Source
end

-- Number of steps in a path: one for the root plus one per `.` or `:`.
const function GetReferenceOrder(Source: string): number
	return 1 + select(2, string.gsub(Source, "[%.:]", ""))
end

-- Name is the local name the definition is imported as, in any case mode.
const function BuildDefinitionEntry(Name: string, Line: string, Source: string, Catalog: SettingsDefinitions.Catalog): Entry
	const Definition = Catalog.ByLocalName[string.lower(Name)]
	const Identity = if Definition then Definition.Identity else Name

	return {
		Kind = "Definition",
		Name = Name,
		Line = Line,
		Source = Source,
		Group = Identity,
		Order = if Definition then Definition.Order else UnknownDefinitionOrder,
		Identity = `Definition:{Identity}`,
	}
end

const function BuildServiceEntry(Name: string, Line: string, ServiceName: string, Identity: string): Entry
	return {
		Kind = "Service",
		Name = Name,
		Line = Line,
		Source = ServiceName,
		Group = ServiceName,
		Order = 0,
		Identity = Identity,
	}
end

const function BuildModuleEntry(Name: string, Line: string, Source: string, Identity: string): Entry
	return {
		Kind = "Module",
		Name = Name,
		Line = Line,
		Source = Source,
		Group = GetModuleGroup(Source),
		Order = 0,
		Identity = Identity,
	}
end

const function BuildReferenceEntry(Name: string, Line: string, Source: string, Expression: string, Identity: string): Entry
	return {
		Kind = "Reference",
		Name = Name,
		Line = Line,
		Source = Source,
		Group = GetReferenceGroup(Expression),
		Order = GetReferenceOrder(Source),
		Identity = Identity,
	}
end

const function BuildRecordEntry(Record: DocumentStructure.ImportRecord, Line: string, Catalog: SettingsDefinitions.Catalog): Entry
	if Record.Kind == "Definition" then
		return BuildDefinitionEntry(Record.Name, Line, Record.Source, Catalog)
	elseif Record.Kind == "Service" then
		return BuildServiceEntry(Record.Name, Line, Record.Source, Record.Identity)
	elseif Record.Kind == "Module" then
		return BuildModuleEntry(Record.Name, Line, Record.Source, Record.Identity)
	end

	const Expression = select(2, DocumentStructure.ReadDeclaration(Line))

	return BuildReferenceEntry(Record.Name, Line, Record.Source, Expression or Record.Source, Record.Identity)
end

-- Reads the import records of the block, ordered by line, into a model.
const function Build(Lines: {string}, Records: {DocumentStructure.ImportRecord}, Catalog: SettingsDefinitions.Catalog): Model
	const Model = {
		Services = {},
		References = {},
		Modules = {},
		Definitions = {},
	}
	const Positions: {[string]: number} = {}

	for _, Record in Records do
		const DocumentLine = Record.Position.x
		const Entry = BuildRecordEntry(Record, Lines[DocumentLine] or "", Catalog)
		const Section = GetSection(Model, Entry.Kind)
		-- Same source under another name is a separate binding the document may read; only exact repeats collapse.
		const Key = `{Entry.Kind}:{Entry.Identity}:{Entry.Name}`
		const Position = Positions[Key]

		Entry.DocumentLine = DocumentLine

		if Position then
			Section[Position] = Entry
		else
			Section[#Section + 1] = Entry
			Positions[Key] = #Section
		end
	end

	return Model
end

-- Whether the document structure reads the declaration on Line as a catalog definition.
const function IsDefinitionLine(Line: string, Catalog: SettingsDefinitions.Catalog): boolean
	local Found = false

	const function Visit(): boolean
		Found = true

		return true
	end

	DocumentStructure.Build(Buffer(Line), Catalog):ForEachImports("Definition", Visit)

	return Found
end

-- Reads one pending line as an entry, with the source later lines may know its name by.
const function BuildPendingEntry(
	Line: string,
	FallbackKind: Kind,
	Aliases: {[string]: string},
	Catalog: SettingsDefinitions.Catalog
): (Entry?, string?)
	const Name, DeclarationExpression = DocumentStructure.ReadDeclaration(Line)
	const RawExpression = if DeclarationExpression then DocumentStructure.StripTypeAssertion(DeclarationExpression) else nil

	if not Name or not RawExpression then
		return nil, nil
	end

	if const ServiceName = GetServiceName(DocumentStructure.ResolveSource(RawExpression, Aliases)) then
		const Identity = DocumentStructure.GetSourceIdentity("Service", ServiceName)

		return BuildServiceEntry(Name, Line, ServiceName, Identity), `game:GetService'{ServiceName}'`
	end

	const RequireSource = string.match(RawExpression, "^require%s*%(%s*(.-)%s*%)$")
		or string.match(RawExpression, "^require%s+(.+)$")

	if RequireSource then
		const Literal = string.match(RequireSource, "^[\"'`](.-)[\"'`]$")
		const Source = if Literal then `string:{Literal}` else DocumentStructure.ResolveSource(RequireSource, Aliases)
		const Identity = DocumentStructure.GetSourceIdentity("Module", if Literal then RequireSource else Source)

		return BuildModuleEntry(Name, Line, Source, Identity), Source
	end

	-- A definition that is an instance root such as `Players.LocalPlayer` is a root for later lines too.
	if Catalog.ByLocalName[string.lower(Name)] and (FallbackKind == "Definition" or IsDefinitionLine(Line, Catalog)) then
		const Source = DocumentStructure.ResolveSource(RawExpression, Aliases)

		return BuildDefinitionEntry(Name, Line, Name, Catalog), if string.find(Source, "^game:GetService'[^']+'[%w_%.]*$") then Source else nil
	end

	const Source = DocumentStructure.ResolveSource(RawExpression, Aliases)

	if string.find(Source, "^[%a_][%w_]*[%.:]") then
		const Identity = DocumentStructure.GetSourceIdentity("Reference", Source)

		return BuildReferenceEntry(Name, Line, Source, RawExpression, Identity), Source
	end

	if FallbackKind == "Definition" then
		return {
			Kind = "Definition",
			Name = Name,
			Line = Line,
			Source = Source,
			Group = Name,
			Order = UnknownDefinitionOrder,
			Identity = `Definition:{Name}`,
		}, nil
	end

	return nil, nil
end

-- The section a pending line goes to; lines that read as no import keep the fallback kind.
const function ReadPendingKind(Line: string, FallbackKind: Kind, Catalog: SettingsDefinitions.Catalog): Kind
	const Entry = BuildPendingEntry(Line, FallbackKind, {}, Catalog)

	return if Entry then Entry.Kind else FallbackKind
end

-- Adds an entry for each line of Text unless the model already holds the same import.
const function AddPending(Model: Model, Text: string, FallbackKind: Kind, Catalog: SettingsDefinitions.Catalog)
	const Aliases: {[string]: string} = {}
	-- A pending line repeats an entry only under the same name: a new name for an existing import is bound because
	-- the existing one cannot be used where it is read (it is shadowed there).
	const Bindings: {[string]: boolean} = {}

	for _, Section in {Model.Services, Model.References, Model.Modules, Model.Definitions} do
		for _, Entry in Section do
			Bindings[`{Entry.Kind}:{Entry.Identity}:{Entry.Name}`] = true

			if Entry.Kind == "Service" then
				Aliases[Entry.Name] = `game:GetService'{Entry.Source}'`
			elseif Entry.Kind == "Reference" then
				Aliases[Entry.Name] = Entry.Source
			end
		end
	end

	for Line in string.gmatch(Text, "[^\n]+") do
		const Entry, AliasSource = BuildPendingEntry(Line, FallbackKind, Aliases, Catalog)

		if not Entry then
			continue
		end

		const Key = `{Entry.Kind}:{Entry.Identity}:{Entry.Name}`

		if not Bindings[Key] then
			const Section = GetSection(Model, Entry.Kind)

			Section[#Section + 1] = Entry
			Bindings[Key] = true
		end

		if AliasSource then
			Aliases[Entry.Name] = AliasSource
		end
	end
end

return {
	AddPending = AddPending,
	Build = Build,
	GetSection = GetSection,
	IsModuleBefore = IsModuleBefore,
	IsNameBefore = IsNameBefore,
	ReadPendingKind = ReadPendingKind,
}
