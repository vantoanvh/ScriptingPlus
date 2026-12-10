--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Rewrites a syntax tree through hooks chosen by node Kind. A hook sees a node before its children and returns
        the node to keep (itself or a replacement), whose children are then rewritten.

    Invariants:
        - Nodes are never changed: a node whose children all come back the same is returned as it is; one with a
          changed child is copied with that child replaced, so only the tables on the path to a change are new.
        - Tokens are leaves; hooks never see them.
]]

const Tree = require("@Formatter/Syntax/Tree")

export type Hooks<State> = {[string]: (State, unknown) -> unknown}

type Fields = {[unknown]: unknown}

const function Walk<State>(Value: unknown, Hooks: Hooks<State>, State: State): unknown
	if type(Value) ~= "table" or Tree.IsToken(Value) then
		return Value
	end

	local Node = Value :: Fields
	const Kind = Node.Kind

	if type(Kind) == "string" then
		const Hook = Hooks[Kind]

		if Hook then
			Node = Hook(State, Node) :: Fields
		end
	end

	local Copy: Fields? = nil

	for Key, Field in Node do
		if type(Field) ~= "table" then
			continue
		end

		const Rewritten = Walk(Field, Hooks, State)

		if Rewritten ~= Field then
			if Copy == nil then
				Copy = table.clone(Node)
			end

			(Copy :: Fields)[Key] = Rewritten
		end
	end

	return Copy or Node
end

return Walk
