--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The lossless syntax tree of a Luau file: tokens with their trivia, and the nodes the parser builds from
        them. Printing a tree gives back the exact text it was parsed from.

    Invariants:
        - Nodes are never changed after they are built; a rewrite builds new nodes and shares the unchanged ones.
        - Every token of the source is in exactly one node, so whitespace and comments live only in trivia.
        - A token the formatter makes has positions 0.

    Design Notes:
        Tokens and nodes both carry Kind; a token is told apart by its Leading trivia. A List keeps the separator
        after each item (Separators[Index] follows Items[Index]; only the last item may have none, except in
        parsed tables and laid-out lists, which may end with one). Names that may carry a type (locals, parameters, loop
        variables) are Parameter nodes, so a name and its type print together.
        Fields lists, per node Kind, the fields in print order; walks and printing read only that table.
]]

export type TriviaKind = "Whitespace" | "Comment" | "BlockComment" | "Shebang"

export type Trivia = {
	Kind: TriviaKind,
	Text: string,
	Start: number,
	End: number,
}

-- Whitespace tokens are made only by the layout, for a line break standing where a separator would be.
export type TokenKind = "Identifier" | "Symbol" | "Number" | "String" | "Interpolated" | "Whitespace" | "Eof"

export type Token = {
	Kind: TokenKind,
	Text: string,
	Leading: {Trivia},
	Trailing: {Trivia},
	-- Zero-based byte offsets of the token's text, end exclusive.
	Start: number,
	End: number,
	-- Lines of the first and last character.
	Line: number,
	EndLine: number,
}

export type List<T> = {
	Kind: "List",
	Items: {T},
	Separators: {Token},
}

export type Block = {
	Kind: "Block",
	Statements: {Statement},
	-- The `;` after a statement, by statement index.
	Semicolons: {[number]: Token},
	Last: LastStatement?,
	LastSemicolon: Token?,
}

export type Ast = {
	Kind: "Ast",
	Body: Block,
	Eof: Token,
}

export type TypeSpecifier = {
	Kind: "TypeSpecifier",
	Punctuation: Token,
	Type: Type,
}

export type Parameter = {
	Kind: "Parameter",
	Name: Token,
	Type: TypeSpecifier?,
}

-- `@name`, or the bracketed form `@[name, name(arguments), name {table}, name "string"]` (Name or Open, Entries
-- and Close).
export type Attribute = {
	Kind: "Attribute",
	At: Token,
	Name: Token?,
	Open: Token?,
	Entries: List<AttributeEntry>?,
	Close: Token?,
}

-- One attribute inside `@[...]`, with its arguments when it takes any.
export type AttributeEntry = {
	Kind: "AttributeEntry",
	Name: Token,
	Args: Arguments?,
}

export type ConditionBinding = {
	Kind: "ConditionBinding",
	Keyword: Token,
	Name: Token,
	Type: TypeSpecifier?,
	Equal: Token,
}

export type GenericParameter = {
	Kind: "GenericParameter",
	Name: Token,
	Ellipsis: Token?,
	Equal: Token?,
	Default: Type?,
}

export type GenericDeclaration = {
	Kind: "GenericDeclaration",
	Open: Token,
	Parameters: List<GenericParameter>,
	Close: Token,
}

export type FunctionBody = {
	Kind: "FunctionBody",
	Generics: GenericDeclaration?,
	Open: Token,
	Parameters: List<Parameter>,
	Close: Token,
	ReturnType: TypeSpecifier?,
	Body: Block,
	End: Token,
}

export type FunctionName = {
	Kind: "FunctionName",
	Names: List<Token>,
	Colon: Token?,
	Method: Token?,
}

-- Statements

export type Assignment = {
	Kind: "Assignment",
	Targets: List<Expression>,
	Equal: Token,
	Values: List<Expression>,
}

export type CompoundAssignment = {
	Kind: "CompoundAssignment",
	Target: Expression,
	Operator: Token,
	Value: Expression,
}

export type Do = {
	Kind: "Do",
	Do: Token,
	Body: Block,
	End: Token,
}

export type FunctionDeclaration = {
	Kind: "FunctionDeclaration",
	Attributes: {Attribute},
	Function: Token,
	Name: FunctionName,
	Body: FunctionBody,
}

export type GenericFor = {
	Kind: "GenericFor",
	For: Token,
	Names: List<Parameter>,
	In: Token,
	Values: List<Expression>,
	Do: Token,
	Body: Block,
	End: Token,
}

export type ElseIf = {
	Kind: "ElseIf",
	ElseIf: Token,
	Binding: ConditionBinding?,
	Condition: Expression,
	Then: Token,
	Body: Block,
}

export type If = {
	Kind: "If",
	If: Token,
	Binding: ConditionBinding?,
	Condition: Expression,
	Then: Token,
	Body: Block,
	ElseIfs: {ElseIf},
	Else: Token?,
	ElseBody: Block?,
	End: Token,
}

-- `local` or `const` names, with values when Equal is present.
export type Local = {
	Kind: "Local",
	Keyword: Token,
	Names: List<Parameter>,
	Equal: Token?,
	Values: List<Expression>,
}

-- `local function` or `const function`.
export type LocalFunction = {
	Kind: "LocalFunction",
	Attributes: {Attribute},
	Keyword: Token,
	Function: Token,
	Name: Token,
	Body: FunctionBody,
}

export type NumericFor = {
	Kind: "NumericFor",
	For: Token,
	Index: Parameter,
	Equal: Token,
	Start: Expression,
	StartComma: Token,
	Limit: Expression,
	StepComma: Token?,
	Step: Expression?,
	Do: Token,
	Body: Block,
	End: Token,
}

export type Repeat = {
	Kind: "Repeat",
	Repeat: Token,
	Body: Block,
	Until: Token,
	Condition: Expression,
}

export type While = {
	Kind: "While",
	While: Token,
	Binding: ConditionBinding?,
	Condition: Expression,
	Do: Token,
	Body: Block,
	End: Token,
}

export type TypeDeclaration = {
	Kind: "TypeDeclaration",
	Export: Token?,
	Type: Token,
	Name: Token,
	Generics: GenericDeclaration?,
	Equal: Token,
	Value: Type,
}

export type TypeFunction = {
	Kind: "TypeFunction",
	Export: Token?,
	Type: Token,
	Function: Token,
	Name: Token,
	Body: FunctionBody,
}

export type Statement =
	Assignment
	| CompoundAssignment
	| Call
	| Do
	| FunctionDeclaration
	| GenericFor
	| If
	| Local
	| LocalFunction
	| NumericFor
	| Repeat
	| While
	| TypeDeclaration
	| TypeFunction

export type Return = {
	Kind: "Return",
	Return: Token,
	Values: List<Expression>,
}

export type Break = {
	Kind: "Break",
	Token: Token,
}

export type Continue = {
	Kind: "Continue",
	Token: Token,
}

export type LastStatement = Return | Break | Continue

-- Expressions

export type Binary = {
	Kind: "Binary",
	Left: Expression,
	Operator: Token,
	Right: Expression,
}

export type Unary = {
	Kind: "Unary",
	Operator: Token,
	Operand: Expression,
}

export type Parentheses = {
	Kind: "Parentheses",
	Open: Token,
	Inner: Expression,
	Close: Token,
}

export type Function = {
	Kind: "Function",
	Attributes: {Attribute},
	Function: Token,
	Body: FunctionBody,
}

export type Name = {
	Kind: "Name",
	Token: Token,
}

-- A number, a quoted or long string, `true`, `false`, `nil` or `...`.
export type Literal = {
	Kind: "Literal",
	Token: Token,
}

export type ArgumentList = {
	Kind: "ArgumentList",
	Open: Token,
	Arguments: List<Expression>,
	Close: Token,
}

export type Arguments = ArgumentList | Literal | Table

export type Prefix = Name | Parentheses

export type AnonymousCall = {
	Kind: "AnonymousCall",
	Args: Arguments,
}

export type MethodCall = {
	Kind: "MethodCall",
	Colon: Token,
	Name: Token,
	TypeArguments: TypeInstantiation?,
	Args: Arguments,
}

export type BracketIndex = {
	Kind: "BracketIndex",
	Open: Token,
	Key: Expression,
	Close: Token,
}

export type DotIndex = {
	Kind: "DotIndex",
	Dot: Token,
	Name: Token,
}

-- `<<T>>` after a call target or method name.
export type TypeInstantiation = {
	Kind: "TypeInstantiation",
	OuterOpen: Token,
	InnerOpen: Token,
	Types: List<Type>,
	InnerClose: Token,
	OuterClose: Token,
}

export type Suffix = AnonymousCall | MethodCall | BracketIndex | DotIndex | TypeInstantiation

-- A call: its last suffix is AnonymousCall or MethodCall.
export type Call = {
	Kind: "Call",
	Prefix: Prefix,
	Suffixes: {Suffix},
}

-- A variable reached through suffixes; its last suffix is an index or a type instantiation.
export type Index = {
	Kind: "Index",
	Prefix: Prefix,
	Suffixes: {Suffix},
}

export type ElseIfExpression = {
	Kind: "ElseIfExpression",
	ElseIf: Token,
	Binding: ConditionBinding?,
	Condition: Expression,
	Then: Token,
	Value: Expression,
}

export type IfExpression = {
	Kind: "IfExpression",
	If: Token,
	Binding: ConditionBinding?,
	Condition: Expression,
	Then: Token,
	Value: Expression,
	ElseIfs: {ElseIfExpression},
	Else: Token,
	ElseValue: Expression,
}

export type Segment = {
	Kind: "Segment",
	Literal: Token,
	Value: Expression,
}

export type InterpolatedString = {
	Kind: "InterpolatedString",
	Segments: {Segment},
	Last: Token,
}

export type KeyField = {
	Kind: "KeyField",
	Open: Token,
	Key: Expression,
	Close: Token,
	Equal: Token,
	Value: Expression,
}

export type NameField = {
	Kind: "NameField",
	Name: Token,
	Equal: Token,
	Value: Expression,
}

export type ValueField = {
	Kind: "ValueField",
	Value: Expression,
}

export type Field = KeyField | NameField | ValueField

export type Table = {
	Kind: "Table",
	Open: Token,
	Fields: List<Field>,
	Close: Token,
}

export type TypeAssertion = {
	Kind: "TypeAssertion",
	Value: Expression,
	Operator: Token,
	Type: Type,
}

export type Expression =
	Binary
	| Unary
	| Parentheses
	| Function
	| Call
	| Name
	| Index
	| Literal
	| IfExpression
	| InterpolatedString
	| Table
	| TypeAssertion

-- Types

export type ArrayType = {
	Kind: "ArrayType",
	Open: Token,
	Access: Token?,
	Element: Type,
	Close: Token,
}

-- A name, or `nil`.
export type BasicType = {
	Kind: "BasicType",
	Token: Token,
}

export type StringType = {
	Kind: "StringType",
	Token: Token,
}

export type BooleanType = {
	Kind: "BooleanType",
	Token: Token,
}

export type TypeArgument = {
	Kind: "TypeArgument",
	Name: Token?,
	Colon: Token?,
	Type: Type,
}

export type CallbackType = {
	Kind: "CallbackType",
	Generics: GenericDeclaration?,
	Open: Token,
	Arguments: List<TypeArgument>,
	Close: Token,
	Arrow: Token,
	Return: Type,
}

export type GenericType = {
	Kind: "GenericType",
	Base: Token,
	Open: Token,
	Arguments: List<Type>,
	Close: Token,
}

export type GenericPackType = {
	Kind: "GenericPackType",
	Name: Token,
	Ellipsis: Token,
}

export type UnionType = {
	Kind: "UnionType",
	LeadingOperator: Token?,
	Types: List<Type>,
}

export type IntersectionType = {
	Kind: "IntersectionType",
	LeadingOperator: Token?,
	Types: List<Type>,
}

export type ModuleType = {
	Kind: "ModuleType",
	Module: Token,
	Dot: Token,
	Type: BasicType | GenericType,
}

export type OptionalType = {
	Kind: "OptionalType",
	Base: Type,
	Question: Token,
}

export type IndexKey = {
	Kind: "IndexKey",
	Open: Token,
	Key: Type,
	Close: Token,
}

export type TypeField = {
	Kind: "TypeField",
	Access: Token?,
	-- A name token, or a bracketed key type.
	Key: Token | IndexKey,
	Colon: Token,
	Value: Type,
}

export type TableType = {
	Kind: "TableType",
	Open: Token,
	Fields: List<TypeField>,
	Close: Token,
}

export type TypeofType = {
	Kind: "TypeofType",
	Typeof: Token,
	Open: Token,
	Inner: Expression,
	Close: Token,
}

export type TupleType = {
	Kind: "TupleType",
	Open: Token,
	Types: List<Type>,
	Close: Token,
}

export type VariadicType = {
	Kind: "VariadicType",
	Ellipsis: Token,
	Type: Type,
}

export type Type =
	ArrayType
	| BasicType
	| StringType
	| BooleanType
	| CallbackType
	| GenericType
	| GenericPackType
	| UnionType
	| IntersectionType
	| ModuleType
	| OptionalType
	| TableType
	| TypeofType
	| TupleType
	| VariadicType

export type Node =
	Ast
	| Block
	| Statement
	| LastStatement
	| Expression
	| Type
	| List<unknown>
	| TypeSpecifier
	| Parameter
	| Attribute
	| AttributeEntry
	| ConditionBinding
	| GenericParameter
	| GenericDeclaration
	| FunctionBody
	| FunctionName
	| ElseIf
	| ElseIfExpression
	| Segment
	| Field
	| Suffix
	| ArgumentList
	| TypeArgument
	| IndexKey
	| TypeField

-- The fields of each node kind, in print order. Block and List are walked by hand.
const Fields = {
	Ast = {"Body", "Eof"},
	TypeSpecifier = {"Punctuation", "Type"},
	Parameter = {"Name", "Type"},
	Attribute = {"At", "Name", "Open", "Entries", "Close"},
	AttributeEntry = {"Name", "Args"},
	ConditionBinding = {"Keyword", "Name", "Type", "Equal"},
	GenericParameter = {"Name", "Ellipsis", "Equal", "Default"},
	GenericDeclaration = {"Open", "Parameters", "Close"},
	FunctionBody = {"Generics", "Open", "Parameters", "Close", "ReturnType", "Body", "End"},
	FunctionName = {"Names", "Colon", "Method"},
	Assignment = {"Targets", "Equal", "Values"},
	CompoundAssignment = {"Target", "Operator", "Value"},
	Do = {"Do", "Body", "End"},
	FunctionDeclaration = {"Attributes", "Function", "Name", "Body"},
	GenericFor = {"For", "Names", "In", "Values", "Do", "Body", "End"},
	ElseIf = {"ElseIf", "Binding", "Condition", "Then", "Body"},
	If = {"If", "Binding", "Condition", "Then", "Body", "ElseIfs", "Else", "ElseBody", "End"},
	Local = {"Keyword", "Names", "Equal", "Values"},
	LocalFunction = {"Attributes", "Keyword", "Function", "Name", "Body"},
	NumericFor = {"For", "Index", "Equal", "Start", "StartComma", "Limit", "StepComma", "Step", "Do", "Body", "End"},
	Repeat = {"Repeat", "Body", "Until", "Condition"},
	While = {"While", "Binding", "Condition", "Do", "Body", "End"},
	TypeDeclaration = {"Export", "Type", "Name", "Generics", "Equal", "Value"},
	TypeFunction = {"Export", "Type", "Function", "Name", "Body"},
	Return = {"Return", "Values"},
	Break = {"Token"},
	Continue = {"Token"},
	Binary = {"Left", "Operator", "Right"},
	Unary = {"Operator", "Operand"},
	Parentheses = {"Open", "Inner", "Close"},
	Function = {"Attributes", "Function", "Body"},
	Name = {"Token"},
	Literal = {"Token"},
	ArgumentList = {"Open", "Arguments", "Close"},
	AnonymousCall = {"Args"},
	MethodCall = {"Colon", "Name", "TypeArguments", "Args"},
	BracketIndex = {"Open", "Key", "Close"},
	DotIndex = {"Dot", "Name"},
	TypeInstantiation = {"OuterOpen", "InnerOpen", "Types", "InnerClose", "OuterClose"},
	Call = {"Prefix", "Suffixes"},
	Index = {"Prefix", "Suffixes"},
	ElseIfExpression = {"ElseIf", "Binding", "Condition", "Then", "Value"},
	IfExpression = {"If", "Binding", "Condition", "Then", "Value", "ElseIfs", "Else", "ElseValue"},
	Segment = {"Literal", "Value"},
	InterpolatedString = {"Segments", "Last"},
	KeyField = {"Open", "Key", "Close", "Equal", "Value"},
	NameField = {"Name", "Equal", "Value"},
	ValueField = {"Value"},
	Table = {"Open", "Fields", "Close"},
	TypeAssertion = {"Value", "Operator", "Type"},
	ArrayType = {"Open", "Access", "Element", "Close"},
	BasicType = {"Token"},
	StringType = {"Token"},
	BooleanType = {"Token"},
	TypeArgument = {"Name", "Colon", "Type"},
	CallbackType = {"Generics", "Open", "Arguments", "Close", "Arrow", "Return"},
	GenericType = {"Base", "Open", "Arguments", "Close"},
	GenericPackType = {"Name", "Ellipsis"},
	UnionType = {"LeadingOperator", "Types"},
	IntersectionType = {"LeadingOperator", "Types"},
	ModuleType = {"Module", "Dot", "Type"},
	OptionalType = {"Base", "Question"},
	IndexKey = {"Open", "Key", "Close"},
	TypeField = {"Access", "Key", "Colon", "Value"},
	TableType = {"Open", "Fields", "Close"},
	TypeofType = {"Typeof", "Open", "Inner", "Close"},
	TupleType = {"Open", "Types", "Close"},
	VariadicType = {"Ellipsis", "Type"},
} :: {[string]: {string}}

type Visit = (Token) -> boolean?

const function IsToken(Value: unknown): boolean
	return type(Value) == "table" and (Value :: {[string]: unknown}).Leading ~= nil
end

-- Calls Visit with each token of Value in print order until Visit returns true; returns whether it did.
const function Walk(Value: unknown, Visit: Visit): boolean
	if type(Value) ~= "table" then
		return false
	end

	const Data = Value :: {[string]: unknown}

	if Data.Leading ~= nil then
		return Visit(Value :: Token) == true
	end

	const Kind = Data.Kind

	if Kind == nil then
		for _, Item in Value :: {unknown} do
			if Walk(Item, Visit) then
				return true
			end
		end

		return false
	elseif Kind == "List" then
		const List = Value :: List<unknown>

		for Position, Item in List.Items do
			if Walk(Item, Visit) or Walk(List.Separators[Position], Visit) then
				return true
			end
		end

		return false
	elseif Kind == "Block" then
		const Block = Value :: Block

		for Position, Statement in Block.Statements do
			if Walk(Statement, Visit) or Walk(Block.Semicolons[Position], Visit) then
				return true
			end
		end

		return Walk(Block.Last, Visit) or Walk(Block.LastSemicolon, Visit)
	end

	for _, Field in Fields[Kind :: string] do
		if Walk(Data[Field], Visit) then
			return true
		end
	end

	return false
end

-- Calls Visit with every token of Value in print order.
const function EachToken(Value: unknown, Visit: (Token) -> ())
	Walk(Value, function(Token: Token): boolean?
		Visit(Token)
		return nil
	end)
end

const function FirstToken(Value: unknown): Token?
	local First: Token? = nil

	Walk(Value, function(Token: Token): boolean?
		First = Token
		return true
	end)

	return First
end

const function LastToken(Value: unknown): Token?
	local Last: Token? = nil

	Walk(Value, function(Token: Token): boolean?
		Last = Token
		return nil
	end)

	return Last
end

const function AppendTrivia(Parts: {string}, Trivia: {Trivia})
	for _, Item in Trivia do
		table.insert(Parts, Item.Text)
	end
end

-- The exact text of Value: every token with its trivia.
const function Print(Value: unknown): string
	const Parts: {string} = {}

	EachToken(Value, function(Token: Token)
		AppendTrivia(Parts, Token.Leading)
		table.insert(Parts, Token.Text)
		AppendTrivia(Parts, Token.Trailing)
	end)

	return table.concat(Parts)
end

return {
	Fields = Fields,
	IsToken = IsToken,
	Walk = Walk,
	EachToken = EachToken,
	FirstToken = FirstToken,
	LastToken = LastToken,
	Print = Print,
}
