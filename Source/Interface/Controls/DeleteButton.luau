--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Delete that needs a second click: the first click arms it (red, labelled "Delete"); clicking again confirms.
        It disarms after three seconds or when the mouse leaves it.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

const ArmedSeconds = 3

const Rules = {
	{
		Selector = ".Delete",
		Properties = {Size = UDim2.fromOffset(24, 24), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, BackgroundColor3 = "$Danger", Text = ""},
		Transitions = {BackgroundTransparency = "$Fast"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 4),
				},
			},
			{Selector = ">.Icon", Properties = {Size = UDim2.fromOffset(16, 16), ImageTransparency = 0.2}},
			{
				Selector = ">.Label",
				Properties = {Visible = false, Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, Text = "Delete", TextSize = 12, FontFace = "$SansSemibold", TextColor3 = "$OnAccent"},
			},
		},
	},
	{Selector = ".Delete:Hover", Priority = 2, Properties = {BackgroundTransparency = 0.78}},
	{
		Selector = ".Delete.Armed",
		Priority = 3,
		Properties = {BackgroundTransparency = 0},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingRight = UDim.new(0, 8)}},
			{Selector = ">.Icon", Properties = {ImageColor3 = "$OnAccent", ImageTransparency = 0}},
			{Selector = ">.Label", Properties = {Visible = true}},
		},
	},
} :: {Style.Rule}

const function Create(OnConfirm: () -> ()): TextButton
	const Button = Builder.Create(Instance.new("TextButton"), "Delete", {Builder.Icon("Delete"), Builder.Create(Instance.new("TextLabel"), "Label")})
	local ArmedAt = 0

	const function Disarm()
		ArmedAt = 0
		Builder.SetTag(Button, "Armed", false)
	end

	Button.Activated:Connect(function()
		if Button:HasTag("Armed") then
			Disarm()
			OnConfirm()

			return
		end

		const Stamp = os.clock()

		ArmedAt = Stamp
		Builder.SetTag(Button, "Armed", true)
		task.delay(ArmedSeconds, function()
			if ArmedAt == Stamp then
				Disarm()
			end
		end)
	end)
	Button.MouseLeave:Connect(Disarm)

	return Button
end

return {
	Create = Create,
	Rules = Rules,
}
