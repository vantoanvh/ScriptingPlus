--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Segmented switch between a few options; a thumb slides under the active option (Smooth).

    Design Notes:
        The thumb sits beside the option row, not in it, so the row's list layout does not place it. Its position and
        width are measured from the active option and re-measured when the switch resizes.
]]

const Builder = require("@Interface/Builder")
const Motion = require("@Interface/Motion")
const Style = require("@Interface/Style")

const Rules = {
	{
		Selector = ".Segmented",
		Properties = {Size = UDim2.fromOffset(0, 28), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 0, BackgroundColor3 = "$Field"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
			{Selector = ">.Thumb", Properties = {BackgroundTransparency = 0, BackgroundColor3 = "$Hover", ZIndex = 1}, Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, 2)}}}},
			{
				Selector = ">.Options",
				Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 2},
				Rules = {
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 1), PaddingRight = UDim.new(0, 1), PaddingTop = UDim.new(0, 1), PaddingBottom = UDim.new(0, 1)}},
					{Selector = "::UIListLayout", Properties = {FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder}},
				},
			},
		},
	},
	{
		Selector = ".SegmentOption",
		Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextSize = 13, TextColor3 = "$Muted", ZIndex = 2},
		Transitions = {TextColor3 = "$Smooth"},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10)}},
			{Selector = "::UISizeConstraint", Properties = {MinSize = Vector2.new(44, 0)}},
		},
	},
	{Selector = ".SegmentOption:Hover", Priority = 2, Properties = {TextColor3 = "$Text"}},
	{Selector = ".SegmentOption.Active", Priority = 3, Properties = {TextColor3 = "$Emphasis"}},
} :: {Style.Rule}

const function Create(Options: {string}, Current: string, OnChange: (Option: string) -> ()): Frame
	const Thumb = Builder.Create(Instance.new("Frame"), "Thumb")
	const Row = Builder.Create(Instance.new("Frame"), "Options")
	const Root = Builder.Create(Instance.new("Frame"), "Segmented", {Thumb, Row})
	const Slide = Motion.Channel(Thumb, Motion.Smooth)
	const Buttons: {[string]: TextButton} = {}
	local Active = Current

	-- Animate is false for the first placement and resizes, which should not slide.
	const function Place(Animate: boolean)
		const Button = Buttons[Active]
		const Position = UDim2.fromOffset(Button.AbsolutePosition.X - Root.AbsolutePosition.X, 1)
		const Size = UDim2.new(0, Button.AbsoluteSize.X, 1, -2)

		if Animate then
			Slide:To({Position = Position, Size = Size})
		else
			Thumb.Position = Position
			Thumb.Size = Size
		end
	end

	for Index, Option in Options do
		const Button = Builder.Create(Instance.new("TextButton"), "SegmentOption")

		Button.Text = Option
		Button.LayoutOrder = Index
		Button.Parent = Row
		Buttons[Option] = Button
		Button.Activated:Connect(function()
			if Option ~= Active then
				Builder.SetTag(Buttons[Active], "Active", false)
				Active = Option
				Builder.SetTag(Button, "Active", true)
				Place(true)
				OnChange(Option)
			end
		end)
	end

	Builder.SetTag(Buttons[Active], "Active", true)
	Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		Place(false)
	end)
	Root.Destroying:Connect(function()
		Slide:Destroy()
	end)

	return Root
end

return {
	Create = Create,
	Rules = Rules,
}
