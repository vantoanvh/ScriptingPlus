--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Lays out table constructors on one line or one field per line, and provides the brace and field-list
        layouts that table types share with them.

    Design Notes:
        Whether a table fits on one line is guessed from the source distance between its braces, as StyLua does:
        laying the table out to measure it costs exponential time in its nesting depth. Single-line comments after
        a field move after its comma; the field formatter hands them back for that.
]]

const Rules = require("./Rules")
const Measure = require("./Measure")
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
type TableKind = Rules.TableKind
type FieldFormatter<T> = Rules.FieldFormatter<T>

const function WithoutNewLines(List: {Trivia}): {Trivia}
	const Result: {Trivia} = {}

	for _, Item in List do
		if not Trivia.IsNewLine(Item) then
			table.insert(Result, Item)
		end
	end

	return Result
end

-- A field's value, hung at its operators when that is shorter or the single line is too wide. Its multiline
-- comments stay; its single-line comments are dropped, as the caller moves them after the comma.
const function FormatFieldValue(Context: Context, Value: Expression, Shape: Shape): Expression
	const Comments = Trivia.TrailingComments(Value, "Multiline")

	if not Shapes.CanHangExpression(Value) then
		return Trivia.WithTrailing(Rules.Expression(Context, Value, Shape), Comments)
	end

	const Hanging = Trivia.WithTrailing(Rules.HangExpression(Context, Value, Shape, 1), Comments)

	if Trivia.HasInlineComments(Value) then
		return Hanging
	end

	const SingleLine = Trivia.WithTrailing(Rules.Expression(Context, Value, Shape), Comments)

	if
		Space.TestOverBudget(Shape, SingleLine)
		or #Space.Lines(Tree.Print(Hanging)) < #Space.Lines(Tree.Print(SingleLine))
	then
		return Hanging
	end

	return SingleLine
end

-- The equal sign and value of a keyed field: hung at the sign when single-line comments lead the value, otherwise
-- the value laid out from ValueShape.
const function FormatKeyedValue(
	Context: Context,
	Equal: Token,
	Value: Expression,
	Shape: Shape,
	ValueShape: Shape
): (Token, Expression)
	if not Trivia.HasLeadingComments(Value, "Single") then
		return Equal, FormatFieldValue(Context, Value, ValueShape)
	end

	const Comments = Trivia.TrailingComments(Value, "Multiline")
	const HungEqual, Hung = Rules.HangAtEqualsDueToComments(Context, Equal, Value, Shape)

	return HungEqual, Trivia.WithTrailing(Hung, Comments)
end

-- The leading trivia of a field key: its own, then the comments after the key and around the equal sign, each on
-- its own line before it (and the field's indent in a multiline table); and a new equal sign without comments.
const function MoveKeyComments(
	Context: Context,
	Leading: {Trivia},
	Trailing: {Trivia},
	Equal: Token,
	Kind: TableKind,
	Shape: Shape
): ({Trivia}, Token)
	const Result = table.clone(Leading)
	const Moved = Trivia.Comments(Trailing)

	for _, Side in {Equal.Leading, Equal.Trailing} do
		for _, Comment in Trivia.Comments(Side) do
			table.insert(Moved, Comment)
		end
	end

	for _, Comment in Moved do
		table.insert(Result, Style.Indent(Context, Shape))
		table.insert(Result, Comment)
		table.insert(Result, Style.NewLine())
	end

	if Kind == "MultiLine" then
		table.insert(Result, Style.Indent(Context, Shape))
	end

	return Result, Tokens.Symbol("=", {Style.Spaces(1)}, {Style.Spaces(1)})
end

-- A field of a table constructor, and the single-line comments taken from after it.
const function FormatField(Context: Context, Field: Tree.Field, Kind: TableKind, Shape: Shape): (Tree.Field, {Trivia})
	if not Style.ShouldFormat(Context, Field) then
		return Field, {}
	end

	const Taken = Trivia.TrailingComments(Field.Value, "Single")

	if Field.Kind == "KeyField" then
		const Open = Tokens.Format(Context, Field.Open, Shape)
		const Close = Tokens.Format(Context, Field.Close, Shape)
		const SpaceBrackets = Rules.IsBracketsString(Field.Key)
		local Key = Rules.Expression(Context, Field.Key, Space.Add(Shape, if SpaceBrackets then 2 else 1))

		if SpaceBrackets then
			Key = Trivia.AppendTrailing(Trivia.AppendLeading(Key, {Style.Spaces(1)}), {Style.Spaces(1)})
		end

		const KeyLeading, Equal = MoveKeyComments(Context, Open.Leading, Close.Trailing, Field.Equal, Kind, Shape)
		-- 2 for the brackets, 3 for " = ", 2 for the spaces inside the brackets.
		const ValueShape = Space.Add(Space.TakeLastLine(Shape, Key), if SpaceBrackets then 7 else 5)
		const FieldEqual, Value = FormatKeyedValue(Context, Equal, Field.Value, Shape, ValueShape)

		return {
			Kind = "KeyField",
			Open = Trivia.WithLeading(Open, KeyLeading),
			Key = Key,
			Close = Trivia.WithTrailing(Close, {}),
			Equal = FieldEqual,
			Value = Value,
		}, Taken
	elseif Field.Kind == "NameField" then
		const Name = Tokens.Format(Context, Field.Name, Shape)
		const KeyLeading, Equal = MoveKeyComments(Context, Name.Leading, Name.Trailing, Field.Equal, Kind, Shape)
		const ValueShape = Space.Add(Shape, #Name.Text + 3)
		const FieldEqual, Value = FormatKeyedValue(Context, Equal, Field.Value, Shape, ValueShape)

		return {
			Kind = "NameField",
			Name = Tokens.New(Name.Kind, Name.Text, KeyLeading, {}),
			Equal = FieldEqual,
			Value = Value,
		}, Taken
	end

	if Kind == "MultiLine" then
		const Value = FormatFieldValue(Context, Field.Value, Shape)

		return {Kind = "ValueField", Value = Trivia.AppendLeading(Value, {Style.Indent(Context, Shape)})}, Taken
	end

	return {Kind = "ValueField", Value = Rules.Expression(Context, Field.Value, Shape)}, Taken
end

const function IsMultilineFunction(Context: Context, Node: Expression): boolean
	return Node.Kind == "Function" and not Rules.ShouldCollapseFunctionBody(Context, Node.Body)
end

-- Whether the table must span several lines: it has comments inside, or a function that will not collapse.
const function ShouldExpand(Context: Context, Node: Tree.Table): boolean
	if
		Trivia.HasTrailingComments(Node.Open, "All")
		or Trivia.HasLeadingComments(Node.Close, "All")
		or Trivia.ContainsComments(Node.Fields)
	then
		return true
	end

	for _, Field in Node.Fields.Items do
		if Field.Kind == "KeyField" and IsMultilineFunction(Context, Field.Key) then
			return true
		elseif IsMultilineFunction(Context, Field.Value) then
			return true
		end
	end

	return false
end

const function ChooseKind(Context: Context, Node: Tree.Table, Shape: Shape, Trailing: number): TableKind
	if #Node.Fields.Items == 0 then
		return if ShouldExpand(Context, Node) then "MultiLine" else "Empty"
	elseif Trivia.ContainsNewLine(Node.Open.Trailing) or ShouldExpand(Context, Node) then
		return "MultiLine"
	end

	-- StyLua guesses from the source width between the braces; the laid-out width decides here, so formatted code
	-- is laid out the same way again. The style's column width decides even where a rule tries a layout at no width
	-- limit: a table breaks there as it will break when printed (and as a table already written over several lines
	-- stays broken), so the trial matches the output. As in StyLua's guess, what follows the table is not counted,
	-- except the Trailing width the caller asks for. (StyLua's guess also misses the opening brace; counting it
	-- keeps the choice in line with the overflow tests on whole lines.)
	const Width, OneLine = Measure(Context, "Table", Node, function(Unlimited: Shape): unknown
		const Open, Laid, Close = Rules.SingleLineTable(Context, Node.Open, Node.Fields, Node.Close, FormatField, Unlimited)

		return {Kind = "Table", Open = Open, Fields = Laid, Close = Close}
	end)

	const Limit = Space.WithColumnWidth(Shape, Context.Options.ColumnWidth)

	return if not OneLine or Space.OverBudget(Space.Add(Limit, Width + Trailing)) then "MultiLine" else "SingleLine"
end

function Rules.TableBraces(Context: Context, Open: Token, Close: Token, Kind: TableKind, Shape: Shape): (Token, Token)
	if Kind == "MultiLine" then
		return Trivia.AppendTrailing(Tokens.FormatSymbol(Context, Open, "{", Shape), {Style.NewLine()}),
			Trivia.AppendLeading(Tokens.FormatEnd(Context, Close, true, Shape), {Style.Indent(Context, Shape)})
	elseif Kind == "SingleLine" then
		return Tokens.Spaced(Tokens.FormatSymbol(Context, Open, "{", Shape), false, true), Tokens.Spaced(Tokens.FormatSymbol(Context, Close, "}", Shape), true, false)
	end

	const FormattedOpen = Tokens.FormatSymbol(Context, Open, "{", Shape)
	const FormattedClose = Tokens.FormatSymbol(Context, Close, "}", Shape)

	return Trivia.WithTrailing(FormattedOpen, WithoutNewLines(FormattedOpen.Trailing)),
		Trivia.WithLeading(FormattedClose, WithoutNewLines(FormattedClose.Leading))
end

function Rules.SingleLineTable<T>(
	Context: Context,
	Open: Token,
	Fields: List<T>,
	Close: Token,
	Format: FieldFormatter<T>,
	Shape: Shape
): (Token, List<T>, Token)
	const FormattedOpen, FormattedClose = Rules.TableBraces(Context, Open, Close, "SingleLine", Shape)
	const Result = {Kind = "List", Items = {}, Separators = {}} :: List<T>
	const Count = #Fields.Items
	-- 2 for "{ ".
	local Current = Space.Add(Shape, 2)

	for Position, Field in Fields.Items do
		const Formatted = Format(Context, Field, "SingleLine", Current)

		Result.Items[Position] = Formatted

		if Position < Count then
			-- 2 for ", ".
			Current = Space.Add(Current, #Tree.Print(Formatted) + 2)
			Result.Separators[Position] = Tokens.Spaced(Tokens.FormatSymbol(Context, Fields.Separators[Position], ",", Current), false, true)
		end
	end

	return FormattedOpen, Result, FormattedClose
end

function Rules.MultilineTable<T>(
	Context: Context,
	Open: Token,
	Fields: List<T>,
	Close: Token,
	Format: FieldFormatter<T>,
	Shape: Shape
): (Token, List<T>, Token)
	const FormattedOpen, FormattedClose = Rules.TableBraces(Context, Open, Close, "MultiLine", Shape)
	const Result = {Kind = "List", Items = {}, Separators = {}} :: List<T>
	-- Each field starts a new line one level deeper; 1 for the comma after it.
	const FieldShape = Space.Add(Space.Reset(Space.IncrementAdditionalIndent(Shape)), 1)
	local Current = Context

	for Position, Field in Fields.Items do
		const Separator = Fields.Separators[Position]

		Current = Style.Toggle(Current, Field)

		if not Style.ShouldFormat(Current, Field) then
			Result.Items[Position] = Field
			Result.Separators[Position] = Separator

			continue
		end

		const Formatted, Taken = Format(Current, Field, "MultiLine", FieldShape)
		const Comments: {Trivia} = {}

		for _, Item in Taken do
			if not Trivia.IsWhitespace(Item) then
				table.insert(Comments, Item)
			end
		end

		const Trailing = Tokens.LoadTrivia(Current, Comments, "Trailing", FieldShape)
		const Comma = if Separator then Tokens.FormatSymbol(Current, Separator, ",", FieldShape) else Tokens.Symbol(",")

		table.insert(Trailing, Style.NewLine())
		Result.Items[Position] = Formatted
		Result.Separators[Position] = Trivia.AppendTrailing(Comma, Trailing)
	end

	return FormattedOpen, Result, FormattedClose
end

function Rules.Table(Context: Context, Node: Tree.Table, Shape: Shape, Trailing: number?): Tree.Table
	const Kind = ChooseKind(Context, Node, Shape, Trailing or 0)

	if Kind == "Empty" then
		const Open, Close = Rules.TableBraces(Context, Node.Open, Node.Close, Kind, Shape)

		return {Kind = "Table", Open = Open, Fields = Node.Fields, Close = Close}
	end

	const Layout = if Kind == "SingleLine" then Rules.SingleLineTable else Rules.MultilineTable
	const Open, Fields, Close = Layout(Context, Node.Open, Node.Fields, Node.Close, FormatField, Shape)

	return {Kind = "Table", Open = Open, Fields = Fields, Close = Close}
end

return {}
