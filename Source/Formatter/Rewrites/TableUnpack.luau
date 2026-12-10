--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Turns reads of the global `unpack` (Lua 5.1's name) into `table.unpack`: `unpack(t)` and the value `unpack`.
        In Luau both names hold the same function.

    Invariants:
        - Only reads change, never `unpack = ...`, `function unpack()` or `unpack.x`; the file is left alone when it
          declares a local named `unpack` or `table`, so both names are the globals.

    Design Notes:
        Our tree uses one Name node for a read, an assignment target and the prefix of a call or index, so the
        hooks for those parents mark the names a plain read must not turn into (State.Kept) before the walk reaches
        them.
]]

const Resolve = require("./Scope")
const Tokens = require("@Formatter/Layout/Tokens")
const Tree = require("@Formatter/Syntax/Tree")
const Walk = require("./Walk")

type Token = Tree.Token

type State = {
	Resolution: Resolve.Resolution,
	-- Name nodes left as they are: assignment targets and prefixes.
	Kept: {[Tree.Name]: boolean},
}

const function IsGlobalUnpack(State: State, Node: Tree.Expression): boolean
	return Node.Kind == "Name" and Node.Token.Text == "unpack" and State.Resolution.Uses[Node.Token] == nil
end

-- `table` with the trivia before `unpack`, and the `.unpack` index after it with the trivia after.
const function TableUnpack(Token: Token): (Tree.Name, Tree.DotIndex)
	const Table = Tokens.New("Identifier", "table", Token.Leading, {})
	const Name = Tokens.New("Identifier", "unpack", {}, Token.Trailing)

	return {Kind = "Name", Token = Table}, {Kind = "DotIndex", Dot = Tokens.Symbol("."), Name = Name}
end

const function VisitCall(State: State, Node: unknown): unknown
	const Call = Node :: Tree.Call
	const Prefix = Call.Prefix

	if Prefix.Kind ~= "Name" then
		return Node
	elseif not IsGlobalUnpack(State, Prefix) or Call.Suffixes[1].Kind ~= "AnonymousCall" then
		State.Kept[Prefix] = true

		return Node
	end

	const Table, Index = TableUnpack(Prefix.Token)
	const Suffixes = table.clone(Call.Suffixes)
	const Copy = table.clone(Call)

	table.insert(Suffixes, 1, Index)
	Copy.Prefix = Table
	Copy.Suffixes = Suffixes

	return Copy
end

const function VisitIndex(State: State, Node: unknown): unknown
	const Prefix = (Node :: Tree.Index).Prefix

	if Prefix.Kind == "Name" then
		State.Kept[Prefix] = true
	end

	return Node
end

const function KeepTargets(State: State, Targets: {Tree.Expression})
	for _, Target in Targets do
		if Target.Kind == "Name" then
			State.Kept[Target] = true
		end
	end
end

const function VisitAssignment(State: State, Node: unknown): unknown
	KeepTargets(State, (Node :: Tree.Assignment).Targets.Items)

	return Node
end

const function VisitCompoundAssignment(State: State, Node: unknown): unknown
	KeepTargets(State, {(Node :: Tree.CompoundAssignment).Target})

	return Node
end

const function VisitName(State: State, Node: unknown): unknown
	const Name = Node :: Tree.Name

	if State.Kept[Name] or not IsGlobalUnpack(State, Name) then
		return Node
	end

	const Table, Index = TableUnpack(Name.Token)

	return {Kind = "Index", Prefix = Table, Suffixes = {Index}} :: Tree.Index
end

const function TableUnpackRewrite(Ast: Tree.Ast): Tree.Ast
	const Resolution = Resolve(Ast)

	for _, Binding in Resolution.Bindings do
		if Binding.Name == "unpack" or Binding.Name == "table" then
			return Ast
		end
	end

	const Hooks = {
		Call = VisitCall,
		Index = VisitIndex,
		Assignment = VisitAssignment,
		CompoundAssignment = VisitCompoundAssignment,
		Name = VisitName,
	} :: Walk.Hooks<State>

	return Walk(Ast, Hooks, {Resolution = Resolution, Kept = {}} :: State) :: Tree.Ast
end

return TableUnpackRewrite
