--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Section for a user entry (snippet, service, definition): the header shows the entry's name in the mono font,
        a muted detail, an optional status tag ("Error", "Warning", "Locked", ...) and action buttons.

    Design Notes:
        Name and Detail are RichText so pages can mark search matches. The tag's "Error" and "Caution" tags color it.
        Its value rows ("EntryRow") keep a narrow label column and give the rest to the value, unlike settings rows
        whose labels are long.
]]

const Builder = require("@Interface/Builder")
const Section = require("./Section")
const Style = require("@Interface/Style")

export type Options = {
	Rows: {Instance},
	Open: boolean,
	OnToggle: () -> (),
	Actions: {Instance},
}

export type EntryCard = {
	Instance: Frame,
	Header: TextButton,
	-- The collapsing wrapper around the rows.
	Body: Frame,
	Name: TextLabel,
	Detail: TextLabel,
	Tag: TextLabel,
	SetOpen: (Open: boolean) -> (),
}

const LabelWidth = 120

const Rules = {
	{
		Selector = ".EntryCard",
		Priority = 2,
		Rules = {{Selector = ">.SectionHeader", Properties = {Size = UDim2.new(1, 0, 0, 34)}, Rules = {{Selector = "::UIPadding", Properties = {PaddingRight = UDim.new(0, 6)}}}}},
	},
	{
		Selector = ".EntryName",
		Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, RichText = true, FontFace = "$Mono", TextTruncate = Enum.TextTruncate.AtEnd},
		Rules = {{Selector = "::UISizeConstraint", Properties = {MaxSize = Vector2.new(260, math.huge)}}},
	},
	{
		Selector = ".EntryDetail",
		Properties = {
			Size = UDim2.fromScale(0, 1),
			RichText = true,
			TextSize = 13,
			TextColor3 = "$Muted",
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		},
		Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
	},
	-- Padded on the right, since a tag can end the header (a built-in definition with nothing to reset).
	{
		Selector = ".EntryTag",
		Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextSize = 12, TextColor3 = "$Muted"},
		Rules = {{Selector = "::UIPadding", Properties = {PaddingRight = UDim.new(0, 8)}}},
	},
	{Selector = ".EntryTag.Error", Priority = 2, Properties = {TextColor3 = "$Danger"}},
	{Selector = ".EntryTag.Caution", Priority = 2, Properties = {TextColor3 = "$Caution"}},
	{
		Selector = ".Row.EntryRow",
		Priority = 3,
		Rules = {
			{
				Selector = ">.Label",
				Properties = {Size = UDim2.new(0, LabelWidth, 1, 0)},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.None}}},
			},
			{
				Selector = ">.Value",
				Properties = {Size = UDim2.fromScale(0, 1)},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
			},
		},
	},
	-- Above ValueRow's Tall sizes.
	{
		Selector = ".Row.EntryRow.Tall",
		Priority = 5,
		Rules = {{Selector = ">.Label", Properties = {Size = UDim2.fromOffset(LabelWidth, 0)}}, {Selector = ">.Value", Properties = {Size = UDim2.fromScale(0, 0)}}},
	},
} :: {Style.Rule}

const function Create(Options: Options): EntryCard
	const Name = Builder.Create(Instance.new("TextLabel"), "EntryName")
	const Detail = Builder.Create(Instance.new("TextLabel"), "EntryDetail")
	const Tag = Builder.Create(Instance.new("TextLabel"), "EntryTag")
	const Card = Section.Create({
		Header = {Name, Detail, Tag, table.unpack(Options.Actions)},
		Rows = Options.Rows,
		Open = Options.Open,
		OnToggle = Options.OnToggle,
	})

	Tag.Visible = false
	Builder.SetTag(Card.Instance, "EntryCard", true)

	for _, Row in Options.Rows do
		if Row:HasTag("Row") then
			Builder.SetTag(Row, "EntryRow", true)
		end
	end

	return {
		Instance = Card.Instance,
		Header = Card.Header,
		Body = Card.Body,
		Name = Name,
		Detail = Detail,
		Tag = Tag,
		SetOpen = Card.SetOpen,
	}
end

return {
	Create = Create,
	Rules = Rules,
}
