--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        A page's vertical scroll area: a frame holding the scrolling area and the scrollbar's track. The track is
        always shown and the scrollbar's space always kept, with an 8px gap before it, so the bar sits centred between
        the content and the body's edge, and content coming or going never changes the content's width (which would
        rewrap text, change the content's height, and so flip the bar again). The thumb shows over the track while the
        content overflows.
        Pages stack their cards in a "Stack" frame inside it: 8px apart, inset 1px so card borders are not clipped.

    Design Notes:
        A ScrollingFrame draws no track, and its children scroll with the content, so the track is a sibling behind it
        lined up with the scrollbar.
]]

const Builder = require("@Interface/Builder")
const Style = require("@Interface/Style")

export type Scroll = {
	-- The frame pages lay out (tagged "Scroll").
	Instance: Frame,
	Area: ScrollingFrame,
}

-- Matches the base ScrollingFrame rule's ScrollBarThickness.
const TrackWidth = 6

const Rules = {
	{
		Selector = ".Scroll",
		Properties = {Size = UDim2.fromScale(1, 1)},
		Rules = {
			{
				Selector = ">.ScrollArea",
				Properties = {Size = UDim2.fromScale(1, 1), VerticalScrollBarInset = Enum.ScrollBarInset.Always, ZIndex = 2},
				Rules = {
					{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}},
					{Selector = "::UIPadding", Properties = {PaddingRight = UDim.new(0, 8)}},
				},
			},
			{
				Selector = ">.ScrollTrack",
				Properties = {
					AnchorPoint = Vector2.xAxis,
					Position = UDim2.fromScale(1, 0),
					Size = UDim2.new(0, TrackWidth, 1, 0),
					BackgroundTransparency = 0,
					BackgroundColor3 = "$Track",
				},
				Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, TrackWidth / 2)}}},
			},
		},
	},
	{
		Selector = ".Stack",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y},
		Rules = {
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8)}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 1), PaddingRight = UDim.new(0, 1), PaddingTop = UDim.new(0, 1), PaddingBottom = UDim.new(0, 1)}},
		},
	},
} :: {Style.Rule}

const function Create(Children: {Instance}): Scroll
	const Area = Builder.Create(Instance.new("ScrollingFrame"), "ScrollArea", Children)

	return {
		Instance = Builder.Create(Instance.new("Frame"), "Scroll", {Builder.Create(Instance.new("Frame"), "ScrollTrack"), Area}),
		Area = Area,
	}
end

-- Scrolls Area just enough to show Object, one of its descendants.
const function Reveal(Area: ScrollingFrame, Object: GuiObject)
	const Top = Object.AbsolutePosition.Y - Area.AbsolutePosition.Y
	const Bottom = Top + Object.AbsoluteSize.Y - Area.AbsoluteWindowSize.Y

	if Top < 0 then
		Area.CanvasPosition += Vector2.new(0, Top)
	elseif Bottom > 0 then
		Area.CanvasPosition += Vector2.new(0, Bottom)
	end
end

return {
	Create = Create,
	Reveal = Reveal,
	Rules = Rules,
}
