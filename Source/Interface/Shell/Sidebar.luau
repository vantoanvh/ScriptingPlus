--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The sidebar: captioned groups of page tabs, each with an icon, a name and an optional badge (a count). The
        selected tab is highlighted and its accent bar grows in. When the widget is narrow the sidebar
        shrinks to its icons; the tab names stay available as hover tips.

    Design Notes:
        A group's border is its border-colored background showing through a 1px padding, with the first and last tabs
        rounding the corners (Style's RoundTop and RoundBottom), so no two rounded backgrounds stack at a corner.
        The scrollbar's space is always kept, so showing it never moves the tabs, and the bar itself shows only while
        the pointer is over the sidebar, so it does not sit as a second line beside the divider.
]]

const Builder = require("@Interface/Builder")
const Page = require("@Interface/Page")
const Style = require("@Interface/Style")
const Tooltip = require("@Interface/Controls/Tooltip")

export type Sidebar = {
	Instance: ScrollingFrame,
	Select: (Id: string) -> (),
	RefreshBadges: () -> (),
	SetNarrow: (Narrow: boolean) -> (),
}

const TabHeight = 34
const TextLeft = 40
const IndicatorInset = 12

const Rules = {
	{
		Selector = ".Sidebar",
		Properties = {
			Size = UDim2.new(0, 220, 1, 0),
			VerticalScrollBarInset = Enum.ScrollBarInset.Always,
			ScrollBarThickness = 4,
			ScrollBarImageTransparency = 1,
		},
		Transitions = {Size = "$Slow", ScrollBarImageTransparency = "$Fast"},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 4), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8)}},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6)}},
			{
				Selector = ">.Caption",
				Properties = {
					Size = UDim2.new(1, 0, 0, 22),
					FontFace = "$SansSemibold",
					TextSize = 13,
					TextColor3 = "$Muted",
					TextTransparency = 0,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextYAlignment = Enum.TextYAlignment.Bottom,
					TextTruncate = Enum.TextTruncate.AtEnd,
				},
				Transitions = {Size = "$Slow", TextTransparency = "$Slow"},
				Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 4), PaddingBottom = UDim.new(0, 2)}}},
			},
			{
				Selector = ">.Group",
				Properties = {
					Size = UDim2.fromScale(1, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 0,
					BackgroundColor3 = "$Border",
					ClipsDescendants = true,
				},
				Rules = {
					{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 1), PaddingRight = UDim.new(0, 1), PaddingTop = UDim.new(0, 1), PaddingBottom = UDim.new(0, 1)}},
					{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}},
				},
			},
		},
	},
	{
		Selector = ".Tab",
		Properties = {Size = UDim2.new(1, 0, 0, TabHeight), BackgroundTransparency = 0, BackgroundColor3 = "$Surface", Text = ""},
		Transitions = {BackgroundColor3 = "$Slow"},
		Rules = {
			{
				Selector = ">.Indicator",
				Properties = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0, 0.5),
					Size = UDim2.fromOffset(2, 0),
					BackgroundTransparency = 0,
					BackgroundColor3 = "$Accent",
				},
				Transitions = {Size = "$Smooth"},
				Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, 1)}}},
			},
			{
				Selector = ">.Icon",
				Properties = {AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 12, 0.5, 0), Size = UDim2.fromOffset(18, 18)},
				Transitions = {Position = "$Slow"},
			},
			{
				Selector = ">.Label",
				Properties = {Position = UDim2.fromOffset(TextLeft, 0), Size = UDim2.new(1, -TextLeft - 10, 1, 0)},
				Rules = {
					{
						Selector = "::UIListLayout",
						Properties = {
							FillDirection = Enum.FillDirection.Horizontal,
							VerticalAlignment = Enum.VerticalAlignment.Center,
							SortOrder = Enum.SortOrder.LayoutOrder,
							Padding = UDim.new(0, 10),
						},
					},
					{
						Selector = ">.Name",
						Properties = {Size = UDim2.fromScale(0, 1), TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd},
						Transitions = {TextColor3 = "$Slow"},
						Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
					},
					{Selector = ">.Badge", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextColor3 = "$Muted"}},
				},
			},
			{
				Selector = ">.Divider",
				Properties = {Position = UDim2.fromOffset(TextLeft, 0), Size = UDim2.new(1, -TextLeft, 0, 1), BackgroundTransparency = 0, BackgroundColor3 = "$Border"},
			},
		},
	},
	{Selector = ".Tab:Hover", Priority = 2, Properties = {BackgroundColor3 = "$Hover"}},
	{
		Selector = ".Tab.Selected",
		Priority = 3,
		Properties = {BackgroundColor3 = "$Hover"},
		Rules = {
			{Selector = ">.Indicator", Properties = {Size = UDim2.new(0, 2, 1, -IndicatorInset)}},
			{Selector = ">.Label", Rules = {{Selector = ">.Name", Properties = {TextColor3 = "$Emphasis"}}}},
		},
	},
	{
		Selector = ".Sidebar.Narrow",
		Priority = 4,
		Properties = {Size = UDim2.new(0, 52, 1, 0)},
		Rules = {
			{Selector = ">.Caption", Properties = {Size = UDim2.new(1, 0, 0, 8), TextTransparency = 1}},
			{
				Selector = ">.Group",
				Rules = {
					{
						Selector = ">.Tab",
						Rules = {
							{Selector = ">.Icon", Properties = {Position = UDim2.new(0, 11, 0.5, 0)}},
							{Selector = ">.Label", Properties = {Visible = false}},
							{Selector = ">.Divider", Properties = {Position = UDim2.fromOffset(6, 0), Size = UDim2.new(1, -12, 0, 1)}},
						},
					},
				},
			},
		},
	},
	{Selector = ".Sidebar.Hovered", Priority = 2, Properties = {ScrollBarImageTransparency = 0}},
} :: {Style.Rule}

const function Create(Groups: {Page.Group}, OnOpen: (Tab: Page.Tab) -> ()): Sidebar
	const Children: {Instance} = {}
	const Buttons: {[string]: TextButton} = {}
	const Badges: {[TextLabel]: () -> string} = {}

	for _, Group in Groups do
		const Caption = Builder.Create(Instance.new("TextLabel"), "Caption")
		const Tabs: {Instance} = {}

		for Index, Tab in Group.Tabs do
			const Name = Builder.Create(Instance.new("TextLabel"), "Name")
			const LabelParts = {Name} :: {Instance}
			const Parts = {Builder.Create(Instance.new("Frame"), "Indicator"), Builder.Icon(Tab.Id)} :: {Instance}

			Name.Text = Tab.Name

			if const Badge = Tab.Badge then
				const Label = Builder.Create(Instance.new("TextLabel"), "Badge")

				Label.Text = Badge()
				Badges[Label] = Badge
				table.insert(LabelParts, Label)
			end

			table.insert(Parts, Builder.Create(Instance.new("Frame"), "Label", LabelParts))

			if Index > 1 then
				table.insert(Parts, Builder.Create(Instance.new("Frame"), "Divider"))
			end

			const Button = Builder.Create(Instance.new("TextButton"), "Tab", Parts)

			Builder.SetTag(Button, "RoundTop", Index == 1)
			Builder.SetTag(Button, "RoundBottom", Index == #Group.Tabs)

			Tooltip.Attach(Button, `{Tab.Name}: {Tab.Tip}`)
			Button.Activated:Connect(function()
				OnOpen(Tab)
			end)
			Buttons[Tab.Id] = Button
			table.insert(Tabs, Button)
		end

		Caption.Text = Group.Caption
		table.insert(Children, Caption)
		table.insert(Children, Builder.Create(Instance.new("Frame"), "Group", Tabs))
	end

	const Root = Builder.Create(Instance.new("ScrollingFrame"), "Sidebar", Children)

	const function Select(Id: string)
		for TabId, Button in Buttons do
			Builder.SetTag(Button, "Selected", TabId == Id)
		end
	end

	const function RefreshBadges()
		for Label, Badge in Badges do
			Label.Text = Badge()
		end
	end

	const function SetNarrow(Narrow: boolean)
		Builder.SetTag(Root, "Narrow", Narrow)
	end

	Root.MouseEnter:Connect(function()
		Builder.SetTag(Root, "Hovered", true)
	end)
	Root.MouseLeave:Connect(function()
		Builder.SetTag(Root, "Hovered", false)
	end)

	return {
		Instance = Root,
		Select = Select,
		RefreshBadges = RefreshBadges,
		SetNarrow = SetNarrow,
	}
end

return {
	Create = Create,
	Rules = Rules,
}
