--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Advanced > Quick-access: dotted expressions (math.random, string.sub, ...) grouped by library in collapsible
        sections, one settings-style row each: the editable expression, a toggle for putting the cursor inside the
        parentheses (with a preview of where it lands), and delete on hover. Create adds a new expression and focuses it.

    Design Notes:
        The page edits its own copy of the list and writes the whole list to the settings store after every accepted
        change; the store's copy is read again on every mount. Each row sits in its own Collapse so it can slide in when
        created and out when deleted. Rows are value rows whose label cell holds the expression input. Collapsed
        libraries live as long as the tab.
]]

const Builder = require("@Interface/Builder")
const Collapse = require("@Interface/Controls/Collapse")
const DeleteButton = require("@Interface/Controls/DeleteButton")
const EntryList = require("@Interface/EntryList")
const Page = require("@Interface/Page")
const Scroll = require("@Interface/Controls/Scroll")
const SettingsEntries = require("@Settings/Entries")
const Section = require("@Interface/Controls/Section")
const Style = require("@Interface/Style")
const Text = require("@Interface/Text")
const Toggle = require("@Interface/Controls/Toggle")
const Tooltip = require("@Interface/Controls/Tooltip")
const ValidatedInput = require("@Interface/Controls/ValidatedInput")
const ValueRow = require("@Interface/Controls/ValueRow")

type Item = {
	Expression: string,
	Parameters: boolean,
}

type Row = {
	Wrapper: Collapse.Collapse,
	Instance: Frame,
	Input: TextBox,
	Preview: TextLabel,
}

type Group = {
	View: Section.Section,
	Badge: TextLabel,
}

const NewExpression = "New.QuickAccess"
const NoItems = "No quick-access items. Use Create to add one."
const ExpressionProblem = "Use library.function, like math.clamp."

const Rules = {
	{
		Selector = ".QuickGroup",
		Priority = 2,
		Rules = {
			{
				Selector = ">.SectionHeader",
				Rules = {
					{Selector = "::UIPadding", Properties = {PaddingRight = UDim.new()}},
					{
						Selector = ">.HeaderValue",
						Properties = {Size = UDim2.fromScale(0.46, 1)},
						Rules = {
							{Selector = "::UISizeConstraint", Properties = {MinSize = Vector2.new(150, 0)}},
							{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 12)}},
							{
								Selector = "::UIListLayout",
								Properties = {
									FillDirection = Enum.FillDirection.Horizontal,
									VerticalAlignment = Enum.VerticalAlignment.Center,
									SortOrder = Enum.SortOrder.LayoutOrder,
								},
							},
							{
								Selector = ">.ColumnLabel",
								Properties = {Size = UDim2.fromScale(0, 1), TextSize = 12, TextColor3 = "$Muted", TextXAlignment = Enum.TextXAlignment.Left},
								Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
							},
							{Selector = ">.Badge", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextColor3 = "$Muted"}},
						},
					},
				},
			},
		},
	},
	{
		Selector = ".QuickRow",
		Priority = 2,
		Rules = {
			{Selector = ">.Label", Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(), PaddingRight = UDim.new()}}}},
			{
				Selector = ">.Value",
				Rules = {
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 4)}},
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
						Selector = ">.CursorPreview",
						Properties = {Size = UDim2.fromScale(0, 1), FontFace = "$Mono", TextSize = 13, TextColor3 = "$Muted", TextXAlignment = Enum.TextXAlignment.Left},
						Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
					},
					{Selector = ">.Delete", Properties = {Visible = false}},
				},
			},
		},
	},
	{Selector = ".QuickRow.Hovered", Priority = 3, Rules = {{Selector = ">.Value", Rules = {{Selector = ">.Delete", Properties = {Visible = true}}}}}},
} :: {Style.Rule}

const function Library(Item: Item): string
	return string.split(Item.Expression, ".")[1]
end

const function IsLibraryBefore(Left: string, Right: string): boolean
	return string.lower(Left) < string.lower(Right)
end

const function Create(): Page.Page
	const Collapsed: {[string]: boolean} = {}

	const function Mount(Host: GuiObject, Context: Page.Context): Page.Controller
		const Settings = Context.Settings
		const Items: {Item} = {}
		const Rows: {[Item]: Row} = {}
		const Groups: {[string]: Group} = {}
		local Query = ""

		for _, Entry in Settings.QuickAccess do
			table.insert(Items, {Expression = Entry.Expression, Parameters = Entry.Parameters})
		end

		-- Legacy rules: at least two identifier segments, unique (case-insensitive). Why Value cannot be Self's
		-- expression, "" when it can.
		const function Problem(Value: string, Self: Item): string
			const Trimmed = Text.Trim(Value)
			const Segments = string.split(Trimmed, ".")

			if #Segments < 2 then
				return ExpressionProblem
			end

			for _, Segment in Segments do
				if not string.find(Segment, "^[%a_][%w_]*$") then
					return ExpressionProblem
				end
			end

			for _, Other in Items do
				if Other ~= Self and string.lower(Other.Expression) == string.lower(Trimmed) then
					return `{Trimmed} is already in quick-access.`
				end
			end

			return ""
		end

		const function Save()
			const Entries: {SettingsEntries.QuickAccessEntry} = {}

			for _, Item in Items do
				table.insert(Entries, {Expression = Item.Expression, SearchKey = string.lower(Item.Expression), Parameters = Item.Parameters})
			end

			Settings:SetQuickAccess(Entries)
		end

		const List = EntryList({Host = Host, Context = Context, NoItems = NoItems, Icon = "QuickAccess", Save = Save})

		const function SyncPreview(Item: Item)
			const Preview = Rows[Item].Preview

			Preview.Text = if Item.Parameters then "(│)" else "()│"
			Tooltip.SetText(Preview, if Item.Parameters then "Cursor goes inside the parentheses" else "Cursor goes after the parentheses")
		end

		const function Update()
			local Shown = 0
			const Counts: {[string]: number} = {}

			for Item, Row in Rows do
				const Visible = Text.Matches(Item.Expression, Query)
				const Name = Library(Item)

				Row.Wrapper.Instance.Visible = Visible
				Counts[Name] = (Counts[Name] or 0) + if Visible then 1 else 0
			end

			for Name, Group in Groups do
				const Count = Counts[Name] or 0
				const Open = not Collapsed[Name]

				Group.View.Instance.Visible = Count > 0
				Group.View.SetOpen(Open)
				Group.Badge.Text = tostring(Count)
				Shown += Count
			end

			List.Summarize(Shown, #Items, #Items, Query)
		end

		const function BuildGroup(Name: string): Group
			const Label = Builder.Create(Instance.new("TextLabel"), "Name")
			const ColumnLabel = Builder.Create(Instance.new("TextLabel"), "ColumnLabel")
			const Badge = Builder.Create(Instance.new("TextLabel"), "Badge")

			const function OnToggle()
				Collapsed[Name] = not Collapsed[Name]
				Update()
			end

			const View = Section.Create({
				Header = {Label, Builder.Create(Instance.new("Frame"), "HeaderValue", {ColumnLabel, Badge})},
				Rows = {},
				Open = not Collapsed[Name],
				OnToggle = OnToggle,
			})

			Label.Text = Name
			ColumnLabel.Text = "Cursor in ( )"
			Builder.SetTag(View.Instance, "QuickGroup", true)
			View.Instance.Parent = List.Stack

			const Group = {View = View, Badge = Badge}

			Groups[Name] = Group

			return Group
		end

		-- Places every row in its library's section (sections sorted by name), creating and dropping sections as needed.
		-- Rows move before empty sections are dropped: destroying a section destroys what is still inside it.
		const function Arrange()
			const Names: {string} = {}

			for _, Item in Items do
				if not table.find(Names, Library(Item)) then
					table.insert(Names, Library(Item))
				end
			end

			table.sort(Names, IsLibraryBefore)

			for Index, Name in Names do
				const Group = Groups[Name] or BuildGroup(Name)

				Group.View.Instance.LayoutOrder = Index
			end

			for Index, Item in Items do
				const Wrapper = Rows[Item].Wrapper.Instance

				Wrapper.LayoutOrder = Index
				Wrapper.Parent = Groups[Library(Item)].View.Rows
			end

			for Name, Group in Groups do
				if not table.find(Names, Name) then
					Group.View.Instance:Destroy()
					Groups[Name] = nil
				end
			end
		end

		const function BuildRow(Item: Item, Open: boolean): Row
			const Preview = Builder.Create(Instance.new("TextLabel"), "CursorPreview")

			const function OnCommit(Value: string)
				if Value == Item.Expression then
					return
				end

				const Moved = string.split(Value, ".")[1] ~= Library(Item)

				Item.Expression = Value
				List.Save()

				if Moved then
					Arrange()
				end

				Update()

				if Moved then
					task.defer(Scroll.Reveal, List.Area, Rows[Item].Instance)
				end
			end

			const function Validate(Value: string): string
				return Problem(Value, Item)
			end

			const function OnToggle(Value: boolean)
				Item.Parameters = Value
				List.Save()
				SyncPreview(Item)
			end

			const function OnDelete()
				const Row = Rows[Item]

				Rows[Item] = nil
				List.Delete(Items, Item, Row.Wrapper, function()
					Arrange()
					Update()
				end)
				Update()
			end

			const Input = ValidatedInput.Create({
				Value = Item.Expression,
				Placeholder = "library.function",
				Tags = "ValueInput Code Expression",
				Validate = Validate,
				OnCommit = OnCommit,
			})
			const View = ValueRow.Build({Input}, {Toggle.Create(Item.Parameters, OnToggle).Instance, Preview, DeleteButton.Create(OnDelete)}, "QuickRow")
			const Row = {
				Wrapper = Collapse.Create(View, Open),
				Instance = View,
				Input = Input,
				Preview = Preview,
			}

			Rows[Item] = Row
			Tooltip.Attach(Preview, "")
			SyncPreview(Item)

			return Row
		end

		const function Filter(Next: string)
			Query = Next

			-- A search reveals matches inside collapsed sections.
			if Query ~= "" then
				table.clear(Collapsed)
			end

			Update()
		end

		-- First unused expression: New.QuickAccess, New.QuickAccess2, ... (case-insensitive).
		const function UniqueExpression(): string
			const Taken: {[string]: boolean} = {}

			for _, Item in Items do
				Taken[string.lower(Item.Expression)] = true
			end

			local Index = 1

			while true do
				const Expression = if Index == 1 then NewExpression else `{NewExpression}{Index}`

				if not Taken[string.lower(Expression)] then
					return Expression
				end

				Index += 1
			end
		end

		const function CreateItem()
			const Item = {Expression = UniqueExpression(), Parameters = true}

			table.insert(Items, Item)

			const Row = BuildRow(Item, false)

			Collapsed[Library(Item)] = nil
			List.Save()
			Arrange()
			Update()
			List.Enter(Row.Wrapper, Row.Instance, Row.Input)
		end

		for _, Item in Items do
			BuildRow(Item, true)
		end

		Arrange()
		Update()

		return {Filter = Filter, Create = CreateItem}
	end

	return {HasCreate = true, Mount = Mount}
end

return {
	Create = Create,
	Rules = Rules,
}
