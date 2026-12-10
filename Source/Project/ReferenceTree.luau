--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Defines which descendants of a reference root count as references: every object that is not
        a ModuleScript and is reachable from the root through Folder or Configuration containers only.
        Index building and hierarchy watching share it so both agree on membership.
]]

const function IsContainer(Object: Instance): boolean
	return Object:IsA("Folder") or Object:IsA("Configuration")
end

const function IsReferencePath(Root: Instance, Object: Instance): boolean
	local Current = Object.Parent

	while Current and Current ~= Root do
		if not IsContainer(Current) then
			return false
		end

		Current = Current.Parent
	end

	return Current == Root
end

-- Appends the references below `Parent`, excluding `Parent` itself, to `Output`.
const function Collect(Parent: Instance, Output: {Instance})
	const Stack: {Instance} = {}

	for _, Child in Parent:GetChildren() do
		Stack[#Stack + 1] = Child
	end

	while const Object = table.remove(Stack) do
		if Object:IsA("ModuleScript") then
			continue
		end

		Output[#Output + 1] = Object

		if IsContainer(Object) then
			for _, Child in Object:GetChildren() do
				Stack[#Stack + 1] = Child
			end
		end
	end
end

return {
	Collect = Collect,
	IsContainer = IsContainer,
	IsReferencePath = IsReferencePath,
}
