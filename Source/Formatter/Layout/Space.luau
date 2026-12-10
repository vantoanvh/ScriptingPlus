--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The room left on the current line while laying out code: the indent (block levels plus hanging levels),
        the width already used after it, and the column limit. Layout decisions ask whether text fits.

    Invariants:
        - A Shape is never changed; every operation returns a new one.
        - Widths are bytes, as StyLua measures them.

    Design Notes:
        Text is split into lines the way Rust's `str::lines` does (a final new line ends the last line instead of
        starting an empty one, and a `\r` before a new line is not part of the line), since StyLua measures that way.
]]

const Tree = require("@Formatter/Syntax/Tree")

export type Shape = {
	-- Indent levels from enclosing blocks.
	Block: number,
	-- Indent levels from hanging (continued) lines.
	Additional: number,
	-- Width of one indent level.
	IndentWidth: number,
	-- Width used on the current line after the indent.
	Offset: number,
	ColumnWidth: number,
	-- Set while trying a layout with StyLua's simple heuristics.
	Simple: boolean,
}

const function New(IndentWidth: number, ColumnWidth: number): Shape
	return {Block = 0, Additional = 0, IndentWidth = IndentWidth, Offset = 0, ColumnWidth = ColumnWidth, Simple = false}
end

const function Add(Shape: Shape, Width: number): Shape
	const Copy = table.clone(Shape)

	Copy.Offset += Width

	return Copy
end

const function Reset(Shape: Shape): Shape
	const Copy = table.clone(Shape)

	Copy.Offset = 0

	return Copy
end

const function WithColumnWidth(Shape: Shape, ColumnWidth: number): Shape
	const Copy = table.clone(Shape)

	Copy.ColumnWidth = ColumnWidth

	return Copy
end

const function WithInfiniteWidth(Shape: Shape): Shape
	return WithColumnWidth(Shape, math.huge)
end

const function WithSimpleHeuristics(Shape: Shape): Shape
	const Copy = table.clone(Shape)

	Copy.Simple = true

	return Copy
end

const function IncrementBlockIndent(Shape: Shape): Shape
	const Copy = table.clone(Shape)

	Copy.Block += 1

	return Copy
end

-- Sets the hanging levels to Additional.
const function WithAdditionalIndent(Shape: Shape, Additional: number): Shape
	const Copy = table.clone(Shape)

	Copy.Additional = Additional

	return Copy
end

-- Adds Amount hanging levels.
const function AddIndentLevel(Shape: Shape, Amount: number): Shape
	return WithAdditionalIndent(Shape, Shape.Additional + Amount)
end

const function IncrementAdditionalIndent(Shape: Shape): Shape
	return WithAdditionalIndent(Shape, Shape.Additional + 1)
end

-- Copies the indent levels of From.
const function WithIndentOf(Shape: Shape, From: Shape): Shape
	const Copy = table.clone(Shape)

	Copy.Block = From.Block
	Copy.Additional = From.Additional

	return Copy
end

const function IndentWidth(Shape: Shape): number
	return (Shape.Block + Shape.Additional) * Shape.IndentWidth
end

const function UsedWidth(Shape: Shape): number
	return IndentWidth(Shape) + Shape.Offset
end

const function OverBudget(Shape: Shape): boolean
	return UsedWidth(Shape) > Shape.ColumnWidth
end

-- The lines of Text as Rust's `str::lines` gives them.
const function Lines(Text: string): {string}
	const Result: {string} = {}

	if Text == "" then
		return Result
	end

	const Body = if string.byte(Text, -1) == 10 then string.sub(Text, 1, -2) else Text

	for Line in string.gmatch(`{Body}\n`, "([^\n]*)\n") do
		table.insert(Result, if string.byte(Line, -1) == 13 then string.sub(Line, 1, -2) else Line)
	end

	return Result
end

const function TextOf(Value: unknown): string
	return if type(Value) == "string" then Value else Tree.Print(Value)
end

-- Adds the width of the first line of Value (a node, token or text).
const function TakeFirstLine(Shape: Shape, Value: unknown): Shape
	const Text = TextOf(Value)
	const NewLine = string.find(Text, "\n", 1, true)
	local Line = if NewLine then string.sub(Text, 1, NewLine - 1) else Text

	if string.byte(Line, -1) == 13 then
		Line = string.sub(Line, 1, -2)
	end

	return Add(Shape, #Line)
end

-- Moves past Value: onto its last line, at the start of a line when Value spans several.
const function TakeLastLine(Shape: Shape, Value: unknown): Shape
	const Lines = Lines(TextOf(Value))
	const Last = Lines[#Lines] or ""

	if #Lines > 1 then
		return Add(Reset(Shape), #Last)
	end

	return Add(Shape, #Last)
end

-- Whether any line of Node, printed without its comments, goes past the column limit.
const function TestOverBudget(Shape: Shape, Node: unknown): boolean
	const Parts: {string} = {}

	Tree.EachToken(Node, function(Token: Tree.Token)
		for _, Trivia in Token.Leading do
			if Trivia.Kind == "Whitespace" then
				table.insert(Parts, Trivia.Text)
			end
		end

		table.insert(Parts, Token.Text)

		for _, Trivia in Token.Trailing do
			if Trivia.Kind == "Whitespace" then
				table.insert(Parts, Trivia.Text)
			end
		end
	end)

	for Index, Line in Lines(table.concat(Parts)) do
		if OverBudget(Add(if Index == 1 then Shape else Reset(Shape), #Line)) then
			return true
		end
	end

	return false
end

return {
	New = New,
	Add = Add,
	Reset = Reset,
	WithColumnWidth = WithColumnWidth,
	WithInfiniteWidth = WithInfiniteWidth,
	WithSimpleHeuristics = WithSimpleHeuristics,
	IncrementBlockIndent = IncrementBlockIndent,
	IncrementAdditionalIndent = IncrementAdditionalIndent,
	AddIndentLevel = AddIndentLevel,
	WithAdditionalIndent = WithAdditionalIndent,
	WithIndentOf = WithIndentOf,
	IndentWidth = IndentWidth,
	UsedWidth = UsedWidth,
	OverBudget = OverBudget,
	Lines = Lines,
	TakeFirstLine = TakeFirstLine,
	TakeLastLine = TakeLastLine,
	TestOverBudget = TestOverBudget,
}
