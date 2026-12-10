--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Builds instance trees the way the HTML mockup builds its DOM: an instance gets space-separated style tags (the
        mockup's class names) and its children in order. Looks come from the style sheet, not from properties set here.
        State tags (On, Open, Hovered, ...) are switched here too, so rules can restyle an instance by its state.

    Design Notes:
        Child order becomes LayoutOrder, so list layouts show children in the order they were given.
        Moving a tree costs per instance, so large subtrees are best given to a parent that is already in place.
]]

const Icons = require("@Interface/Icons")

const function Create<T>(Object: T & Instance, Tags: string, Children: {Instance}?): T & Instance
	for Tag in string.gmatch(Tags, "%S+") do
		Object:AddTag(Tag)
	end

	-- Set here, not styled: focusing reads the instance's own value, so a styled false still cleared the text.
	if Object:IsA("TextBox") then
		Object.ClearTextOnFocus = false
	end

	if Children then
		for Index, Child in Children do
			if Child:IsA("GuiObject") then
				Child.LayoutOrder = Index
			end

			Child.Parent = Object
		end
	end

	return Object
end

-- An icon image tagged "Icon" (tinted by the theme, unless it is a colored icon) plus Tags.
const function Icon(Name: string, Tags: string?): ImageLabel
	const Image = Create(Instance.new("ImageLabel"), `Icon {if Icons.Colored[Name] then "Colored" else ""} {Tags or ""}`)

	Image.Image = Icons.Images[Name]

	return Image
end

-- An icon that rules can rotate (`.Tags >.Icon`): it sits in a holder carrying Tags, as a direct child of a
-- UIListLayout does not render its Rotation.
const function TurningIcon(Name: string, Tags: string): Frame
	return Create(Instance.new("Frame"), `IconTurn {Tags}`, {Icon(Name)})
end

-- Adds or removes a state tag (On, Open, Invalid, Selected, ...), which restyles the instance through its rules.
const function SetTag(Object: Instance, Tag: string, Enabled: boolean)
	if Enabled then
		Object:AddTag(Tag)
	else
		Object:RemoveTag(Tag)
	end
end

return {
	Create = Create,
	Icon = Icon,
	SetTag = SetTag,
	TurningIcon = TurningIcon,
}
