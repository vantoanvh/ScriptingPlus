--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Lays out Luau's type syntax: types of every kind (unions and intersections hung at their operators, callback
        types, table types), generics and their defaults, type specifiers and casts, type declarations and type
        functions, type instantiations, condition bindings and attributes.

    Design Notes:
        A type is laid out knowing what encloses it (Within), which decides whether parentheses around a single
        type may be dropped. Widths follow StyLua exactly, including where it measures source text or skips the
        width of earlier union members.
]]

const Lists = require("./Lists")
const Rules = require("./Rules")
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
type Type = Tree.Type
type TableKind = Rules.TableKind
type Search = Trivia.Search

-- A union or an intersection.
type Composite = Tree.UnionType | Tree.IntersectionType

-- What encloses a type.
type Within = {
	Optional: boolean,
	Variadic: boolean,
	-- A generic argument: parentheses may form a single-type pack.
	Generic: boolean,
	-- The key of a table indexer.
	Indexer: boolean,
	-- A member of a union or an intersection.
	Union: boolean,
	Intersection: boolean,
}

type Flag = "Optional" | "Variadic" | "Generic" | "Indexer" | "Union" | "Intersection"

type Helpers = {
	Type: (Context, Type, Within, Shape) -> Type,
	-- Type hung at its operators when comments or the width call for it.
	Hangable: (Context, Type, Within, Shape, HangLevel: number) -> Type,
	-- Type hung at its operators, HangLevel levels deeper.
	Hang: (Context, Type, Within, Shape, HangLevel: number) -> Type,
}

const Helpers = {} :: Helpers

const Plain = {
	Optional = false,
	Variadic = false,
	Generic = false,
	Indexer = false,
	Union = false,
	Intersection = false,
} :: Within

const function Mark(Within: Within, Flag: Flag): Within
	const Marked = table.clone(Within)

	if Flag == "Optional" then
		Marked.Optional = true
	elseif Flag == "Variadic" then
		Marked.Variadic = true
	elseif Flag == "Generic" then
		Marked.Generic = true
	elseif Flag == "Indexer" then
		Marked.Indexer = true
	elseif Flag == "Union" then
		Marked.Union = true
	else
		Marked.Intersection = true
	end

	return Marked
end

const InGeneric = Mark(Plain, "Generic")

-- A keyword (`type`, `export`) followed by a space.
const function Keyword(Context: Context, Token: Token, Shape: Shape): Token
	return Tokens.Spaced(Tokens.Format(Context, Token, Shape), false, true)
end

const function Joined(First: {Trivia}, Second: {Trivia}): {Trivia}
	const Result = table.clone(First)

	table.move(Second, 1, #Second, #Result + 1, Result)

	return Result
end

-- The width of Text in characters.
const function Characters(Text: string): number
	return utf8.len(Text) or #Text
end

const function MakeComposite(Source: Composite, Leading: Token?, Types: List<Type>): Type
	if Source.Kind == "UnionType" then
		return {Kind = "UnionType", LeadingOperator = Leading, Types = Types}
	end

	return {Kind = "IntersectionType", LeadingOperator = Leading, Types = Types}
end

-- The operator text of a composite and the flag its members are laid out within.
const function OperatorOf(Node: Composite): (string, Flag)
	if Node.Kind == "UnionType" then
		return "|", "Union"
	end

	return "&", "Intersection"
end

const function KeepParentheses(Node: Type, Within: Within): boolean
	if
		Node.Kind == "CallbackType" and (Within.Optional or Within.Variadic or Within.Intersection or Within.Union)
	then
		return true
	elseif
		(Node.Kind == "UnionType" or Node.Kind == "OptionalType")
		and (Within.Optional or Within.Variadic or Within.Indexer or Within.Intersection)
	then
		return true
	elseif
		Node.Kind == "IntersectionType"
		and (Within.Optional or Within.Variadic or Within.Indexer or Within.Union)
	then
		return true
	end

	return Within.Generic
end

const function CanHang(Node: Type): boolean
	return Node.Kind == "UnionType" or Node.Kind == "IntersectionType"
end

-- Whether comments inside a union or intersection force it to hang.
const function ShouldHang(Node: Type, Search: Search): boolean
	if Node.Kind ~= "UnionType" and Node.Kind ~= "IntersectionType" then
		return false
	end

	const Leading = Node.LeadingOperator

	if Leading and Trivia.HasTrailingComments(Leading, Search) then
		return true
	end

	for Position, Item in Node.Types.Items do
		const Separator = Node.Types.Separators[Position]

		if Separator then
			if
				((Position ~= 1 or Leading ~= nil) and Trivia.HasLeadingComments(Item, Search))
				or Trivia.HasTrailingComments(Item, Search)
				or Trivia.TokenContainsComments(Separator)
			then
				return true
			end
		elseif Trivia.HasLeadingComments(Item, Search) then
			return true
		end
	end

	return false
end

-- Whether a hung type may instead hug its table: `A | B | {` ... `}`.
const function ShouldHug(Node: Type): boolean
	if Node.Kind == "UnionType" or Node.Kind == "IntersectionType" then
		for _, Item in Node.Types.Items do
			if ShouldHug(Item) then
				return true
			end
		end

		return false
	end

	return Node.Kind == "TableType"
end

const function IsUnionOfTables(Node: Type): boolean
	if Node.Kind ~= "UnionType" then
		return false
	end

	for _, Item in Node.Types.Items do
		if Item.Kind ~= "TableType" then
			return false
		end
	end

	return true
end

-- An operator starting a hung line: comments around it and before the next member move above it.
const function HangOperator(Context: Context, Operator: Token, Shape: Shape, NextComments: {Trivia}): Token
	const Leading: {Trivia} = {}

	for _, Comment in Trivia.Comments(Operator.Leading) do
		table.insert(Leading, Style.NewLine())
		table.insert(Leading, Style.Indent(Context, Shape))
		table.insert(Leading, Comment)
	end

	for _, Item in Trivia.SpacePrefixedComments(Operator.Trailing) do
		table.insert(Leading, Item)
	end

	for _, Comment in NextComments do
		table.insert(Leading, Style.NewLine())
		table.insert(Leading, Style.Indent(Context, Shape))
		table.insert(Leading, Comment)
	end

	table.insert(Leading, Style.NewLine())
	table.insert(Leading, Style.Indent(Context, Shape))

	return Trivia.WithTrailing(Trivia.WithLeading(Operator, Leading), {Style.Spaces(1)})
end

-- The `<...>` arguments of a generic type.
const function FormatTypeArguments(
	Context: Context,
	Open: Token,
	Arguments: List<Type>,
	Close: Token,
	Shape: Shape
): (Token, List<Type>, Token)
	const SingleOpen = Tokens.Format(Context, Open, Shape)
	const SingleClose = Tokens.Format(Context, Close, Shape)
	const SingleArguments = Lists.Format(
		Context,
		Arguments,
		Space.WithInfiniteWidth(Shape),
		function(Context: Context, Item: Type, Shape: Shape): Type
			return Helpers.Type(Context, Item, InGeneric, Shape)
		end
	)

	local HasComments = Trivia.HasTrailingComments(Open, "Single") or Trivia.HasLeadingComments(Close, "Single")

	for Position, Item in Arguments.Items do
		const Separator = Arguments.Separators[Position]

		if
			Trivia.ContainsComments(Item, "Single")
			or Trivia.HasLeadingComments(Item, "All")
			or (Separator ~= nil and Trivia.TokenContainsComments(Separator, "Single"))
		then
			HasComments = true
			break
		end
	end

	const Expand = HasComments or Space.TestOverBudget(Space.Add(Shape, 2), SingleArguments)
	local CanHugTable = false

	if Expand and #Arguments.Items == 1 then
		const Only = Arguments.Items[1]

		-- StyLua's check: the table hugs unless both braces have line comments outside them.
		if Only.Kind == "TableType" then
			CanHugTable = not Trivia.HasLeadingComments(Only.Open, "Single")
				or not Trivia.HasTrailingComments(Only.Close, "Single")
		end
	end

	if Expand and not CanHugTable then
		return Lists.FormatContainedMultiline(Context, Open, Arguments, Close, function(Context: Context, Item: Type, Shape: Shape): Type
			return Helpers.Hangable(Context, Item, InGeneric, Shape, 0)
		end, Shape)
	end

	return SingleOpen, SingleArguments, SingleClose
end

const function FormatGeneric(Context: Context, Node: Tree.GenericType, Shape: Shape): Tree.GenericType
	const Base = Tokens.Format(Context, Node.Base, Shape)
	const Open, Arguments, Close =
		FormatTypeArguments(Context, Node.Open, Node.Arguments, Node.Close, Space.TakeFirstLine(Shape, Base))

	return {Kind = "GenericType", Base = Base, Open = Open, Arguments = Arguments, Close = Close}
end

const function FormatTypeArgument(Context: Context, Node: Tree.TypeArgument, Shape: Shape): Tree.TypeArgument
	local Name: Token? = nil
	local Colon: Token? = nil
	local Current = Shape

	if Node.Name and Node.Colon then
		Name = Tokens.Format(Context, Node.Name, Shape)
		Colon = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Colon, ":", Shape), false, true)
		Current = Space.Add(Shape, #Tree.Print(Trivia.Strip(Name)) + 2)
	end

	return {Kind = "TypeArgument", Name = Name, Colon = Colon, Type = Helpers.Hangable(Context, Node.Type, Plain, Current, 1)}
end

const function FormatArray(Context: Context, Node: Tree.ArrayType, Shape: Shape): Tree.ArrayType
	const HasComments = Trivia.HasTrailingComments(Node.Open, "All")
		or Trivia.HasLeadingComments(Node.Close, "All")
		or (Node.Access ~= nil and Trivia.TokenContainsComments(Node.Access))
		or Trivia.ContainsComments(Node.Element)
	const Inner = Space.IncrementAdditionalIndent(Shape)
	-- Comments on the access modifier are laid out at the multiline element indent.
	const Access = if Node.Access
		then Tokens.Format(Context, Node.Access, if HasComments then Inner else Space.Add(Shape, 2))
		else nil
	const AccessWidth = if Access then #Tree.Print(Trivia.Strip(Access)) + 1 else 0
	const SingleLine = if HasComments
		then nil
		else Helpers.Hangable(Context, Node.Element, Plain, Space.Add(Shape, 2 + AccessWidth), 0)
	const Kind: TableKind = if SingleLine and not Trivia.SpansMultipleLines(SingleLine) then "SingleLine" else "MultiLine"
	const Open, Close = Rules.TableBraces(Context, Node.Open, Node.Close, Kind, Shape)
	local Element: Type
	local Leading: {Trivia} = {}
	local Trailing: {Trivia} = {}

	if Kind == "MultiLine" then
		Element = Helpers.Hangable(Context, Node.Element, Plain, Inner, 0)
		Leading = {Style.Indent(Context, Inner)}
		Trailing = {Style.NewLine()}
	else
		Element = SingleLine :: Type
	end

	local FormattedAccess: Token? = nil

	if Access then
		-- A line comment after the modifier must end before the element type.
		const Separator = if Trivia.HasTrailingComments(Access, "Single")
			then {Style.NewLine(), Style.Indent(Context, Inner)}
			else {Style.Spaces(1)}

		FormattedAccess = Trivia.AppendTrailing(Trivia.AppendLeading(Access, Leading), Separator)
		Leading = {}
	end

	return {
		Kind = "ArrayType",
		Open = Open,
		Access = FormattedAccess,
		Element = Trivia.AppendTrailing(Trivia.AppendLeading(Element, Leading), Trailing),
		Close = Close,
	}
end

const function FormatCallback(Context: Context, Node: Tree.CallbackType, Shape: Shape): Tree.CallbackType
	const Generics = if Node.Generics then Rules.GenericDeclaration(Context, Node.Generics, Shape) else nil
	local Current = if Generics then Space.TakeLastLine(Shape, Generics) else Shape
	-- Measures the source text, as StyLua does: `(` `)` ` -> ` around the arguments, then the return type.
	const Multiline = Trivia.HasTrailingComments(Node.Open, "All")
		or Trivia.HasLeadingComments(Node.Close, "All")
		or Trivia.ContainsComments(Node.Arguments)
		or Space.OverBudget(
			Space.Add(Current, 6 + #Tree.Print(Node.Arguments) + #Tree.Print(Trivia.StripTrailing(Node.Return)))
		)
	local Open: Token
	local Arguments: List<Tree.TypeArgument>
	local Close: Token

	if Multiline then
		Open, Arguments, Close =
			Lists.FormatContainedMultiline(Context, Node.Open, Node.Arguments, Node.Close, FormatTypeArgument, Current)
		Current = Space.Add(Space.Reset(Current), 1)
	else
		Open = Tokens.Format(Context, Node.Open, Current)
		Close = Tokens.Format(Context, Node.Close, Current)
		Arguments = Lists.Format(Context, Node.Arguments, Space.Add(Current, 1), FormatTypeArgument)
		Current = Space.Add(Current, 2 + #Tree.Print(Arguments))
	end

	const Arrow = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Arrow, "->", Current), true, true)

	return {
		Kind = "CallbackType",
		Generics = Generics,
		Open = Open,
		Arguments = Arguments,
		Close = Close,
		Arrow = Arrow,
		Return = Helpers.Hangable(Context, Node.Return, Plain, Space.Add(Current, 4), 1),
	}
end

-- A union or intersection on one line.
const function FormatComposite(Context: Context, Node: Composite, Within: Within, Shape: Shape): Type
	const Operator, Flag = OperatorOf(Node)
	const Inner = Mark(Within, Flag)
	const Items: {Type} = {}
	const Separators: {Token} = {}
	local Current = Shape
	local Leading: Token? = nil

	if Node.LeadingOperator then
		Leading = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.LeadingOperator, Operator, Current), false, true)
		Current = Space.Add(Current, 2)
	end

	-- StyLua advances only by the operators, not by the members before them.
	for Position, Item in Node.Types.Items do
		const Separator = Node.Types.Separators[Position]

		if Separator then
			table.insert(Items, Helpers.Type(Context, Item, Inner, Current))
			table.insert(Separators, Tokens.Spaced(Tokens.FormatSymbol(Context, Separator, Operator, Current), true, true))
			Current = Space.Add(Current, 3)
		else
			table.insert(Items, Helpers.Type(Context, Item, Inner, Space.Add(Current, 3)))
		end
	end

	return MakeComposite(Node, Leading, {Kind = "List", Items = Items, Separators = Separators})
end

-- A union or intersection with each operator starting a new line.
const function HangComposite(Context: Context, Node: Composite, Within: Within, Shape: Shape, HangLevel: number): Type
	const Operator, Flag = OperatorOf(Node)
	const Inner = Mark(Within, Flag)
	const Hanging = Space.AddIndentLevel(Shape, HangLevel)
	const Items: {Type} = {}
	const Separators: {Token} = {}

	for Position, Item in Node.Types.Items do
		const Separator = Node.Types.Separators[Position]

		if Separator then
			const Source = if Position == 1 then Item else Trivia.WithLeading(Item, {})

			table.insert(Items, Helpers.Type(Context, Source, Inner, if Position == 1 then Shape else Hanging))
			table.insert(
				Separators,
				HangOperator(Context, Separator, Hanging, Trivia.LeadingComments(Node.Types.Items[Position + 1]))
			)
		else
			table.insert(
				Items,
				Helpers.Type(Context, Trivia.WithLeading(Item, {}), Inner, Space.Add(Space.Reset(Hanging), 2))
			)
		end
	end

	const Leading = if Node.LeadingOperator
		then Tokens.Spaced(Tokens.FormatSymbol(Context, Node.LeadingOperator, Operator, Shape), false, true)
		else nil

	return MakeComposite(Node, Leading, {Kind = "List", Items = Items, Separators = Separators})
end

const function FormatIndexKey(Context: Context, Node: Tree.IndexKey, Leading: {Trivia}, Shape: Shape): Tree.IndexKey
	return {
		Kind = "IndexKey",
		Open = Trivia.AppendLeading(Tokens.Format(Context, Node.Open, Shape), Leading),
		Key = Helpers.Type(Context, Node.Key, Mark(Plain, "Indexer"), Space.Add(Shape, 1)),
		Close = Tokens.Format(Context, Node.Close, Shape),
	}
end

-- A field of a table type, and the line comments after its value (moved by the table layout).
const function FormatTypeField(
	Context: Context,
	Node: Tree.TypeField,
	Kind: TableKind,
	Shape: Shape
): (Tree.TypeField, {Trivia})
	const Leading = if Kind == "MultiLine" then {Style.Indent(Context, Shape)} else {}
	const Access = if Node.Access
		then Trivia.AppendTrailing(Trivia.AppendLeading(Tokens.Format(Context, Node.Access, Shape), Leading), {Style.Spaces(1)})
		else nil
	const AccessWidth = if Access then #Tree.Print(Trivia.StripLeading(Access)) + 1 else 0
	const KeyLeading = if Access then {} else Leading
	const Key: Token | Tree.IndexKey = if Node.Key.Kind == "IndexKey"
		then FormatIndexKey(Context, Node.Key, KeyLeading, Shape)
		else Trivia.AppendLeading(Tokens.Format(Context, Node.Key, Shape), KeyLeading)
	const Colon = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Colon, ":", Shape), false, true)
	const ValueShape = Space.Add(Shape, AccessWidth + #Tree.Print(Trivia.StripLeading(Key)) + 2)
	local Value = Helpers.Type(Context, Node.Value, Plain, ValueShape)
	const Comments = Trivia.TrailingComments(Value, "Single")

	if Kind == "MultiLine" then
		if
			CanHang(Node.Value)
			and (ShouldHang(Node.Value, "Single") or Space.TestOverBudget(ValueShape, Value))
		then
			Value = Helpers.Hang(Context, Node.Value, Plain, ValueShape, 1)
		end

		-- Block comments stay in place; line comments move after the separator.
		Value = Trivia.WithTrailing(Value, Trivia.TrailingComments(Value, "Multiline"))
	end

	return {Kind = "TypeField", Access = Access, Key = Key, Colon = Colon, Value = Value}, Comments
end

const function FormatTable(Context: Context, Node: Tree.TableType, Shape: Shape): Tree.TableType
	local HasComments = Trivia.HasTrailingComments(Node.Open, "All") or Trivia.HasLeadingComments(Node.Close, "All")

	for Position, Field in Node.Fields.Items do
		const Separator = Node.Fields.Separators[Position]

		if (Separator ~= nil and Trivia.TokenContainsComments(Separator)) or Trivia.ContainsComments(Field) then
			HasComments = true
			break
		end
	end

	-- Without comments, the source width between the braces decides; a new line after `{` keeps it multiline.
	const Kind: TableKind = if HasComments
		then "MultiLine"
		elseif #Node.Fields.Items == 0 then "Empty"
		elseif
			Space.OverBudget(Space.Add(Shape, Node.Close.Start - Node.Open.End))
			or Trivia.ContainsNewLine(Node.Open.Trailing)
		then "MultiLine"
		else "SingleLine"

	if Kind == "Empty" then
		const Open, Close = Rules.TableBraces(Context, Node.Open, Node.Close, Kind, Shape)

		return {Kind = "TableType", Open = Open, Fields = {Kind = "List", Items = {}, Separators = {}}, Close = Close}
	end

	const Layout = if Kind == "SingleLine" then Rules.SingleLineTable else Rules.MultilineTable
	const Open, Fields, Close = Layout(Context, Node.Open, Node.Fields, Node.Close, FormatTypeField, Shape)

	return {Kind = "TableType", Open = Open, Fields = Fields, Close = Close}
end

const function FormatTuple(Context: Context, Node: Tree.TupleType, Within: Within, Shape: Shape): Type
	local Multiline = Trivia.HasTrailingComments(Node.Open, "Single") or Trivia.HasLeadingComments(Node.Close, "Single")

	for Position, Item in Node.Types.Items do
		const Separator = Node.Types.Separators[Position]
		const HasComments = if Separator
			then Trivia.TokenContainsComments(Separator)
			else Trivia.HasTrailingComments(Item, "All")

		if HasComments then
			Multiline = true
			break
		end
	end

	const SingleOpen = Tokens.Format(Context, Node.Open, Shape)
	const SingleClose = Tokens.Format(Context, Node.Close, Shape)
	const SingleTypes = Lists.Format(
		Context,
		Node.Types,
		Space.Add(Shape, 1),
		function(Context: Context, Item: Type, Shape: Shape): Type
			return Helpers.Type(Context, Item, Within, Shape)
		end
	)

	if Multiline or Space.TestOverBudget(Space.Add(Shape, 2), SingleTypes) then
		const Open, Types, Close = Lists.FormatContainedMultiline(
			Context,
			Node.Open,
			Node.Types,
			Node.Close,
			function(Context: Context, Item: Type, Shape: Shape): Type
				return Helpers.Hangable(Context, Item, Plain, Shape, 0)
			end,
			Shape
		)

		return {Kind = "TupleType", Open = Open, Types = Types, Close = Close}
	elseif #Node.Types.Items == 1 and not KeepParentheses(Node.Types.Items[1], Within) then
		-- Parentheses around one plain type go; comments after them move to the type.
		return Trivia.AppendTrailing(SingleTypes.Items[1], Trivia.TrailingComments(SingleClose))
	end

	return {Kind = "TupleType", Open = SingleOpen, Types = SingleTypes, Close = SingleClose}
end

-- The `=` and the type after it, in a type declaration or a generic default: hung after the `=` when the type
-- has comments before it or does not fit, and at its operators when it can.
const function FormatAssignedType(
	Context: Context,
	Equal: Token,
	Node: Type,
	Within: Within,
	Shape: Shape
): (Token, Type)
	const Hanging = Space.IncrementAdditionalIndent(Space.Reset(Shape))

	if Trivia.TokenContainsComments(Equal) or Trivia.HasLeadingComments(Node, "All") then
		local Value: Type

		if Trivia.ContainsComments(Trivia.Strip(Node)) then
			Value = Helpers.Hang(Context, Node, Within, Hanging, 0)
		else
			Value = Helpers.Type(Context, Node, Within, Hanging)

			if Space.TestOverBudget(Hanging, Value) then
				Value = Helpers.Hang(Context, Node, Within, Hanging, 0)
			end
		end

		const Leading: {Trivia} = {}

		for _, Comment in Trivia.LeadingComments(Node) do
			table.insert(Leading, Style.Indent(Context, Hanging))
			table.insert(Leading, Comment)
			table.insert(Leading, Style.NewLine())
		end

		table.insert(Leading, Style.Indent(Context, Hanging))

		return Rules.HangEqualToken(Context, Equal, Shape, false), Trivia.WithLeading(Value, Leading)
	end

	const AfterEqual = Space.Add(Shape, 3)
	const SingleLine = Helpers.Type(Context, Node, Within, Space.WithInfiniteWidth(Shape))
	const Proper = Helpers.Type(Context, Node, Within, AfterEqual)
	const MustHang = ShouldHang(Node, "All")

	if
		CanHang(Node)
		and (
			MustHang
			or Space.TestOverBudget(AfterEqual, Trivia.StripTrailing(SingleLine))
			or Trivia.SpansMultipleLines(SingleLine)
		)
	then
		if
			not MustHang
			and ShouldHug(Node)
			and not IsUnionOfTables(Node)
			and not Space.TestOverBudget(AfterEqual, Proper)
		then
			return Equal, Proper
		end

		return Rules.HangEqualToken(Context, Equal, Shape, true), Helpers.Hang(Context, Node, Within, Hanging, 0)
	elseif Space.TestOverBudget(AfterEqual, Proper) then
		return Rules.HangEqualToken(Context, Equal, Shape, true), Helpers.Type(Context, Node, Within, Hanging)
	end

	return Equal, Proper
end

const function FormatGenericParameter(Context: Context, Node: Tree.GenericParameter, Shape: Shape): Tree.GenericParameter
	-- A pack's default may be a parenthesized single-type pack, so it keeps its parentheses.
	const Within = if Node.Ellipsis then InGeneric else Plain
	local Equal: Token? = nil
	local Default: Type? = nil

	if Node.Equal and Node.Default then
		Equal, Default = FormatAssignedType(
			Context,
			Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Equal, "=", Shape), true, true),
			Node.Default,
			Within,
			Shape
		)
	end

	return {
		Kind = "GenericParameter",
		Name = Tokens.Format(Context, Node.Name, Shape),
		Ellipsis = if Node.Ellipsis then Tokens.FormatSymbol(Context, Node.Ellipsis, "...", Shape) else nil,
		Equal = Equal,
		Default = Default,
	}
end

-- A `type` declaration; Export is the formatted `export` token, if any.
const function FormatTypeDeclaration(
	Context: Context,
	Node: Tree.TypeDeclaration,
	Export: Token?,
	Shape: Shape
): Tree.TypeDeclaration
	local TypeToken = Keyword(Context, Node.Type, Shape)

	if not Export then
		TypeToken = Trivia.AppendLeading(TypeToken, {Style.Indent(Context, Shape)})
	end

	local Current = Space.Add(Shape, 5)
	local Name = Tokens.Format(Context, Node.Name, Current)

	Current = Space.Add(Current, #Tree.Print(Name))

	local Generics = if Node.Generics then Rules.GenericDeclaration(Context, Node.Generics, Current) else nil

	if Generics then
		Current = Space.TakeLastLine(Current, Generics)
	end

	const AssignedEqual, Value = FormatAssignedType(
		Context,
		Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Equal, "=", Current), true, true),
		Node.Value,
		Plain,
		Current
	)
	local Equal = AssignedEqual

	-- Comments between the name, the generics and the `=` move after the name and the generics.
	if
		Trivia.HasTrailingComments(Name, "All")
		or (Generics ~= nil and Trivia.HasLeadingComments(Generics.Open, "All"))
		or Trivia.HasLeadingComments(Equal, "All")
	then
		if Generics then
			const NameComments = Trivia.SpacePrefixedComments(Joined(Name.Trailing, Generics.Open.Leading))
			const ArrowComments = Trivia.SpacePrefixedComments(Joined(Generics.Close.Trailing, Equal.Leading))

			Generics = {
				Kind = "GenericDeclaration",
				Open = Trivia.WithLeading(Generics.Open, if #NameComments > 0 then {Style.Spaces(1)} else {}),
				Parameters = Generics.Parameters,
				Close = Trivia.WithTrailing(Generics.Close, ArrowComments),
			}
			Name = Trivia.WithTrailing(Name, NameComments)
		else
			Name = Trivia.WithTrailing(Name, Trivia.SpacePrefixedComments(Joined(Name.Trailing, Equal.Leading)))
		end

		Equal = Trivia.WithLeading(Equal, {Style.Spaces(1)})
	end

	return {
		Kind = "TypeDeclaration",
		Export = Export,
		Type = TypeToken,
		Name = Name,
		Generics = Generics,
		Equal = Equal,
		Value = Trivia.AppendTrailing(Value, {Style.NewLine()}),
	}
end

-- A `type function`; Export is the formatted `export` token, if any.
const function FormatTypeFunction(Context: Context, Node: Tree.TypeFunction, Export: Token?, Shape: Shape): Tree.TypeFunction
	local TypeToken = Keyword(Context, Node.Type, Shape)

	if not Export then
		TypeToken = Trivia.AppendLeading(TypeToken, {Style.Indent(Context, Shape)})
	end

	const Name = Trivia.AppendTrailing(Tokens.Format(Context, Node.Name, Shape), {Style.DefinitionSpace(Context)})
	const BodyShape = Space.Add(Shape, 14 + #Tree.Print(Trivia.Strip(Name)))

	return {
		Kind = "TypeFunction",
		Export = Export,
		Type = TypeToken,
		Function = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Function, "function", Shape), false, true),
		Name = Name,
		Body = Trivia.AppendTrailing(Rules.FunctionBody(Context, Node.Body, BodyShape), {Style.NewLine()}),
	}
end

-- The `export` keyword starting a line, and the shape after it.
const function FormatExport(Context: Context, Export: Token, Shape: Shape): (Token, Shape)
	const Start = Space.Reset(Shape)

	return Trivia.AppendLeading(Keyword(Context, Export, Start), {Style.Indent(Context, Start)}), Space.Add(Start, 7)
end

-- An attribute inside `@[...]`: its name, then its arguments as written: `name(a, b)`, `name {table}`, `name "text"`.
const function FormatAttributeEntry(Context: Context, Node: Tree.AttributeEntry, Shape: Shape): Tree.AttributeEntry
	local Name = Tokens.Format(Context, Node.Name, Shape)
	const Args = Node.Args

	if not Args then
		return {Kind = "AttributeEntry", Name = Name}
	end

	const After = Space.Add(Shape, #Name.Text)

	if Args.Kind == "ArgumentList" then
		return {
			Kind = "AttributeEntry",
			Name = Name,
			Args = {
				Kind = "ArgumentList",
				Open = Tokens.FormatSymbol(Context, Args.Open, "(", After),
				Arguments = Lists.Format(Context, Args.Arguments, Space.Add(After, 1), Rules.Expression),
				Close = Tokens.FormatSymbol(Context, Args.Close, ")", After),
			},
		}
	end

	Name = Trivia.AppendTrailing(Name, {Style.Spaces(1)})

	return {Kind = "AttributeEntry", Name = Name, Args = Rules.Expression(Context, Args, Space.Add(After, 1)) :: Tree.Arguments}
end

function Helpers.Type(Context: Context, Node: Type, Within: Within, Shape: Shape): Type
	if Node.Kind == "ArrayType" then
		return FormatArray(Context, Node, Shape)
	elseif Node.Kind == "BasicType" then
		return {Kind = "BasicType", Token = Tokens.Format(Context, Node.Token, Shape)}
	elseif Node.Kind == "StringType" then
		return {Kind = "StringType", Token = Tokens.Format(Context, Node.Token, Shape)}
	elseif Node.Kind == "BooleanType" then
		return {Kind = "BooleanType", Token = Tokens.Format(Context, Node.Token, Shape)}
	elseif Node.Kind == "CallbackType" then
		return FormatCallback(Context, Node, Shape)
	elseif Node.Kind == "GenericType" then
		return FormatGeneric(Context, Node, Shape)
	elseif Node.Kind == "GenericPackType" then
		return {
			Kind = "GenericPackType",
			Name = Tokens.Format(Context, Node.Name, Shape),
			Ellipsis = Tokens.FormatSymbol(Context, Node.Ellipsis, "...", Shape),
		}
	elseif Node.Kind == "UnionType" or Node.Kind == "IntersectionType" then
		return FormatComposite(Context, Node, Within, Shape)
	elseif Node.Kind == "ModuleType" then
		const Module = Tokens.Format(Context, Node.Module, Shape)
		const TypeShape = Space.Add(Shape, #Tree.Print(Trivia.Strip(Module)) + 1)
		const Inner = Node.Type

		return {
			Kind = "ModuleType",
			Module = Module,
			Dot = Tokens.FormatSymbol(Context, Node.Dot, ".", Shape),
			Type = if Inner.Kind == "GenericType"
				then FormatGeneric(Context, Inner, TypeShape)
				else {Kind = "BasicType", Token = Tokens.Format(Context, Inner.Token, TypeShape)},
		}
	elseif Node.Kind == "OptionalType" then
		return {
			Kind = "OptionalType",
			Base = Helpers.Type(Context, Node.Base, Mark(Mark(Within, "Optional"), "Union"), Shape),
			Question = Tokens.FormatSymbol(Context, Node.Question, "?", Shape),
		}
	elseif Node.Kind == "TableType" then
		return FormatTable(Context, Node, Shape)
	elseif Node.Kind == "TypeofType" then
		const Inner = Space.Add(Shape, 6)
		const Typeof = Tokens.Format(Context, Node.Typeof, Shape)

		-- Comments inside the parentheses are laid out as a call argument's are (StyLua leaves them where they
		-- fall, so its output moves them again).
		if
			Trivia.HasTrailingComments(Node.Open, "All")
			or Trivia.HasLeadingComments(Node.Close, "All")
			or Trivia.HasLeadingComments(Node.Inner, "All")
			or Trivia.HasTrailingComments(Node.Inner, "All")
		then
			const Arguments = {
				Kind = "ArgumentList",
				Open = Node.Open,
				Arguments = {Kind = "List", Items = {Node.Inner}, Separators = {}},
				Close = Node.Close,
			} :: Tree.ArgumentList
			const Call = Rules.CallSuffix(Context, {Kind = "AnonymousCall", Args = Arguments}, Inner, true)
			const Laid = (Call :: Tree.AnonymousCall).Args :: Tree.ArgumentList
			-- The line break a multiline list ends its last item with is a separator token; here it is trivia.
			const Separator = Laid.Arguments.Separators[1]
			local Value = Laid.Arguments.Items[1]

			if Separator then
				const After = table.clone(Separator.Leading)

				table.insert(After, Style.Whitespace(Separator.Text))
				table.move(Separator.Trailing, 1, #Separator.Trailing, #After + 1, After)
				Value = Trivia.AppendTrailing(Value, After)
			end

			return {
				Kind = "TypeofType",
				Typeof = Typeof,
				Open = Laid.Open,
				Inner = Value,
				Close = Laid.Close,
			}
		end

		return {
			Kind = "TypeofType",
			Typeof = Typeof,
			Open = Tokens.Format(Context, Node.Open, Inner),
			Inner = Rules.Expression(Context, Node.Inner, Space.Add(Inner, 1)),
			Close = Tokens.Format(Context, Node.Close, Inner),
		}
	elseif Node.Kind == "TupleType" then
		return FormatTuple(Context, Node, Within, Shape)
	end

	return {
		Kind = "VariadicType",
		Ellipsis = Tokens.FormatSymbol(Context, Node.Ellipsis, "...", Shape),
		Type = Helpers.Type(Context, Node.Type, Mark(Within, "Variadic"), Space.Add(Shape, 3)),
	}
end

function Helpers.Hangable(Context: Context, Node: Type, Within: Within, Shape: Shape, HangLevel: number): Type
	if CanHang(Node) then
		const SingleLine = Helpers.Type(Context, Node, Plain, Space.WithInfiniteWidth(Shape))

		if ShouldHang(Node, "Single") or Space.TestOverBudget(Shape, Trivia.StripTrailing(SingleLine)) then
			return Helpers.Hang(Context, Node, Within, Shape, HangLevel)
		end
	end

	return Helpers.Type(Context, Node, Within, Shape)
end

function Helpers.Hang(Context: Context, Node: Type, Within: Within, Shape: Shape, HangLevel: number): Type
	if Node.Kind == "UnionType" or Node.Kind == "IntersectionType" then
		return HangComposite(Context, Node, Within, Shape, HangLevel)
	end

	return Helpers.Type(Context, Node, Within, Shape)
end

function Rules.Type(Context: Context, Node: Type, Shape: Shape): Type
	return Helpers.Type(Context, Node, Plain, Shape)
end

function Rules.TypeSpecifier(Context: Context, Node: Tree.TypeSpecifier, Shape: Shape): Tree.TypeSpecifier
	return {
		Kind = "TypeSpecifier",
		Punctuation = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Punctuation, ":", Shape), false, true),
		Type = Rules.Type(Context, Node.Type, Space.Add(Shape, 2)),
	}
end

function Rules.TypeCast(Context: Context, Operator: Token, Node: Type, Shape: Shape): (Token, Type)
	return Tokens.Spaced(Tokens.FormatSymbol(Context, Operator, "::", Shape), true, true),
		Rules.Type(Context, Node, Space.Add(Shape, 4))
end

function Rules.GenericDeclaration(Context: Context, Node: Tree.GenericDeclaration, Shape: Shape): Tree.GenericDeclaration
	const SingleParameters = Lists.Format(Context, Node.Parameters, Space.WithInfiniteWidth(Shape), FormatGenericParameter)
	const Expand = Trivia.HasTrailingComments(Node.Open, "All")
		or Trivia.HasLeadingComments(Node.Close, "All")
		or Trivia.ContainsComments(Node.Parameters)
		or Space.TestOverBudget(Space.Add(Shape, 2), SingleParameters)

	if Expand then
		const Open, Parameters, Close =
			Lists.FormatContainedMultiline(Context, Node.Open, Node.Parameters, Node.Close, FormatGenericParameter, Shape)

		return {Kind = "GenericDeclaration", Open = Open, Parameters = Parameters, Close = Close}
	end

	return {
		Kind = "GenericDeclaration",
		Open = Tokens.Format(Context, Node.Open, Shape),
		Parameters = SingleParameters,
		Close = Tokens.Format(Context, Node.Close, Shape),
	}
end

function Rules.TypeInstantiation(Context: Context, Node: Tree.TypeInstantiation, Shape: Shape): Tree.TypeInstantiation
	return {
		Kind = "TypeInstantiation",
		OuterOpen = Tokens.Format(Context, Node.OuterOpen, Shape),
		InnerOpen = Tokens.Format(Context, Node.InnerOpen, Shape),
		Types = Lists.Format(Context, Node.Types, Shape, function(Context: Context, Item: Type, Shape: Shape): Type
			return Helpers.Type(Context, Item, InGeneric, Shape)
		end),
		InnerClose = Tokens.Format(Context, Node.InnerClose, Shape),
		OuterClose = Tokens.Format(Context, Node.OuterClose, Shape),
	}
end

function Rules.TypeDeclaration(Context: Context, Node: Tree.TypeDeclaration, Shape: Shape): Tree.TypeDeclaration
	if Node.Export then
		const Export, After = FormatExport(Context, Node.Export, Shape)

		return FormatTypeDeclaration(Context, Node, Export, After)
	end

	return FormatTypeDeclaration(Context, Node, nil, Shape)
end

function Rules.TypeFunction(Context: Context, Node: Tree.TypeFunction, Shape: Shape): Tree.TypeFunction
	if Node.Export then
		const Export, After = FormatExport(Context, Node.Export, Shape)

		return FormatTypeFunction(Context, Node, Export, After)
	end

	return FormatTypeFunction(Context, Node, nil, Shape)
end

-- `local name: Type = ` before the condition of an `if`, `elseif` or `while`.
function Rules.ConditionBinding(Context: Context, Node: Tree.ConditionBinding, Shape: Shape): Tree.ConditionBinding
	const NameShape = Space.Add(Shape, Characters(Node.Keyword.Text) + 1)
	const TypeShape = Space.Add(NameShape, Characters(Node.Name.Text))

	return {
		Kind = "ConditionBinding",
		Keyword = Trivia.AppendTrailing(Tokens.Format(Context, Node.Keyword, Shape), {Style.Spaces(1)}),
		Name = Tokens.Format(Context, Node.Name, NameShape),
		Type = if Node.Type then Rules.TypeSpecifier(Context, Node.Type, TypeShape) else nil,
		Equal = Tokens.Spaced(Tokens.FormatSymbol(Context, Node.Equal, "=", Shape), true, true),
	}
end

-- The width in characters of the last line of `local name: Type =`, without comments.
function Rules.ConditionBindingWidth(Node: Tree.ConditionBinding): number
	const Annotation = if Node.Type then `: {Tree.Print(Trivia.Strip(Node.Type.Type))}` else ""
	const Lines = Space.Lines(`{Node.Keyword.Text} {Node.Name.Text}{Annotation} =`)
	const Last = Lines[#Lines]

	return if Last then Characters(Last) else 0
end

-- `@name`, or `@[name, name(arguments)]` on one line.
function Rules.Attribute(Context: Context, Node: Tree.Attribute, Shape: Shape): Tree.Attribute
	const At = Tokens.FormatSymbol(Context, Node.At, "@", Shape)

	if const Name = Node.Name then
		return {Kind = "Attribute", At = At, Name = Tokens.Format(Context, Name, Shape)}
	end

	return {
		Kind = "Attribute",
		At = At,
		Open = Tokens.FormatSymbol(Context, Node.Open :: Tree.Token, "[", Shape),
		Entries = Lists.Format(Context, Node.Entries :: Tree.List<Tree.AttributeEntry>, Space.Add(Shape, 2), FormatAttributeEntry),
		Close = Tokens.FormatSymbol(Context, Node.Close :: Tree.Token, "]", Shape),
	}
end

return {}
