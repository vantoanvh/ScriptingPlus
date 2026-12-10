--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Questions about a node's structure that several layout rules ask before choosing a layout: whether an
        expression can hang, and whether a block is simple enough to collapse onto one line.
]]

const Tree = require("@Formatter/Syntax/Tree")

type Expression = Tree.Expression

-- Whether Node has a place to break when hung: an operator, or parentheses at its start.
const function CanHangExpression(Node: Expression): boolean
	if Node.Kind == "Parentheses" or Node.Kind == "Binary" then
		return true
	elseif Node.Kind == "Unary" then
		return CanHangExpression(Node.Operand)
	elseif Node.Kind == "TypeAssertion" then
		return CanHangExpression(Node.Value)
	elseif Node.Kind == "Call" or Node.Kind == "Index" then
		return Node.Prefix.Kind == "Parentheses"
	end

	return false
end

-- An expression without a function, directly or as an argument of a call in it.
const function IsExpressionSimple(Node: Expression): boolean
	if Node.Kind == "Function" then
		return false
	elseif Node.Kind ~= "Call" then
		return true
	end

	for _, Suffix in Node.Suffixes do
		if (Suffix.Kind == "AnonymousCall" or Suffix.Kind == "MethodCall") and Suffix.Args.Kind == "ArgumentList" then
			for _, Argument in Suffix.Args.Arguments.Items do
				if not IsExpressionSimple(Argument) then
					return false
				end
			end
		end
	end

	return true
end

-- A block of one simple statement: a `return` of simple values, a `break` or `continue`, a `local` of one name,
-- an assignment to one target, or a call.
const function IsBlockSimple(Block: Tree.Block): boolean
	const Last = Block.Last

	if #Block.Statements == 0 then
		if not Last then
			return false
		elseif Last.Kind ~= "Return" then
			return true
		end

		for _, Value in Last.Values.Items do
			if not IsExpressionSimple(Value) then
				return false
			end
		end

		return true
	elseif #Block.Statements ~= 1 or Last then
		return false
	end

	const Statement = Block.Statements[1]

	if Statement.Kind == "Local" then
		-- StyLua's full-moon has `const` declarations as their own statement, which is never simple.
		return Statement.Keyword.Text == "local" and #Statement.Names.Items == 1 and #Statement.Values.Items <= 1
	elseif Statement.Kind == "Assignment" then
		return #Statement.Targets.Items == 1 and #Statement.Values.Items <= 1
	end

	return Statement.Kind == "Call"
end

return {
	CanHangExpression = CanHangExpression,
	IsBlockSimple = IsBlockSimple,
}
