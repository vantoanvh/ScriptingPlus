--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Settings > Themes: a live Script Editor preview of the selected theme above (or, in a wide widget, beside) the
        theme list, where variants hang off their family (Catppuccin > Latte, Frappe, ...).
        Selecting previews at once; Apply asks for confirmation inline, since applying rewrites every Script Editor
        color and can freeze Studio briefly. Double-click or Enter on a theme asks to apply it; arrows move the
        selection while the mouse is over the list. The toolbar filters by dark or light themes, and searching matches
        family, name and mode.

    Design Notes:
        The applied theme is read back from Studio's current editor colors, so it stays right when colors are changed
        elsewhere. The selection, the mode filter and collapsed families live as long as the tab.
        One "Applied" mark is moved to the applied theme's row rather than every row carrying a hidden one.
        The list and preview draw their borders as their border-colored backgrounds through a 1px padding, and the
        pieces at their corners round themselves (Style's RoundTop and RoundBottom); the list's first and last shown
        pieces change with the search, the mode and the open families.
]]

const Builder = require("@Interface/Builder")
const Button = require("@Interface/Controls/Button")
const Collapse = require("@Interface/Controls/Collapse")
const EditorColors = require("@self/EditorColors")
const Empty = require("@Interface/Controls/Empty")
const Page = require("@Interface/Page")
const Palettes = require("@self/Palettes")
const Preview = require("@self/Preview")
const Scroll = require("@Interface/Controls/Scroll")
const Segmented = require("@Interface/Controls/Segmented")
const Style = require("@Interface/Style")
const Text = require("@Interface/Text")

type Variant = {
	Id: string,
	Family: string,
	Name: string,
	Dark: boolean,
	IsChild: boolean,
	Palette: Palettes.Palette,
}

type Family = {
	Instance: Frame,
	Header: TextButton,
	Name: TextLabel,
	Badge: TextLabel,
	Body: Collapse.Collapse,
	Children: Frame,
	Variants: {Variant},
}

type Row = {
	Instance: TextButton,
	Content: Frame,
	Name: TextLabel,
}

const ConfirmMessage = "Applying rewrites every Script Editor color and can freeze Studio for a few seconds."
const WideWidth = 680
const ListWidth = 250
const DoubleClickSeconds = 0.35
const SwatchKeys = {"Keyword Color", "String Color", "Number Color", "Function Name Color"}

const Rules = {
	{
		Selector = ".ThemeLayout",
		Properties = {Size = UDim2.fromScale(1, 1)},
		Rules = {
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8)}},
			{Selector = ">.Preview", Properties = {Size = UDim2.fromScale(1, 0)}},
		},
	},
	{
		Selector = ".ThemeLayout >.Scroll",
		Priority = 2,
		Properties = {Size = UDim2.fromScale(1, 0)},
		Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
	},
	{
		Selector = ".ThemeLayout.Wide",
		Priority = 3,
		Rules = {
			{Selector = "::UIListLayout", Properties = {FillDirection = Enum.FillDirection.Horizontal}},
			{Selector = ">.Scroll", Properties = {Size = UDim2.new(0, ListWidth, 1, 0)}, Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.None}}}},
			{Selector = ">.Preview", Properties = {Size = UDim2.fromScale(0, 0)}, Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}}},
		},
	},
	{
		Selector = ".Preview",
		Properties = {AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0, BackgroundColor3 = "$Border", ClipsDescendants = true},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 1), PaddingRight = UDim.new(0, 1), PaddingTop = UDim.new(0, 1), PaddingBottom = UDim.new(0, 1)}},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}},
			{Selector = ">.PreviewLine", Properties = {Size = UDim2.new(1, 0, 0, 1), BackgroundTransparency = 0, BackgroundColor3 = "$Border"}},
		},
	},
	{Selector = ".PreviewFill", Properties = {BackgroundTransparency = 0, BackgroundColor3 = "$Surface"}},
	{
		Selector = ".PreviewHeader",
		Properties = {Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 0, BackgroundColor3 = "$Surface"},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 8)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 8),
				},
			},
			{
				Selector = ">.PreviewName",
				Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, FontFace = "$SansSemibold", TextTruncate = Enum.TextTruncate.AtEnd},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Shrink}}},
			},
			{Selector = ">.PreviewFamily", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextColor3 = "$Muted"}},
			{Selector = ">.Spacer", Properties = {Size = UDim2.fromScale(0, 1)}, Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}}},
			{
				Selector = ">.ModeTag",
				Properties = {Size = UDim2.fromOffset(0, 18), AutomaticSize = Enum.AutomaticSize.X, TextSize = 11, TextColor3 = "$Muted"},
				Rules = {
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6)}},
					{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, 9)}},
					{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
				},
			},
		},
	},
	{
		Selector = ".ConfirmBody",
		Properties = {AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0.92, BackgroundColor3 = "$Danger"},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 8),
				},
			},
			{
				Selector = ">.ConfirmText",
				Properties = {Size = UDim2.fromScale(0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 13, TextColor3 = "$DangerText", TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
			},
		},
	},
	{
		Selector = ".ThemeList",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0, BackgroundColor3 = "$Border"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 1), PaddingRight = UDim.new(0, 1), PaddingTop = UDim.new(0, 1), PaddingBottom = UDim.new(0, 1)}},
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1)}},
		},
	},
	{
		Selector = ".ThemeGroup",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y},
		Rules = {{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}}},
	},
	{
		Selector = ".ThemeChildren",
		Properties = {BackgroundTransparency = 0, BackgroundColor3 = "$Border"},
		Rules = {
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1)}},
			{Selector = "::UIPadding", Properties = {PaddingTop = UDim.new(0, 1)}},
		},
	},
	{
		Selector = ".ThemeFamily",
		Properties = {Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 0, BackgroundColor3 = "$Surface", Text = ""},
		Transitions = {BackgroundColor3 = "$Fast"},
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
			{Selector = ">.FamilyArrow", Properties = {Size = UDim2.fromOffset(12, 12)}, Rules = {{Selector = ">.Icon", Properties = {ImageTransparency = 0.25}}}},
			{
				Selector = ">.Name",
				Properties = {Size = UDim2.fromScale(0, 1), RichText = true, FontFace = "$SansSemibold", TextColor3 = "$Strong", TextXAlignment = Enum.TextXAlignment.Left},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
			},
			{Selector = ">.Badge", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextSize = 13, TextColor3 = "$Muted"}},
		},
	},
	{Selector = ".ThemeFamily:Hover", Priority = 2, Properties = {BackgroundColor3 = "$Hover"}},
	{
		Selector = ".ThemeGroup.Open >.ThemeFamily >.FamilyArrow",
		Priority = 2,
		Rules = {{Selector = ">.Icon", Properties = {Rotation = 90}}},
	},
	{
		Selector = ".ThemeRow",
		Properties = {Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 0, BackgroundColor3 = "$Surface", Text = ""},
		Transitions = {BackgroundColor3 = "$Fast"},
		Rules = {
			{
				Selector = ">.ThemeContent",
				Properties = {Size = UDim2.fromScale(1, 1)},
				Rules = {
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10)}},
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
						Properties = {Size = UDim2.fromScale(0, 1), RichText = true, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd},
						Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
					},
					{
						Selector = ">.AppliedMark",
						Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, FontFace = "$SansSemibold", TextSize = 12, TextColor3 = "$Accent"},
					},
				},
			},
			{Selector = ">.Stem", Properties = {Position = UDim2.fromOffset(15, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundTransparency = 0, BackgroundColor3 = "$BorderHover"}},
			{
				Selector = ">.Branch",
				Properties = {Position = UDim2.new(0, 15, 0.5, 0), Size = UDim2.fromOffset(10, 1), BackgroundTransparency = 0, BackgroundColor3 = "$BorderHover"},
			},
		},
	},
	{Selector = ".ThemeRow:Hover", Priority = 2, Properties = {BackgroundColor3 = "$Hover"}},
	{Selector = ".ThemeRow.Selected", Priority = 3, Properties = {BackgroundColor3 = "$Selection"}},
	{
		Selector = ".ThemeRow.Child",
		Priority = 2,
		Properties = {Size = UDim2.new(1, 0, 0, 32)},
		Rules = {{Selector = ">.ThemeContent", Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 34)}}}}},
	},
	{Selector = ".ThemeRow.Last", Priority = 3, Rules = {{Selector = ">.Stem", Properties = {Size = UDim2.new(0, 1, 0.5, 0)}}}},
	{
		Selector = ".Swatch",
		Properties = {Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 0},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5)}},
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$SwatchBorder", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 3),
				},
			},
			{
				Selector = ">.SwatchDot",
				Properties = {Size = UDim2.fromOffset(6, 6), BackgroundTransparency = 0},
				Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0.5, 0)}}},
			},
		},
	},
} :: {Style.Rule}

table.move(Preview.Rules, 1, #Preview.Rules, #Rules + 1, Rules)

const Variants: {Variant} = {}

for _, Entry in Palettes.Order do
	if const Children = Entry.Children then
		const Family = Palettes.Families[Entry.Name] :: {[string]: Palettes.Palette}

		for _, Child in Children do
			table.insert(Variants, {
				Id = `{Entry.Name}/{Child.Name}`,
				Family = Entry.Name,
				Name = Child.Name,
				Dark = Child.Dark,
				IsChild = true,
				Palette = Family[Child.Name],
			})
		end
	else
		table.insert(Variants, {
			Id = Entry.Name,
			Family = Entry.Name,
			Name = Entry.Name,
			Dark = Entry.Dark == true,
			IsChild = false,
			Palette = Palettes.Families[Entry.Name] :: Palettes.Palette,
		})
	end
end

const function PaletteColor(Variant: Variant, Key: string): Color3
	return Color3.fromHex(Variant.Palette[Key] or Variant.Palette["Text Color"])
end

const function BuildSwatch(Variant: Variant): Frame
	const Dots: {Instance} = {}

	for _, Key in SwatchKeys do
		const Dot = Builder.Create(Instance.new("Frame"), "SwatchDot")

		Dot.BackgroundColor3 = PaletteColor(Variant, Key)
		table.insert(Dots, Dot)
	end

	const Swatch = Builder.Create(Instance.new("Frame"), "Swatch", Dots)

	Swatch.BackgroundColor3 = PaletteColor(Variant, "Background Color")

	return Swatch
end

const function FirstDark(): Variant
	for _, Variant in Variants do
		if Variant.Dark then
			return Variant
		end
	end

	return Variants[1]
end

const function Create(): Page.Page
	local Selected: Variant? = nil
	local Mode = "All"
	const Collapsed: {[string]: boolean} = {}

	const function Mount(Host: GuiObject, Context: Page.Context): Page.Controller
		const Code = Preview.Create()
		const PreviewName = Builder.Create(Instance.new("TextLabel"), "PreviewName")
		const PreviewFamily = Builder.Create(Instance.new("TextLabel"), "PreviewFamily")
		const ModeTag = Builder.Create(Instance.new("TextLabel"), "ModeTag")
		const ConfirmLabel = Builder.Create(Instance.new("TextLabel"), "ConfirmText")
		const ConfirmBody = Builder.Create(Instance.new("Frame"), "ConfirmBody", {ConfirmLabel})
		const Confirm = Collapse.Create(ConfirmBody, false)
		const List = Builder.Create(Instance.new("Frame"), "ThemeList")
		const Nothing = Empty.Create(Empty.NoMatch)
		const Scrolling = Scroll.Create({List, Nothing.Instance})
		const Area = Scrolling.Area
		const AppliedMark = Builder.Create(Instance.new("TextLabel"), "AppliedMark")
		const Rows: {[Variant]: Row} = {}
		const Families: {[string]: Family} = {}
		-- The list's own pieces in order: ungrouped theme rows and family groups.
		const Pieces: {GuiObject} = {}
		const GroupOf: {[GuiObject]: Family} = {}
		local Applied: Variant? = nil
		local Query = ""
		local LastClick = 0
		local LastClicked: Variant? = nil

		for _, Variant in Variants do
			if EditorColors.IsApplied(Variant.Palette) then
				Applied = Variant

				break
			end
		end

		if not Selected then
			Selected = Applied or FirstDark()
		end

		const function Current(): Variant
			return Selected or FirstDark()
		end

		const function OpenConfirm()
			Confirm.SetOpen(true)
		end

		const function CloseConfirm()
			Confirm.SetOpen(false)
		end

		const ApplyButton = Button.Create("Apply", "Primary", OpenConfirm)
		const Layout = Builder.Create(Instance.new("Frame"), "ThemeLayout", {
			Builder.Create(Instance.new("Frame"), "Preview", {
				Builder.Create(Instance.new("Frame"), "PreviewHeader", {
					PreviewName,
					PreviewFamily,
					Builder.Create(Instance.new("Frame"), "Spacer"),
					ModeTag,
					ApplyButton,
				}),
				Builder.Create(Instance.new("Frame"), "PreviewLine"),
				Confirm.Instance,
				Builder.Create(Instance.new("Frame"), "PreviewLine"),
				Code.Instance,
			}),
			Scrolling.Instance,
		})

		Builder.SetTag(Confirm.Instance, "PreviewFill", true)
		Builder.SetTag(Code.Instance, "RoundBottom", true)

		-- Attached first, so the theme rows are built in place instead of moved there afterwards.
		Builder.Create(Host, "", {Layout})

		-- Shows the selected theme in the preview and marks the selected and applied rows.
		const function SyncSelection()
			const Variant = Current()
			const IsApplied = Applied == Variant

			Code.Paint(Variant.Palette)
			PreviewName.Text = Variant.Name
			PreviewFamily.Text = if Variant.IsChild then Variant.Family else ""
			PreviewFamily.Visible = Variant.IsChild
			ModeTag.Text = if Variant.Dark then "Dark" else "Light"
			Button.SetLabel(ApplyButton, if IsApplied then "Applied" else "Apply")
			ApplyButton.Interactable = not IsApplied
			AppliedMark.Parent = if Applied then Rows[Applied].Content else nil

			for Each, Row in Rows do
				Builder.SetTag(Row.Instance, "Selected", Each == Variant)
			end
		end

		const function Select(Variant: Variant)
			Selected = Variant
			CloseConfirm()
			SyncSelection()
			Scroll.Reveal(Area, Rows[Variant].Instance)
		end

		const function ApplyCurrent()
			const Variant = Current()

			EditorColors.Apply(Variant.Palette)
			Applied = Variant
			CloseConfirm()
			SyncSelection()
		end

		const ApplyConfirmed = Button.Create("Apply theme", "Primary", ApplyCurrent)
		const Cancel = Button.Create("Cancel", "Default", CloseConfirm)

		Cancel.LayoutOrder = 2
		Cancel.Parent = ConfirmBody
		ApplyConfirmed.LayoutOrder = 3
		ApplyConfirmed.Parent = ConfirmBody

		const function IsOpen(Name: string): boolean
			return not Collapsed[Name]
		end

		-- Themes the arrows can reach: shown, and not inside a collapsed family.
		const function Reachable(): {Variant}
			const Shown: {Variant} = {}

			for _, Variant in Variants do
				if Rows[Variant].Instance.Visible and (not Variant.IsChild or IsOpen(Variant.Family)) then
					table.insert(Shown, Variant)
				end
			end

			return Shown
		end

		-- Rounds the list's corners on its first and last shown pieces: a family's header, or the last shown theme of
		-- an open family.
		const function MarkCorners()
			local First: GuiObject? = nil
			local Last: GuiObject? = nil

			for _, Row in Rows do
				Builder.SetTag(Row.Instance, "RoundTop", false)
				Builder.SetTag(Row.Instance, "RoundBottom", false)
			end

			for _, Group in Families do
				Builder.SetTag(Group.Header, "RoundTop", false)
				Builder.SetTag(Group.Header, "RoundBottom", false)
			end

			for _, Piece in Pieces do
				if Piece.Visible then
					First = First or Piece
					Last = Piece
				end
			end

			if First then
				const Group = GroupOf[First]

				Builder.SetTag(if Group then Group.Header else First, "RoundTop", true)
			end

			if Last then
				local Bottom: GuiObject = Last

				if const Group = GroupOf[Last] then
					Bottom = Group.Header

					if IsOpen(Group.Variants[1].Family) then
						for _, Variant in Group.Variants do
							if Rows[Variant].Instance.Visible then
								Bottom = Rows[Variant].Instance
							end
						end
					end
				end

				Builder.SetTag(Bottom, "RoundBottom", true)
			end
		end

		-- Shows the themes matching the search and mode, and the families' counts and open states.
		const function SyncList()
			local Shown = 0

			for Variant, Row in Rows do
				const ModeMatch = Mode == "All" or (Mode == "Dark") == Variant.Dark
				const Visible = ModeMatch and Text.Matches(`{Variant.Family} {Variant.Name} {if Variant.Dark then "dark" else "light"}`, Query)

				Row.Instance.Visible = Visible
				Row.Name.Text = Text.Highlight(Variant.Name, Query)
				Shown += if Visible then 1 else 0
			end

			for Name, Group in Families do
				local Count = 0
				local LastShown: Variant? = nil

				for _, Variant in Group.Variants do
					if Rows[Variant].Instance.Visible then
						Count += 1
						LastShown = Variant
					end
				end

				for _, Variant in Group.Variants do
					Builder.SetTag(Rows[Variant].Instance, "Last", Variant == LastShown)
				end

				Group.Instance.Visible = Count > 0
				Group.Name.Text = Text.Highlight(Name, Query)
				Group.Badge.Text = tostring(Count)
				Builder.SetTag(Group.Instance, "Open", IsOpen(Name))
				Group.Body.SetOpen(IsOpen(Name))
			end

			MarkCorners()
			List.Visible = Shown > 0
			Nothing.Instance.Visible = Shown == 0
			Context.SetCount(`{Shown}/{#Variants}`)
		end

		const function BuildRow(Variant: Variant): TextButton
			const Name = Builder.Create(Instance.new("TextLabel"), "Name")
			const Content = Builder.Create(Instance.new("Frame"), "ThemeContent", {BuildSwatch(Variant), Name})
			const Parts = {Content} :: {Instance}

			if Variant.IsChild then
				table.insert(Parts, Builder.Create(Instance.new("Frame"), "Stem"))
				table.insert(Parts, Builder.Create(Instance.new("Frame"), "Branch"))
			end

			const Row = Builder.Create(Instance.new("TextButton"), if Variant.IsChild then "ThemeRow Child" else "ThemeRow", Parts)

			Rows[Variant] = {Instance = Row, Content = Content, Name = Name}
			Row.Activated:Connect(function()
				const Now = os.clock()

				if LastClicked == Variant and Now - LastClick < DoubleClickSeconds and Applied ~= Variant then
					OpenConfirm()
				else
					Select(Variant)
				end

				LastClick = Now
				LastClicked = Variant
			end)

			return Row
		end

		const function BuildFamily(Name: string): Family
			const Label = Builder.Create(Instance.new("TextLabel"), "Name")
			const Badge = Builder.Create(Instance.new("TextLabel"), "Badge")
			const Header = Builder.Create(Instance.new("TextButton"), "ThemeFamily", {Builder.TurningIcon("Chevron", "FamilyArrow"), Label, Badge})
			const Children = Builder.Create(Instance.new("Frame"), "ThemeChildren")
			const Body = Collapse.Create(Children, IsOpen(Name))
			const Group = {
				Instance = Builder.Create(Instance.new("Frame"), "ThemeGroup", {Header, Body.Instance}),
				Header = Header,
				Name = Label,
				Badge = Badge,
				Body = Body,
				Children = Children,
				Variants = {},
			} :: Family

			Header.Activated:Connect(function()
				Collapsed[Name] = IsOpen(Name)
				SyncList()
			end)

			return Group
		end

		for Index, Variant in Variants do
			const Row = BuildRow(Variant)

			if not Variant.IsChild then
				Row.LayoutOrder = Index
				Row.Parent = List
				table.insert(Pieces, Row)

				continue
			end

			local Group = Families[Variant.Family]

			if not Group then
				const Created = BuildFamily(Variant.Family)

				Created.Instance.LayoutOrder = Index
				Created.Instance.Parent = List
				Families[Variant.Family] = Created
				table.insert(Pieces, Created.Instance)
				GroupOf[Created.Instance] = Created
				Group = Created
			end

			table.insert(Group.Variants, Variant)
			Row.LayoutOrder = #Group.Variants
			Row.Parent = Group.Children
		end

		const ModeSwitch = Segmented.Create({"All", "Dark", "Light"}, Mode, function(Option: string)
			Mode = Option
			SyncList()
		end)

		-- Arrow keys and Enter reach the list while the mouse is over it.
		List.InputBegan:Connect(function(Input: InputObject)
			const Shown = Reachable()
			const Index = table.find(Shown, Current()) or 0

			if Input.KeyCode == Enum.KeyCode.Down or Input.KeyCode == Enum.KeyCode.Up then
				const Step = if Input.KeyCode == Enum.KeyCode.Down then 1 else -1

				if const Next = Shown[math.clamp(Index + Step, 1, #Shown)] then
					Select(Next)
				end
			elseif Input.KeyCode == Enum.KeyCode.Return and Applied ~= Current() then
				OpenConfirm()
			end
		end)

		Host:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			const Wide = Host.AbsoluteSize.X >= WideWidth

			Builder.SetTag(Layout, "Wide", Wide)
			Scrolling.Instance.LayoutOrder = if Wide then 0 else 2
		end)

		const function Filter(Next: string)
			Query = Next

			-- A search reveals matching variants inside collapsed families.
			if Query ~= "" then
				table.clear(Collapsed)
			end

			SyncList()
		end

		const function Destroy()
			Code.Destroy()
		end

		ConfirmLabel.Text = ConfirmMessage
		AppliedMark.Text = "Applied"
		AppliedMark.LayoutOrder = 3
		Context.SetActions({ModeSwitch})
		SyncList()
		SyncSelection()

		return {Filter = Filter, Destroy = Destroy}
	end

	return {HasCreate = false, Mount = Mount}
end

return {
	Create = Create,
	Rules = Rules,
}
