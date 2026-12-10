--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Centred muted message (with an optional faded icon) shown where a page or list has nothing to show.
        NoMatch is the message every page shows when a search matches nothing.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

export type Empty = {
	Instance: Frame,
	Label: TextLabel,
}

const NoMatch = "Cannot find anything? Did you mean something else?"

const Rules = {
	{
		Selector = ".Empty",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 24), PaddingBottom = UDim.new(0, 24)}},
			{
				Selector = "::UIListLayout",
				Properties = {HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8)},
			},
			{Selector = ">.Icon", Properties = {Size = UDim2.fromOffset(32, 32), ImageTransparency = 0.45}},
			{
				Selector = ">.Message",
				Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, TextColor3 = "$Muted", TextWrapped = true},
			},
		},
	},
} :: {Style.Rule}

const function Create(Text: string, Icon: string?): Empty
	const Label = Builder.Create(Instance.new("TextLabel"), "Message")

	Label.Text = Text

	return {
		Instance = Builder.Create(Instance.new("Frame"), "Empty", if Icon then {Builder.Icon(Icon), Label} :: {Instance} else {Label} :: {Instance}),
		Label = Label,
	}
end

return {
	Create = Create,
	NoMatch = NoMatch,
	Rules = Rules,
}
