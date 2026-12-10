--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Rewrites Lua habits in a parsed tree into Luau idioms before layout, each behind its own choice.

    Design Notes:
        Order matters: condition bindings first (a merged `local` may then become `const`), if-expressions before
        compound assignments (a branch `v = v + 1` is not a plain value), and `const` last so it sees every local
        the earlier rewrites made. Padding runs after layout, on the laid-out tree, so it is its own module.
]]

const Bindings = require("@self/Bindings")
const CompoundAssignments = require("@self/CompoundAssignments")
const Const = require("@self/Const")
const IfExpressions = require("@self/IfExpressions")
const Interpolation = require("@self/Interpolation")
const TableUnpack = require("@self/TableUnpack")
const Tree = require("@Formatter/Syntax/Tree")

export type Choices = {
	ConditionBindings: boolean,
	IfExpressions: boolean,
	CompoundAssignments: boolean,
	Interpolation: boolean,
	TableUnpack: boolean,
	Const: boolean,
}

const function Rewrite(Ast: Tree.Ast, Choices: Choices): Tree.Ast
	local Result = Ast

	if Choices.ConditionBindings then
		Result = Bindings(Result)
	end

	if Choices.IfExpressions then
		Result = IfExpressions(Result)
	end

	if Choices.CompoundAssignments then
		Result = CompoundAssignments(Result)
	end

	if Choices.Interpolation then
		Result = Interpolation(Result)
	end

	if Choices.TableUnpack then
		Result = TableUnpack(Result)
	end

	if Choices.Const then
		Result = Const(Result)
	end

	return Result
end

return Rewrite
