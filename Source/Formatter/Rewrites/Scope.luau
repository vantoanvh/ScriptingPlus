--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Resolves the names of a syntax tree to their local bindings with Luau's scoping, so rewrites can tell where
        a local is used and whether it is ever written.

    Design Notes:
        Nodes that bind names are walked in source order; any other node's children in field order, since no
        expression binds a name (a function expression's body is walked as a FunctionBody). A `local`/`const` binds
        its names after its values, a `local function` before its body. An `if`/`elseif` binding is visible in its
        `then` block only, a `while` binding in its body only, an if-expression binding in its `then` value only; the
        locals of a `repeat` body are visible in `until`. A `type function` body sees no local of the file.
        A write is `x = `, `x op= ` or `function x()`; a write is also a use.
]]

const Tree = require("@Formatter/Syntax/Tree")

type Token = Tree.Token

export type Binding = {
	Name: string,
	Declaration: Token,
	-- Every use, writes included.
	Uses: {Token},
	Writes: {Token},
	-- Used in a function nested in the one that declares it.
	Captured: boolean,
	FunctionDepth: number,
}

export type Resolution = {
	-- By the token that declares the binding.
	Bindings: {[Token]: Binding},
	-- By the token of each use; a global's uses are not in it.
	Uses: {[Token]: Binding},
}

type Walker = {
	Resolution: Resolution,
	Scopes: {{[string]: Binding}},
	FunctionDepth: number,
}

const function Declare(State: Walker, Token: Token)
	const Binding = {
		Name = Token.Text,
		Declaration = Token,
		Uses = {} :: {Token},
		Writes = {} :: {Token},
		Captured = false,
		FunctionDepth = State.FunctionDepth,
	}

	State.Scopes[#State.Scopes][Binding.Name] = Binding
	State.Resolution.Bindings[Token] = Binding
end

const function Use(State: Walker, Token: Token, IsWrite: boolean)
	for Index = #State.Scopes, 1, -1 do
		const Binding = State.Scopes[Index][Token.Text]

		if Binding then
			table.insert(Binding.Uses, Token)

			if IsWrite then
				table.insert(Binding.Writes, Token)
			end

			if State.FunctionDepth > Binding.FunctionDepth then
				Binding.Captured = true
			end

			State.Resolution.Uses[Token] = Binding

			return
		end
	end
end

const function PushScope(State: Walker, Binding: Tree.ConditionBinding?)
	table.insert(State.Scopes, {} :: {[string]: Binding})

	if Binding then
		Declare(State, Binding.Name)
	end
end

const function PopScope(State: Walker)
	table.remove(State.Scopes)
end

const function Walk(State: Walker, Value: unknown)
	if type(Value) ~= "table" or Tree.IsToken(Value) then
		return
	end

	const Node = Value :: {[string]: unknown}
	const Kind = Node.Kind

	if Kind == nil then
		for _, Child in Value :: {unknown} do
			Walk(State, Child)
		end
	elseif Kind == "List" then
		for _, Item in (Value :: Tree.List<unknown>).Items do
			Walk(State, Item)
		end
	elseif Kind == "Block" or Kind == "Repeat" then
		const Block = if Kind == "Block" then Value :: Tree.Block else (Value :: Tree.Repeat).Body

		PushScope(State, nil)

		for _, Statement in Block.Statements do
			Walk(State, Statement)
		end

		Walk(State, Block.Last)

		if Kind == "Repeat" then
			Walk(State, (Value :: Tree.Repeat).Condition)
		end

		PopScope(State)
	elseif Kind == "Local" then
		const Declaration = Value :: Tree.Local

		Walk(State, Declaration.Values)

		for _, Name in Declaration.Names.Items do
			Walk(State, Name.Type)
		end

		for _, Name in Declaration.Names.Items do
			Declare(State, Name.Name)
		end
	elseif Kind == "LocalFunction" then
		const Function = Value :: Tree.LocalFunction

		Declare(State, Function.Name)
		Walk(State, Function.Body)
	elseif Kind == "FunctionDeclaration" then
		const Declaration = Value :: Tree.FunctionDeclaration
		const Names = Declaration.Name.Names.Items

		Use(State, Names[1], #Names == 1 and Declaration.Name.Method == nil)
		Walk(State, Declaration.Body)
	elseif Kind == "FunctionBody" then
		const Body = Value :: Tree.FunctionBody

		State.FunctionDepth += 1

		for _, Parameter in Body.Parameters.Items do
			Walk(State, Parameter.Type)
		end

		Walk(State, Body.ReturnType)
		PushScope(State, nil)

		for _, Parameter in Body.Parameters.Items do
			if Parameter.Name.Text ~= "..." then
				Declare(State, Parameter.Name)
			end
		end

		Walk(State, Body.Body)
		PopScope(State)
		State.FunctionDepth -= 1
	elseif Kind == "TypeFunction" then
		const Saved = State.Scopes

		State.Scopes = {}
		Walk(State, (Value :: Tree.TypeFunction).Body)
		State.Scopes = Saved
	elseif Kind == "NumericFor" then
		const Loop = Value :: Tree.NumericFor

		Walk(State, Loop.Start)
		Walk(State, Loop.Limit)
		Walk(State, Loop.Step)
		Walk(State, Loop.Index.Type)
		PushScope(State, nil)
		Declare(State, Loop.Index.Name)
		Walk(State, Loop.Body)
		PopScope(State)
	elseif Kind == "GenericFor" then
		const Loop = Value :: Tree.GenericFor

		Walk(State, Loop.Values)

		for _, Name in Loop.Names.Items do
			Walk(State, Name.Type)
		end

		PushScope(State, nil)

		for _, Name in Loop.Names.Items do
			Declare(State, Name.Name)
		end

		Walk(State, Loop.Body)
		PopScope(State)
	elseif Kind == "If" or Kind == "ElseIf" or Kind == "While" then
		-- The binding's type sees the scope around the statement, its name only the block.
		const Statement = Value :: Tree.ElseIf

		Walk(State, Statement.Condition)
		Walk(State, Statement.Binding and Statement.Binding.Type)
		PushScope(State, Statement.Binding)
		Walk(State, Statement.Body)
		PopScope(State)

		if Kind == "If" then
			const Branches = Value :: Tree.If

			Walk(State, Branches.ElseIfs)
			Walk(State, Branches.ElseBody)
		end
	elseif Kind == "IfExpression" or Kind == "ElseIfExpression" then
		const Expression = Value :: Tree.ElseIfExpression

		Walk(State, Expression.Condition)
		Walk(State, Expression.Binding and Expression.Binding.Type)
		PushScope(State, Expression.Binding)
		Walk(State, Expression.Value)
		PopScope(State)

		if Kind == "IfExpression" then
			const Branches = Value :: Tree.IfExpression

			Walk(State, Branches.ElseIfs)
			Walk(State, Branches.ElseValue)
		end
	elseif Kind == "Assignment" or Kind == "CompoundAssignment" then
		const Targets = if Kind == "Assignment"
			then (Value :: Tree.Assignment).Targets.Items
			else {(Value :: Tree.CompoundAssignment).Target}

		for _, Target in Targets do
			if Target.Kind == "Name" then
				Use(State, Target.Token, true)
			else
				Walk(State, Target)
			end
		end

		Walk(State, if Kind == "Assignment" then (Value :: Tree.Assignment).Values else (Value :: Tree.CompoundAssignment).Value)
	elseif Kind == "Name" then
		Use(State, (Value :: Tree.Name).Token, false)
	else
		for _, Field in Tree.Fields[Kind :: string] do
			Walk(State, Node[Field])
		end
	end
end

-- The bindings of every name in Ast.
const function Resolve(Ast: Tree.Ast): Resolution
	const State = {
		Resolution = {Bindings = {}, Uses = {}},
		Scopes = {},
		FunctionDepth = 0,
	} :: Walker

	Walk(State, Ast.Body)

	return State.Resolution
end

return Resolve
