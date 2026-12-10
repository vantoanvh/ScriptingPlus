--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns the definition list autocomplete offers (Camera, Player, Character, ...): normalizes the persisted list,
        seeds it from the built-in definitions while none is saved, writes it back, and indexes it by name, alias and
        identity for the completion engine and document structure.

    Invariants:
        - Names and aliases are identifiers, used once across the whole list (case-insensitively).
        - The list is in Order; a gap in the numbering stands for a blank line between generated imports.
        - An expression reads its imports through <$N> placeholders, N being the import's position.
        - A definition with an empty expression is still being written: it is kept but autocomplete ignores it.
        - So is a definition on an import cycle (it imports itself through other definitions), as reading its source
          would never end. The definitions page reports the cycle; a hand-edited save may contain one too.

    Design Notes:
        The definitions page edits drafts instead: expressions name their imports, and Spaced (a blank line above the
        definition) stands in for gaps in the Order numbering. ToDrafts and FromDrafts convert between the two.
        The built-in definitions are read once, at load; BuiltinDraft hands out copies because callers edit drafts.
]]

const Dictionary = require("@Shared/Dictionary")
const Identifiers = require("@Shared/Identifiers")
const NamePolicy = require("@Shared/NamePolicy")
const Schema = require("./Schema")

export type Import = Dictionary.DefinitionImport

export type Definition = {
	Name: string,
	Detail: string,
	Expression: string,
	Context: Dictionary.DefinitionContext,
	Kind: string?,
	-- What the definition stands for; definitions with one identity are the same instance under other names.
	Identity: string,
	Aliases: {string},
	Order: number,
	Imports: {Import},
	-- The built-in definition this entry started from, so it can be reset to it.
	Builtin: string?,
}

export type Catalog = {
	-- Every definition, unusable ones (empty expression, on an import cycle) included.
	List: {Definition},
	-- The definitions autocomplete uses, in order; the lookups below hold only these.
	Usable: {Definition},
	ByName: {[string]: Definition},
	-- Lowercased names and aliases.
	BySpelling: {[string]: Definition},
	-- Lowercased spellings of every name and alias in every case mode, as imports may be named.
	ByLocalName: {[string]: Definition},
	ByIdentity: {[string]: {Definition}},
}

export type Draft = {
	Name: string,
	Detail: string,
	-- Reads its imports by name.
	Expression: string,
	-- "" for none.
	Kind: string,
	Client: boolean,
	Server: boolean,
	Plugin: boolean,
	Imports: {Import},
	Aliases: {string},
	Builtin: string?,
	-- Set only when it differs from the name; otherwise the identity follows the name, as it does when saved.
	Identity: string?,
	-- A blank line above it in generated imports.
	Spaced: boolean,
}

type Record = {[string]: Schema.Variant}

const CaseModes = {"Automatic", "Pascal", "Camel", "Snake"} :: {NamePolicy.CaseMode}

-- The built-in definitions as a saved list would hold them. Read only reads these records, so they are shared.
const BuiltinRecords: {Record} = {}

for Name, Info in Dictionary.Definitions do
	const Imports: {Schema.Variant} = {}

	for _, Import in Info.Imports do
		table.insert(Imports, {Kind = Import.Kind, Name = Import.Name} :: Record)
	end

	table.insert(BuiltinRecords, {
		Name = Name,
		Detail = Info.Detail,
		Expression = Info.Expression,
		Kind = Info.Kind,
		Identity = Info.Identity,
		Client = Info.Context.Client,
		Server = Info.Context.Server,
		Plugin = Info.Context.Plugin,
		Aliases = (Info.Aliases or {}) :: {Schema.Variant},
		Order = Info.Order,
		Imports = Imports,
		Builtin = Name,
	} :: Record)
end

const function ReadString(Record: Record, Field: string): string?
	const Value = Record[Field]

	return if type(Value) == "string" and Value ~= "" then Value else nil
end

const function ReadImports(Value: Schema.Variant): {Import}
	const Imports: {Import} = {}

	if type(Value) == "table" then
		for _, Raw in Value do
			if type(Raw) ~= "table" then
				continue
			end

			const Kind = Raw.Kind
			const Name = Raw.Name

			if (Kind == "Service" or Kind == "Definition") and type(Name) == "string" and NamePolicy.IsIdentifier(Name) then
				table.insert(Imports, {Kind = Kind, Name = Name})
			end
		end
	end

	return Imports
end

const function IsBefore(Left: Definition, Right: Definition): boolean
	return if Left.Order == Right.Order then Left.Name < Right.Name else Left.Order < Right.Order
end

const function CloneImports(Imports: {Import}): {Import}
	const Copy: {Import} = {}

	for _, Import in Imports do
		table.insert(Copy, {Kind = Import.Kind, Name = Import.Name})
	end

	return Copy
end

-- Indexes Spelling (the name or an alias of Definition) by its lowercase form and by every local name an import of it
-- may get.
const function IndexSpelling(Catalog: Catalog, Definition: Definition, Spelling: string)
	Catalog.BySpelling[string.lower(Spelling)] = Definition

	for _, Mode in CaseModes do
		if const LocalName = NamePolicy.ToImportAlias(Spelling, Mode) then
			Catalog.ByLocalName[string.lower(LocalName)] = Definition
		end
	end
end

-- The saved list as definitions; the built-in ones while nothing is saved. Malformed entries and names already
-- used are dropped.
const function Read(Value: Schema.Variant): {Definition}
	local Records = BuiltinRecords

	if type(Value) == "table" then
		Records = {}

		for _, Raw in Value do
			if type(Raw) == "table" then
				table.insert(Records, Raw)
			end
		end
	end

	const List: {Definition} = {}
	const Taken: {[string]: boolean} = {}
	local LastOrder = 0

	for _, Record in Records do
		const Name = ReadString(Record, "Name")

		if not Name or not NamePolicy.IsIdentifier(Name) then
			continue
		end

		const NameKey = string.lower(Name)

		if Taken[NameKey] then
			continue
		end

		Taken[NameKey] = true

		const Aliases: {string} = {}

		if type(Record.Aliases) == "table" then
			for _, Alias in Record.Aliases do
				if type(Alias) ~= "string" or not NamePolicy.IsIdentifier(Alias) then
					continue
				end

				const AliasKey = string.lower(Alias)

				if not Taken[AliasKey] then
					Taken[AliasKey] = true
					table.insert(Aliases, Alias)
				end
			end
		end

		const Order = if type(Record.Order) == "number" and math.isfinite(Record.Order) then Record.Order else LastOrder + 1

		LastOrder = Order
		table.insert(List, {
			Name = Name,
			Detail = ReadString(Record, "Detail") or "",
			Expression = ReadString(Record, "Expression") or "",
			Context = {
				Client = Record.Client ~= false,
				Server = Record.Server ~= false,
				Plugin = Record.Plugin ~= false,
			},
			Kind = ReadString(Record, "Kind"),
			Identity = ReadString(Record, "Identity") or Name,
			Aliases = Aliases,
			Order = Order,
			Imports = ReadImports(Record.Imports),
			Builtin = ReadString(Record, "Builtin"),
		})
	end

	table.sort(List, IsBefore)

	return List
end

-- The list as it is saved.
const function Write(List: {Definition}): {Schema.Variant}
	const Records: {Schema.Variant} = {}

	for _, Definition in List do
		const Imports: {Schema.Variant} = {}

		for _, Import in Definition.Imports do
			table.insert(Imports, {Kind = Import.Kind, Name = Import.Name} :: Record)
		end

		table.insert(Records, {
			Name = Definition.Name,
			Detail = Definition.Detail,
			Expression = Definition.Expression,
			Kind = Definition.Kind,
			Identity = if Definition.Identity ~= Definition.Name then Definition.Identity else nil,
			Client = Definition.Context.Client,
			Server = Definition.Context.Server,
			Plugin = Definition.Context.Plugin,
			Aliases = table.clone(Definition.Aliases) :: {Schema.Variant},
			Order = Definition.Order,
			Imports = Imports,
			Builtin = Definition.Builtin,
		} :: Record)
	end

	return Records
end

-- Names of the definitions on an import cycle, among Finished (by name).
const function FindCycles(Finished: {[string]: Definition}): {[string]: boolean}
	const Cyclic: {[string]: boolean} = {}
	const Done: {[string]: boolean} = {}
	const Path: {string} = {}
	const OnPath: {[string]: number} = {}

	const function Visit(Name: string)
		const Definition = Finished[Name]

		if not Definition or Done[Name] then
			return
		elseif const Start = OnPath[Name] then
			for Index = Start, #Path do
				Cyclic[Path[Index]] = true
			end

			return
		end

		table.insert(Path, Name)
		OnPath[Name] = #Path

		for _, Import in Definition.Imports do
			if Import.Kind == "Definition" then
				Visit(Import.Name)
			end
		end

		table.remove(Path)
		OnPath[Name] = nil
		Done[Name] = true
	end

	for Name in Finished do
		Visit(Name)
	end

	return Cyclic
end

const function Index(List: {Definition}): Catalog
	const Catalog = {
		List = List,
		Usable = {},
		ByName = {},
		BySpelling = {},
		ByLocalName = {},
		ByIdentity = {},
	} :: Catalog
	const Finished: {[string]: Definition} = {}

	for _, Definition in List do
		if Definition.Expression ~= "" then
			Finished[Definition.Name] = Definition
		end
	end

	const Cyclic = FindCycles(Finished)

	for _, Definition in List do
		if Definition.Expression == "" or Cyclic[Definition.Name] then
			continue
		end

		table.insert(Catalog.Usable, Definition)
		Catalog.ByName[Definition.Name] = Definition

		const Group = Catalog.ByIdentity[Definition.Identity] or {}

		table.insert(Group, Definition)
		Catalog.ByIdentity[Definition.Identity] = Group
		IndexSpelling(Catalog, Definition, Definition.Name)

		for _, Alias in Definition.Aliases do
			IndexSpelling(Catalog, Definition, Alias)
		end
	end

	return Catalog
end

-- The expression with each <$N> placeholder written as the name of import N (unknown N stay placeholders).
const function Expand(Expression: string, Imports: {Import}): string
	const Names: {[string]: string} = {}

	for Index, Import in Imports do
		Names[tostring(Index)] = Import.Name
	end

	return (string.gsub(Expression, "<%$(%d+)>", Names))
end

-- The expression with each import it reads by name written as that import's <$N> placeholder.
const function Compact(Expression: string, Imports: {Import}): string
	const Placeholders: {[string]: string} = {}

	for Index, Import in Imports do
		Placeholders[Import.Name] = Placeholders[Import.Name] or `<${Index}>`
	end

	return Identifiers.Replace(Expression, Placeholders)
end

const function ToDraft(Definition: Definition, Spaced: boolean): Draft
	return {
		Name = Definition.Name,
		Detail = Definition.Detail,
		Expression = Expand(Definition.Expression, Definition.Imports),
		Kind = Definition.Kind or "",
		Client = Definition.Context.Client,
		Server = Definition.Context.Server,
		Plugin = Definition.Context.Plugin,
		Imports = CloneImports(Definition.Imports),
		Aliases = table.clone(Definition.Aliases),
		Builtin = Definition.Builtin,
		Identity = if Definition.Identity ~= Definition.Name then Definition.Identity else nil,
		Spaced = Spaced,
	}
end

-- The list as drafts, in order; a gap in the numbering marks the definition after it Spaced.
const function ToDrafts(List: {Definition}): {Draft}
	const Drafts: {Draft} = {}

	for Index, Definition in List do
		const Previous = List[Index - 1]

		table.insert(Drafts, ToDraft(Definition, Previous ~= nil and Definition.Order - Previous.Order > 1))
	end

	return Drafts
end

-- Drafts as definitions: numbered by position, one extra step above each spaced draft.
const function FromDrafts(Drafts: {Draft}): {Definition}
	const List: {Definition} = {}
	local Order = 0

	for _, Draft in Drafts do
		Order += if Draft.Spaced then 2 else 1
		table.insert(List, {
			Name = Draft.Name,
			Detail = Draft.Detail,
			Expression = Compact(Draft.Expression, Draft.Imports),
			Context = {Client = Draft.Client, Server = Draft.Server, Plugin = Draft.Plugin},
			Kind = if Draft.Kind ~= "" then Draft.Kind else nil,
			Identity = Draft.Identity or Draft.Name,
			Aliases = table.clone(Draft.Aliases),
			Order = Order,
			Imports = CloneImports(Draft.Imports),
			Builtin = Draft.Builtin,
		})
	end

	return List
end

-- The built-in definitions as drafts (not spaced), by name.
const BuiltinDrafts: {[string]: Draft} = {}

for _, Definition in Read(nil) do
	BuiltinDrafts[Definition.Name] = ToDraft(Definition, false)
end

-- A copy of the built-in definition Name as a draft, to reset an edited copy to.
const function BuiltinDraft(Name: string, Spaced: boolean): Draft?
	const Builtin = BuiltinDrafts[Name]

	if not Builtin then
		return nil
	end

	const Draft = table.clone(Builtin)

	Draft.Imports = CloneImports(Builtin.Imports)
	Draft.Aliases = table.clone(Builtin.Aliases)
	Draft.Spaced = Spaced

	return Draft
end

-- Whether two drafts define the same thing (position aside).
const function IsSameDraft(Left: Draft, Right: Draft): boolean
	if Left.Name ~= Right.Name
		or Left.Identity ~= Right.Identity
		or Left.Detail ~= Right.Detail
		or Left.Expression ~= Right.Expression
		or Left.Kind ~= Right.Kind
		or Left.Client ~= Right.Client
		or Left.Server ~= Right.Server
		or Left.Plugin ~= Right.Plugin
		or #Left.Imports ~= #Right.Imports
		or #Left.Aliases ~= #Right.Aliases
	then
		return false
	end

	for Index, Import in Left.Imports do
		if Import.Kind ~= Right.Imports[Index].Kind or Import.Name ~= Right.Imports[Index].Name then
			return false
		end
	end

	for Index, Alias in Left.Aliases do
		if Alias ~= Right.Aliases[Index] then
			return false
		end
	end

	return true
end

return {
	BuiltinDraft = BuiltinDraft,
	FromDrafts = FromDrafts,
	Index = Index,
	IsSameDraft = IsSameDraft,
	Read = Read,
	ToDrafts = ToDrafts,
	Write = Write,
}
