--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The layout rules one layout module calls in another. Expressions contain functions, functions contain
        blocks, blocks contain expressions, so the modules cannot require each other; each instead fills in its
        rules here when required, and calls the others' through this table.

    Invariants:
        - Every rule is filled in by exactly one module, named beside it; Layout/init.luau requires them all before
          any rule runs.

    Design Notes:
        Rules a module only uses itself stay local to it. Every rule takes nodes from the input tree and returns
        new nodes; none changes its input.
]]

const Style = require("./Style")
const Space = require("./Space")
const Tree = require("@Formatter/Syntax/Tree")

type Context = Style.Context
type Shape = Space.Shape
type Token = Tree.Token
type Trivia = Tree.Trivia
type List<T> = Tree.List<T>
type Expression = Tree.Expression

-- How a table is laid out.
export type TableKind = "MultiLine" | "SingleLine" | "Empty"

-- A field formatter for table layouts: the formatted field and the comments taken from after it.
export type FieldFormatter<T> = (Context, T, TableKind, Shape) -> (T, {Trivia})

export type Rules = {
	-- Expressions.luau
	Expression: (Context, Expression, Shape) -> Expression,
	-- Expression laid out over several lines at its binary operators, hung HangLevel levels when given.
	HangExpression: (Context, Expression, Shape, HangLevel: number?) -> Expression,
	-- HangExpression ending with a new line, for a condition before `then` or `do`.
	HangExpressionTrailingNewLine: (Context, Expression, Shape, HangLevel: number?) -> Expression,
	-- Trailing is the width of the suffixes after the prefix on its line, which a parenthesized table leaves room for.
	Prefix: (Context, Tree.Prefix, Shape, Trailing: number) -> Tree.Prefix,
	-- KeepParentheses: the call is followed by an index or method call, so its arguments keep their parentheses.
	Suffix: (Context, Tree.Suffix, Shape, KeepParentheses: boolean) -> Tree.Suffix,
	-- An assignable expression: a Name or an Index.
	Variable: (Context, Expression, Shape) -> Expression,
	IsBracketsString: (Expression) -> boolean,
	-- `.name`, with the dot moved after comments between them.
	DotName: (Context, Dot: Token, Name: Token, Shape) -> (Token, Token),

	-- Functions.luau
	AnonymousFunction: (Context, Tree.Function, Shape) -> Tree.Function,
	Call: (Context, Tree.Call, Shape) -> Tree.Call,
	-- A call suffix (AnonymousCall or MethodCall).
	CallSuffix: (Context, Tree.AnonymousCall | Tree.MethodCall, Shape, KeepParentheses: boolean) -> Tree.Suffix,
	FunctionBody: (Context, Tree.FunctionBody, Shape) -> Tree.FunctionBody,
	ShouldCollapseFunctionBody: (Context, Tree.FunctionBody) -> boolean,
	FunctionDeclaration: (Context, Tree.FunctionDeclaration, Shape) -> Tree.FunctionDeclaration,
	-- `local function` and `const function`.
	LocalFunction: (Context, Tree.LocalFunction, Shape) -> Tree.LocalFunction,

	-- Tables.luau
	-- Trailing is the width of what follows the table on its last line (` :: T`), which one line must leave room for.
	Table: (Context, Tree.Table, Shape, Trailing: number?) -> Tree.Table,
	TableBraces: (Context, Open: Token, Close: Token, TableKind, Shape) -> (Token, Token),
	SingleLineTable: <T>(Context, Open: Token, List<T>, Close: Token, FieldFormatter<T>, Shape) -> (Token, List<T>, Token),
	MultilineTable: <T>(Context, Open: Token, List<T>, Close: Token, FieldFormatter<T>, Shape) -> (Token, List<T>, Token),

	-- Types.luau
	Type: (Context, Tree.Type, Shape) -> Tree.Type,
	TypeSpecifier: (Context, Tree.TypeSpecifier, Shape) -> Tree.TypeSpecifier,
	-- The `:: Type` of a type assertion.
	TypeCast: (Context, Operator: Token, Tree.Type, Shape) -> (Token, Tree.Type),
	GenericDeclaration: (Context, Tree.GenericDeclaration, Shape) -> Tree.GenericDeclaration,
	TypeInstantiation: (Context, Tree.TypeInstantiation, Shape) -> Tree.TypeInstantiation,
	-- `type` and `export type` declarations.
	TypeDeclaration: (Context, Tree.TypeDeclaration, Shape) -> Tree.TypeDeclaration,
	-- `type function` and `export type function`.
	TypeFunction: (Context, Tree.TypeFunction, Shape) -> Tree.TypeFunction,
	ConditionBinding: (Context, Tree.ConditionBinding, Shape) -> Tree.ConditionBinding,
	ConditionBindingWidth: (Tree.ConditionBinding) -> number,
	Attribute: (Context, Tree.Attribute, Shape) -> Tree.Attribute,

	-- Assignments.luau
	Assignment: (Context, Tree.Assignment, Shape) -> Tree.Assignment,
	-- `local` and `const` declarations.
	Local: (Context, Tree.Local, Shape) -> Tree.Local,
	-- Assignment and Local without the indent and new line around them, for a collapsed body.
	AssignmentNoTrivia: (Context, Tree.Assignment, Shape) -> Tree.Assignment,
	LocalNoTrivia: (Context, Tree.Local, Shape) -> Tree.Local,
	CompoundAssignment: (Context, Tree.CompoundAssignment, Shape) -> Tree.CompoundAssignment,
	CalculateHangLevel: (Expression) -> number?,
	HangList: (Context, List<Expression>, Shape) -> List<Expression>,
	HangEqualToken: (Context, Equal: Token, Shape, IndentFirstItem: boolean) -> Token,
	HangAtEqualsDueToComments: (Context, Equal: Token, Expression, Shape) -> (Token, Expression),

	-- Statements.luau
	Statement: (Context, Tree.Statement, Shape) -> Tree.Statement,
	-- A statement without the indent and new line around it, for a collapsed body.
	StatementNoTrivia: (Context, Tree.Statement, Shape) -> Tree.Statement,
	RemoveConditionParentheses: (Expression) -> Expression,

	-- Blocks.luau
	Block: (Context, Tree.Block, Shape) -> Tree.Block,
	LastStatement: (Context, Tree.LastStatement, Shape) -> Tree.LastStatement,
	LastStatementNoTrivia: (Context, Tree.LastStatement, Shape) -> Tree.LastStatement,
}

return {} :: Rules
