--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Collapsible card: a header button (chevron plus the caller's header content) over a list of rows. Settings
        sections and entry cards (snippets, services, definitions) are both sections.

    Design Notes:
        The card's border is its own border-colored background showing through a 1px padding, and the rows list is
        transparent, so its 1px gaps draw the lines between rows and under the header too.
        Buttons inside the header take their own clicks, so only the header itself toggles.
        Children are not clipped to the card's rounded corners, so each piece rounds its own (Style's RoundTop and
        RoundBottom): the header all four (only the top two while open), the last shown row the bottom two. The last
        shown row (direct child, or the content of a Collapse wrapping it) carries "LastRow" for its cells to round.
        The rows are added once the card is assembled: moving an instance tree costs per instance, so the rows are
        placed once rather than carried along with each wrapper.
]]

const Builder = require("@Interface/Builder")
const Collapse = require("./Collapse")
const Style = require("@Interface/Style")

export type Options = {
	Header: {Instance},
	Rows: {Instance},
	Open: boolean,
	OnToggle: () -> (),
}

export type Section = {
	Instance: Frame,
	Header: TextButton,
	Rows: Frame,
	-- The collapsing wrapper around the rows.
	Body: Frame,
	SetOpen: (Open: boolean) -> (),
}

const Rules = {
	{
		Selector = ".SectionCard",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0, BackgroundColor3 = "$Border"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 1), PaddingRight = UDim.new(0, 1), PaddingTop = UDim.new(0, 1), PaddingBottom = UDim.new(0, 1)}},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}},
		},
	},
	{
		Selector = ".SectionHeader",
		Properties = {Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 0, BackgroundColor3 = "$Inset", Text = ""},
		Transitions = {BackgroundColor3 = "$Fast"},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 12)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 8),
				},
			},
			{Selector = ">.Chevron", Properties = {Size = UDim2.fromOffset(12, 12)}, Rules = {{Selector = ">.Icon", Properties = {ImageTransparency = 0.25}}}},
			{
				Selector = ">.Name",
				Properties = {Size = UDim2.fromScale(0, 1), FontFace = "$SansSemibold", TextColor3 = "$Strong", TextXAlignment = Enum.TextXAlignment.Left},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
			},
			{Selector = ">.Badge", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextColor3 = "$Muted"}},
		},
	},
	{Selector = ".SectionHeader:Hover", Priority = 2, Properties = {BackgroundColor3 = "$InsetHover"}},
	{
		Selector = ".SectionCard.Open >.SectionHeader",
		Priority = 2,
		Rules = {{Selector = ">.Chevron", Rules = {{Selector = ">.Icon", Properties = {Rotation = 90}}}}},
	},
	{
		Selector = ".SectionRows",
		Rules = {
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1)}},
			{Selector = "::UIPadding", Properties = {PaddingTop = UDim.new(0, 1)}},
		},
	},
	{
		Selector = ".LastRow",
		Rules = {
			{
				Selector = "::UICorner",
				Properties = {TopLeftRadius = UDim.new(), TopRightRadius = UDim.new(), BottomLeftRadius = "$RadiusInner", BottomRightRadius = "$RadiusInner"},
			},
		},
	},
} :: {Style.Rule}

-- The row a direct child of the rows list shows: the child, or the content of a Collapse wrapping it.
const function ShownRow(Child: GuiObject): GuiObject
	if Child:HasTag("Collapse") then
		if const Content = Child:FindFirstChildWhichIsA("GuiObject") then
			return Content
		end
	end

	return Child
end

const function Create(Options: Options): Section
	const Header = Builder.Create(Instance.new("TextButton"), "SectionHeader", {Builder.TurningIcon("Chevron", "Chevron"), table.unpack(Options.Header)})
	const Rows = Builder.Create(Instance.new("Frame"), "SectionRows")
	const Body = Collapse.Create(Rows, Options.Open)
	const Card = Builder.Create(Instance.new("Frame"), "SectionCard", {Header, Body.Instance})

	const function SetOpen(Open: boolean)
		Builder.SetTag(Card, "Open", Open)
		Builder.SetTag(Header, "RoundBottom", not Open)
		Body.SetOpen(Open)
	end

	const function MarkLast()
		local Last: GuiObject? = nil

		for _, Child in Rows:GetChildren() do
			if Child:IsA("GuiObject") then
				Builder.SetTag(ShownRow(Child), "LastRow", false)

				if Child.Visible and (not Last or Child.LayoutOrder >= Last.LayoutOrder) then
					Last = Child
				end
			end
		end

		if Last then
			Builder.SetTag(ShownRow(Last), "LastRow", true)
		end
	end

	Builder.SetTag(Card, "Open", Options.Open)
	Builder.SetTag(Header, "RoundTop", true)
	Builder.SetTag(Header, "RoundBottom", not Options.Open)
	Builder.Create(Rows, "", Options.Rows)

	for _, Child in Rows:GetChildren() do
		if Child:IsA("GuiObject") then
			Child:GetPropertyChangedSignal("Visible"):Connect(MarkLast)
		end
	end

	MarkLast()
	Header.Activated:Connect(function()
		Options.OnToggle()
	end)

	return {
		Instance = Card,
		Header = Header,
		Rows = Rows,
		Body = Body.Instance,
		SetOpen = SetOpen,
	}
end

return {
	Create = Create,
	Rules = Rules,
}
