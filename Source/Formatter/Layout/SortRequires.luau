--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Sorts the requires at the top level of a file by name before layout: each run of consecutive
        `local|const Name = require(...)` (or `game:GetService(...)`) statements is sorted in place.

    Invariants:
        - Only top-level statements move, and never across a statement of another kind, a blank line, or a switch
          between requires and services.
        - A run holding a statement that is not formatted stays as written.

    Design Notes:
        Remakes StyLua's sort_requires.rs. The sort is stable, as Rust's sort_by_key is. The leading trivia of a run
        stays at the top of the run. StyLua recomputes token positions afterwards; the layout reads positions only
        to compare lines within one statement, which moving whole statements does not change, so positions are
        kept.
]]

const Style = require("./Style")
const Tree = require("@Formatter/Syntax/Tree")
const Trivia = require("./Trivia")

type Token = Tree.Token

type GroupKind = "Require" | "GetService"

type Entry = {
	Statement: Tree.Statement,
	Semicolon: Token?,
	-- The bound name of a require.
	Name: string,
}

-- A run of requires of one kind, or of other statements (Kind nil).
type Part = {
	Kind: GroupKind?,
	Entries: {Entry},
}

-- What a require value calls: `require(...)` or `game:GetService(...)`, possibly cast.
const function ExpressionKind(Node: Tree.Expression): GroupKind?
	if Node.Kind == "TypeAssertion" then
		return ExpressionKind(Node.Value)
	elseif Node.Kind ~= "Call" or Node.Prefix.Kind ~= "Name" then
		return nil
	end

	const Name = Node.Prefix.Token.Text

	if Name == "require" then
		return "Require"
	elseif Name ~= "game" then
		return nil
	end

	const First = Node.Suffixes[1]

	if First.Kind == "MethodCall" and First.Name.Text == "GetService" then
		return "GetService"
	end

	return nil
end

-- The name, kind and line of a sortable require: one name bound to one require value.
const function Sortable(Statement: Tree.Statement): (string?, GroupKind?, number)
	if Statement.Kind ~= "Local" or #Statement.Names.Items ~= 1 or #Statement.Values.Items ~= 1 then
		return nil, nil, 0
	end

	const Kind = ExpressionKind(Statement.Values.Items[1])

	if not Kind then
		return nil, nil, 0
	end

	const Name = Statement.Names.Items[1].Name

	return Name.Text, Kind, Name.Line
end

-- The line the entry ends on: its `;`, or its last token.
const function EndLine(Entry: Entry): number
	const Last = Entry.Semicolon or Tree.LastToken(Entry.Statement)

	return (Last :: Token).EndLine
end

-- The statements of Body split into runs of requires and runs of other statements.
const function Partition(Body: Tree.Block): {Part}
	const Parts: {Part} = {}

	for Index, Statement in Body.Statements do
		const Name, Kind, Line = Sortable(Statement)
		const Previous = Parts[#Parts]
		const Entry = {Statement = Statement, Semicolon = Body.Semicolons[Index], Name = Name or ""} :: Entry

		if Name and Kind then
			const StartsGroup = Previous == nil
				or Previous.Kind ~= Kind
				or Line - EndLine(Previous.Entries[#Previous.Entries]) > 1

			if StartsGroup then
				table.insert(Parts, {Kind = Kind, Entries = {Entry}})
			else
				table.insert(Previous.Entries, Entry)
			end
		elseif Previous == nil or Previous.Kind ~= nil then
			table.insert(Parts, {Kind = nil, Entries = {Entry}})
		else
			table.insert(Previous.Entries, Entry)
		end
	end

	return Parts
end

-- Entries sorted by name, the first keeping the leading trivia the run started with.
const function SortGroup(Entries: {Entry}): {Entry}
	const Sorted = table.clone(Entries)
	const First = Sorted[1]
	const Leading = Trivia.Leading(First.Statement)

	Sorted[1] = {Statement = Trivia.WithLeading(First.Statement, {}), Semicolon = First.Semicolon, Name = First.Name} :: Entry

	for Index = 2, #Sorted do
		const Entry = Sorted[Index]
		local Position = Index

		while Position > 1 and Sorted[Position - 1].Name > Entry.Name do
			Sorted[Position] = Sorted[Position - 1]
			Position -= 1
		end

		Sorted[Position] = Entry
	end

	const Top = Sorted[1]

	Sorted[1] = {Statement = Trivia.WithLeading(Top.Statement, Leading), Semicolon = Top.Semicolon, Name = Top.Name} :: Entry

	return Sorted
end

const function SortRequires(Context: Style.Context, Body: Tree.Block): Tree.Block
	const Parts = Partition(Body)

	if #Parts == 0 or (#Parts == 1 and Parts[1].Kind == nil) then
		return Body
	end

	const Statements: {Tree.Statement} = {}
	const Semicolons: {[number]: Token} = {}

	for _, Part in Parts do
		local Entries = Part.Entries

		if Part.Kind then
			local Formatted = true

			for _, Entry in Entries do
				if not Style.ShouldFormat(Context, Entry.Statement) then
					Formatted = false

					break
				end
			end

			if Formatted then
				Entries = SortGroup(Entries)
			end
		end

		for _, Entry in Entries do
			table.insert(Statements, Entry.Statement)
			Semicolons[#Statements] = Entry.Semicolon
		end
	end

	return {Kind = "Block", Statements = Statements, Semicolons = Semicolons, Last = Body.Last, LastSemicolon = Body.LastSemicolon}
end

return SortRequires
