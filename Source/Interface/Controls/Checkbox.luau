--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Labelled checkbox drawn with Studio's own checkbox images (as in the Properties widget), which the "On" tag
        swaps through the theme's image tokens; a disabled checkbox is dimmed and ignores clicks.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

export type Checkbox = {
	Instance: TextButton,
	Set: (Value: boolean) -> (),
}

const Rules = {
	-- A row of checkboxes filling a value cell.
	{
		Selector = ".Checks",
		Properties = {Size = UDim2.fromScale(1, 1)},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 14),
				},
			},
		},
	},
	{
		Selector = ".Check",
		Properties = {Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, Text = ""},
		Rules = {
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 8),
				},
			},
			{
				Selector = ">.Box",
				Properties = {Size = UDim2.fromOffset(16, 16), Image = "$CheckOff", ImageTransparency = 0.25},
				Transitions = {ImageTransparency = "$Fast"},
			},
			{Selector = ">.Label", Properties = {AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(0, 1), TextColor3 = "$Soft"}},
		},
	},
	{Selector = ".Check:Hover", Priority = 2, Rules = {{Selector = ">.Box", Properties = {ImageTransparency = 0}}}},
	{Selector = ".Check.On", Priority = 3, Rules = {{Selector = ">.Box", Properties = {Image = "$CheckOn", ImageTransparency = 0}}}},
	{
		Selector = ".Check:NonInteractable",
		Priority = 4,
		Rules = {
			{Selector = ">.Box", Properties = {ImageTransparency = 0.55}},
			{Selector = ">.Label", Properties = {TextTransparency = 0.55}},
		},
	},
} :: {Style.Rule}

const function Create(Label: string, Value: boolean, OnChange: (Value: boolean) -> (), Disabled: boolean?): Checkbox
	const Text = Builder.Create(Instance.new("TextLabel"), "Label")
	const Button = Builder.Create(Instance.new("TextButton"), "Check", {Builder.Create(Instance.new("ImageLabel"), "Box"), Text})
	local Current = Value

	const function Set(Next: boolean)
		Current = Next
		Builder.SetTag(Button, "On", Next)
	end

	Text.Text = Label
	Button.Interactable = not Disabled
	Set(Value)
	Button.Activated:Connect(function()
		Set(not Current)
		OnChange(Current)
	end)

	return {
		Instance = Button,
		Set = Set,
	}
end

return {
	Create = Create,
	Rules = Rules,
}
