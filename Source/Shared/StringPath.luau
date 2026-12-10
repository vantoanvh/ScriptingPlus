--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns canonical instance paths and source-identity strings used by import generation.
        Does not index project objects or choose completion providers.

    Invariants:
        - A require string is built only when every name is a valid segment; otherwise there is none and
          callers write the instance path instead.
]]

-- Reverses List in place, so paths collected leaf first read root first.
const function Reverse<T>(List: {T}): {T}
	for Left = 1, #List // 2 do
		const Right = #List - Left + 1

		List[Left], List[Right] = List[Right], List[Left]
	end

	return List
end

-- Object and its ancestors below the root (the data model), root side first.
const function BuildInstanceChain(Object: Instance?): {Instance}
	const Path: {Instance} = {}
	local Current = Object

	while Current and Current.Parent do
		Path[#Path + 1] = Current
		Current = Current.Parent
	end

	return Reverse(Path)
end

-- The names of BuildInstanceChain(Object).
const function BuildInstancePath(Object: Instance?): { string }
	const Path: { string } = {}
	local Current = Object

	while Current and Current.Parent do
		Path[#Path + 1] = Current.Name
		Current = Current.Parent
	end

	return Reverse(Path)
end

-- Require strings split on "/" and "\" and read "." and ".." as navigation, so such names cannot be segments.
const function IsRequireSegment(Name: string): boolean
	return Name ~= "" and Name ~= "." and Name ~= ".." and not string.find(Name, "[/\\]")
end

-- Appends Names to Prefix as require string segments, or returns nil when a name cannot be one.
const function JoinRequirePath(Prefix: string, Names: { string }): string?
	const Segments = { Prefix }

	for _, Name in Names do
		if not IsRequireSegment(Name) then
			return nil
		end

		Segments[#Segments + 1] = Name
	end

	return table.concat(Segments, "/")
end

-- Returns how many levels FromObject must climb to reach the common ancestor, and the names down to ToObject.
const function BuildInstanceRelative(FromObject: Instance?, ToObject: Instance?): (number?, { string }?)
	const FromPath = BuildInstanceChain(FromObject)
	const ToPath = BuildInstanceChain(ToObject)
	local Common = 0

	while Common < #FromPath and Common < #ToPath and FromPath[Common + 1] == ToPath[Common + 1] do
		Common += 1
	end

	if Common == 0 then
		return nil, nil
	end

	const Names: { string } = {}

	for Index = Common + 1, #ToPath do
		Names[#Names + 1] = ToPath[Index].Name
	end

	return #FromPath - Common, Names
end

-- Returns the `@self/`, `./` or `../` string reaching ToObject, or nil when ToObject is FromObject or one of its
-- ancestors (a string require must name at least one child) or a name cannot be a segment.
const function BuildInstanceRequireString(FromObject: Instance?, ToObject: Instance?): string?
	const UpCount, Names = BuildInstanceRelative(FromObject, ToObject)

	if not UpCount or not Names or #Names == 0 then
		return nil
	end

	const Prefix = if UpCount == 0 then "@self" elseif UpCount == 1 then "." else `{string.rep("../", UpCount - 2)}..`

	return JoinRequirePath(Prefix, Names)
end

return {
	BuildInstanceChain = BuildInstanceChain,
	BuildInstancePath = BuildInstancePath,
	BuildInstanceRelative = BuildInstanceRelative,
	BuildInstanceRequireString = BuildInstanceRequireString,
	JoinRequirePath = JoinRequirePath,
}
