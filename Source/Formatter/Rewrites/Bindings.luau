--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Turns a local that only feeds the next condition into a condition binding:

            local x = e                  if local x = e then
            if x then           -->         ...
                ...                      end
            end

            local x = e                  while local x = e do
            while x do          -->         ...
                ...                      end
                x = e
            end

        The `local` stays `local`; the Const rewrite, which runs later, makes it `const` when nothing writes it.

    Invariants:
        - Behavior is kept: `x` is one name with one value, used nowhere but in the condition and the `then` block
          (`if`) or the loop (`while`). For `while`, the body ends with `x = e` (the same tokens, each name bound as
          in the `local`), the only write of `x`; no `continue` of the loop skips it and no function captures `x`.
        - A statement whose comments would move or vanish is left alone; comments above the `local` move above the
          new statement.
]]

const Build = require("./Build")
const Resolve = require("./Scope")
const Tree = require("@Formatter/Syntax/Tree")
const Walk = require("./Walk")

type Token = Tree.Token

type State = {
	Resolution: Resolve.Resolution,
}

const function TokenSet(Value: unknown): {[Token]: boolean}
	const Set: {[Token]: boolean} = {}

	Tree.EachToken(Value, function(Token: Token)
		Set[Token] = true
	end)

	return Set
end

const function Tokens(Value: unknown): {Token}
	const List: {Token} = {}

	Tree.EachToken(Value, function(Token: Token)
		table.insert(List, Token)
	end)

	return List
end

const function IsUseOf(State: State, Condition: Tree.Expression, Binding: Resolve.Binding): boolean
	return Condition.Kind == "Name" and State.Resolution.Uses[Condition.Token] == Binding
end

const function UsedOnlyIn(Binding: Resolve.Binding, Inside: {[Token]: boolean}): boolean
	for _, Use in Binding.Uses do
		if not Inside[Use] then
			return false
		end
	end

	return true
end

-- The same tokens, each name bound to the same binding (or both globals).
const function SameExpression(State: State, Left: Tree.Expression, Right: Tree.Expression): boolean
	const LeftTokens = Tokens(Left)
	const RightTokens = Tokens(Right)

	if #LeftTokens ~= #RightTokens then
		return false
	end

	for Index, Token in LeftTokens do
		const Other = RightTokens[Index]

		if Token.Text ~= Other.Text or State.Resolution.Uses[Token] ~= State.Resolution.Uses[Other] then
			return false
		end
	end

	return true
end

-- Whether a `continue` of the loop whose body Block is may run (one inside a nested loop is that loop's).
const function Continues(Block: Tree.Block): boolean
	if Block.Last and Block.Last.Kind == "Continue" then
		return true
	end

	for _, Statement in Block.Statements do
		if Statement.Kind == "Do" and Continues(Statement.Body) then
			return true
		elseif Statement.Kind == "If" then
			if Continues(Statement.Body) or (Statement.ElseBody and Continues(Statement.ElseBody)) then
				return true
			end

			for _, ElseIf in Statement.ElseIfs do
				if Continues(ElseIf.Body) then
					return true
				end
			end
		end
	end

	return false
end

-- The keyword of the new statement, with the trivia above the `local` in front of its own.
const function TakeLeading(Token: Token, Local: Tree.Local): Token
	const Copy = table.clone(Token)
	const Leading = table.clone(Local.Keyword.Leading)

	table.move(Token.Leading, 1, #Token.Leading, #Leading + 1, Leading)
	Copy.Leading = Leading

	return Copy
end

-- The binding a `local` makes for the condition; the trivia above the `local` goes to the statement's keyword.
const function Bind(Local: Tree.Local, Name: Tree.Parameter): Tree.ConditionBinding
	const Keyword = table.clone(Local.Keyword)

	Keyword.Leading = {}

	return {Kind = "ConditionBinding", Keyword = Keyword, Name = Name.Name, Type = Name.Type, Equal = Local.Equal :: Token}
end

-- The binding of `local x = e` when the statement can become one.
const function Candidate(State: State, Local: Tree.Local): (Resolve.Binding?, Tree.Parameter?, Tree.Expression?)
	const Name = Build.Only(Local.Names)
	const Value = Build.Only(Local.Values)

	if Local.Keyword.Text ~= "local" or Name == nil or Value == nil or Build.HasComments(Local, false, true) then
		return nil, nil, nil
	end

	return State.Resolution.Bindings[Name.Name], Name, Value
end

const function BindIf(State: State, Local: Tree.Local, Statement: Tree.If): Tree.If?
	const Binding, Name, Value = Candidate(State, Local)

	if Binding == nil or Name == nil or Value == nil or Statement.Binding ~= nil then
		return nil
	elseif not IsUseOf(State, Statement.Condition, Binding) then
		return nil
	elseif not UsedOnlyIn(Binding, TokenSet({Statement.Condition, Statement.Body})) then
		return nil
	end

	const Copy = table.clone(Statement)

	Copy.If = TakeLeading(Statement.If, Local)
	Copy.Binding = Bind(Local, Name)
	Copy.Condition = Value

	return Copy
end

const function BindWhile(State: State, Local: Tree.Local, Loop: Tree.While): Tree.While?
	const Binding, Name, Value = Candidate(State, Local)

	if Binding == nil or Name == nil or Value == nil or Loop.Binding ~= nil or not IsUseOf(State, Loop.Condition, Binding) then
		return nil
	end

	const Body = Loop.Body
	const Last = Body.Statements[#Body.Statements]

	if Last == nil or Body.Last ~= nil or Last.Kind ~= "Assignment" or Build.HasComments(Last, true, true) then
		return nil
	end

	const Target = Build.Only(Last.Targets)
	const Again = Build.Only(Last.Values)

	if Target == nil or Target.Kind ~= "Name" or Again == nil or #Binding.Writes ~= 1 or Binding.Writes[1] ~= Target.Token then
		return nil
	elseif Binding.Captured or Continues(Body) or not SameExpression(State, Value, Again) then
		return nil
	elseif not UsedOnlyIn(Binding, TokenSet({Loop.Condition, Body})) then
		return nil
	end

	const Remaining = table.clone(Body)

	Remaining.Statements = table.clone(Body.Statements)
	Remaining.Semicolons = table.clone(Body.Semicolons)
	Remaining.Semicolons[#Remaining.Statements] = nil
	table.remove(Remaining.Statements)

	const Copy = table.clone(Loop)

	Copy.While = TakeLeading(Loop.While, Local)
	Copy.Binding = Bind(Local, Name)
	Copy.Condition = Value
	Copy.Body = Remaining

	return Copy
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
		local Merged: Tree.Statement? = nil

		if Next and Current.Kind == "Local" and Build.CanMergeAfter(Block, Index) then
			if Next.Kind == "If" then
				Merged = BindIf(State, Current, Next)
			elseif Next.Kind == "While" then
				Merged = BindWhile(State, Current, Next)
			end
		end

		if Merged then
			table.insert(Statements, Merged)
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

const function Bindings(Ast: Tree.Ast): Tree.Ast
	return Walk(Ast, {Block = VisitBlock} :: Walk.Hooks<State>, {Resolution = Resolve(Ast)}) :: Tree.Ast
end

return Bindings
