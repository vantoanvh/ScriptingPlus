--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Measures how wide a node is when laid out without a width limit, so a rule decides between one line and
        several from the code it will print rather than from how the source happened to be written.

    Design Notes:
        StyLua guesses these widths from source positions, so formatting its own output can lay it out again
        differently. Laying a part out at no width limit gives the width it has on one line: when it fits, the
        real layout makes the same choices inside it. Rules measure their parts again at every nesting level, so
        widths are memoized per layout, purpose and node; each node is measured once.
]]

const Space = require("./Space")
const Style = require("./Style")
const Trivia = require("./Trivia")
const Tree = require("@Formatter/Syntax/Tree")

type Context = Style.Context
type Shape = Space.Shape

-- The printed length of Node laid out by Lay without a width limit (line breaks and indentation included), and
-- whether that layout is one line: it spans lines for a comment or a part that never fits on one line. Purpose
-- names what Lay does with Node, since one node can be laid out differently in different places.
const function Measure(Context: Context, Purpose: string, Node: unknown, Lay: (Shape) -> unknown): (number, boolean)
	local Known = Context.Widths[Purpose]

	if Known == nil then
		Known = {}
		Context.Widths[Purpose] = Known
	end

	const Cached = Known[Node]

	if Cached ~= nil then
		return Cached.Width, Cached.OneLine
	end

	const Text = Tree.Print(Trivia.Strip(Lay(Space.WithInfiniteWidth(Style.RootShape(Context)))))
	const Measured = {Width = #Text, OneLine = string.find(Text, "\n", 1, true) == nil}

	Known[Node] = Measured

	return Measured.Width, Measured.OneLine
end

return Measure
