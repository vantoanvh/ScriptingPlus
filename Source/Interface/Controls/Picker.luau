--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Searchable picker dialog (add service, add import): a search box over a list of items, an exact name first,
        then names starting with the query, then the rest that contain it. Clicking an item puts its name in the
        search box; arrows move the highlight; Enter, double-click or the action button picks it.

    Design Notes:
        Rows are built once and reordered with LayoutOrder and Visible on each search.
        Footer controls (such as contexts for the highlighted service) sit beside the buttons; OnActivate reports the
        highlighted item so the caller can rebuild them.
]]

const Builder = require("@Interface/Builder")
const Button = require("./Button")
const IconButton = require("./IconButton")
const Modal = require("./Modal")
const Scroll = require("./Scroll")
const Style = require("@Interface/Style")
const Text = require("@Interface/Text")

export type Item<T> = {
	Name: string,
	Detail: string,
	Tag: string?,
	Disabled: boolean?,
	Value: T,
}

export type Options<T> = {
	Title: string,
	Placeholder: string,
	ActionLabel: string,
	Items: {Item<T>},
	Footer: {Instance}?,
	OnActivate: ((Item: Item<T>?) -> ())?,
	OnPick: (Item: Item<T>) -> (),
}

const RowHeight = 44
const VisibleRows = 6
const DoubleClickSeconds = 0.35

const Rules = {
	{
		Selector = ".Picker",
		Priority = 3,
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(), PaddingRight = UDim.new(), PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new()}},
			{Selector = "::UIListLayout", Properties = {HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 12)}},
		},
	},
	{
		Selector = ".PickerHead",
		Properties = {Size = UDim2.new(1, 0, 0, 24)},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 12)}},
			{Selector = ">.IconButton", Properties = {AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5)}},
		},
	},
	{Selector = ".PickerHead >.DialogTitle", Priority = 2, Properties = {Size = UDim2.new(1, -24, 1, 0)}},
	{
		Selector = ".PickerBox",
		Properties = {Size = UDim2.new(1, -24, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0, BackgroundColor3 = "$Field"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, Transitions = {Color = "$Fast"}},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}},
		},
	},
	{Selector = ".PickerBox.Focused", Priority = 2, Rules = {{Selector = "::UIStroke", Properties = {Color = "$Accent"}}}},
	{
		Selector = ".PickerSearch",
		Properties = {Size = UDim2.new(1, 0, 0, 34)},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 8),
				},
			},
			{Selector = ">.Icon", Properties = {Size = UDim2.fromOffset(14, 14), ImageTransparency = 0.4}},
			{
				Selector = ">.Query",
				Properties = {Size = UDim2.fromScale(0, 1), TextXAlignment = Enum.TextXAlignment.Left},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
			},
			{Selector = ">.Count", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextSize = 13, TextColor3 = "$Muted"}},
		},
	},
	{Selector = ".PickerLine", Properties = {Size = UDim2.new(1, 0, 0, 1), BackgroundTransparency = 0, BackgroundColor3 = "$Border"}},
	{
		Selector = ".PickerList",
		Properties = {Size = UDim2.new(1, 0, 0, RowHeight * VisibleRows)},
		Rules = {{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1)}}},
	},
	{
		Selector = ".PickerItem",
		Properties = {Size = UDim2.new(1, 0, 0, RowHeight - 1), BackgroundTransparency = 1, BackgroundColor3 = "$Selection", Text = ""},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5)}},
			{
				Selector = ">.Name",
				Properties = {Size = UDim2.new(1, -80, 0, 18), RichText = true, FontFace = "$Mono", TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd},
			},
			{
				Selector = ">.Tag",
				Properties = {Size = UDim2.fromOffset(80, 18), AnchorPoint = Vector2.xAxis, Position = UDim2.fromScale(1, 0), TextSize = 12, TextColor3 = "$Muted", TextXAlignment = Enum.TextXAlignment.Right},
			},
			{
				Selector = ">.Detail",
				Properties = {
					Size = UDim2.new(1, 0, 0, 14),
					Position = UDim2.fromOffset(0, 19),
					TextSize = 12,
					TextColor3 = "$Muted",
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
				},
			},
		},
	},
	{Selector = ".PickerItem.Active", Priority = 2, Properties = {BackgroundTransparency = 0}},
	{
		Selector = ".PickerItem.Taken",
		Priority = 3,
		Rules = {
			{Selector = ">.Name", Properties = {TextTransparency = 0.55}},
			{Selector = ">.Tag", Properties = {TextTransparency = 0.55}},
			{Selector = ">.Detail", Properties = {TextTransparency = 0.55}},
		},
	},
	{
		Selector = ".PickerEmpty",
		Properties = {Size = UDim2.new(1, 0, 0, RowHeight * VisibleRows), Text = "Nothing matches. Did you mean something else?", TextSize = 13, TextColor3 = "$Muted"},
	},
	{
		Selector = ".PickerFoot",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0, BackgroundColor3 = "$Inset"},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 14),
				},
			},
			{Selector = "::UISizeConstraint", Properties = {MinSize = Vector2.new(0, 44)}},
		},
	},
	{
		Selector = ".PickerFoot >.DialogButtons",
		Priority = 2,
		Properties = {Size = UDim2.new(0, 0, 0, 26), AutomaticSize = Enum.AutomaticSize.X},
		Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
	},
	{Selector = ".PickerNote", Properties = {Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, TextSize = 12, TextColor3 = "$Muted"}},
} :: {Style.Rule}

const function Open<T>(Options: Options<T>)
	Modal.Open(function(Dialog: Frame, Close: () -> ())
		const Query = Builder.Create(Instance.new("TextBox"), "Query")
		const Count = Builder.Create(Instance.new("TextLabel"), "Count")
		const List = Builder.Create(Instance.new("ScrollingFrame"), "PickerList")
		const Empty = Builder.Create(Instance.new("TextLabel"), "PickerEmpty")
		const Box = Builder.Create(Instance.new("Frame"), "PickerBox", {
			Builder.Create(Instance.new("Frame"), "PickerSearch", {Builder.Icon("Search"), Query, Count}),
			Builder.Create(Instance.new("Frame"), "PickerLine"),
			List,
			Empty,
		})
		const Rows: {[Item<T>]: TextButton} = {}
		const Names: {[Item<T>]: TextLabel} = {}
		const Shown: {Item<T>} = {}
		local Active: Item<T>? = nil
		local LastClick = 0
		local LastClicked: Item<T>? = nil

		const function Submit()
			if const Item = Active then
				if not Item.Disabled then
					Close()
					Options.OnPick(Item)
				end
			end
		end

		const PickButton = Button.Create(Options.ActionLabel, "Primary", Submit, "Plus")

		const function Activate(Item: Item<T>?)
			if const Previous = Active then
				Builder.SetTag(Rows[Previous], "Active", false)
			end

			Active = Item

			if Item then
				Builder.SetTag(Rows[Item], "Active", true)
				Scroll.Reveal(List, Rows[Item])
			end

			PickButton.Interactable = Item ~= nil and not Item.Disabled

			if const OnActivate = Options.OnActivate then
				OnActivate(Item)
			end
		end

		const function Rank(Item: Item<T>, Lower: string): number
			const Name = string.lower(Item.Name)

			return if Name == Lower then 0 elseif string.sub(Name, 1, #Lower) == Lower then 1 else 2
		end

		const function Render()
			const Search = Text.Trim(Query.Text)
			const Lower = string.lower(Search)
			local FirstAvailable: Item<T>? = nil

			table.clear(Shown)

			for _, Item in Options.Items do
				const Row = Rows[Item]
				const Visible = Text.Matches(Item.Name, Search)

				Row.Visible = Visible

				if Visible then
					table.insert(Shown, Item)
				end
			end

			table.sort(Shown, function(Left: Item<T>, Right: Item<T>): boolean
				const LeftRank = Rank(Left, Lower)
				const RightRank = Rank(Right, Lower)

				return if LeftRank == RightRank then Left.Name < Right.Name else LeftRank < RightRank
			end)

			for Index, Item in Shown do
				Rows[Item].LayoutOrder = Index
				Names[Item].Text = Text.Highlight(Item.Name, Search)

				if not FirstAvailable and not Item.Disabled then
					FirstAvailable = Item
				end
			end

			List.Visible = #Shown > 0
			Empty.Visible = #Shown == 0
			Count.Text = tostring(#Shown)
			List.CanvasPosition = Vector2.zero
			Activate(FirstAvailable or Shown[1])
		end

		for _, Item in Options.Items do
			const Name = Builder.Create(Instance.new("TextLabel"), "Name")
			const Tag = Builder.Create(Instance.new("TextLabel"), "Tag")
			const Detail = Builder.Create(Instance.new("TextLabel"), "Detail")
			const Row = Builder.Create(Instance.new("TextButton"), if Item.Disabled then "PickerItem Taken" else "PickerItem", {Name, Tag, Detail})

			Tag.Text = Item.Tag or ""
			Detail.Text = Item.Detail
			Row.Parent = List
			Rows[Item] = Row
			Names[Item] = Name
			Row.MouseEnter:Connect(function()
				if Active ~= Item then
					Activate(Item)
				end
			end)
			Row.Activated:Connect(function()
				const Now = os.clock()

				if LastClicked == Item and Now - LastClick < DoubleClickSeconds then
					Submit()

					return
				end

				LastClick = Now
				LastClicked = Item
				Query.Text = Item.Name
				Activate(Item)
				Query:CaptureFocus()
			end)
		end

		const Title = Builder.Create(Instance.new("TextLabel"), "DialogTitle")
		const Footer: {Instance} = table.clone(Options.Footer or {})

		table.insert(Footer, Builder.Create(Instance.new("Frame"), "DialogButtons", {Button.Create("Cancel", "Default", Close), PickButton}))
		Title.Text = Options.Title
		Query.Text = ""
		Query.PlaceholderText = Options.Placeholder
		Builder.SetTag(Dialog, "Picker", true)
		Builder.Create(Dialog, "", {
			Builder.Create(Instance.new("Frame"), "PickerHead", {Title, IconButton.Create("Close", Close)}),
			Box,
			Builder.Create(Instance.new("Frame"), "PickerFoot", Footer),
		})

		Query:GetPropertyChangedSignal("Text"):Connect(Render)
		Query.Focused:Connect(function()
			Builder.SetTag(Box, "Focused", true)
		end)
		Query.FocusLost:Connect(function(EnterPressed: boolean)
			Builder.SetTag(Box, "Focused", false)

			if EnterPressed then
				Submit()
			end
		end)
		Query.InputBegan:Connect(function(Input: InputObject)
			const Index = if Active then table.find(Shown, Active) or 0 else 0

			if Input.KeyCode == Enum.KeyCode.Down then
				Activate(Shown[math.min(#Shown, Index + 1)])
			elseif Input.KeyCode == Enum.KeyCode.Up then
				Activate(Shown[math.max(1, Index - 1)])
			end
		end)

		Render()
		task.defer(function()
			Query:CaptureFocus()
		end)
	end, true)
end

return {
	Open = Open,
	Rules = Rules,
}
