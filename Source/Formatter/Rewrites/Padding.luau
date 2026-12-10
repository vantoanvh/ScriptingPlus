--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Separates logical groups of statements with one blank line, on the laid-out tree: two statements of a block
        are separated when their categories differ or the first is a function or a control statement; two type
        declarations when either is exported or spans several lines. Other gaps keep the blank line the layout left
        (none or one).

    Invariants:
        - Only a blank line is added, in front of a statement whose leading trivia has no comment or line break (a
          gap with a comment is the author's); the layout already removed blank lines at the start and end of each
          block.
]]

const Style = require("@Formatter/Layout/Style")
const Tree = require("@Formatter/Syntax/Tree")
const Trivia = require("@Formatter/Layout/Trivia")
const Walk = require("./Walk")

-- A statement of a block, or its last statement.
type Item = Tree.Statement | Tree.LastStatement

const Categories = {
	Local = "Declaration",
	TypeDeclaration = "Declaration",
	LocalFunction = "Function",
	FunctionDeclaration = "Function",
	If = "Control",
	While = "Control",
	Repeat = "Control",
	NumericFor = "Control",
	GenericFor = "Control",
	Return = "Finalization",
	Break = "Finalization",
	Continue = "Finalization",
} :: {[string]: string}

const function IsMultiline(Statement: Item): boolean
	return string.find(Tree.Print(Trivia.Strip(Statement)), "\n", 1, true) ~= nil
end

const function NeedsGroupBreak(Left: Item, Right: Item): boolean
	if Left.Kind == "TypeDeclaration" and Right.Kind == "TypeDeclaration" then
		return Left.Export ~= nil or Right.Export ~= nil or IsMultiline(Left) or IsMultiline(Right)
	end

	const LeftCategory = Categories[Left.Kind] or "Operation"
	const RightCategory = Categories[Right.Kind] or "Operation"

	return LeftCategory ~= RightCategory or LeftCategory == "Function" or LeftCategory == "Control"
end

-- The statement with a blank line in front, unless its gap holds a comment or a line break already.
const function Separate<T>(Statement: T): T
	const Leading = Trivia.Leading(Statement)

	for _, Item in Leading do
		if Trivia.IsComment(Item) or Trivia.ContainsNewLine({Item}) then
			return Statement
		end
	end

	const Padded = table.clone(Leading)

	table.insert(Padded, 1, Style.NewLine())

	return Trivia.WithLeading(Statement, Padded)
end

const function VisitBlock(State: nil, Node: unknown): unknown
	const Block = Node :: Tree.Block
	const Statements = table.clone(Block.Statements)
	local Changed = false

	for Index = 2, #Statements do
		if NeedsGroupBreak(Block.Statements[Index - 1], Statements[Index]) then
			const Separated = Separate(Statements[Index])

			Changed = Changed or Separated ~= Statements[Index]
			Statements[Index] = Separated
		end
	end

	const Previous = Block.Statements[#Block.Statements]
	local Last = Block.Last

	if Last and Previous and NeedsGroupBreak(Previous, Last) then
		const Separated = Separate(Last)

		Changed = Changed or Separated ~= Last
		Last = Separated
	end

	if not Changed then
		return Node
	end

	const Copy = table.clone(Block)

	Copy.Statements = Statements
	Copy.Last = Last

	return Copy
end

const function Padding(Ast: Tree.Ast): Tree.Ast
	return Walk(Ast, {Block = VisitBlock} :: Walk.Hooks<nil>, nil) :: Tree.Ast
end

return Padding
