--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Text button with an optional leading icon, in the default, Primary (accent) or Danger (red outline, for
        destructive actions) variant. Hover and the disabled look come from style rules; disable a button through
        Interactable.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

export type Variant = "Default" | "Primary" | "Danger"

const DisabledTransparency = 0.6

const Rules = {
	{
		Selector = ".Button",
		Properties = {
			Size = UDim2.fromOffset(0, 26),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 0,
			BackgroundColor3 = "$Field",
			Text = "",
		},
		Transitions = {BackgroundColor3 = "$Fast", BackgroundTransparency = "$Fast"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, Transitions = {Color = "$Fast", Transparency = "$Fast"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					HorizontalAlignment = Enum.HorizontalAlignment.Center,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 6),
				},
			},
			{Selector = ">.Icon", Properties = {Size = UDim2.fromOffset(14, 14)}, Transitions = {ImageTransparency = "$Fast"}},
			{Selector = ">.Label", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X}, Transitions = {TextTransparency = "$Fast"}},
		},
	},
	{
		Selector = ".Button:Hover",
		Priority = 2,
		Properties = {BackgroundColor3 = "$FieldHover"},
		Rules = {{Selector = "::UIStroke", Properties = {Color = "$BorderHover"}}},
	},
	{
		Selector = ".Button.Primary",
		Priority = 3,
		Properties = {BackgroundColor3 = "$Accent"},
		Rules = {
			{Selector = "::UIStroke", Properties = {Color = "$AccentPress"}},
			{Selector = ">.Label", Properties = {TextColor3 = "$OnAccent"}},
			{Selector = ">.Icon", Properties = {ImageColor3 = "$OnAccent"}},
		},
	},
	{
		Selector = ".Button.Primary:Hover",
		Priority = 4,
		Properties = {BackgroundColor3 = "$AccentHover"},
		Rules = {{Selector = "::UIStroke", Properties = {Color = "$Accent"}}},
	},
	{
		Selector = ".Button.Danger",
		Priority = 3,
		Rules = {
			{Selector = "::UIStroke", Properties = {Color = "$Danger", Transparency = 0.4}},
			{Selector = ">.Label", Properties = {TextColor3 = "$DangerText"}},
			{Selector = ">.Icon", Properties = {ImageColor3 = "$DangerText"}},
		},
	},
	{Selector = ".Button.Danger:Hover", Priority = 4, Rules = {{Selector = "::UIStroke", Properties = {Color = "$Danger", Transparency = 0}}}},
	{
		Selector = ".Button:NonInteractable",
		Priority = 5,
		Properties = {BackgroundTransparency = DisabledTransparency},
		Rules = {
			{Selector = "::UIStroke", Properties = {Transparency = DisabledTransparency}},
			{Selector = ">.Label", Properties = {TextTransparency = DisabledTransparency}},
			{Selector = ">.Icon", Properties = {ImageTransparency = DisabledTransparency}},
		},
	},
} :: {Style.Rule}

-- Children are the icon (when given) and the label, so their tags are part of the rules above.
const function Create(Label: string, Variant: Variant, OnClick: () -> (), Icon: string?): TextButton
	const Text = Builder.Create(Instance.new("TextLabel"), "Label")
	const Children: {Instance} = {}

	if Icon then
		table.insert(Children, Builder.Icon(Icon))
	end

	table.insert(Children, Text)

	const Button = Builder.Create(Instance.new("TextButton"), if Variant == "Default" then "Button" else `Button {Variant}`, Children)

	Text.Text = Label
	Button.Activated:Connect(function()
		OnClick()
	end)

	return Button
end

-- Changes the label of a button made by Create.
const function SetLabel(Button: TextButton, Label: string)
	for _, Child in Button:GetChildren() do
		if Child:IsA("TextLabel") and Child:HasTag("Label") then
			Child.Text = Label
		end
	end
end

return {
	Create = Create,
	SetLabel = SetLabel,
	Rules = Rules,
}
