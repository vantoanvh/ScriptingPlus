--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Turns `v = v <op> e` into `v <op>= e` for the operators `+ - * / // % ^` when the target is the same pure
        expression as the operator's left operand.

    Invariants:
        - Behavior is kept: the target is pure (names, literals, `.name` and `[pure]` indexes, operators on pure
          operands), so reading it once instead of twice changes nothing; only the value's top-level operator is
          rewritten, so `v = v - a - b` (`(v - a) - b`) is left alone. Names compare by text: both sides are in one
          statement, where one name is one variable.
]]

const Build = require("./Build")
const Tree = require("@Formatter/Syntax/Tree")
const Walk = require("./Walk")

type Expression = Tree.Expression

const Operators = {
	["+"] = "+=",
	["-"] = "-=",
	["*"] = "*=",
	["/"] = "/=",
	["//"] = "//=",
	["%"] = "%=",
	["^"] = "^=",
}

-- The node under any parentheses.
const function Unwrap(Node: Expression): Expression
	local Current = Node

	while Current.Kind == "Parentheses" do
		Current = Current.Inner
	end

	return Current
end

-- The resolver's samePureExpression: the same expression, which has no effect to repeat.
const function SamePure(LeftNode: Expression, RightNode: Expression): boolean
	const Left = Unwrap(LeftNode)
	const Right = Unwrap(RightNode)

	if Left.Kind == "Name" and Right.Kind == "Name" then
		return Left.Token.Text == Right.Token.Text
	elseif Left.Kind == "Index" and Right.Kind == "Index" then
		if #Left.Suffixes ~= #Right.Suffixes or not SamePure(Left.Prefix, Right.Prefix) then
			return false
		end

		for Index, Mine in Left.Suffixes do
			const Theirs = Right.Suffixes[Index]

			if Mine.Kind == "DotIndex" and Theirs.Kind == "DotIndex" then
				if Mine.Name.Text ~= Theirs.Name.Text then
					return false
				end
			elseif Mine.Kind == "BracketIndex" and Theirs.Kind == "BracketIndex" then
				if not SamePure(Mine.Key, Theirs.Key) then
					return false
				end
			else
				return false
			end
		end

		return true
	elseif Left.Kind == "Literal" and Right.Kind == "Literal" then
		const Text = Left.Token.Text
		const Kind = Left.Token.Kind

		if Kind == "Number" or Kind == "String" then
			return Right.Token.Kind == Kind and Text == Right.Token.Text
		end

		return (Text == "true" or Text == "false") and Text == Right.Token.Text
	elseif Left.Kind == "Binary" and Right.Kind == "Binary" then
		return Left.Operator.Text == Right.Operator.Text and SamePure(Left.Left, Right.Left) and SamePure(Left.Right, Right.Right)
	elseif Left.Kind == "Unary" and Right.Kind == "Unary" then
		return Left.Operator.Text == Right.Operator.Text and SamePure(Left.Operand, Right.Operand)
	end

	return false
end

const function VisitAssignment(State: nil, Node: unknown): unknown
	const Assignment = Node :: Tree.Assignment
	const Target = Build.Only(Assignment.Targets)
	const Value = Build.Only(Assignment.Values)

	if Target == nil or Value == nil or Value.Kind ~= "Binary" then
		return Node
	end

	const Operator = Operators[Value.Operator.Text]

	if Operator == nil or not SamePure(Target, Value.Left) or Build.HasComments(Assignment, false, false) then
		return Node
	end

	const Rewritten = Build.Statement(`{Build.Text(Target)} {Operator} {Build.Text(Value.Right)}`)

	return Build.Transplant(Rewritten, Assignment, Assignment)
end

const function CompoundAssignments(Ast: Tree.Ast): Tree.Ast
	return Walk(Ast, {Assignment = VisitAssignment} :: Walk.Hooks<nil>, nil) :: Tree.Ast
end

return CompoundAssignments
