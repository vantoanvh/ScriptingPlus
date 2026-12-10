--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Dialog over the widget: the backdrop darkens (to 50% black) while the dialog grows in from 96% scale (Fast).
        Clicking the backdrop or pressing Escape closes it.

    Design Notes:
        No CanvasGroup: it renders its text blurred. So the backdrop's transparency animates, and the dialog only
        scales. The modal only exists while open.
        The backdrop's transparency is styled (a style rule overrides a transparency set on a Frame): "Shown" darkens
        it through a style transition. The tag goes on a frame after the modal appears, once its clear backdrop has
        been styled, so the transition runs from clear.
        Build receives the dialog (a vertical list with 10px gaps) and the close function, and fills it.
]]

const Builder = require("@Interface/Builder")
const Hover = require("@Interface/Hover")
const Motion = require("@Interface/Motion")
const Overlay = require("./Overlay")
const Style = require("@Interface/Style")

const ShownBackdrop = 0.5

const Rules = {
	{
		Selector = ".Modal",
		Properties = {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BackgroundColor3 = Color3.new(0, 0, 0), ZIndex = 30},
		Transitions = {BackgroundTransparency = "$Fast"},
		Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14), PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 14)}}},
	},
	{Selector = ".Modal.Shown", Priority = 2, Properties = {BackgroundTransparency = ShownBackdrop}},
	{Selector = ".Dismiss", Properties = {Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 30}},
	{
		Selector = ".Dialog",
		Properties = {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 0,
			BackgroundColor3 = "$Surface",
			ZIndex = 31,
		},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
			{Selector = "::UISizeConstraint", Properties = {MaxSize = Vector2.new(400, math.huge)}},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10)}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12)}},
		},
	},
	{Selector = ".Dialog.Wide", Priority = 2, Rules = {{Selector = "::UISizeConstraint", Properties = {MaxSize = Vector2.new(560, math.huge)}}}},
	{
		Selector = ".DialogTitle",
		Properties = {Size = UDim2.new(1, 0, 0, 20), FontFace = "$SansSemibold", TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left},
	},
	{
		Selector = ".DialogButtons",
		Properties = {Size = UDim2.new(1, 0, 0, 26)},
		Rules = {
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					HorizontalAlignment = Enum.HorizontalAlignment.Right,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 8),
				},
			},
		},
	},
} :: {Style.Rule}

const ShownScale = 1
const HiddenScale = 0.96

-- Opens a dialog filled by Build; returns the function that closes it.
const function Open(Build: (Dialog: Frame, Close: () -> ()) -> (), Wide: boolean?): () -> ()
	const Scale = Instance.new("UIScale")
	const Dialog = Builder.Create(Instance.new("Frame"), if Wide then "Dialog Wide" else "Dialog", {Scale})
	const Dismiss = Builder.Create(Instance.new("TextButton"), "Dismiss")
	const Root = Builder.Create(Instance.new("Frame"), "Modal", {Dismiss, Dialog})
	const Grow = Motion.Channel(Scale, Motion.Fast, {Shown = {Scale = ShownScale}, Hidden = {Scale = HiddenScale}})
	const Unblock = Hover.Block()
	local Closed = false

	const function Close()
		if Closed then
			return
		end

		Closed = true
		Unblock()
		Dialog.Visible = false
		Builder.SetTag(Root, "Shown", false)
		Grow:Play("Hidden")
		task.delay(Motion.Fast.Time, function()
			Grow:Destroy()
			Root:Destroy()
		end)
	end

	Dialog.Active = true
	Scale.Scale = HiddenScale
	Build(Dialog, Close)
	Root.Parent = Overlay.GetLayer()
	Dismiss.Activated:Connect(Close)
	Dismiss.InputBegan:Connect(function(Input: InputObject)
		if Input.KeyCode == Enum.KeyCode.Escape then
			Close()
		end
	end)
	Grow:Play("Shown")
	task.delay(0, function()
		if not Closed then
			Builder.SetTag(Root, "Shown", true)
		end
	end)

	return Close
end

return {
	Open = Open,
	Rules = Rules,
}
