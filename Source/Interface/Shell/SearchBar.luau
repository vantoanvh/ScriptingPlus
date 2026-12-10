--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The search bar shared by every page, with the page's result count at its right edge.
        Its states follow the legacy search filter: the glyph is the search icon, or a clear button once filled;
        focusing hides the glyph and slides the text left; the hint slides away once something is typed; the outline is
        focused > filled > hovered > idle. Escape or the clear button empties it.
]]

const Builder = require("@Interface/Builder")
const Hover = require("@Interface/Hover")
const Icons = require("@Interface/Icons")
const Style = require("@Interface/Style")
const Tooltip = require("@Interface/Controls/Tooltip")

export type SearchBar = {
	Instance: Frame,
	Reset: () -> (),
	SetPlaceholder: (Text: string) -> (),
	SetCount: (Text: string) -> (),
}

const HintLeft = 28

const function HintPosition(Shift: number): UDim2
	return UDim2.new(0, HintLeft + Shift, 0.5, 0)
end

const Rules = {
	{
		Selector = ".Search",
		Properties = {Size = UDim2.fromScale(0, 1), BackgroundTransparency = 0, BackgroundColor3 = "$Field"},
		Rules = {
			{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}},
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, Transitions = {Color = "$Fast"}},
			{
				Selector = ">.Field",
				Properties = {Size = UDim2.fromScale(1, 1)},
				Rules = {
					{Selector = "::UIListLayout", Properties = {FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder}},
					{
						Selector = ">.SearchInput",
						Properties = {Size = UDim2.fromScale(0, 1), TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd},
						Rules = {
							{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}},
							{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 27), PaddingRight = UDim.new(0, 8)}, Transitions = {PaddingLeft = "$Fast"}},
						},
					},
					{
						Selector = ">.Count",
						Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextSize = 13, TextColor3 = "$Muted"},
						Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 10)}}},
					},
				},
			},
			{
				Selector = ">.Hint",
				Properties = {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = HintPosition(0),
					Size = UDim2.fromScale(0, 1),
					AutomaticSize = Enum.AutomaticSize.X,
					TextColor3 = "$Muted",
					TextTransparency = 0,
				},
				Transitions = {Position = "$Fast", TextTransparency = "$Fast"},
			},
			{
				Selector = ">.Glyph",
				Properties = {AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Size = UDim2.fromOffset(14, 14), Text = "", ZIndex = 2},
				Rules = {
					{
						Selector = ">.Icon",
						Properties = {AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(12, 12), ImageTransparency = 0.25},
						Transitions = {ImageTransparency = "$Fast"},
					},
				},
			},
		},
	},
	{Selector = ".Search.Hovered", Priority = 2, Rules = {{Selector = "::UIStroke", Properties = {Color = "$BorderHover"}}}},
	{
		Selector = ".Search.Filled",
		Priority = 3,
		Rules = {
			{Selector = "::UIStroke", Properties = {Color = "$AccentPress"}},
			{Selector = ">.Hint", Properties = {Position = HintPosition(12), TextTransparency = 1}},
		},
	},
	{
		Selector = ".Search.Focused",
		Priority = 4,
		Rules = {
			{Selector = "::UIStroke", Properties = {Color = "$Accent"}},
			{Selector = ">.Hint", Properties = {Position = HintPosition(-18)}},
			{Selector = ">.Glyph", Rules = {{Selector = ">.Icon", Properties = {ImageTransparency = 1}}}},
			{Selector = ">.Field", Rules = {{Selector = ">.SearchInput", Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 9)}}}}}},
		},
	},
	{Selector = ".Search.Focused.Filled", Priority = 5, Rules = {{Selector = ">.Hint", Properties = {Position = HintPosition(-6), TextTransparency = 1}}}},
} :: {Style.Rule}

const function Create(OnInput: (Query: string) -> ()): SearchBar
	const Input = Builder.Create(Instance.new("TextBox"), "SearchInput")
	const Count = Builder.Create(Instance.new("TextLabel"), "Count")
	const Hint = Builder.Create(Instance.new("TextLabel"), "Hint")
	const Icon = Builder.Icon("Search")
	const Glyph = Builder.Create(Instance.new("TextButton"), "Glyph", {Icon})
	const Root = Builder.Create(Instance.new("Frame"), "Search", {Builder.Create(Instance.new("Frame"), "Field", {Input, Count}), Hint, Glyph})

	const function Refresh()
		const Filled = Input.Text ~= ""
		const Focused = Input:IsFocused()

		Builder.SetTag(Root, "Filled", Filled)
		Builder.SetTag(Root, "Focused", Focused)
		Icon.Image = Icons.Images[if Filled then "Clear" else "Search"]
		Glyph.Interactable = not Focused
		Tooltip.SetText(Glyph, if Filled then "Clear" else "")
	end

	const function Reset()
		Input.Text = ""
		Input:ReleaseFocus()
		Refresh()
	end

	const function SetPlaceholder(Text: string)
		Hint.Text = Text
	end

	const function SetCount(Text: string)
		Count.Text = Text
	end

	Tooltip.Attach(Glyph, "")
	Input:GetPropertyChangedSignal("Text"):Connect(function()
		Refresh()
		OnInput(Input.Text)
	end)
	Input.Focused:Connect(Refresh)
	Input.FocusLost:Connect(Refresh)
	Input.InputBegan:Connect(function(Key: InputObject)
		if Key.KeyCode == Enum.KeyCode.Escape then
			Reset()
		end
	end)
	Glyph.Activated:Connect(function()
		if Input.Text == "" then
			Input:CaptureFocus()
		else
			Reset()
		end
	end)
	Hover.Track(Root)

	return {
		Instance = Root,
		Reset = Reset,
		SetPlaceholder = SetPlaceholder,
		SetCount = SetCount,
	}
end

return {
	Create = Create,
	Rules = Rules,
}
