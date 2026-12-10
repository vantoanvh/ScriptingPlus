--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Settings-style row: label cell | divider | value cell, the value cell 46% wide (at least 150px). Hovering the
        row lights both cells; a "Selected" row highlights its label. A "Changeable" row's "Changed" tag shows an
        accent dot after its label. "Tall" rows grow with their value (previews, problem lists) and top-align the label.
        The label is rich text (search highlights); extra label controls (such as an info button) sit at its right end.
        Build makes a row whose label cell holds something other than text (an editable name).

    Design Notes:
        Rows sit in a list with 1px gaps over a border-colored background, which draws the lines between them.
        Hover is tracked with a "Hovered" tag because the value cell's controls would take the row's hover state.
        The dot and the spacer before the extras exist only on rows that use them.
]]

const Builder = require("@Interface/Builder")
const Hover = require("@Interface/Hover")
const Style = require("@Interface/Style")

export type Options = {
	Label: string,
	Value: GuiObject,
	Tags: string?,
	-- Adds the accent dot shown while the row carries the "Changed" tag.
	Changeable: boolean?,
	-- Controls at the right end of the label cell.
	Extras: {Instance}?,
}

export type ValueRow = {
	Instance: Frame,
	Text: TextLabel,
	Label: Frame,
}

const Rules = {
	{
		Selector = ".Row",
		Properties = {Size = UDim2.new(1, 0, 0, 35), AutomaticSize = Enum.AutomaticSize.None, BackgroundTransparency = 0, BackgroundColor3 = "$Surface"},
		Rules = {
			{Selector = "::UIListLayout", Properties = {FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder}},
			{
				Selector = ">.Label",
				Properties = {Size = UDim2.fromScale(0, 1), BackgroundTransparency = 0, BackgroundColor3 = "$Surface"},
				Transitions = {BackgroundColor3 = "$Fast"},
				Rules = {
					{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}},
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 8)}},
					{
						Selector = "::UIListLayout",
						Properties = {
							FillDirection = Enum.FillDirection.Horizontal,
							VerticalAlignment = Enum.VerticalAlignment.Center,
							SortOrder = Enum.SortOrder.LayoutOrder,
							Padding = UDim.new(0, 6),
						},
					},
					{
						Selector = ">.Text",
						Properties = {
							Size = UDim2.fromScale(0, 1),
							AutomaticSize = Enum.AutomaticSize.X,
							RichText = true,
							TextXAlignment = Enum.TextXAlignment.Left,
							TextTruncate = Enum.TextTruncate.AtEnd,
						},
						Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Shrink}}},
					},
					{
						Selector = ">.ChangedDot",
						Properties = {Size = UDim2.fromOffset(5, 5), Visible = false, BackgroundTransparency = 0, BackgroundColor3 = "$Accent"},
						Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0.5, 0)}}},
					},
					{
						Selector = ">.Spacer",
						Properties = {Size = UDim2.fromScale(0, 1)},
						Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
					},
				},
			},
			{Selector = ">.Divider", Properties = {Size = UDim2.new(0, 1, 1, 0), BackgroundTransparency = 0, BackgroundColor3 = "$Border"}},
			{
				Selector = ">.Value",
				Properties = {Size = UDim2.fromScale(0.46, 1), BackgroundTransparency = 0, BackgroundColor3 = "$Field"},
				Transitions = {BackgroundColor3 = "$Fast"},
				Rules = {{Selector = "::UISizeConstraint", Properties = {MinSize = Vector2.new(150, 0)}}},
			},
		},
	},
	{
		Selector = ".Row.Hovered",
		Priority = 2,
		Rules = {
			{Selector = ">.Label", Properties = {BackgroundColor3 = "$Hover"}},
			{Selector = ">.Value", Properties = {BackgroundColor3 = "$FieldHover"}},
		},
	},
	{
		Selector = ".Row.Selected",
		Priority = 3,
		Rules = {{Selector = ">.Label", Properties = {BackgroundColor3 = "$Selection"}}},
	},
	{
		Selector = ".Row.Changed",
		Priority = 3,
		Rules = {{Selector = ">.Label", Rules = {{Selector = ">.ChangedDot", Properties = {Visible = true}}}}},
	},
	-- The last row of a card rounds the card's bottom corners (see Section); its own background would show at them.
	{
		Selector = ".Row.LastRow",
		Properties = {BackgroundTransparency = 1},
		Rules = {
			{
				Selector = ">.Label",
				Rules = {{Selector = "::UICorner", Properties = {TopLeftRadius = UDim.new(), TopRightRadius = UDim.new(), BottomRightRadius = UDim.new(), BottomLeftRadius = "$RadiusInner"}}},
			},
			{
				Selector = ">.Value",
				Rules = {{Selector = "::UICorner", Properties = {TopLeftRadius = UDim.new(), TopRightRadius = UDim.new(), BottomLeftRadius = UDim.new(), BottomRightRadius = "$RadiusInner"}}},
			},
		},
	},
	-- Sized by its value: the label and divider stretch to the row's line instead of filling the row (a child sized
	-- by scale inside an automatic size feeds back into it and grows without end).
	{
		Selector = ".Row.Tall",
		Priority = 4,
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y},
		Rules = {
			{Selector = "::UIListLayout", Properties = {ItemLineAlignment = Enum.ItemLineAlignment.Stretch}},
			{
				Selector = ">.Label",
				Properties = {Size = UDim2.fromScale(0, 0)},
				Rules = {
					{Selector = "::UISizeConstraint", Properties = {MinSize = Vector2.new(0, 35)}},
					{Selector = "::UIListLayout", Properties = {VerticalAlignment = Enum.VerticalAlignment.Top}},
					{Selector = ">.Text", Properties = {Size = UDim2.new(1, 0, 0, 35), TextYAlignment = Enum.TextYAlignment.Center}},
				},
			},
			{Selector = ">.Divider", Properties = {Size = UDim2.fromOffset(1, 0)}},
			{Selector = ">.Value", Properties = {Size = UDim2.fromScale(0.46, 0), AutomaticSize = Enum.AutomaticSize.Y}},
		},
	},
} :: {Style.Rule}

-- A row with LabelParts in its label cell and ValueParts in its value cell; returns the row and its label cell.
const function Build(LabelParts: {Instance}, ValueParts: {Instance}, Tags: string?): (Frame, Frame)
	const Label = Builder.Create(Instance.new("Frame"), "Label", LabelParts)
	const Row = Builder.Create(Instance.new("Frame"), `Row {Tags or ""}`, {
		Label,
		Builder.Create(Instance.new("Frame"), "Divider"),
		Builder.Create(Instance.new("Frame"), "Value", ValueParts),
	})

	Hover.Track(Row)

	return Row, Label
end

const function Create(Options: Options): ValueRow
	const Text = Builder.Create(Instance.new("TextLabel"), "Text")
	const LabelParts = {Text} :: {Instance}

	if Options.Changeable then
		table.insert(LabelParts, Builder.Create(Instance.new("Frame"), "ChangedDot"))
	end

	if const Extras = Options.Extras then
		table.insert(LabelParts, Builder.Create(Instance.new("Frame"), "Spacer"))
		table.move(Extras, 1, #Extras, #LabelParts + 1, LabelParts)
	end

	const Row, Label = Build(LabelParts, {Options.Value}, Options.Tags)

	Text.Text = Options.Label

	return {
		Instance = Row,
		Text = Text,
		Label = Label,
	}
end

return {
	Create = Create,
	Build = Build,
	Rules = Rules,
}
