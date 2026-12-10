--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Turns a local set by every branch of the `if` after it into a local initialized by an if-expression:

            local v                       local v = if c then a else b
            if c then          -->
                v = a
            else
                v = b
            end

        and `local v = <literal>` followed by such an `if` without `else` takes the literal as the `else` value.

    Invariants:
        - Behavior is kept: each branch is exactly `v = <value>` for this local; the conditions and values do not use
          `v` (in the new statement they would see an outer `v`); a literal has no effect, so evaluating it after the
          conditions is the same.
        - Every condition and value is free of `{` and `function` (tokens, not line breaks, decide, so the output is
          decided the same way again), the `if` has no binding, and neither statement has a comment that would move
          (comments above the `local` stay above it).
]]

const Build = require("./Build")
const Resolve = require("./Scope")
const Tree = require("@Formatter/Syntax/Tree")
const Walk = require("./Walk")

type Token = Tree.Token

type State = {
	Resolution: Resolve.Resolution,
}

type Branch = {
	Condition: Tree.Expression,
	Body: Tree.Block,
}

-- An expression with no effect: a number, a quoted or long string, true, false or nil.
const function IsLiteral(Node: Tree.Expression): boolean
	if Node.Kind ~= "Literal" then
		return false
	end

	const Token = Node.Token

	return Token.Kind == "Number" or Token.Kind == "String" or Token.Text == "true" or Token.Text == "false" or Token.Text == "nil"
end

-- The value a branch gives the binding: the block is exactly `v = <value>`, or nil.
const function BranchValue(State: State, Body: Tree.Block, Binding: Resolve.Binding): Tree.Expression?
	if #Body.Statements ~= 1 or Body.Last ~= nil then
		return nil
	end

	const Only = Body.Statements[1]

	if Only.Kind ~= "Assignment" then
		return nil
	end

	const Target = Build.Only(Only.Targets)

	if Target == nil or Target.Kind ~= "Name" or State.Resolution.Uses[Target.Token] ~= Binding then
		return nil
	end

	return Build.Only(Only.Values)
end

-- `if c then a elseif c2 then b else <Otherwise>` from the `if`, or nil when it does not fit.
const function IfExpressionText(State: State, Statement: Tree.If, Binding: Resolve.Binding, Otherwise: Tree.Expression?): string?
	if Statement.Binding ~= nil then
		return nil
	end

	const Branches = {{Condition = Statement.Condition, Body = Statement.Body}} :: {Branch}

	for _, ElseIf in Statement.ElseIfs do
		if ElseIf.Binding ~= nil then
			return nil
		end

		table.insert(Branches, {Condition = ElseIf.Condition, Body = ElseIf.Body})
	end

	-- An `else` gives the last value; a literal stands in for a missing one.
	if (Statement.ElseBody == nil) == (Otherwise == nil) then
		return nil
	end

	const Inside: {Tree.Expression} = {}
	const Parts: {string} = {}

	for Index, Each in Branches do
		const Value = BranchValue(State, Each.Body, Binding)

		if Value == nil then
			return nil
		end

		table.insert(Inside, Each.Condition)
		table.insert(Inside, Value)
		table.insert(Parts, `{if Index == 1 then "if" else "elseif"} {Build.Text(Each.Condition)} then {Build.Text(Value)}`)
	end

	const Last = if Statement.ElseBody then BranchValue(State, Statement.ElseBody, Binding) else Otherwise

	if Last == nil then
		return nil
	end

	table.insert(Inside, Last)
	table.insert(Parts, `else {Build.Text(Last)}`)

	if Build.HasBlock(Inside) then
		return nil
	end

	-- The conditions and values must not read the local: in the new statement its name is another variable.
	const ReadsLocal = Tree.Walk(Inside, function(Token: Token): boolean?
		return State.Resolution.Uses[Token] == Binding
	end)

	return if ReadsLocal then nil else table.concat(Parts, " ")
end

-- The statement replacing the local and the `if`, or nil.
const function Combine(State: State, Local: Tree.Local, Statement: Tree.If): Tree.Statement?
	const Name = Build.Only(Local.Names)

	if Local.Keyword.Text ~= "local" or Name == nil then
		return nil
	elseif Build.HasComments(Local, false, true) or Build.HasComments(Statement, true, false) then
		return nil
	end

	const Binding = State.Resolution.Bindings[Name.Name]
	const Values = Local.Values.Items
	local Otherwise: Tree.Expression? = nil

	if Binding == nil then
		return nil
	elseif #Values == 1 then
		Otherwise = Values[1]

		if not IsLiteral(Values[1]) then
			return nil
		end
	elseif #Values > 1 or Local.Equal ~= nil then
		return nil
	end

	const Text = IfExpressionText(State, Statement, Binding, Otherwise)

	if Text == nil then
		return nil
	end

	const Head = `local {Build.Text(Name)}`

	return Build.Transplant(Build.Statement(`{Head} = {Text}`), Local, Statement)
end

const function VisitBlock(State: State, Node: unknown): unknown
	const Block = Node :: Tree.Block
	const Statements: {Tree.Statement} = {}
	const Semicolons: {[number]: Token} = {}
	local Changed = false
	local Index = 1

	while Index <= #Block.Statements do
		const Current = Block.Statements[Index]
		const Next = Block.Statements[Index + 1]
		local Combined: Tree.Statement? = nil

		if Next and Current.Kind == "Local" and Next.Kind == "If" and Build.CanMergeAfter(Block, Index) then
			Combined = Combine(State, Current, Next)
		end

		if Combined then
			table.insert(Statements, Combined)
			Semicolons[#Statements] = Block.Semicolons[Index + 1]
			Changed = true
			Index += 2
		else
			table.insert(Statements, Current)
			Semicolons[#Statements] = Block.Semicolons[Index]
			Index += 1
		end
	end

	if not Changed then
		return Node
	end

	const Copy = table.clone(Block)

	Copy.Statements = Statements
	Copy.Semicolons = Semicolons

	return Copy
end

const function IfExpressions(Ast: Tree.Ast): Tree.Ast
	return Walk(Ast, {Block = VisitBlock} :: Walk.Hooks<State>, {Resolution = Resolve(Ast)}) :: Tree.Ast
end

return IfExpressions
