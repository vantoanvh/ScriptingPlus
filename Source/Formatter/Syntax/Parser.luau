--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Builds the syntax tree of Luau source by recursive descent, accepting the same programs as full-moon (the
        parser StyLua formats with). Raises "line:column: problem" at the first problem.

    Design Notes:
        full-moon recovers from errors to report several; StyLua refuses any source with one, so this stops at the
        first. Where full-moon drops tokens without reporting (a `type X =` with no type), this refuses too, rather
        than lose code.
        Grammar decisions follow full-moon exactly: which tokens start what, contextual keywords (`type`, `export`,
        `continue`, `const`) only after a bare name, a `<` starting a type instantiation only when doubled, a
        parenthesized single type being a tuple unless named arguments, generics or `->` make it a function type.
        So does its nesting limit: 64 levels counted at the same places (blocks, primary expressions, operator
        right-hand sides, simple types), since full-moon refuses deeper source.
        The mutually recursive rules live in Rules, so each can call the others whatever their order.
]]

const Lexer = require("./Lexer")
const Tree = require("./Tree")

type Token = Tree.Token
type Block = Tree.Block
type Expression = Tree.Expression
type Type = Tree.Type
type Statement = Tree.Statement
type LastStatement = Tree.LastStatement
type Parameter = Tree.Parameter
type Prefix = Tree.Prefix
type Suffix = Tree.Suffix
type FunctionBody = Tree.FunctionBody
type GenericDeclaration = Tree.GenericDeclaration
type ConditionBinding = Tree.ConditionBinding
type TypeSpecifier = Tree.TypeSpecifier
type Attribute = Tree.Attribute
type List<T> = Tree.List<T>

type Rules = {
	Block: () -> Block,
	Expression: () -> Expression?,
	Primary: () -> Expression?,
	WithPrecedence: (Left: Expression, Precedence: number) -> Expression,
	Type: () -> Type,
	SimpleType: (AllowPack: boolean) -> Type?,
	FunctionBody: () -> FunctionBody?,
	Table: (Open: Token) -> Tree.Table,
}

const MaximumDepth = 64

const BinaryPrecedence = {
	["^"] = 12,
	["*"] = 10,
	["/"] = 10,
	["//"] = 10,
	["%"] = 10,
	["+"] = 9,
	["-"] = 9,
	[".."] = 8,
	["=="] = 3,
	["~="] = 3,
	["<"] = 3,
	["<="] = 3,
	[">"] = 3,
	[">="] = 3,
	["and"] = 2,
	["or"] = 1,
}

const UnaryPrecedence = 11

const CompoundOperators = {
	["+="] = true,
	["-="] = true,
	["*="] = true,
	["/="] = true,
	["//="] = true,
	["%="] = true,
	["^="] = true,
	["..="] = true,
}

const function NewList<T>(): List<T>
	return {Kind = "List", Items = {}, Separators = {}}
end

const function IsSymbol(Token: Token?, Text: string): boolean
	return Token ~= nil and Token.Kind == "Symbol" and Token.Text == Text
end

const function IsIdentifier(Token: Token?, Text: string?): boolean
	return Token ~= nil and Token.Kind == "Identifier" and (Text == nil or Token.Text == Text)
end

const function IsCallSuffix(Suffix: Suffix?): boolean
	return Suffix ~= nil and (Suffix.Kind == "AnonymousCall" or Suffix.Kind == "MethodCall")
end

const function Parse(Source: string): Tree.Ast
	const Tokens = Lexer.Tokenize(Source)
	const Rules = {} :: Rules
	local Position = 1
	local Depth = 0

	const function Refuse(Token: Token, Problem: string): never
		const Line, Column = Lexer.Locate(Source, Token.Start)
		const Shown = if Token.Kind == "Eof" then "end of file" else `\`{Token.Text}\``

		error(`{Line}:{Column}: {Problem} (found {Shown})`, 0)
	end

	const function Current(): Token
		return Tokens[Position]
	end

	const function Peek(): Token?
		return Tokens[Position + 1]
	end

	const function Consume(): Token
		const Token = Tokens[Position]

		if Token.Kind ~= "Eof" then
			Position += 1
		end

		return Token
	end

	const function ConsumeIf(Text: string): Token?
		return if IsSymbol(Current(), Text) then Consume() else nil
	end

	const function Require(Text: string, Problem: string): Token
		const Token = Current()

		if not IsSymbol(Token, Text) then
			Refuse(Token, Problem)
		end

		return Consume()
	end

	const function RequireIdentifier(Problem: string): Token
		const Token = Current()

		if Token.Kind ~= "Identifier" then
			Refuse(Token, Problem)
		end

		return Consume()
	end

	-- Value, refusing at At when there is none.
	const function Expect<T>(Value: T?, At: Token, Problem: string): T
		if Value == nil then
			return Refuse(At, Problem)
		end

		return Value
	end

	const function Enter()
		if Depth >= MaximumDepth then
			Refuse(Current(), "exceeded allowed recursion depth")
		end

		Depth += 1
	end

	const function Leave()
		Depth -= 1
	end

	const function RequireExpression(Problem: string, At: Token): Expression
		return Expect(Rules.Expression(), At, Problem)
	end

	-- One or more items separated by `,`; nil when there is none.
	const function ParseSeparated<T>(ParseItem: () -> T?): List<T>?
		const Items = NewList<<T>>()

		while true do
			const Item = ParseItem()

			if Item == nil then
				break
			end

			table.insert(Items.Items, Item)

			const Comma = ConsumeIf(",")

			if not Comma then
				break
			end

			table.insert(Items.Separators, Comma)
		end

		if #Items.Items == 0 then
			return nil
		elseif #Items.Separators == #Items.Items then
			Refuse(Items.Separators[#Items.Separators], "trailing commas are not allowed")
		end

		return Items
	end

	const function ParseExpressionList(): List<Expression>?
		return ParseSeparated(Rules.Expression)
	end

	const function NestedBlock(): Block
		Enter()

		const Body = Rules.Block()

		Leave()

		return Body
	end

	const function BlockWithEnd(Problem: string): (Block, Token)
		const Body = NestedBlock()

		return Body, Require("end", Problem)
	end

	-- Types

	const function NestedSimpleType(AllowPack: boolean): Type?
		Enter()

		const Simple = Rules.SimpleType(AllowPack)

		Leave()

		return Simple
	end

	-- Unions, intersections and optionals after Simple, or after a leading `|` or `&` when Simple is nil.
	const function ParseTypeSuffix(Simple: Type?): Type
		local IsUnion = false
		local IsIntersection = false
		local LeadingOperator: Token? = nil
		local Next = Simple
		const Types = NewList<<Type>>()

		if Simple == nil then
			IsUnion = IsSymbol(Current(), "|")
			IsIntersection = not IsUnion
			LeadingOperator = Consume()
		end

		while true do
			const Item = if Next then Next else Expect(NestedSimpleType(false), Current(), "expected a type")
			const Token = Current()

			Next = nil

			if IsSymbol(Token, "?") then
				if IsIntersection then
					Refuse(Token, "cannot mix union and intersection types")
				end

				Next = {Kind = "OptionalType", Base = Item, Question = Consume()} :: Tree.OptionalType
				IsUnion = true
			elseif IsSymbol(Token, "|") or IsSymbol(Token, "&") then
				const Union = Token.Text == "|"

				if (Union and IsIntersection) or (not Union and IsUnion) then
					Refuse(Token, "cannot mix union and intersection types")
				end

				table.insert(Types.Items, Item)
				table.insert(Types.Separators, Consume())
				IsUnion = IsUnion or Union
				IsIntersection = IsIntersection or not Union
			elseif #Types.Items == 0 and LeadingOperator == nil then
				return Item
			else
				table.insert(Types.Items, Item)
				break
			end
		end

		if IsUnion then
			return {Kind = "UnionType", LeadingOperator = LeadingOperator, Types = Types}
		end

		return {Kind = "IntersectionType", LeadingOperator = LeadingOperator, Types = Types}
	end

	function Rules.Type(): Type
		if IsSymbol(Current(), "|") or IsSymbol(Current(), "&") then
			return ParseTypeSuffix(nil)
		end

		return ParseTypeSuffix(Expect(NestedSimpleType(false), Current(), "expected a type"))
	end

	const function ParseTypeOrPack(): Type
		if IsSymbol(Current(), "|") or IsSymbol(Current(), "&") then
			return ParseTypeSuffix(nil)
		end

		const Simple = Expect(NestedSimpleType(true), Current(), "expected a type")

		if Simple.Kind == "TupleType" and #Simple.Types.Items ~= 1 then
			return Simple
		end

		return ParseTypeSuffix(Simple)
	end

	const function ParseTypePack(): Type?
		const Token = Current()

		if IsSymbol(Token, "...") then
			const Ellipsis = Consume()

			return {Kind = "VariadicType", Ellipsis = Ellipsis, Type = Rules.Type()}
		elseif Token.Kind == "Identifier" and IsSymbol(Peek(), "...") then
			const Name = Consume()

			return {Kind = "GenericPackType", Name = Name, Ellipsis = Consume()}
		end

		return nil
	end

	const function ParseReturnType(): Type
		return ParseTypePack() or ParseTypeOrPack()
	end

	const function ParseTypeSpecifier(Punctuation: Token): TypeSpecifier
		return {Kind = "TypeSpecifier", Punctuation = Punctuation, Type = Rules.Type()}
	end

	-- `<T, U...>` declared by a function or type; WithDefaults allows `= Default` (type declarations).
	const function ParseGenericDeclaration(WithDefaults: boolean): GenericDeclaration?
		const Open = ConsumeIf("<")

		if not Open then
			return nil
		end

		const Parameters = NewList<<Tree.GenericParameter>>()
		local SeenPack = false
		local SeenDefault = false

		while true do
			const Name = RequireIdentifier("expected a generic type name")
			local Ellipsis: Token? = nil
			local Equal: Token? = nil
			local Default: Type? = nil

			if SeenPack or IsSymbol(Current(), "...") then
				SeenPack = true
				Ellipsis = Require("...", "generic types come before generic type packs")

				if WithDefaults and IsSymbol(Current(), "=") then
					const PackEqual = Consume()
					const Pack = ParseTypePack() or ParseTypeOrPack()

					if Pack.Kind ~= "VariadicType" and Pack.Kind ~= "GenericPackType" and Pack.Kind ~= "TupleType" then
						Refuse(PackEqual, "expected type pack after `=` but got type instead")
					end

					SeenDefault = true
					Equal = PackEqual
					Default = Pack
				elseif SeenDefault then
					Refuse(Current(), "expected default type after type name")
				end
			elseif WithDefaults and IsSymbol(Current(), "=") then
				SeenDefault = true
				Equal = Consume()
				Default = Rules.Type()
			elseif SeenDefault then
				Refuse(Current(), "expected default type after type name")
			end

			table.insert(
				Parameters.Items,
				{
					Kind = "GenericParameter",
					Name = Name,
					Ellipsis = Ellipsis,
					Equal = Equal,
					Default = Default,
				} :: Tree.GenericParameter
			)

			const Comma = ConsumeIf(",")

			if not Comma then
				break
			end

			table.insert(Parameters.Separators, Comma)

			if IsSymbol(Current(), ">") then
				Refuse(Current(), "expected type after `,` but got `>` instead")
			end
		end

		return {
			Kind = "GenericDeclaration",
			Open = Open,
			Parameters = Parameters,
			Close = Require(">", "expected `>` to close generic list"),
		}
	end

	-- The types inside `<...>` up to and including the closing `>`.
	const function ParseTypeArguments(): (List<Type>, Token)
		const Types = NewList<<Type>>()

		while not IsSymbol(Current(), ">") do
			table.insert(Types.Items, ParseTypePack() or ParseTypeOrPack())

			const Comma = ConsumeIf(",")

			if not Comma then
				break
			end

			table.insert(Types.Separators, Comma)

			if IsSymbol(Current(), ">") then
				Refuse(Current(), "expected type after `,` but got `>` instead")
			end
		end

		return Types, Require(">", "expected `>` to close generic type parameter list")
	end

	const function ParseTypeInstantiation(OuterOpen: Token): Tree.TypeInstantiation
		const InnerOpen = Require("<", "expected second `<` in type instantiation")
		const Types, InnerClose = ParseTypeArguments()

		return {
			Kind = "TypeInstantiation",
			OuterOpen = OuterOpen,
			InnerOpen = InnerOpen,
			Types = Types,
			InnerClose = InnerClose,
			OuterClose = Require(">", "expected second `>` in type instantiation"),
		}
	end

	const function ParseTableType(Open: Token): Type
		const Fields = NewList<<Tree.TypeField>>()
		local HasIndexer = false

		while true do
			local Access: Token? = nil

			if
				(IsIdentifier(Current(), "read") or IsIdentifier(Current(), "write"))
				and not IsSymbol(Peek(), ":")
			then
				Access = Consume()
			end

			const Token = Current()

			if IsSymbol(Token, "}") then
				if Access then
					Refuse(Token, "expected a field after the access modifier")
				end

				break
			elseif IsSymbol(Token, "[") then
				const KeyOpen = Consume()
				local Key: Type

				if Current().Kind == "String" then
					const Property = {Kind = "StringType", Token = Consume()} :: Tree.StringType

					Key = if IsSymbol(Current(), "]") then Property else ParseTypeSuffix(Property)
				else
					if HasIndexer then
						Refuse(KeyOpen, "cannot have more than one table indexer")
					end

					Key = Rules.Type()
					HasIndexer = true
				end

				const KeyClose = Require("]", "expected `]` to close `[` for type table field")
				const Colon = Require(":", "expected `:` after type field key")

				table.insert(
					Fields.Items,
					{
						Kind = "TypeField",
						Access = Access,
						Key = {Kind = "IndexKey", Open = KeyOpen, Key = Key, Close = KeyClose} :: Tree.IndexKey,
						Colon = Colon,
						Value = Rules.Type(),
					} :: Tree.TypeField
				)
			elseif
				#Fields.Items == 0
				and not HasIndexer
				and not (Token.Kind == "Identifier" and IsSymbol(Peek(), ":"))
			then
				const Element = Rules.Type()

				return {
					Kind = "ArrayType",
					Open = Open,
					Access = Access,
					Element = Element,
					Close = Require("}", "expected `}` to close type table"),
				}
			elseif Token.Kind == "Identifier" then
				const Name = Consume()
				const Colon = Require(":", "expected `:` after type field key")

				table.insert(
					Fields.Items,
					{Kind = "TypeField", Access = Access, Key = Name, Colon = Colon, Value = Rules.Type()} :: Tree.TypeField
				)
			else
				break
			end

			const Separator = Current()

			if not (IsSymbol(Separator, ",") or IsSymbol(Separator, ";")) then
				break
			end

			table.insert(Fields.Separators, Consume())
		end

		return {Kind = "TableType", Open = Open, Fields = Fields, Close = Require("}", "expected `}` to close type table")}
	end

	-- A function type, or a parenthesized type list (a tuple) when nothing makes it a function.
	const function ParseFunctionType(AllowPack: boolean): Type
		local IsCallback = IsSymbol(Current(), "<")
		const Generics = ParseGenericDeclaration(false)
		const Open = Require("(", "expected `(`")
		const Arguments = NewList<<Tree.TypeArgument>>()

		while not IsSymbol(Current(), ")") do
			const Pack = ParseTypePack()

			if Pack then
				table.insert(Arguments.Items, {Kind = "TypeArgument", Type = Pack} :: Tree.TypeArgument)
				break
			end

			local Name: Token? = nil
			local Colon: Token? = nil

			if Current().Kind == "Identifier" and IsSymbol(Peek(), ":") then
				Name = Consume()
				Colon = Consume()
				IsCallback = true
			end

			table.insert(
				Arguments.Items,
				{Kind = "TypeArgument", Name = Name, Colon = Colon, Type = Rules.Type()} :: Tree.TypeArgument
			)

			const Comma = ConsumeIf(",")

			if not Comma then
				break
			end

			table.insert(Arguments.Separators, Comma)

			if IsSymbol(Current(), ")") then
				Refuse(Current(), "expected type after `,` but got `)` instead")
			end
		end

		const Close = Require(")", "expected `)` to close `(`")

		if not IsCallback and not IsSymbol(Current(), "->") then
			const Single = #Arguments.Items == 1 and Arguments.Items[1].Type.Kind ~= "VariadicType"

			if Single or AllowPack then
				const Types = NewList<<Type>>()

				for Index, Argument in Arguments.Items do
					Types.Items[Index] = Argument.Type
				end

				Types.Separators = Arguments.Separators

				return {Kind = "TupleType", Open = Open, Types = Types, Close = Close}
			end
		end

		const Arrow = Require("->", "expected `->` after `()` for function type")

		return {
			Kind = "CallbackType",
			Generics = Generics,
			Open = Open,
			Arguments = Arguments,
			Close = Close,
			Arrow = Arrow,
			Return = ParseReturnType(),
		}
	end

	const function ParseNamedType(Name: Token): Type
		if Name.Text == "typeof" then
			const Open = Require("(", "expected `(` after `typeof`")
			const Inner = RequireExpression("expected an expression", Open)

			return {
				Kind = "TypeofType",
				Typeof = Name,
				Open = Open,
				Inner = Inner,
				Close = Require(")", "expected `)` to close typeof call"),
			}
		elseif IsSymbol(Current(), ".") then
			const Dot = Consume()
			const Base = RequireIdentifier("expected identifier after `.`")

			if IsSymbol(Current(), "<") then
				const Open = Consume()
				const Arguments, Close = ParseTypeArguments()

				return {
					Kind = "ModuleType",
					Module = Name,
					Dot = Dot,
					Type = {Kind = "GenericType", Base = Base, Open = Open, Arguments = Arguments, Close = Close} :: Tree.GenericType,
				}
			end

			return {Kind = "ModuleType", Module = Name, Dot = Dot, Type = {Kind = "BasicType", Token = Base} :: Tree.BasicType}
		elseif IsSymbol(Current(), "<") then
			const Open = Consume()
			const Arguments, Close = ParseTypeArguments()

			return {Kind = "GenericType", Base = Name, Open = Open, Arguments = Arguments, Close = Close}
		end

		return {Kind = "BasicType", Token = Name}
	end

	function Rules.SimpleType(AllowPack: boolean): Type?
		const Token = Current()

		if IsSymbol(Token, "nil") then
			return {Kind = "BasicType", Token = Consume()}
		elseif IsSymbol(Token, "true") or IsSymbol(Token, "false") then
			return {Kind = "BooleanType", Token = Consume()}
		elseif Token.Kind == "String" then
			return {Kind = "StringType", Token = Consume()}
		elseif Token.Kind == "Interpolated" then
			return Refuse(Token, "interpolated string literals cannot be used as types")
		elseif Token.Kind == "Identifier" then
			return ParseNamedType(Consume())
		elseif IsSymbol(Token, "{") then
			return ParseTableType(Consume())
		elseif IsSymbol(Token, "(") or IsSymbol(Token, "<") then
			return ParseFunctionType(AllowPack)
		end

		return nil
	end

	-- Names

	-- A name, with `: Type` when one follows.
	const function ParseParameter(): Parameter?
		if Current().Kind ~= "Identifier" then
			return nil
		end

		const Name = Consume()
		const Colon = ConsumeIf(":")

		return {Kind = "Parameter", Name = Name, Type = if Colon then ParseTypeSpecifier(Colon) else nil}
	end

	-- `local x =` or `const x =` before a condition; Statement names it in problems.
	const function ParseConditionBinding(Statement: string): ConditionBinding?
		const Token = Current()
		const Next = Peek()
		const IsConst = IsIdentifier(Token, "const") and Next ~= nil and Next.Kind == "Identifier"

		if not (IsSymbol(Token, "local") or IsConst) then
			return nil
		end

		const Keyword = Consume()
		const Name = Expect(ParseParameter(), Keyword, `expected a variable name after \`{Statement}\` binding`)

		return {
			Kind = "ConditionBinding",
			Keyword = Keyword,
			Name = Name.Name,
			Type = Name.Type,
			Equal = Require("=", `expected \`=\` after \`{Statement}\` binding name`),
		}
	end

	-- Expressions

	const function ParseArguments(): Tree.Arguments?
		const Token = Current()

		if IsSymbol(Token, "(") then
			const Open = Consume()
			const Arguments = ParseExpressionList() or NewList<<Expression>>()

			return {
				Kind = "ArgumentList",
				Open = Open,
				Arguments = Arguments,
				Close = Require(")", "expected `)` to close function call"),
			}
		elseif IsSymbol(Token, "{") then
			return Rules.Table(Consume())
		elseif Token.Kind == "String" then
			return {Kind = "Literal", Token = Consume()}
		end

		return nil
	end

	-- One attribute inside `@[...]`: a name, with call-like arguments when it takes any.
	const function ParseAttributeEntry(): Tree.AttributeEntry?
		if Current().Kind ~= "Identifier" then
			return nil
		end

		return {Kind = "AttributeEntry", Name = Consume(), Args = ParseArguments()}
	end

	-- The attributes before a function: `@name` and `@[name, name(arguments)]`, in any number.
	const function ParseAttributes(): {Attribute}
		const Attributes: {Attribute} = {}

		while true do
			const At = ConsumeIf("@")

			if not At then
				break
			end

			const Open = ConsumeIf("[")

			if Open then
				const Entries = Expect(ParseSeparated(ParseAttributeEntry), Open, "expected attribute name after `@[`")

				table.insert(Attributes, {
					Kind = "Attribute",
					At = At,
					Open = Open,
					Entries = Entries,
					Close = Require("]", "expected `]` to close attribute list"),
				} :: Attribute)
			else
				table.insert(Attributes, {Kind = "Attribute", At = At, Name = RequireIdentifier("expected identifier after `@`")} :: Attribute)
			end
		end

		return Attributes
	end

	const function ParseSuffix(): Suffix?
		const Token = Current()

		if IsSymbol(Token, ".") then
			const Dot = Consume()

			return {Kind = "DotIndex", Dot = Dot, Name = RequireIdentifier("expected identifier after `.`")}
		elseif IsSymbol(Token, "[") then
			const Open = Consume()
			const Key = RequireExpression("expected expression after `[`", Open)

			return {
				Kind = "BracketIndex",
				Open = Open,
				Key = Key,
				Close = Require("]", "expected `]` to close index expression"),
			}
		elseif IsSymbol(Token, "(") or IsSymbol(Token, "{") or Token.Kind == "String" then
			return {Kind = "AnonymousCall", Args = ParseArguments() :: Tree.Arguments}
		elseif IsSymbol(Token, "<") and IsSymbol(Peek(), "<") then
			return ParseTypeInstantiation(Consume())
		elseif IsSymbol(Token, ":") then
			const Colon = Consume()
			const Name = RequireIdentifier("expected identifier after `:`")
			const TypeArguments = if IsSymbol(Current(), "<") then ParseTypeInstantiation(Consume()) else nil
			const Args = Expect(ParseArguments(), Name, "expected arguments after `:`")

			return {Kind = "MethodCall", Colon = Colon, Name = Name, TypeArguments = TypeArguments, Args = Args}
		end

		return nil
	end

	const function ParsePrefix(): Prefix?
		const Token = Current()

		if IsSymbol(Token, "(") then
			const Open = Consume()
			const Inner = RequireExpression("expected an expression after `(`", Open)

			return {Kind = "Parentheses", Open = Open, Inner = Inner, Close = Require(")", "expected `)` after expression")}
		elseif Token.Kind == "Identifier" then
			return {Kind = "Name", Token = Consume()}
		end

		return nil
	end

	const function ParseSuffixes(): {Suffix}
		const Suffixes: {Suffix} = {}

		while true do
			const Suffix = ParseSuffix()

			if not Suffix then
				return Suffixes
			end

			table.insert(Suffixes, Suffix)
		end
	end

	-- A prefix with its suffixes: the prefix alone, a call, or an indexed variable.
	const function Chain(Prefix: Prefix, Suffixes: {Suffix}): Expression
		if #Suffixes == 0 then
			return Prefix
		elseif IsCallSuffix(Suffixes[#Suffixes]) then
			return {Kind = "Call", Prefix = Prefix, Suffixes = Suffixes} :: Tree.Call
		end

		return {Kind = "Index", Prefix = Prefix, Suffixes = Suffixes} :: Tree.Index
	end

	function Rules.Table(Open: Token): Tree.Table
		const Fields = NewList<<Tree.Field>>()

		while not IsSymbol(Current(), "}") do
			const Token = Current()

			if IsSymbol(Token, "[") then
				const KeyOpen = Consume()
				const Key = RequireExpression("expected an expression after `[`", KeyOpen)
				const KeyClose = Require("]", "expected `]` after expression")
				const Equal = Require("=", "expected `=` after expression")
				const Value = RequireExpression("expected an expression after `=`", Equal)

				table.insert(
					Fields.Items,
					{Kind = "KeyField", Open = KeyOpen, Key = Key, Close = KeyClose, Equal = Equal, Value = Value} :: Tree.KeyField
				)
			elseif Token.Kind == "Identifier" and IsSymbol(Peek(), "=") then
				const Name = Consume()
				const Equal = Consume()
				const Value = RequireExpression("expected an expression after `=`", Equal)

				table.insert(Fields.Items, {Kind = "NameField", Name = Name, Equal = Equal, Value = Value} :: Tree.NameField)
			else
				table.insert(
					Fields.Items,
					{Kind = "ValueField", Value = RequireExpression("expected a field", Token)} :: Tree.ValueField
				)
			end

			const Separator = Current()

			if not (IsSymbol(Separator, ",") or IsSymbol(Separator, ";")) then
				break
			end

			table.insert(Fields.Separators, Consume())
		end

		return {Kind = "Table", Open = Open, Fields = Fields, Close = Require("}", "expected `}` after last field")}
	end

	const function ParseIfExpression(If: Token): Tree.IfExpression
		const Binding = ParseConditionBinding("if")
		const Condition = RequireExpression("expected a condition", If)
		const Then = Require("then", "expected `then` after condition")
		const Value = RequireExpression("expected an expression", Then)
		const ElseIfs: {Tree.ElseIfExpression} = {}

		while true do
			const ElseIf = ConsumeIf("elseif")

			if not ElseIf then
				break
			end

			const ElseIfBinding = ParseConditionBinding("if")
			const ElseIfCondition = RequireExpression("expected a condition", ElseIf)
			const ElseIfThen = Require("then", "expected `then` after condition")

			table.insert(
				ElseIfs,
				{
					Kind = "ElseIfExpression",
					ElseIf = ElseIf,
					Binding = ElseIfBinding,
					Condition = ElseIfCondition,
					Then = ElseIfThen,
					Value = RequireExpression("expected an expression", ElseIfThen),
				} :: Tree.ElseIfExpression
			)
		end

		const Else = Require("else", "expected `else` when parsing if then else expression")

		return {
			Kind = "IfExpression",
			If = If,
			Binding = Binding,
			Condition = Condition,
			Then = Then,
			Value = Value,
			ElseIfs = ElseIfs,
			Else = Else,
			ElseValue = RequireExpression("expected an expression", Else),
		}
	end

	-- The rest of an interpolated string after its first section, Begin.
	const function ParseInterpolatedString(Begin: Token): Tree.InterpolatedString
		const Segments: {Tree.Segment} = {}
		local Literal = Begin

		while true do
			if #Literal.Trailing == 0 and IsSymbol(Current(), "{") then
				Refuse(Current(), "unexpected double brace, try \\{ if you meant to escape")
			end

			const Value = RequireExpression("expected expression after `{`", Literal)

			table.insert(Segments, {Kind = "Segment", Literal = Literal, Value = Value} :: Tree.Segment)

			const Next = Current()

			if Next.Kind ~= "Interpolated" then
				Refuse(Next, "interpolated string parameter can only contain an expression")
			end

			Literal = Consume()

			-- Only a section starting with `}` closes the string; a nested backtick string continues it, as in full-moon.
			if string.byte(Literal.Text, 1) == 125 and string.byte(Literal.Text, -1) == 96 then
				return {Kind = "InterpolatedString", Segments = Segments, Last = Literal}
			end
		end
	end

	-- Precedence climbing, as full-moon does it: an operator binds the right operand of a lower-precedence one,
	-- and `^` and `..` bind to the right.
	function Rules.WithPrecedence(Left: Expression, Precedence: number): Expression
		local Result = Left

		while true do
			const Operator = Current()
			const OperatorPrecedence = if Operator.Kind == "Symbol" then BinaryPrecedence[Operator.Text] else nil

			if not OperatorPrecedence or OperatorPrecedence < Precedence then
				return Result
			end

			Consume()
			Enter()

			local Right = Expect(Rules.Primary(), Operator, "expected expression after binary operator")

			Leave()

			while true do
				const Next = Current()
				const NextPrecedence = if Next.Kind == "Symbol" then BinaryPrecedence[Next.Text] else nil

				if not NextPrecedence then
					break
				end

				local Search: number

				if NextPrecedence > OperatorPrecedence then
					Search = OperatorPrecedence + 1
				elseif NextPrecedence == OperatorPrecedence and (Next.Text == "^" or Next.Text == "..") then
					Search = OperatorPrecedence
				else
					break
				end

				Enter()
				Right = Rules.WithPrecedence(Right, Search)
				Leave()
			end

			Result = {Kind = "Binary", Left = Result, Operator = Operator, Right = Right} :: Tree.Binary
		end
	end

	-- An expression without binary operators: full-moon's primary expression, which includes unary operators
	-- and a `::` assertion.
	const function ParseOperand(): Expression?
		const Token = Current()

		if IsSymbol(Token, "@") or IsSymbol(Token, "function") then
			const Attributes = ParseAttributes()
			const Function = Require("function", "expected `function` after attributes")
			const Body = Expect(Rules.FunctionBody(), Function, "expected a function body")

			return {Kind = "Function", Attributes = Attributes, Function = Function, Body = Body} :: Tree.Function
		elseif
			IsSymbol(Token, "true")
			or IsSymbol(Token, "false")
			or IsSymbol(Token, "nil")
			or IsSymbol(Token, "...")
			or Token.Kind == "String"
			or Token.Kind == "Number"
		then
			return {Kind = "Literal", Token = Consume()} :: Tree.Literal
		elseif Token.Kind == "Identifier" or IsSymbol(Token, "(") then
			const Prefix = ParsePrefix() :: Prefix

			return Chain(Prefix, ParseSuffixes())
		elseif IsSymbol(Token, "-") or IsSymbol(Token, "not") or IsSymbol(Token, "#") then
			const Operator = Consume()

			Enter()

			const Operand = Expect(Rules.Primary(), Operator, `expected an expression after {Operator.Text}`)

			Leave()

			return {
				Kind = "Unary",
				Operator = Operator,
				Operand = Rules.WithPrecedence(Operand, UnaryPrecedence),
			} :: Tree.Unary
		elseif IsSymbol(Token, "{") then
			return Rules.Table(Consume())
		elseif IsSymbol(Token, "if") then
			return ParseIfExpression(Consume())
		elseif Token.Kind == "Interpolated" and string.byte(Token.Text, 1) == 96 then
			const Begin = Consume()

			if string.byte(Begin.Text, -1) == 96 then
				return {Kind = "InterpolatedString", Segments = {}, Last = Begin} :: Tree.InterpolatedString
			end

			return ParseInterpolatedString(Begin)
		end

		return nil
	end

	function Rules.Primary(): Expression?
		const Operand = ParseOperand()

		if Operand == nil then
			return nil
		end

		const Operator = ConsumeIf("::")

		if Operator then
			return {Kind = "TypeAssertion", Value = Operand, Operator = Operator, Type = Rules.Type()} :: Tree.TypeAssertion
		end

		return Operand
	end

	function Rules.Expression(): Expression?
		Enter()

		const Primary = Rules.Primary()

		Leave()

		if not Primary then
			return nil
		end

		return Rules.WithPrecedence(Primary, 0)
	end

	-- Functions

	-- `...` as the last parameter, with its type or generic pack.
	const function ParseVariadicParameter(): Parameter
		const Ellipsis = Consume()
		const Colon = ConsumeIf(":")

		if not Colon then
			return {Kind = "Parameter", Name = Ellipsis}
		elseif Current().Kind == "Identifier" and IsSymbol(Peek(), "...") then
			const Name = Consume()
			const Pack = {Kind = "GenericPackType", Name = Name, Ellipsis = Consume()} :: Tree.GenericPackType

			return {Kind = "Parameter", Name = Ellipsis, Type = {Kind = "TypeSpecifier", Punctuation = Colon, Type = Pack}}
		end

		return {Kind = "Parameter", Name = Ellipsis, Type = ParseTypeSpecifier(Colon)}
	end

	function Rules.FunctionBody(): FunctionBody?
		const Generics = ParseGenericDeclaration(false)
		const Open = ConsumeIf("(")

		if not Open then
			if Generics then
				Refuse(Current(), "expected `(` after generics")
			end

			return nil
		end

		const Parameters = NewList<<Parameter>>()

		while not IsSymbol(Current(), ")") do
			const Token = Current()

			if IsSymbol(Token, "...") then
				table.insert(Parameters.Items, ParseVariadicParameter())
				break
			elseif Token.Kind ~= "Identifier" then
				Refuse(Token, "expected a parameter name or `)`")
			end

			table.insert(Parameters.Items, ParseParameter() :: Parameter)

			const Comma = ConsumeIf(",")

			if not Comma then
				break
			end

			table.insert(Parameters.Separators, Comma)
		end

		const Close = Require(")", "expected a `)`")

		if #Parameters.Items > 0 and #Parameters.Separators == #Parameters.Items then
			Refuse(Parameters.Separators[#Parameters.Separators], "trailing commas in arguments are not allowed")
		end

		local ReturnType: TypeSpecifier? = nil
		const Colon = ConsumeIf(":")

		if Colon then
			ReturnType = {Kind = "TypeSpecifier", Punctuation = Colon, Type = ParseReturnType()} :: TypeSpecifier
		elseif IsSymbol(Current(), "->") then
			Refuse(Current(), "function return type annotations should use `:` instead of `->`")
		end

		const Body, End = BlockWithEnd("expected `end` to close function body block")

		return {
			Kind = "FunctionBody",
			Generics = Generics,
			Open = Open,
			Parameters = Parameters,
			Close = Close,
			ReturnType = ReturnType,
			Body = Body,
			End = End,
		}
	end

	-- Statements

	const function ParseLocal(Keyword: Token): Tree.Local
		const Names = ParseSeparated(ParseParameter) :: List<Parameter>
		const Equal = ConsumeIf("=")
		const Values = if Equal
			then Expect(ParseExpressionList(), Equal, "expected an expression")
			else NewList<<Expression>>()

		if Keyword.Text == "const" then
			if not Equal then
				Refuse(Keyword, "const declaration must have an assignment")
			end

			const Last = Values.Items[#Values.Items]
			const Expands = Last.Kind == "Call" or (Last.Kind == "Literal" and IsSymbol(Last.Token, "..."))

			if not Expands and #Names.Items ~= #Values.Items then
				Refuse(Keyword, `const declaration has {#Names.Items} names but {#Values.Items} values`)
			end
		end

		return {Kind = "Local", Keyword = Keyword, Names = Names, Equal = Equal, Values = Values}
	end

	const function ParseLocalFunction(Attributes: {Attribute}, Keyword: Token, Function: Token): Tree.LocalFunction
		const Name = RequireIdentifier("expected a function name")

		return {
			Kind = "LocalFunction",
			Attributes = Attributes,
			Keyword = Keyword,
			Function = Function,
			Name = Name,
			Body = Expect(Rules.FunctionBody(), Function, "expected a function body"),
		}
	end

	const function ParseFunctionDeclaration(Attributes: {Attribute}, Function: Token): Tree.FunctionDeclaration
		const Names = NewList<<Token>>()
		local Colon: Token? = nil
		local Method: Token? = nil

		table.insert(Names.Items, RequireIdentifier("expected function name"))

		while true do
			if IsSymbol(Current(), ".") then
				table.insert(Names.Separators, Consume())
				table.insert(Names.Items, RequireIdentifier("expected name after `.`"))
			elseif IsSymbol(Current(), ":") then
				Colon = Consume()
				Method = RequireIdentifier("expected name after `:`")
				break
			else
				break
			end
		end

		return {
			Kind = "FunctionDeclaration",
			Attributes = Attributes,
			Function = Function,
			Name = {Kind = "FunctionName", Names = Names, Colon = Colon, Method = Method},
			Body = Expect(Rules.FunctionBody(), Function, "expected a function body"),
		}
	end

	const function ParseFor(For: Token): Statement
		const Names = Expect(ParseSeparated(ParseParameter), For, "expected name after `for`")

		if #Names.Items == 1 and IsSymbol(Current(), "=") then
			const Equal = Consume()
			const Start = RequireExpression("expected start expression after `=`", Equal)
			const StartComma = Require(",", "expected `,` after start expression")
			const Limit = RequireExpression("expected end expression after `,`", StartComma)
			const StepComma = ConsumeIf(",")
			const Step = if StepComma then RequireExpression("expected step expression after `,`", StepComma) else nil
			const Do = Require("do", "expected `do` after step expression")
			const Body, End = BlockWithEnd("expected `end` to close numeric for loop block")

			return {
				Kind = "NumericFor",
				For = For,
				Index = Names.Items[1],
				Equal = Equal,
				Start = Start,
				StartComma = StartComma,
				Limit = Limit,
				StepComma = StepComma,
				Step = Step,
				Do = Do,
				Body = Body,
				End = End,
			} :: Tree.NumericFor
		end

		const In = Require("in", "expected `in` after name list")
		const Values = Expect(ParseExpressionList(), In, "expected expressions after `in`")
		const Do = Require("do", "expected `do` after expression list")
		const Body, End = BlockWithEnd("expected `end` to close for loop block")

		return {
			Kind = "GenericFor",
			For = For,
			Names = Names,
			In = In,
			Values = Values,
			Do = Do,
			Body = Body,
			End = End,
		} :: Tree.GenericFor
	end

	const function ParseIf(If: Token): Tree.If
		const Binding = ParseConditionBinding("if")
		const Condition = RequireExpression("expected condition after `if`", If)
		const Then = Require("then", "expected `then` after condition")
		const Body = NestedBlock()
		const ElseIfs: {Tree.ElseIf} = {}

		while true do
			const ElseIf = ConsumeIf("elseif")

			if not ElseIf then
				break
			end

			const ElseIfBinding = ParseConditionBinding("if")
			const ElseIfCondition = RequireExpression("expected condition after `elseif`", ElseIf)
			const ElseIfThen = Require("then", "expected `then` after condition")

			table.insert(
				ElseIfs,
				{
					Kind = "ElseIf",
					ElseIf = ElseIf,
					Binding = ElseIfBinding,
					Condition = ElseIfCondition,
					Then = ElseIfThen,
					Body = NestedBlock(),
				} :: Tree.ElseIf
			)
		end

		const Else = ConsumeIf("else")
		const ElseBody = if Else then NestedBlock() else nil

		return {
			Kind = "If",
			If = If,
			Binding = Binding,
			Condition = Condition,
			Then = Then,
			Body = Body,
			ElseIfs = ElseIfs,
			Else = Else,
			ElseBody = ElseBody,
			End = Require("end", "expected `end` to conclude `if`"),
		}
	end

	const function ParseTypeDeclaration(Export: Token?, Type: Token): Tree.TypeDeclaration
		const Name = RequireIdentifier("expected type name")
		const Generics = ParseGenericDeclaration(true)
		const Equal = Require("=", "expected `=` after type name")

		return {
			Kind = "TypeDeclaration",
			Export = Export,
			Type = Type,
			Name = Name,
			Generics = Generics,
			Equal = Equal,
			Value = Rules.Type(),
		}
	end

	-- After `type` (and `export` when present): a type function or a type alias.
	const function ParseTypeStatement(Export: Token?, Type: Token): Statement
		const Function = ConsumeIf("function")

		if not Function then
			return ParseTypeDeclaration(Export, Type)
		end

		const Name = RequireIdentifier("expected a type function name")
		const Body = Expect(Rules.FunctionBody(), Function, "expected a type function body")

		return {Kind = "TypeFunction", Export = Export, Type = Type, Function = Function, Name = Name, Body = Body} :: Tree.TypeFunction
	end

	-- A statement led by a bare name that is not a call or assignment: a contextual keyword's statement.
	const function ParseContextual(Word: Token): Statement | LastStatement
		if Word.Text == "export" then
			if not IsIdentifier(Current(), "type") then
				Refuse(Current(), "expected `type` after `export`")
			end

			return ParseTypeStatement(Word, Consume())
		elseif Word.Text == "type" then
			return ParseTypeStatement(nil, Word)
		elseif Word.Text == "continue" then
			return {Kind = "Continue", Token = Word} :: Tree.Continue
		elseif Word.Text == "const" then
			if Current().Kind == "Identifier" then
				return ParseLocal(Word)
			end

			const Function = Require("function", "expected a variable name or `function` after `const`")

			return ParseLocalFunction({}, Word, Function)
		end

		return Refuse(Current(), "unexpected expression when looking for a statement")
	end

	-- An assignment target after a `,`: a variable, not a call.
	const function ParseTarget(Comma: Token): Expression
		const Prefix = Expect(ParsePrefix(), Comma, "expected another variable")
		const Target = Chain(Prefix, ParseSuffixes())

		if Target.Kind == "Call" then
			Refuse(Comma, "can't assign to the result of a call")
		end

		return Target
	end

	-- A statement starting with a name or `(`: a call, an assignment, or a contextual keyword's statement.
	const function ParseExpressionStatement(): Statement | LastStatement
		const First = Chain(ParsePrefix() :: Prefix, ParseSuffixes())

		if First.Kind == "Call" then
			return First
		end

		const Token = Current()

		if Token.Kind == "Symbol" and CompoundOperators[Token.Text] then
			const Operator = Consume()

			return {
				Kind = "CompoundAssignment",
				Target = First,
				Operator = Operator,
				Value = RequireExpression("expected expression to set to", Operator),
			} :: Tree.CompoundAssignment
		elseif not (IsSymbol(Token, ",") or IsSymbol(Token, "=")) then
			if First.Kind ~= "Name" then
				Refuse(Token, "unexpected expression when looking for a statement")
			end

			return ParseContextual((First :: Tree.Name).Token)
		end

		const Targets = NewList<<Expression>>()

		table.insert(Targets.Items, First)

		while true do
			const Comma = ConsumeIf(",")

			if not Comma then
				break
			end

			table.insert(Targets.Separators, Comma)
			table.insert(Targets.Items, ParseTarget(Comma))
		end

		const Equal = Require("=", "expected `=` after name")
		const Values = Expect(ParseExpressionList(), Equal, "expected values to set to")

		return {Kind = "Assignment", Targets = Targets, Equal = Equal, Values = Values} :: Tree.Assignment
	end

	-- After attributes: the function statement they decorate.
	const function ParseDecorated(Attributes: {Attribute}): Statement
		const Next = Current()

		if IsSymbol(Next, "function") then
			return ParseFunctionDeclaration(Attributes, Consume())
		elseif IsSymbol(Next, "local") or IsIdentifier(Next, "const") then
			const Keyword = Consume()
			const Function = Require("function", `expected \`{Keyword.Text} function\` after attribute`)

			return ParseLocalFunction(Attributes, Keyword, Function)
		end

		return Refuse(Next, "expected `function`, `local function`, or `const function` after attribute")
	end

	-- A statement, or nil when Current cannot start one; `continue` comes back as a last statement.
	const function ParseStatement(): (Statement | LastStatement)?
		const Token = Current()

		if IsSymbol(Token, "local") then
			const Keyword = Consume()

			if Current().Kind == "Identifier" then
				return ParseLocal(Keyword)
			end

			return ParseLocalFunction({}, Keyword, Require("function", "expected either a variable name or `function`"))
		elseif IsSymbol(Token, "for") then
			return ParseFor(Consume())
		elseif IsSymbol(Token, "do") then
			const Do = Consume()
			const Body, End = BlockWithEnd("expected `end` to close do block")

			return {Kind = "Do", Do = Do, Body = Body, End = End} :: Tree.Do
		elseif IsSymbol(Token, "if") then
			return ParseIf(Consume())
		elseif IsSymbol(Token, "function") then
			return ParseFunctionDeclaration({}, Consume())
		elseif IsSymbol(Token, "repeat") then
			const Repeat = Consume()
			const Body = NestedBlock()
			const Until = Require("until", "expected `until` after block")
			const Condition = RequireExpression("expected a condition after `until`", Until)

			return {Kind = "Repeat", Repeat = Repeat, Body = Body, Until = Until, Condition = Condition} :: Tree.Repeat
		elseif IsSymbol(Token, "while") then
			const While = Consume()
			const Binding = ParseConditionBinding("while")
			const Condition = RequireExpression("expected a condition after `while`", While)
			const Do = Require("do", "expected `do` after condition")
			const Body, End = BlockWithEnd("expected `end` to close while loop block")

			return {
				Kind = "While",
				While = While,
				Binding = Binding,
				Condition = Condition,
				Do = Do,
				Body = Body,
				End = End,
			} :: Tree.While
		elseif Token.Kind == "Identifier" or IsSymbol(Token, "(") then
			return ParseExpressionStatement()
		elseif IsSymbol(Token, "@") then
			return ParseDecorated(ParseAttributes())
		end

		return nil
	end

	const function ParseLastStatement(): LastStatement?
		const Token = Current()

		if IsSymbol(Token, "return") then
			const Return = Consume()

			return {Kind = "Return", Return = Return, Values = ParseExpressionList() or NewList<<Expression>>()} :: Tree.Return
		elseif IsSymbol(Token, "break") then
			return {Kind = "Break", Token = Consume()} :: Tree.Break
		end

		return nil
	end

	function Rules.Block(): Block
		const Statements: {Statement} = {}
		const Semicolons: {[number]: Token} = {}
		local Last: LastStatement? = nil

		while true do
			const Statement = ParseStatement()

			if Statement == nil then
				Last = ParseLastStatement()
				break
			elseif Statement.Kind == "Continue" then
				Last = Statement :: Tree.Continue
				break
			end

			table.insert(Statements, Statement :: Statement)
			Semicolons[#Statements] = ConsumeIf(";")
		end

		return {
			Kind = "Block",
			Statements = Statements,
			Semicolons = Semicolons,
			Last = Last,
			LastSemicolon = if Last then ConsumeIf(";") else nil,
		}
	end

	const Body = Rules.Block()
	const Eof = Current()

	if Eof.Kind ~= "Eof" then
		Refuse(
			Eof,
			if Body.Last then "unexpected statement after last statement" else "unexpected token, this needs to be a statement"
		)
	end

	return {Kind = "Ast", Body = Body, Eof = Eof}
end

return Parse
