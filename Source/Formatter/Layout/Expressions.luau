--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Lays out expressions the way StyLua does: operators and their spacing, parentheses that can go, indexes,
        if-expressions and interpolated strings, and long binary expressions hung over several lines at their
        operators.

    Design Notes:
        A hang puts each operator of the top operator's precedence at the start of its own line. The leftmost
        operand stays on the first line, so whatever holds it keeps the hanging levels from before the hang
        (Leftmost); source positions tell which sub-expression holds it, as StyLua's ranges do, and formatted
        tokens have positions 0 there too.
]]

const Rules = require("./Rules")
const Measure = require("./Measure")
const Space = require("./Space")
const Style = require("./Style")
const Tokens = require("./Tokens")
const Tree = require("@Formatter/Syntax/Tree")
const Trivia = require("./Trivia")

const Precedences = {
	["^"] = 12,
	["*"] = 10,
	["/"] = 10,
	["//"] = 10,
	["%"] = 10,
	["+"] = 9,
	["-"] = 9,
	[".."] = 8,
	[">"] = 3,
	[">="] = 3,
	["<"] = 3,
	["<="] = 3,
	["~="] = 3,
	["=="] = 3,
	["and"] = 2,
	["or"] = 1,
} :: {[string]: number}

type Context = Style.Context
type Shape = Space.Shape
type Token = Tree.Token
type Trivia = Tree.Trivia
type Expression = Tree.Expression

-- Where an expression sits, which decides the parentheses around it that must stay:
-- Prefix: called or indexed, so they always stay. Asserted: the value of `::`.
-- LeftOperand: left of a binary operator. PowerBase: left of `^`.
-- Operand: right of a binary operator, or after a unary one.
type Placement = "Standard" | "Prefix" | "Asserted" | "LeftOperand" | "PowerBase" | "Operand"

-- The leftmost operand of a hung expression: its source range and the hanging levels it is laid out at.
type Leftmost = {
	Start: number,
	End: number,
	Additional: number,
}

type Helpers = {
	-- Node laid out with its binary operators hung where needed.
	Hang: (Context, Expression, Shape, Placement, Leftmost?) -> Expression,
	-- Node, an operand under the operator Top, with operators of Top's precedence each starting a line.
	HangChain: (Context, Expression, Top: Token, Shape, Leftmost?, Placement) -> Expression,
}

const Helpers = {} :: Helpers

-- Operators

const function Precedence(Operator: Token): number
	return Precedences[Operator.Text]
end

const function IsRightAssociative(Operator: Token): boolean
	return Operator.Text == "^" or Operator.Text == ".."
end

const function FormatBinaryOperator(Context: Context, Operator: Token, Shape: Shape): Token
	return Tokens.Spaced(Tokens.FormatSymbol(Context, Operator, Operator.Text, Shape), true, true)
end

const function FormatUnaryOperator(Context: Context, Operator: Token, Shape: Shape): Token
	return Tokens.Spaced(Tokens.FormatSymbol(Context, Operator, Operator.Text, Shape), false, Operator.Text == "not")
end

const function LeftPlacement(Operator: Token): Placement
	return if Operator.Text == "^" then "PowerBase" else "LeftOperand"
end

-- Parentheses

-- Whether parentheses around Inner, placed as given, can be removed without changing the meaning.
const function CanDropParentheses(Inner: Expression, Placement: Placement): boolean
	if Inner.Kind == "Parentheses" then
		return true
	elseif Inner.Kind == "Unary" then
		if Placement == "PowerBase" or (Placement == "LeftOperand" and Inner.Operator.Text == "not") then
			return false
		end

		return CanDropParentheses(Inner.Operand, Placement)
	elseif Inner.Kind == "Binary" or Inner.Kind == "Call" or Inner.Kind == "IfExpression" then
		return false
	elseif Inner.Kind == "TypeAssertion" then
		return Placement ~= "Operand" and Placement ~= "LeftOperand" and Placement ~= "PowerBase"
	elseif Inner.Kind == "Literal" then
		return Inner.Token.Text ~= "..."
	end

	return true
end

-- The comments before `(` (each on its own indented line) and after `)` of parentheses being removed.
const function ParenthesesComments(Context: Context, Node: Tree.Parentheses, Shape: Shape): ({Trivia}, {Trivia})
	const Leading: {Trivia} = {}

	for _, Comment in Trivia.Comments(Node.Open.Leading) do
		table.insert(Leading, Style.Indent(Context, Shape))
		table.insert(Leading, Comment)
		table.insert(Leading, Style.NewLine())
	end

	return Leading, Trivia.SpacePrefixedComments(Node.Close.Trailing)
end

const function IsString(Node: Expression): boolean
	if Node.Kind == "Literal" then
		return Node.Token.Kind == "String"
	elseif Node.Kind == "InterpolatedString" then
		return true
	elseif Node.Kind == "Parentheses" then
		return IsString(Node.Inner)
	end

	return false
end

-- Operand of a unary minus, wrapped in parentheses when it starts with a minus too, since `--` starts a comment.
const function WrapDoubleMinus(Operator: Token, Operand: Expression): Expression
	if Operator.Text ~= "-" then
		return Operand
	end

	const Inner = if Operand.Kind == "Parentheses" then Operand.Inner else nil
	const StartsWithMinus = (Operand.Kind == "Unary" and Operand.Operator.Text == "-")
		or (Inner ~= nil and Inner.Kind == "Unary" and Inner.Operator.Text == "-")

	if not StartsWithMinus then
		return Operand
	end

	const Stripped, Comments = Trivia.TakeTrailingComments(Operand)

	return {
		Kind = "Parentheses",
		Open = Tokens.Symbol("("),
		Inner = Stripped,
		Close = Tokens.Symbol(")", {}, Comments),
	} :: Tree.Parentheses
end

-- If-expressions

-- `then <value>` or `else <value>`, with the value hung when it is too wide or holds comments.
const function FormatTokenValue(Context: Context, Keyword: Token, Value: Expression, Shape: Shape): (Token, Expression)
	const Formatted = Tokens.Format(Context, Keyword, Shape)
	const ValueShape = Space.Add(Shape, #Formatted.Text + 1)
	const FormattedValue = Rules.Expression(Context, Value, ValueShape)

	const Multiline = Space.OverBudget(Space.TakeFirstLine(Shape, FormattedValue))
		or Trivia.HasTrailingComments(Keyword, "All")
		or Trivia.ContainsComments(Trivia.StripTrailing(Value))
	const NewLineAfter = Trivia.HasTrailingComments(Keyword, "Single") or Trivia.HasLeadingComments(Value, "Single")
	const FormattedKeyword =
		Trivia.AppendTrailing(Formatted, {if NewLineAfter then Style.NewLine() else Style.Spaces(1)})

	if not Multiline then
		return FormattedKeyword, FormattedValue
	elseif NewLineAfter then
		const Hanging = Space.IncrementAdditionalIndent(Space.Reset(Shape))
		const Hung = Rules.HangExpression(Context, Value, Hanging, Rules.CalculateHangLevel(Value))

		return FormattedKeyword, Trivia.AppendLeading(Hung, {Style.Indent(Context, Hanging)})
	end

	return FormattedKeyword, Rules.HangExpression(Context, Value, ValueShape, Rules.CalculateHangLevel(Value))
end

-- An `elseif` laid out on one line, comments not considered.
const function FormatElseIfSingleLine(Context: Context, Node: Tree.ElseIfExpression, Shape: Shape): Tree.ElseIfExpression
	const Source = Node.Binding
	const Binding = if Source then Rules.ConditionBinding(Context, Source, Shape) else nil
	const BindingWidth = if Binding then Rules.ConditionBindingWidth(Binding) else 0
	const Condition =
		Rules.Expression(Context, Rules.RemoveConditionParentheses(Node.Condition), Space.Add(Shape, 7 + BindingWidth))
	const Then, Value = FormatTokenValue(
		Context,
		Node.Then,
		Node.Value,
		Space.Add(Space.TakeFirstLine(Shape, Condition), 13 + BindingWidth)
	)

	return {
		Kind = "ElseIfExpression",
		ElseIf = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.ElseIf, "elseif", Shape), false, true),
		Binding = Binding,
		Condition = Condition,
		Then = Trivia.AppendLeading(Then, {Style.Spaces(1)}),
		Value = Value,
	}
end

-- An `elseif` of a multiline if-expression: on one line when it fits, otherwise with its condition hung on the
-- next line and its `then` on the line after.
const function FormatElseIfMultiline(
	Context: Context,
	Node: Tree.ElseIfExpression,
	Shape: Shape,
	Hanging: Shape
): Tree.ElseIfExpression
	const SingleLine = FormatElseIfSingleLine(Context, Node, Hanging)

	if
		not Space.OverBudget(Space.TakeFirstLine(Hanging, SingleLine))
		and not Trivia.HasTrailingComments(Node.ElseIf, "All")
		and not Trivia.ContainsComments(Node.Condition)
		and not Trivia.ContainsComments(Node.Then)
	then
		return Trivia.AppendLeading(SingleLine, {Style.NewLine(), Style.Indent(Context, Hanging)})
	end

	local Keyword = Trivia.AppendLeading(
		Tokens.FormatSymbol(Context, Node.ElseIf, "elseif", Shape),
		{Style.NewLine(), Style.Indent(Context, Hanging)}
	)
	const ConditionShape = Space.IncrementAdditionalIndent(Space.Reset(Hanging))
	const Condition = Trivia.AppendLeading(
		Rules.HangExpression(Context, Rules.RemoveConditionParentheses(Node.Condition), ConditionShape, nil),
		{Style.NewLine(), Style.Indent(Context, ConditionShape)}
	)
	const ValueShape = Space.Add(Space.TakeFirstLine(Hanging, Condition), 13)
	const Then, Value = FormatTokenValue(Context, Node.Then, Node.Value, ValueShape)
	const Source = Node.Binding
	local Binding: Tree.ConditionBinding? = nil

	if Source then
		const Formatted = table.clone(Rules.ConditionBinding(Context, Source, ValueShape))

		Formatted.Equal = Trivia.WithTrailing(Formatted.Equal, {})
		Binding = Formatted
		Keyword = Trivia.AppendTrailing(Keyword, {Style.Spaces(1)})
	end

	return {
		Kind = "ElseIfExpression",
		ElseIf = Keyword,
		Binding = Binding,
		Condition = Condition,
		Then = Trivia.AppendLeading(Then, {Style.NewLine(), Style.Indent(Context, ValueShape)}),
		Value = Value,
	}
end

const function FormatIfExpression(Context: Context, Node: Tree.IfExpression, Shape: Shape): Tree.IfExpression
	const If = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.If, "if", Shape), false, true)
	const Source = Node.Binding
	const Binding = if Source then Rules.ConditionBinding(Context, Source, Shape) else nil
	const BindingWidth = if Binding then Rules.ConditionBindingWidth(Binding) else 0

	-- Everything on one line first.
	const Infinite = Space.WithInfiniteWidth(Shape)
	const Condition = Rules.Expression(Context, Rules.RemoveConditionParentheses(Node.Condition), Infinite)
	const Then = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Then, "then", Shape), true, true)
	const Value = Rules.Expression(Context, Node.Value, Infinite)
	const ElseIfs: {Tree.ElseIfExpression} = {}

	for _, ElseIf in Node.ElseIfs do
		table.insert(ElseIfs, FormatElseIfSingleLine(Context, ElseIf, Infinite))
	end

	const Else = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Else, "else", Shape), true, true)
	const ElseValue = Rules.Expression(Context, Node.ElseValue, Infinite)

	-- 15 = "if " + " then " + " else "
	local SingleLine = Space.Add(Shape, 15 + BindingWidth)

	SingleLine = Space.TakeFirstLine(SingleLine, Trivia.Strip(Condition))
	SingleLine = Space.TakeFirstLine(SingleLine, Trivia.Strip(Value))
	SingleLine = Space.TakeFirstLine(SingleLine, Tree.Print(ElseIfs))
	SingleLine = Space.TakeFirstLine(SingleLine, Trivia.Strip(ElseValue))

	local Multiline = Space.OverBudget(SingleLine)
		or Trivia.HasTrailingComments(Node.If, "All")
		or Trivia.ContainsComments(Node.Condition)
		or Trivia.ContainsComments(Node.Then)
		or Trivia.ContainsComments(Node.Value)
		or Trivia.ContainsComments(Node.Else)
		or Trivia.ContainsComments(Node.ElseIfs)
		or Trivia.HasInlineComments(Node.ElseValue)
		or Trivia.SpansMultipleLines(Condition)
		or Trivia.SpansMultipleLines(Value)
		or Trivia.SpansMultipleLines(ElseValue)

	for _, ElseIf in ElseIfs do
		Multiline = Multiline or Trivia.SpansMultipleLines(ElseIf)
	end

	if not Multiline then
		for Index, ElseIf in ElseIfs do
			ElseIfs[Index] = Trivia.AppendLeading(ElseIf, {Style.Spaces(1)})
		end

		return {
			Kind = "IfExpression",
			If = If,
			Binding = Binding,
			Condition = Condition,
			Then = Then,
			Value = Value,
			ElseIfs = ElseIfs,
			Else = Else,
			ElseValue = ElseValue,
		}
	end

	const HungCondition = Rules.HangExpressionTrailingNewLine(
		Context,
		Node.Condition,
		Space.IncrementAdditionalIndent(Space.Add(Shape, BindingWidth)),
		1
	)
	const Hanging = Space.IncrementAdditionalIndent(Space.Reset(Shape))
	const HungThen, HungValue = FormatTokenValue(Context, Node.Then, Node.Value, Hanging)
	const HungElseIfs: {Tree.ElseIfExpression} = {}

	for _, ElseIf in Node.ElseIfs do
		table.insert(HungElseIfs, FormatElseIfMultiline(Context, ElseIf, Shape, Hanging))
	end

	-- 5 = "else "
	const HungElse, HungElseValue = FormatTokenValue(Context, Node.Else, Node.ElseValue, Space.Add(Hanging, 5))

	return {
		Kind = "IfExpression",
		If = If,
		Binding = Binding,
		Condition = HungCondition,
		Then = Trivia.AppendLeading(HungThen, {Style.Indent(Context, Hanging)}),
		Value = HungValue,
		ElseIfs = HungElseIfs,
		Else = Trivia.PrependNewLineIndent(Context, HungElse, Hanging),
		ElseValue = HungElseValue,
	}
end

-- Other expressions

const function FormatInterpolatedString(
	Context: Context,
	Node: Tree.InterpolatedString,
	Shape: Shape
): Tree.InterpolatedString
	const Segments: {Tree.Segment} = {}
	local Current = Shape

	for _, Segment in Node.Segments do
		const Literal = Tokens.Format(Context, Segment.Literal, Current)

		Current = Space.Add(Current, #Tree.Print(Literal))

		local Value = Rules.Expression(Context, Segment.Value, Current)

		Current = Space.TakeLastLine(Current, Value)

		-- `{{` is not valid, so a table gets a space before it.
		if Value.Kind == "Table" then
			Value = Trivia.AppendLeading(Value, {Style.Spaces(1)})
		end

		table.insert(Segments, {Kind = "Segment", Literal = Literal, Value = Value} :: Tree.Segment)
	end

	return {Kind = "InterpolatedString", Segments = Segments, Last = Tokens.Format(Context, Node.Last, Current)}
end

const function FormatBracketIndex(Context: Context, Node: Tree.BracketIndex, Shape: Shape): Tree.BracketIndex
	if
		Trivia.HasTrailingComments(Node.Open, "All")
		or Trivia.ContainsComments(Node.Key)
		or Trivia.HasLeadingComments(Node.Close, "All")
	then
		const Inner = Space.IncrementAdditionalIndent(Space.Reset(Shape))

		return {
			Kind = "BracketIndex",
			Open = Trivia.AppendTrailing(
				Tokens.FormatSymbol(Context, Node.Open, "[", Shape),
				{Style.NewLine(), Style.Indent(Context, Inner)}
			),
			Key = Trivia.AppendTrailing(Rules.Expression(Context, Node.Key, Inner), {Style.NewLine()}),
			Close = Trivia.AppendLeading(Tokens.FormatEnd(Context, Node.Close, true, Shape), {Style.Indent(Context, Shape)}),
		}
	end

	local Key: Expression

	-- `[[[x]]]` would not parse, so a long string key gets spaces around it: `[ [[x]] ]`.
	if Rules.IsBracketsString(Node.Key) then
		Key = Trivia.AppendTrailing(
			Trivia.AppendLeading(Rules.Expression(Context, Node.Key, Space.Add(Shape, 2)), {Style.Spaces(1)}),
			{Style.Spaces(1)}
		)
	else
		Key = Rules.Expression(Context, Node.Key, Space.Add(Shape, 1))
	end

	return {
		Kind = "BracketIndex",
		Open = Tokens.Format(Context, Node.Open, Shape),
		Key = Key,
		Close = Tokens.Format(Context, Node.Close, Shape),
	}
end

-- The width of ` :: T` after an asserted value, laid out on one line (0 when it spans lines).
const function CastWidth(Context: Context, Node: Tree.TypeAssertion): number
	const Width, OneLine = Measure(Context, "Cast", Node, function(Unlimited: Shape): unknown
		const Operator, Type = Rules.TypeCast(Context, Node.Operator, Node.Type, Unlimited)

		return {Operator, Type}
	end)

	-- 1 for the space before `::`, which the measure leaves out with the outer trivia.
	return if OneLine then Width + 1 else 0
end

-- Node laid out on one line where it can be.
const function Format(Context: Context, Node: Expression, Placement: Placement, Shape: Shape): Expression
	if Node.Kind == "Function" then
		return Rules.AnonymousFunction(Context, Node, Shape)
	elseif Node.Kind == "Call" then
		return Rules.Call(Context, Node, Shape)
	elseif Node.Kind == "IfExpression" then
		return FormatIfExpression(Context, Node, Shape)
	elseif Node.Kind == "Literal" then
		return {Kind = "Literal", Token = Tokens.Format(Context, Node.Token, Shape)} :: Tree.Literal
	elseif Node.Kind == "InterpolatedString" then
		return FormatInterpolatedString(Context, Node, Shape)
	elseif Node.Kind == "Table" then
		return Rules.Table(Context, Node, Shape)
	elseif Node.Kind == "Name" or Node.Kind == "Index" then
		return Rules.Variable(Context, Node, Shape)
	elseif Node.Kind == "TypeAssertion" then
		-- A table leaves room for the assertion after its `}`.
		const Value = if Node.Value.Kind == "Table"
			then Rules.Table(Context, Node.Value, Shape, CastWidth(Context, Node))
			else Format(Context, Node.Value, "Asserted", Shape)
		const Operator, Type = Rules.TypeCast(Context, Node.Operator, Node.Type, Shape)

		return {Kind = "TypeAssertion", Value = Value, Operator = Operator, Type = Type} :: Tree.TypeAssertion
	elseif Node.Kind == "Parentheses" then
		if CanDropParentheses(Node.Inner, Placement) and Placement ~= "Prefix" and Placement ~= "Asserted" then
			const Leading, Trailing = ParenthesesComments(Context, Node, Shape)

			return Trivia.AppendTrailing(
				Trivia.AppendLeading(Format(Context, Node.Inner, "Standard", Shape), Leading),
				Trailing
			)
		end

		return {
			Kind = "Parentheses",
			Open = Tokens.Format(Context, Node.Open, Shape),
			Inner = Format(Context, Node.Inner, "Standard", Space.Add(Shape, 1)),
			Close = Tokens.Format(Context, Node.Close, Shape),
		} :: Tree.Parentheses
	elseif Node.Kind == "Unary" then
		const Operator = FormatUnaryOperator(Context, Node.Operator, Shape)
		const Operand =
			Format(Context, Node.Operand, "Operand", Space.Add(Shape, #Tree.Print(Trivia.StripLeading(Operator))))

		return {Kind = "Unary", Operator = Operator, Operand = WrapDoubleMinus(Operator, Operand)} :: Tree.Unary
	end

	local Left = Format(Context, Node.Left, LeftPlacement(Node.Operator), Shape)
	local Operator = Node.Operator

	-- Block comments around an operator follow the left operand, where hanging the operator puts them (so the
	-- layout is the same whether or not an earlier pass hung it).
	if Trivia.TokenContainsComments(Operator) and not Trivia.TokenContainsComments(Operator, "Single") then
		Left = Trivia.AppendTrailing(Left, Trivia.SpacePrefixedComments(Operator.Leading))
		Left = Trivia.AppendTrailing(Left, Trivia.SpacePrefixedComments(Operator.Trailing))
		Operator = Trivia.Strip(Operator)
	end

	Operator = FormatBinaryOperator(Context, Operator, Shape)
	const Right =
		Format(Context, Node.Right, "Operand", Space.Add(Space.TakeLastLine(Shape, Left), #Tree.Print(Operator)))

	return {Kind = "Binary", Left = Left, Operator = Operator, Right = Right} :: Tree.Binary
end

-- Hanging

-- Operator moved to the start of a new line indented for Shape, after its comments and the comments leading
-- Right, each on its own line.
const function HangOperator(Context: Context, Operator: Token, Shape: Shape, Right: Expression): Token
	const Leading: {Trivia} = {}

	for _, Comment in Trivia.LeadingComments(Operator) do
		table.insert(Leading, Style.NewLine())
		table.insert(Leading, Style.Indent(Context, Shape))
		table.insert(Leading, Comment)
	end

	for _, Item in Trivia.TrailingComments(Operator) do
		table.insert(Leading, Item)
	end

	for _, Comment in Trivia.LeadingComments(Right) do
		table.insert(Leading, Style.NewLine())
		table.insert(Leading, Style.Indent(Context, Shape))
		table.insert(Leading, Comment)
	end

	table.insert(Leading, Style.NewLine())
	table.insert(Leading, Style.Indent(Context, Shape))

	return Trivia.WithTrailing(Trivia.WithLeading(Operator, Leading), {Style.Spaces(1)})
end

-- The width of an operand laid out on one line; one that cannot be counts as too wide for any line. StyLua
-- measures the operand's source text instead, so formatting its output could hang it differently.
const function OperandWidth(Context: Context, Node: Expression): number
	-- As in StyLua, an operand spanning lines counts all of its text.
	return (Measure(Context, "Operand", Node, function(Unlimited: Shape): unknown
		return Format(Context, Node, "Operand", Unlimited)
	end))
end

-- The width of the operators of Top's precedence (or higher, same associativity) at the top of Node, with the
-- operands between them; 0 when Node's top operator binds looser than Top.
const function ChainWidth(Context: Context, Node: Expression, Top: Token): number
	if Node.Kind ~= "Binary" then
		return OperandWidth(Context, Node)
	end

	const Operator = Node.Operator

	if Precedence(Operator) < Precedence(Top) or IsRightAssociative(Operator) ~= IsRightAssociative(Top) then
		return 0
	elseif IsRightAssociative(Operator) then
		return ChainWidth(Context, Node.Right, Top) + #Operator.Text + 2 + OperandWidth(Context, Node.Left)
	end

	return ChainWidth(Context, Node.Left, Top) + #Operator.Text + 2 + OperandWidth(Context, Node.Right)
end

-- Whether comments sit between the operands of Top's precedence at the top of Node.
const function ChainHasComments(Node: Expression, Top: Token): boolean
	if Node.Kind ~= "Binary" or Precedence(Node.Operator) ~= Precedence(Top) then
		return false
	end

	return Trivia.TokenContainsComments(Node.Operator)
		or Trivia.HasLeadingComments(Node.Right, "All")
		or Trivia.HasTrailingComments(Node.Left, "All")
		or ChainHasComments(Node.Left, Top)
		or ChainHasComments(Node.Right, Top)
end

-- The source byte range of Node.
const function RangeOf(Node: Expression): (number, number)
	const First = Tree.FirstToken(Node) :: Token
	const Last = Tree.LastToken(Node) :: Token

	return First.Start, Last.End
end

-- The leftmost operand of Node in Placement, looking through parentheses the layout drops (they are not in the
-- output, so formatting it again finds the same operand).
const function FindLeftmost(Node: Expression, Additional: number, Placement: Placement): Leftmost
	if Node.Kind == "Binary" then
		return FindLeftmost(Node.Left, Additional, LeftPlacement(Node.Operator))
	elseif Node.Kind == "Parentheses" and CanDropParentheses(Node.Inner, Placement) then
		return FindLeftmost(Node.Inner, Additional, "Standard")
	end

	const Start, End = RangeOf(Node)

	return {Start = Start, End = End, Additional = Additional}
end

-- Shape for Node: back at the leftmost operand's hanging levels when Node holds that operand.
const function LeftmostShape(Leftmost: Leftmost?, Shape: Shape, Node: Expression): Shape
	if not Leftmost then
		return Shape
	end

	const Start, End = RangeOf(Node)

	if Leftmost.Start >= Start and Leftmost.End <= End then
		return Space.WithAdditionalIndent(Shape, Leftmost.Additional)
	end

	return Shape
end

const function PrecedenceLevel(Node: Expression): number
	return if Node.Kind == "Binary" then Precedence(Node.Operator) else 0
end

-- Whether Node's top operator was moved onto a new line.
const function DidHang(Node: Expression): boolean
	return Node.Kind == "Binary" and Trivia.ContainsNewLine(Node.Operator.Leading)
end

function Helpers.HangChain(
	Context: Context,
	Node: Expression,
	Top: Token,
	Shape: Shape,
	Leftmost: Leftmost?,
	Placement: Placement
): Expression
	if Node.Kind ~= "Binary" then
		return Helpers.Hang(Context, Node, Shape, Placement, Leftmost)
	end

	const Operator = Node.Operator
	const SameLevel = Precedence(Operator) == Precedence(Top)
		and IsRightAssociative(Operator) == IsRightAssociative(Top)
	const TestShape = if SameLevel then Shape else Space.IncrementAdditionalIndent(Shape)
	const OverWidth =
		Space.OverBudget(Space.Add(LeftmostShape(Leftmost, TestShape, Node), ChainWidth(Context, Node, Operator)))

	if not (SameLevel or OverWidth or ChainHasComments(Node, Operator)) then
		-- Comments deeper in the chain still need their part hung.
		const Left = if Trivia.ContainsComments(Node.Left)
			then Helpers.HangChain(Context, Node.Left, Operator, Shape, Leftmost, Placement)
			else Format(Context, Node.Left, LeftPlacement(Operator), Shape)
		const Right = if Trivia.ContainsComments(Node.Right)
			then Helpers.HangChain(Context, Node.Right, Operator, Shape, Leftmost, Placement)
			else Format(Context, Node.Right, "Operand", Shape)

		return {
			Kind = "Binary",
			Left = Left,
			Operator = FormatBinaryOperator(Context, Operator, Shape),
			Right = Right,
		} :: Tree.Binary
	end

	const ChainTop = if SameLevel then Top else Operator
	const RightShape = Space.Add(Space.Reset(TestShape), #Operator.Text + 1)
	local Left: Expression
	local Right: Expression

	if IsRightAssociative(Operator) then
		Left = if Trivia.ContainsComments(Node.Left)
			then Helpers.HangChain(Context, Node.Left, Operator, TestShape, Leftmost, Placement)
			else Format(Context, Node.Left, LeftPlacement(Operator), TestShape)
		Right = Helpers.HangChain(Context, Node.Right, ChainTop, RightShape, Leftmost, Placement)
	else
		Left = Helpers.HangChain(Context, Node.Left, ChainTop, TestShape, Leftmost, Placement)
		Right = if Trivia.ContainsComments(Node.Right)
			then Helpers.HangChain(Context, Node.Right, Operator, TestShape, Leftmost, Placement)
			else Format(Context, Node.Right, "Operand", RightShape)
	end

	return {
		Kind = "Binary",
		Left = Left,
		Operator = HangOperator(Context, Operator, TestShape, Node.Right),
		Right = Trivia.StripLeading(Right),
	} :: Tree.Binary
end

function Helpers.Hang(Context: Context, Node: Expression, Shape: Shape, Placement: Placement, Leftmost: Leftmost?): Expression
	if Node.Kind == "TypeAssertion" then
		-- The width of the assertion counts, so the value's parentheses hang when the whole does not fit.
		const ValueShape = Space.Add(Shape, CastWidth(Context, Node))
		const Value = Helpers.Hang(Context, Node.Value, ValueShape, "Asserted", Leftmost)
		const Operator, Type = Rules.TypeCast(Context, Node.Operator, Node.Type, Space.TakeLastLine(Shape, Value))

		return {Kind = "TypeAssertion", Value = Value, Operator = Operator, Type = Type} :: Tree.TypeAssertion
	elseif Node.Kind == "Parentheses" then
		if CanDropParentheses(Node.Inner, Placement) and Placement ~= "Prefix" and Placement ~= "Asserted" then
			-- Dropped parentheses are not in the output, so they leave the shape as it is.
			const Leading, Trailing = ParenthesesComments(Context, Node, Shape)

			return Trivia.AppendTrailing(
				Trivia.AppendLeading(Helpers.Hang(Context, Node.Inner, Shape, Placement, Leftmost), Leading),
				Trailing
			)
		end

		const Outer = LeftmostShape(Leftmost, Shape, Node)
		const Open = Tokens.Format(Context, Node.Open, Outer)
		const Close = Tokens.Format(Context, Node.Close, Outer)
		const Inner = Format(Context, Node.Inner, "Standard", Space.Add(Outer, 1))

		if
			not Trivia.ContainsComments(Node.Inner)
			and not Space.OverBudget(Space.Add(Outer, 2 + #Tree.Print(Inner)))
		then
			return {Kind = "Parentheses", Open = Open, Inner = Inner, Close = Close} :: Tree.Parentheses
		end

		const InnerShape = Space.IncrementAdditionalIndent(Space.Reset(Outer))

		return {
			Kind = "Parentheses",
			Open = Trivia.AppendTrailing(Open, {Style.NewLine(), Style.Indent(Context, InnerShape)}),
			Inner = Helpers.Hang(Context, Node.Inner, InnerShape, "Standard", nil),
			Close = Trivia.AppendLeading(Close, {Style.NewLine(), Style.Indent(Context, Outer)}),
		} :: Tree.Parentheses
	elseif Node.Kind == "Unary" then
		const Operator = FormatUnaryOperator(Context, Node.Operator, Shape)
		const OperandShape = Space.Add(Shape, #Tree.Print(Trivia.StripLeading(Operator)))
		const Operand = Helpers.Hang(Context, Node.Operand, OperandShape, "Operand", Leftmost)

		return {Kind = "Unary", Operator = Operator, Operand = WrapDoubleMinus(Operator, Operand)} :: Tree.Unary
	elseif Node.Kind ~= "Binary" then
		return Format(Context, Node, Placement, LeftmostShape(Leftmost, Shape, Node))
	end

	const Operator = Node.Operator
	const Left = Helpers.HangChain(Context, Node.Left, Operator, Shape, Leftmost, "Operand")
	const AfterLeft = Space.TakeLastLine(Shape, Left)
	const Current = Space.Add(AfterLeft, 1)
	local FormattedOperator = FormatBinaryOperator(Context, Operator, Current)
	local Right = Helpers.HangChain(
		Context,
		Node.Right,
		Operator,
		Space.Add(Current, #Operator.Text + 1),
		nil,
		"Standard"
	)

	if
		(DidHang(Left) and PrecedenceLevel(Left) >= Precedence(Operator))
		or (DidHang(Right) and PrecedenceLevel(Right) >= Precedence(Operator))
		or Trivia.TokenContainsComments(Operator)
		or Trivia.HasTrailingComments(Left, "All")
		-- ` op ` and the right operand.
		or Space.OverBudget(Space.Add(AfterLeft, #Operator.Text + 2 + OperandWidth(Context, Node.Right)))
	then
		const Hanging = Space.Add(Space.Reset(Shape), #Operator.Text + 1)

		FormattedOperator = HangOperator(Context, Operator, Shape, Node.Right)
		Right = Trivia.StripLeading(Helpers.HangChain(Context, Node.Right, Operator, Hanging, nil, "Standard"))
	end

	return {Kind = "Binary", Left = Left, Operator = FormattedOperator, Right = Right} :: Tree.Binary
end

-- Rules

function Rules.Expression(Context: Context, Node: Expression, Shape: Shape): Expression
	return Format(Context, Node, "Standard", Shape)
end

function Rules.HangExpression(Context: Context, Node: Expression, Shape: Shape, HangLevel: number?): Expression
	if HangLevel == nil then
		return Helpers.Hang(Context, Node, Shape, "Standard", nil)
	end

	return Helpers.Hang(
		Context,
		Node,
		Space.AddIndentLevel(Shape, HangLevel),
		"Standard",
		FindLeftmost(Node, Shape.Additional, "Standard")
	)
end

function Rules.HangExpressionTrailingNewLine(
	Context: Context,
	Node: Expression,
	Shape: Shape,
	HangLevel: number?
): Expression
	return Trivia.AppendTrailing(Rules.HangExpression(Context, Node, Shape, HangLevel), {Style.NewLine()})
end

function Rules.Prefix(Context: Context, Node: Tree.Prefix, Shape: Shape, Trailing: number): Tree.Prefix
	if Node.Kind == "Name" then
		return {Kind = "Name", Token = Tokens.Format(Context, Node.Token, Shape)} :: Tree.Name
	elseif Node.Inner.Kind == "Table" then
		-- `({ ... }).x`: the table leaves room for `)` and the suffixes after it.
		return {
			Kind = "Parentheses",
			Open = Tokens.Format(Context, Node.Open, Shape),
			Inner = Rules.Table(Context, Node.Inner, Space.Add(Shape, 1), 1 + Trailing),
			Close = Tokens.Format(Context, Node.Close, Shape),
		} :: Tree.Parentheses
	end

	const SingleLine = Format(Context, Node, "Prefix", Shape)

	if Space.OverBudget(Space.TakeFirstLine(Shape, Trivia.Strip(SingleLine))) and not IsString(Node) then
		return Helpers.Hang(Context, Node, Shape, "Prefix", nil) :: Tree.Prefix
	end

	return SingleLine :: Tree.Prefix
end

function Rules.Suffix(Context: Context, Node: Tree.Suffix, Shape: Shape, KeepParentheses: boolean): Tree.Suffix
	if Node.Kind == "AnonymousCall" or Node.Kind == "MethodCall" then
		return Rules.CallSuffix(Context, Node, Shape, KeepParentheses)
	elseif Node.Kind == "BracketIndex" then
		return FormatBracketIndex(Context, Node, Shape)
	elseif Node.Kind == "DotIndex" then
		const Dot, Name = Rules.DotName(Context, Node.Dot, Node.Name, Shape)

		return {Kind = "DotIndex", Dot = Dot, Name = Name} :: Tree.DotIndex
	end

	return Rules.TypeInstantiation(Context, Node, Shape)
end

function Rules.Variable(Context: Context, Node: Expression, Shape: Shape): Expression
	if Node.Kind == "Name" then
		return {Kind = "Name", Token = Tokens.Format(Context, Node.Token, Shape)} :: Tree.Name
	end

	-- An index is laid out as a call is; only the kind differs. A parenthesized target (which full-moon accepts and
	-- Luau rejects later) is a prefix without suffixes.
	if Node.Kind == "Parentheses" then
		return Rules.Call(Context, {Kind = "Call", Prefix = Node, Suffixes = {}}, Shape).Prefix
	end

	const Index = Node :: Tree.Index
	const Call = Rules.Call(Context, {Kind = "Call", Prefix = Index.Prefix, Suffixes = Index.Suffixes}, Shape)

	return {Kind = "Index", Prefix = Call.Prefix, Suffixes = Call.Suffixes} :: Tree.Index
end

function Rules.IsBracketsString(Node: Expression): boolean
	if Node.Kind == "Literal" then
		return Node.Token.Kind == "String" and string.byte(Node.Token.Text, 1) == 91
	elseif Node.Kind == "Parentheses" then
		return Rules.IsBracketsString(Node.Inner)
	elseif Node.Kind == "TypeAssertion" then
		return Rules.IsBracketsString(Node.Value)
	end

	return false
end

function Rules.DotName(Context: Context, Dot: Token, Name: Token, Shape: Shape): (Token, Token)
	const FormattedDot, Comments = Trivia.TakeTrailingComments(Tokens.Format(Context, Dot, Shape))
	const FormattedName, NameComments = Trivia.TakeLeadingComments(Tokens.Format(Context, Name, Shape))

	table.move(NameComments, 1, #NameComments, #Comments + 1, Comments)

	if #Comments == 0 then
		return FormattedDot, FormattedName
	end

	return Trivia.PrependNewLineIndent(Context, Trivia.AppendLeading(FormattedDot, Comments), Shape), FormattedName
end

return {}
