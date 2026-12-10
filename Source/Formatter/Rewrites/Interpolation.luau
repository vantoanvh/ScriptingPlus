--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Turns a `..` chain joining quoted string literals and other values into a backtick string:
        `"Hello, " .. Name .. "!"` becomes `` `Hello, {Name}!` ``.

    Invariants:
        - Luau's `..` and interpolation turn numbers into text the same way; they differ only for a value with a
          `__concat` metamethod or one `..` rejects (nil, a boolean, a table), where `..` raises and interpolation
          calls tostring.
        - Literals keep their escapes; `` ` `` and `{` are escaped. A chain with a comment, a long bracket string, a
          `\u` escape (its braces would open an interpolation), a backtick string, or an operand holding braces or a
          function is left alone. The decision reads tokens only, never layout, so formatting the output again gives
          the same output.
]]

const Build = require("./Build")
const Tree = require("@Formatter/Syntax/Tree")
const Walk = require("./Walk")

type Expression = Tree.Expression

-- The operands of an unparenthesized `..` chain, in order.
const function Operands(Node: Expression, Into: {Expression})
	if Node.Kind == "Binary" and Node.Operator.Text == ".." then
		Operands(Node.Left, Into)
		Operands(Node.Right, Into)
	else
		table.insert(Into, Node)
	end
end

const function IsString(Node: Expression): boolean
	return Node.Kind == "Literal" and Node.Token.Kind == "String"
end

-- A quoted literal's text inside backticks, or nil when it cannot be.
const function LiteralText(Node: Tree.Literal): string?
	const Source = Node.Token.Text

	if string.byte(Source, 1) == 91 then
		return nil
	end

	const Text = string.sub(Source, 2, -2)
	const Parts: {string} = {}
	local Index = 1

	while Index <= #Text do
		const Character = string.sub(Text, Index, Index)

		if Character == "\\" then
			const Escaped = string.sub(Text, Index + 1, Index + 1)

			if Escaped == "u" then
				return nil
			end

			table.insert(Parts, `\\{Escaped}`)
			Index += 2
		elseif Character == "`" or Character == "{" then
			table.insert(Parts, `\\{Character}`)
			Index += 1
		else
			table.insert(Parts, Character)
			Index += 1
		end
	end

	return table.concat(Parts)
end

const function VisitConcatenation(State: nil, Node: unknown): unknown
	const Binary = Node :: Tree.Binary

	if Binary.Operator.Text ~= ".." or Build.HasComments(Binary, false, false) then
		return Node
	end

	const Chain: {Expression} = {}

	Operands(Binary, Chain)

	const Parts: {string} = {}
	local Literals = 0
	local Values = 0

	for _, Operand in Chain do
		if IsString(Operand) then
			const Text = LiteralText(Operand :: Tree.Literal)

			if Text == nil then
				return Node
			end

			table.insert(Parts, Text)
			Literals += 1
		elseif Operand.Kind == "InterpolatedString" or Build.HasBlock(Operand) then
			return Node
		else
			table.insert(Parts, `\{{Build.Text(Operand)}}`)
			Values += 1
		end
	end

	if Literals == 0 or Values == 0 then
		return Node
	end

	return Build.Transplant(Build.Expression(`\`{table.concat(Parts)}\``), Binary, Binary)
end

const function Interpolation(Ast: Tree.Ast): Tree.Ast
	return Walk(Ast, {Binary = VisitConcatenation} :: Walk.Hooks<nil>, nil) :: Tree.Ast
end

return Interpolation
