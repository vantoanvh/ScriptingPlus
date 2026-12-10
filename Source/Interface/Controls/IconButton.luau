--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Square icon-only button (close, remove, delete) with a hover background. Extra tags pick a variant, such as
        "Small" for the 18px chip remove button.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

const Rules = {
	{
		Selector = ".IconButton",
		Properties = {Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1, BackgroundColor3 = "$Hover", Text = ""},
		Transitions = {BackgroundTransparency = "$Fast"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{
				Selector = ">.Icon",
				Properties = {
					Size = UDim2.fromOffset(16, 16),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					ImageTransparency = 0.2,
				},
			},
		},
	},
	{Selector = ".IconButton:Hover", Priority = 2, Properties = {BackgroundTransparency = 0}},
	{
		Selector = ".IconButton.Small",
		Priority = 3,
		Properties = {Size = UDim2.fromOffset(18, 18)},
		Rules = {{Selector = ">.Icon", Properties = {Size = UDim2.fromOffset(8, 8)}}},
	},
	{Selector = ".IconButton:NonInteractable", Priority = 4, Rules = {{Selector = ">.Icon", Properties = {ImageTransparency = 0.7}}}},
} :: {Style.Rule}

const function Create(Icon: string, OnClick: () -> (), Tags: string?): TextButton
	const Button = Builder.Create(Instance.new("TextButton"), `IconButton {Tags or ""}`, {Builder.Icon(Icon)})

	Button.Activated:Connect(function()
		OnClick()
	end)

	return Button
end

return {
	Create = Create,
	Rules = Rules,
}
