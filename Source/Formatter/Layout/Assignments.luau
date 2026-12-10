--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Lays out assignments, `local` and `const` declarations and compound assignments: on one line when they
        fit, otherwise trying hangs at the operators of the value or at the equal sign and keeping the shorter.

    Design Notes:
        StyLua keeps a declaration's names and their types in separate lists, laying the names out as a list of
        tokens and each type on its own; the names are split from their Parameter nodes to do the same, and joined
        back after.
]]

const Lists = require("./Lists")
const Rules = require("./Rules")
const Shapes = require("./Shapes")
const Space = require("./Space")
const Style = require("./Style")
const Tokens = require("./Tokens")
const Tree = require("@Formatter/Syntax/Tree")
const Trivia = require("./Trivia")

type Context = Style.Context
type Shape = Space.Shape
type Token = Tree.Token
type Trivia = Tree.Trivia
type List<T> = Tree.List<T>
type Expression = Tree.Expression

-- Width of "local " or "const ".
const KeywordWidth = 6
-- Width of " = ".
const EqualWidth = 3

-- Whether a call passes a function, or more than one table, in parenthesized arguments.
const function IsComplexCall(Node: Tree.Call): boolean
	for _, Suffix in Node.Suffixes do
		if Suffix.Kind ~= "AnonymousCall" and Suffix.Kind ~= "MethodCall" then
			continue
		end

		const Arguments = Suffix.Args

		if Arguments.Kind ~= "ArgumentList" then
			continue
		end

		local Tables = 0

		for _, Argument in Arguments.Arguments.Items do
			if Argument.Kind == "Function" then
				return true
			elseif Argument.Kind == "Table" then
				Tables += 1
			end
		end

		if Tables > 1 then
			return true
		end
	end

	return false
end

-- Whether a value is kept after the equal sign rather than hung there.
const function PreventsEqualHang(Node: Expression): boolean
	if Node.Kind == "Function" or Node.Kind == "IfExpression" then
		return true
	elseif Node.Kind == "Call" then
		return IsComplexCall(Node)
	elseif Node.Kind == "TypeAssertion" then
		return PreventsEqualHang(Node.Value)
	end

	return false
end

-- A table, or a table under a type assertion.
const function IsTable(Node: Expression): boolean
	return Node.Kind == "Table" or (Node.Kind == "TypeAssertion" and IsTable(Node.Value))
end

-- The values of an assignment too wide for one line, and the equal sign before them, from the layout that fits
-- best. Shape is where the values start after Equal.
const function AttemptTactics(Context: Context, Values: List<Expression>, Shape: Shape, Equal: Token): (List<Expression>, Token)
	if #Values.Items > 1 then
		const HungEqual = Rules.HangEqualToken(Context, Equal, Shape, true)
		const HangingShape = Space.IncrementAdditionalIndent(Space.Reset(Shape))
		const OneLine = Lists.Format(Context, Values, Space.WithInfiniteWidth(HangingShape), Rules.Expression)

		if
			not Trivia.ListHasInlineComments(Values :: List<unknown>, true)
			and not Space.OverBudget(Space.TakeFirstLine(HangingShape, Trivia.Strip(OneLine)))
		then
			return OneLine, HungEqual
		end

		-- One value per line, each hung further when it still does not fit.
		const Multiline = Lists.FormatMultiline(Context, Values, HangingShape, Rules.Expression, nil)
		const Result = {Kind = "List", Items = {}, Separators = Multiline.Separators} :: List<Expression>
		const ItemShape = Space.Reset(HangingShape)

		for Position, Formatted in Multiline.Items do
			if
				not Trivia.HasInlineComments(Formatted)
				and not Space.OverBudget(Space.TakeFirstLine(ItemShape, Trivia.StripLeading(Formatted)))
			then
				Result.Items[Position] = Formatted

				continue
			end

			const Original = Values.Items[Position]
			const Hung = Rules.HangExpression(Context, Original, ItemShape, Rules.CalculateHangLevel(Original))

			Result.Items[Position] = if Position == 1 then Hung else Trivia.PrependNewLineIndent(Context, Hung, ItemShape)
		end

		return Result, HungEqual
	end

	const Value = Values.Items[1]

	if Trivia.TokenContainsComments(Equal) or Trivia.HasLeadingComments(Value, "Single") then
		const HungEqual, Hung = Rules.HangAtEqualsDueToComments(Context, Equal, Value, Shape)

		return {Kind = "List", Items = {Hung}, Separators = {}}, HungEqual
	end

	const OneLine = Lists.Format(Context, Values, Shape, Rules.Expression)
	const OneLineShape = Space.TakeFirstLine(Shape, Trivia.StripTrailing(OneLine))

	if Shapes.CanHangExpression(Value) then
		const Hanging = Rules.HangList(Context, Values, Shape)
		const HangingShape = Space.TakeFirstLine(Shape, Trivia.Strip(Hanging))

		if Trivia.HasInlineComments(Value) or Space.UsedWidth(HangingShape) < Space.UsedWidth(OneLineShape) then
			return Hanging, Equal
		end

		return OneLine, Equal
	elseif PreventsEqualHang(Value) then
		return OneLine, Equal
	end

	-- Hang at the equal sign when that fits and takes fewer lines (counting the line it adds), or when the value
	-- does not fit after the sign.
	const HungEqual = Rules.HangEqualToken(Context, Equal, Shape, true)
	const EqualShape = Space.IncrementAdditionalIndent(Space.Reset(Shape))
	const AtEqual = Lists.Format(Context, Values, EqualShape, Rules.Expression)
	const AtEqualShape = Space.TakeFirstLine(EqualShape, Trivia.StripTrailing(AtEqual))
	const AtEqualText = Tree.Print(AtEqual)
	-- A table spanning lines saves lines at the equal sign only by breaking the tables inside it, which then stay
	-- broken after the sign too; so it hangs there only when it fits on the line.
	const SpanningTable = IsTable(Value) and string.find(Tree.Print(Trivia.Strip(AtEqual)), "\n", 1, true) ~= nil

	if
		(
			not Space.OverBudget(AtEqualShape)
			and not SpanningTable
			and #Space.Lines(AtEqualText) + 1 < #Space.Lines(Tree.Print(OneLine))
		) or Space.OverBudget(OneLineShape)
	then
		return AtEqual, HungEqual
	end

	return OneLine, Equal
end

-- The type of each declared name that has one, by position, and their total printed width.
const function FormatTypes(
	Context: Context,
	Names: List<Tree.Parameter>,
	Shape: Shape
): ({[number]: Tree.TypeSpecifier}, number)
	const Types: {[number]: Tree.TypeSpecifier} = {}
	local Width = 0

	for Position, Parameter in Names.Items do
		if Parameter.Type then
			const Formatted = Rules.TypeSpecifier(Context, Parameter.Type, Shape)

			Types[Position] = Formatted
			Width += #Tree.Print(Formatted)
		end
	end

	return Types, Width
end

const function NameTokens(Names: List<Tree.Parameter>): List<Token>
	const Result = {Kind = "List", Items = {}, Separators = Names.Separators} :: List<Token>

	for Position, Parameter in Names.Items do
		Result.Items[Position] = Parameter.Name
	end

	return Result
end

const function JoinTypes(Names: List<Token>, Types: {[number]: Tree.TypeSpecifier}): List<Tree.Parameter>
	const Result = {Kind = "List", Items = {}, Separators = Names.Separators} :: List<Tree.Parameter>

	for Position, Name in Names.Items do
		Result.Items[Position] = {Kind = "Parameter", Name = Name, Type = Types[Position]}
	end

	return Result
end

-- Hangs an expression one level deeper, except parentheses (or an operation or assertion on them), which hang
-- inside themselves.
function Rules.CalculateHangLevel(Node: Expression): number?
	if Node.Kind == "Parentheses" then
		return nil
	elseif Node.Kind == "Unary" then
		return Rules.CalculateHangLevel(Node.Operand)
	elseif Node.Kind == "TypeAssertion" then
		return Rules.CalculateHangLevel(Node.Value)
	end

	return 1
end

function Rules.HangList(Context: Context, Values: List<Expression>, Shape: Shape): List<Expression>
	const Result = {Kind = "List", Items = {}, Separators = {}} :: List<Expression>

	for Position, Value in Values.Items do
		const Hung = Rules.HangExpression(Context, Value, Shape, Rules.CalculateHangLevel(Value))
		const Separator = Values.Separators[Position]

		Result.Items[Position] = if Position == 1 then Hung else Trivia.AppendLeading(Hung, {Style.Indent(Context, Shape)})

		if Separator then
			Result.Separators[Position] =
				Trivia.AppendTrailing(Tokens.FormatSymbol(Context, Separator, ",", Shape), {Style.NewLine()})
		end
	end

	return Result
end

function Rules.HangEqualToken(Context: Context, Equal: Token, Shape: Shape, IndentFirstItem: boolean): Token
	const Trailing = Trivia.SpacePrefixedComments(Equal.Trailing)

	table.insert(Trailing, Style.NewLine())

	if IndentFirstItem then
		table.insert(Trailing, Style.Indent(Context, Space.IncrementAdditionalIndent(Shape)))
	end

	return Trivia.WithTrailing(Equal, Trailing)
end

function Rules.HangAtEqualsDueToComments(Context: Context, Equal: Token, Value: Expression, Shape: Shape): (Token, Expression)
	const HungEqual = Rules.HangEqualToken(Context, Equal, Shape, false)
	const ValueShape = Space.IncrementAdditionalIndent(Space.Reset(Shape))
	const Formatted = if Trivia.HasInlineComments(Trivia.Strip(Value))
		then Rules.HangExpression(Context, Value, ValueShape, nil)
		else Rules.Expression(Context, Value, ValueShape)
	const Stripped, Comments = Trivia.TakeLeadingComments(Formatted)
	const Leading: {Trivia} = {}

	for _, Comment in Comments do
		table.insert(Leading, Style.Indent(Context, ValueShape))
		table.insert(Leading, Comment)
		table.insert(Leading, Style.NewLine())
	end

	table.insert(Leading, Style.Indent(Context, ValueShape))

	return HungEqual, Trivia.WithLeading(Stripped, Leading)
end

function Rules.AssignmentNoTrivia(Context: Context, Node: Tree.Assignment, Shape: Shape): Tree.Assignment
	const ContainsComments = Trivia.TokenContainsComments(Node.Equal)
		or Trivia.ListHasInlineComments(Node.Values :: List<unknown>, true)
	local Targets = Lists.TryFormat(Context, Node.Targets, Space.WithInfiniteWidth(Shape), Rules.Variable, 1)
	local Equal = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Equal, "=", Shape), true, true)
	local Values = Lists.Format(Context, Node.Values, Space.WithInfiniteWidth(Shape), Rules.Expression)
	local Current = Shape

	-- A comment ending the targets puts the equal sign on the next line; 2 for "= ".
	if Trivia.HasTrailingComments(Targets, "Single") then
		Current = Space.Add(Space.IncrementAdditionalIndent(Space.Reset(Shape)), 2)
		Equal = Trivia.PrependNewLineIndent(Context, Equal, Current)
	end

	const TargetsWidth = #Tree.Print(Trivia.StripLeading(Targets)) + EqualWidth

	if ContainsComments or Space.OverBudget(Space.Add(Current, TargetsWidth + #Tree.Print(Trivia.StripTrailing(Values)))) then
		Targets = Lists.TryFormat(Context, Node.Targets, Current, Rules.Variable, 1)

		const ValuesShape = Space.Add(Current, #Tree.Print(Trivia.StripLeading(Targets)) + EqualWidth)

		Values, Equal = AttemptTactics(Context, Node.Values, ValuesShape, Equal)
	end

	return {Kind = "Assignment", Targets = Targets, Equal = Equal, Values = Values}
end

function Rules.Assignment(Context: Context, Node: Tree.Assignment, Shape: Shape): Tree.Assignment
	const Formatted = Trivia.AppendLeading(Rules.AssignmentNoTrivia(Context, Node, Shape), {Style.Indent(Context, Shape)})

	return Trivia.AppendTrailing(Formatted, {Style.NewLine()})
end

function Rules.LocalNoTrivia(Context: Context, Node: Tree.Local, Shape: Shape): Tree.Local
	const Keyword = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Keyword, Node.Keyword.Text, Shape), false, true)
	const Names = NameTokens(Node.Names)
	const SourceEqual = Node.Equal

	if not SourceEqual then
		const NamesShape = Space.Add(Shape, KeywordWidth)
		const NameList = Lists.TryFormat(Context, Names, NamesShape, Tokens.Format, 1)
		const Types = FormatTypes(Context, Node.Names, NamesShape)

		return {Kind = "Local", Keyword = Keyword, Names = JoinTypes(NameList, Types), Equal = nil, Values = Node.Values}
	end

	const ContainsComments = Trivia.TokenContainsComments(SourceEqual)
		or Trivia.ListHasInlineComments(Node.Values :: List<unknown>, true)
	local NameList = Lists.TryFormat(Context, Names, Space.WithInfiniteWidth(Shape), Tokens.Format, 1)
	local Equal = Tokens.Spaced(Tokens.FormatSymbol(Context, SourceEqual, "=", Shape), true, true)
	local Values = Lists.Format(Context, Node.Values, Space.WithInfiniteWidth(Shape), Rules.Expression)
	const Types, TypesWidth = FormatTypes(Context, Node.Names, Shape)
	const LastType = Types[#Node.Names.Items]
	local Current = Shape

	-- A comment ending the names (or the last name's type) puts the equal sign on the next line; 2 for "= ".
	if Trivia.HasTrailingComments(if LastType then LastType else NameList, "Single") then
		Current = Space.Add(Space.IncrementAdditionalIndent(Space.Reset(Shape)), 2)
		Equal = Trivia.PrependNewLineIndent(Context, Equal, Current)
	end

	const NamesWidth = #Tree.Print(Trivia.StripLeading(NameList)) + KeywordWidth + EqualWidth + TypesWidth

	if ContainsComments or Space.OverBudget(Space.Add(Current, NamesWidth + #Tree.Print(Trivia.StripTrailing(Values)))) then
		NameList = Lists.TryFormat(Context, Names, Current, Tokens.Format, 1)

		const ValuesShape =
			Space.Add(Current, #Tree.Print(Trivia.StripLeading(NameList)) + KeywordWidth + EqualWidth + TypesWidth)

		Values, Equal = AttemptTactics(Context, Node.Values, ValuesShape, Equal)
	end

	return {Kind = "Local", Keyword = Keyword, Names = JoinTypes(NameList, Types), Equal = Equal, Values = Values}
end

function Rules.Local(Context: Context, Node: Tree.Local, Shape: Shape): Tree.Local
	const Formatted = Trivia.AppendLeading(Rules.LocalNoTrivia(Context, Node, Shape), {Style.Indent(Context, Shape)})

	return Trivia.AppendTrailing(Formatted, {Style.NewLine()})
end

function Rules.CompoundAssignment(Context: Context, Node: Tree.CompoundAssignment, Shape: Shape): Tree.CompoundAssignment
	const Target = Trivia.AppendLeading(Rules.Variable(Context, Node.Target, Shape), {Style.Indent(Context, Shape)})
	const Operator = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Operator, Node.Operator.Text, Shape), true, true)
	const ValueShape = Space.Add(Shape, #Tree.Print(Trivia.StripLeading(Target)) + #Tree.Print(Operator))
	const Value = Trivia.AppendTrailing(Rules.Expression(Context, Node.Value, ValueShape), {Style.NewLine()})

	return {Kind = "CompoundAssignment", Target = Target, Operator = Operator, Value = Value}
end

return {}
