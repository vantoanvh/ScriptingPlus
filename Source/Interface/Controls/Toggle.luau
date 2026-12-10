--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        On/off switch for boolean values. Colors follow hover and press (Fast, Quart); the knob flips with a slight
        overshoot (Bounce, Back), all through style transitions on the "On" tag.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

export type Toggle = {
	Instance: TextButton,
	Set: (Value: boolean) -> (),
}

const Rules = {
	{
		Selector = ".Toggle",
		Properties = {Size = UDim2.fromOffset(28, 16), BackgroundTransparency = 0, BackgroundColor3 = "$Off", Text = ""},
		Transitions = {BackgroundColor3 = "$Fast"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0.5, 0)}},
			{
				Selector = ">.Knob",
				Properties = {
					Size = UDim2.fromOffset(12, 12),
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 2, 0.5, 0),
					BackgroundTransparency = 0,
					BackgroundColor3 = "$OnAccent",
				},
				Transitions = {Position = "$Bounce"},
				Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0.5, 0)}}},
			},
		},
	},
	{Selector = ".Toggle:Hover", Priority = 2, Properties = {BackgroundColor3 = "$OffHover"}},
	{Selector = ".Toggle:Press", Priority = 3, Properties = {BackgroundColor3 = "$OffPress"}},
	{
		Selector = ".Toggle.On",
		Priority = 4,
		Properties = {BackgroundColor3 = "$Accent"},
		Rules = {{Selector = ">.Knob", Properties = {Position = UDim2.new(0, 14, 0.5, 0)}}},
	},
	{Selector = ".Toggle.On:Hover", Priority = 5, Properties = {BackgroundColor3 = "$AccentHover"}},
	{Selector = ".Toggle.On:Press", Priority = 6, Properties = {BackgroundColor3 = "$AccentPress"}},
} :: {Style.Rule}

-- A switch showing Value; clicking flips it and reports the new value.
const function Create(Value: boolean, OnChange: (Value: boolean) -> ()): Toggle
	const Button = Builder.Create(Instance.new("TextButton"), "Toggle", {Builder.Create(Instance.new("Frame"), "Knob")})
	local Current = Value

	const function Set(Next: boolean)
		Current = Next
		Builder.SetTag(Button, "On", Next)
	end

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
