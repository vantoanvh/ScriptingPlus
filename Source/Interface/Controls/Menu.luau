--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Dropdown menu for an anchor cell: a floating panel with its own border, opening a small gap below the anchor
        (above when there is no room), its height animating open (Smooth). The current option carries a check. One
        menu at a time; opening the same anchor again closes it.

    Design Notes:
        A transparent catcher covers the overlay layer under the menu: clicking it closes the menu, and it receives
        the keyboard while the mouse is over the widget (arrows move the highlight, Enter picks, Escape closes). Hover
        is blocked meanwhile, so nothing under the menu lights up.
        The anchor carries "MenuAnchor" while its menu is open, so pages can mark it as the one the menu belongs to.
        The menu's border is a stroke outside it, so it is not clipped while the height animates.
]]

const Builder = require("@Interface/Builder")
const Hover = require("@Interface/Hover")
const Motion = require("@Interface/Motion")
const Overlay = require("./Overlay")
const Style = require("@Interface/Style")

export type Option = {
	Key: string,
	Label: string,
}

type Open = {
	Anchor: GuiObject,
	Catcher: TextButton,
	Menu: Frame,
	Height: Motion.Channel,
	Unblock: () -> (),
	OnClose: (() -> ())?,
}

const ScreenMargin = 4
-- Space between the anchor and the menu.
const AnchorGap = 4
const OptionHeight = 26
const OptionGap = 2
const ItemsPadding = 4

const Rules = {
	{Selector = ".MenuCatcher", Properties = {Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 40}},
	{
		Selector = ".Menu",
		Properties = {BackgroundTransparency = 0, BackgroundColor3 = "$Surface", ClipsDescendants = true, ZIndex = 41},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
			{
				Selector = "::UIPadding",
				Properties = {
					PaddingLeft = UDim.new(0, ItemsPadding),
					PaddingRight = UDim.new(0, ItemsPadding),
					PaddingTop = UDim.new(0, ItemsPadding),
					PaddingBottom = UDim.new(0, ItemsPadding),
				},
			},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, OptionGap)}},
		},
	},
	{
		Selector = ".Option",
		Properties = {
			Size = UDim2.new(1, 0, 0, OptionHeight),
			BackgroundTransparency = 1,
			BackgroundColor3 = "$Hover",
			TextColor3 = "$Soft",
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 42,
		},
		Transitions = {BackgroundTransparency = "$Fast", TextColor3 = "$Fast"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$RadiusInner"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)}},
			{
				Selector = ">.OptionCheck",
				Properties = {
					Visible = false,
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					AnchorPoint = Vector2.xAxis,
					Position = UDim2.fromScale(1, 0),
					Text = "✓",
					TextColor3 = "$Accent",
					ZIndex = 42,
				},
			},
		},
	},
	{Selector = ".Option.Active", Priority = 2, Properties = {BackgroundTransparency = 0, TextColor3 = "$Text"}},
	{Selector = ".Option.Current", Priority = 3, Properties = {TextColor3 = "$Emphasis"}, Rules = {{Selector = ">.OptionCheck", Properties = {Visible = true}}}},
} :: {Style.Rule}

local Current: Open? = nil

const function Close()
	const Menu = Current

	if not Menu then
		return
	end

	Current = nil
	Menu.Unblock()
	Menu.Catcher:Destroy()
	Menu.Height:To({Size = UDim2.fromOffset(Menu.Menu.Size.X.Offset, 0)})
	Builder.SetTag(Menu.Anchor, "MenuAnchor", false)
	task.delay(Motion.Smooth.Time, function()
		Menu.Height:Destroy()
		Menu.Menu:Destroy()
	end)

	if const OnClose = Menu.OnClose then
		OnClose()
	end
end

-- Options under Anchor with Current marked; picking one reports its key and closes the menu.
const function Open(Anchor: GuiObject, Options: {Option}, Selected: string, OnChoose: (Key: string) -> (), OnClose: (() -> ())?)
	const Reopened = Current ~= nil and Current.Anchor == Anchor

	Close()

	if Reopened then
		return
	end

	const Layer = Overlay.GetLayer()
	const Menu = Builder.Create(Instance.new("Frame"), "Menu")
	const Catcher = Builder.Create(Instance.new("TextButton"), "MenuCatcher")
	const Buttons: {TextButton} = {}
	local Active = 1

	const function Activate(Index: number)
		Builder.SetTag(Buttons[Active], "Active", false)
		Active = Index
		Builder.SetTag(Buttons[Active], "Active", true)
	end

	const function Choose(Index: number)
		OnChoose(Options[Index].Key)
		Close()
	end

	for Index, Option in Options do
		const Button = Builder.Create(Instance.new("TextButton"), if Option.Key == Selected then "Option Current" else "Option", {
			Builder.Create(Instance.new("TextLabel"), "OptionCheck"),
		})

		Button.Text = Option.Label
		Button.LayoutOrder = Index
		Button.Parent = Menu
		Buttons[Index] = Button
		Button.MouseEnter:Connect(function()
			Activate(Index)
		end)
		Button.Activated:Connect(function()
			Choose(Index)
		end)

		if Option.Key == Selected then
			Active = Index
		end
	end

	Builder.SetTag(Buttons[Active], "Active", true)
	Catcher.Parent = Layer
	Menu.Parent = Layer

	const Offset = Overlay.Offset(Anchor)
	-- Computed rather than measured: the items' automatic size is not laid out yet.
	const Height = #Options * OptionHeight + (#Options - 1) * OptionGap + ItemsPadding * 2
	const Below = Offset.Y + Anchor.AbsoluteSize.Y + AnchorGap
	const Above = Offset.Y - AnchorGap
	const Up = Below + Height > Layer.AbsoluteSize.Y - ScreenMargin and Above - Height > ScreenMargin
	const Width = Anchor.AbsoluteSize.X
	const Channel = Motion.Channel(Menu, Motion.Smooth)

	Menu.AnchorPoint = Vector2.new(0, if Up then 1 else 0)
	Menu.Position = UDim2.fromOffset(Offset.X, if Up then Above else Below)
	Menu.Size = UDim2.fromOffset(Width, 0)
	Channel:To({Size = UDim2.fromOffset(Width, Height)})
	Builder.SetTag(Anchor, "MenuAnchor", true)

	Catcher.MouseButton1Down:Connect(Close)
	Catcher.InputBegan:Connect(function(Input: InputObject)
		if Input.KeyCode == Enum.KeyCode.Escape then
			Close()
		elseif Input.KeyCode == Enum.KeyCode.Down then
			Activate(Active % #Buttons + 1)
		elseif Input.KeyCode == Enum.KeyCode.Up then
			Activate((Active - 2) % #Buttons + 1)
		elseif Input.KeyCode == Enum.KeyCode.Return or Input.KeyCode == Enum.KeyCode.Space then
			Choose(Active)
		end
	end)

	Current = {
		Anchor = Anchor,
		Catcher = Catcher,
		Menu = Menu,
		Height = Channel,
		Unblock = Hover.Block(),
		OnClose = OnClose,
	}
end

return {
	Open = Open,
	Close = Close,
	Rules = Rules,
}
