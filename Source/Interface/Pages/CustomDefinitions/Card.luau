--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        One definition on the Custom definitions page: a slot holding the blank-line strip above the definition and its
        entry card. The card header has a drag grip, the name, the description (or expression), an Error/Warning tag,
        and Built-in, Reset and Delete actions; its rows edit the name, aliases, description, imports, expression, type
        and contexts, list the problems (with fixes) and preview the lines a completion inserts.

    Design Notes:
        The card edits its draft in place and reports through the callbacks: Changed after a committed edit, Typed while
        the expression or type is being typed (saved once typing pauses), Fixed after a fix that may have rewritten
        other drafts. Sync redraws what is derived from the drafts, but rebuilds the chips, problem lines and preview
        only when what they show changed, since every edit syncs every card. SyncInputs rewrites the editable fields
        after something other than typing changed them.
        The blank-line strip belongs to the slot's place in the list, not to the card: dragging moves only the body
        (the card), and the page keeps each place's blank line when cards change places. The body's holder takes the
        body's height rather than sizing to it automatically, so the body can be drawn away from its place (following
        the pointer while dragged, or sliding from where it was after a reorder) without pushing the cards below.
        Pressing the header or grip and then holding it for HoldSeconds, moving DragDistance pixels or leaving it
        asks the page to start a drag: the widget only reports the pointer over the pressed control, so the drag has
        to start (and its shield take over the tracking) before the pointer leaves it. The release that ends a drag
        must not also toggle the card, so a press that started one swallows the next toggle (until the next press).
        That release is reported to the pressed control rather than to the shield over it, so the card passes it on.
]]

const Analysis = require("./Analysis")
const Builder = require("@Interface/Builder")
const Button = require("@Interface/Controls/Button")
const Checkbox = require("@Interface/Controls/Checkbox")
const Collapse = require("@Interface/Controls/Collapse")
const DeleteButton = require("@Interface/Controls/DeleteButton")
const Dictionary = require("@Shared/Dictionary")
const EntryCard = require("@Interface/Controls/EntryCard")
const Hover = require("@Interface/Hover")
const IconButton = require("@Interface/Controls/IconButton")
const Motion = require("@Interface/Motion")
const Names = require("@Settings/Names")
const Picker = require("@Interface/Controls/Picker")
const SettingsDefinitions = require("@Settings/Definitions")
const SettingsStore = require("@Settings/Store")
const Style = require("@Interface/Style")
const Syntax = require("@Interface/Syntax")
const Text = require("@Interface/Text")
const Tooltip = require("@Interface/Controls/Tooltip")
const ValidatedInput = require("@Interface/Controls/ValidatedInput")
const ValueRow = require("@Interface/Controls/ValueRow")

type Draft = SettingsDefinitions.Draft
type Import = SettingsDefinitions.Import

export type Options = {
	Settings: SettingsStore.Store,
	Drafts: {Draft},
	Renames: Analysis.Renames,
	Draft: Draft,
	Open: boolean,
	-- Starts collapsed to nothing, to slide in.
	Entering: boolean,
	OnToggle: () -> (),
	Changed: () -> (),
	Typed: () -> (),
	Fixed: () -> (),
	OnDelete: () -> (),
	-- The header or grip was held with the pointer at height Y; returns whether a drag started.
	OnHold: (Y: number) -> boolean,
	-- The press on the header or grip ended.
	OnRelease: () -> (),
	-- Up or Down was pressed over the grip: move by Step places.
	OnStep: (Step: number) -> (),
}

export type Card = {
	Instance: Frame,
	Body: Frame,
	Wrapper: Collapse.Collapse,
	View: EntryCard.EntryCard,
	NameInput: TextBox,
	Sync: (Query: string, GapHidden: boolean) -> (),
	-- Sizes the blank-line strip for the draft's Spaced at once, for a card that just changed places.
	SnapGap: () -> (),
	-- The blank-line strip's height as laid out (0 when hidden).
	GapHeight: () -> number,
	SyncInputs: () -> (),
	-- Draws the body Offset pixels below its place, at once.
	Place: (Offset: number) -> (),
	-- Moves the body By pixels from where it is drawn, then slides it home.
	Slide: (By: number) -> (),
	-- Raises the card above the others and outlines it while dragged.
	Lift: (Lifted: boolean) -> (),
	Destroy: () -> (),
}

const GapHeight = 8
const SpacedGapHeight = 34
const HoldSeconds = 0.25
const DragDistance = 4
const NoPreview = "Fix the errors above to see the generated lines."

const Rules = {
	{
		Selector = ".DefinitionSlot",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1},
		Rules = {{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder}}},
	},
	-- No Size: the card sets it from the body's height.
	{Selector = ".DefinitionHolder", Properties = {BackgroundTransparency = 1, LayoutOrder = 2}},
	{
		Selector = ".DefinitionBody",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1},
	},
	{
		Selector = ".Gap",
		-- Above the card below it, which its toggle overlaps.
		Properties = {ClipsDescendants = false, ZIndex = 2, LayoutOrder = 1},
		Rules = {
			{
				Selector = ">.GapLine",
				Properties = {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.new(1, -16, 0, 1),
					BackgroundTransparency = 1,
					BackgroundColor3 = "$BorderHover",
				},
				Transitions = {BackgroundTransparency = "$Fast"},
			},
			{
				Selector = ">.GapToggle",
				Properties = {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromOffset(0, 18),
					AutomaticSize = Enum.AutomaticSize.X,
					BackgroundTransparency = 0,
					BackgroundColor3 = "$Surface",
					TextSize = 11,
					TextColor3 = "$Muted",
					Visible = false,
					ZIndex = 3,
				},
				Transitions = {TextColor3 = "$Fast"},
				Rules = {
					{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, 9)}},
					{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)}},
					{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, Transitions = {Color = "$Fast"}},
				},
			},
		},
	},
	{Selector = ".Gap.Hovered", Priority = 2, Rules = {{Selector = ">.GapToggle", Properties = {Visible = true}}}},
	{
		Selector = ".Gap.Spaced",
		Priority = 2,
		Rules = {{Selector = ">.GapLine", Properties = {BackgroundTransparency = 0}}, {Selector = ">.GapToggle", Properties = {Visible = true}}},
	},
	{
		Selector = ".GapToggle:Hover",
		Priority = 3,
		Properties = {TextColor3 = "$Text"},
		Rules = {{Selector = "::UIStroke", Properties = {Color = "$BorderHover"}}},
	},
	{
		Selector = ".Grip",
		Properties = {Size = UDim2.fromOffset(12, 18), Text = "", BackgroundTransparency = 1},
		Rules = {
			{
				Selector = "::UIGridLayout",
				Properties = {
					CellSize = UDim2.fromOffset(2, 2),
					CellPadding = UDim2.fromOffset(3, 3),
					HorizontalAlignment = Enum.HorizontalAlignment.Center,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
				},
			},
			{
				Selector = ">.GripDot",
				Properties = {BackgroundTransparency = 0.5, BackgroundColor3 = "$Muted"},
				Transitions = {BackgroundTransparency = "$Fast"},
				Rules = {{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0.5, 0)}}},
			},
		},
	},
	{Selector = ".Grip:Hover", Priority = 2, Rules = {{Selector = ">.GripDot", Properties = {BackgroundTransparency = 0}}}},
	-- The card's border is its background (see Section).
	{Selector = ".EntryCard.Dragging", Priority = 4, Properties = {BackgroundColor3 = "$Accent"}},
	{
		Selector = ".Deps",
		Properties = {Size = UDim2.fromScale(1, 1), ClipsDescendants = true},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 6),
				},
			},
		},
	},
	{
		Selector = ".Deps >.Button",
		Priority = 3,
		Properties = {Size = UDim2.fromOffset(0, 22)},
		Rules = {
			{Selector = ">.Icon", Properties = {Size = UDim2.fromOffset(10, 10)}},
			{Selector = ">.Label", Properties = {TextSize = 12}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)}},
		},
	},
	{
		Selector = ".Dep",
		Properties = {Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 0, BackgroundColor3 = "$Surface"},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, 11)}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 2)}},
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 5),
				},
			},
			{Selector = ">.DepName", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, RichText = true, FontFace = "$Mono", TextSize = 13}},
			{Selector = ">.DepKind", Properties = {Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, TextSize = 12, TextColor3 = "$Muted"}},
		},
	},
	{
		Selector = ".Dep.Missing",
		Priority = 2,
		Rules = {{Selector = "::UIStroke", Properties = {Color = "$Danger"}}, {Selector = ">.DepName", Properties = {TextColor3 = "$Danger"}}},
	},
	{
		Selector = ".AliasInput",
		Properties = {
			Size = UDim2.fromOffset(110, 22),
			BackgroundTransparency = 1,
			BackgroundColor3 = "$Field",
			FontFace = "$Mono",
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = UDim.new(0, 11)}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9)}},
			{Selector = "::UIStroke", Properties = {Color = "$BorderHover", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, Transitions = {Color = "$Fast"}},
		},
	},
	{
		Selector = ".AliasInput.Focused",
		Priority = 2,
		Properties = {BackgroundTransparency = 0},
		Rules = {{Selector = "::UIStroke", Properties = {Color = "$Accent"}}},
	},
	{
		Selector = ".ProblemList",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y},
		Rules = {
			{Selector = "::UIListLayout", Properties = {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4)}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 9), PaddingBottom = UDim.new(0, 9)}},
		},
	},
	{
		Selector = ".Problem",
		Properties = {Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y},
		Rules = {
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
				Selector = ">.ProblemText",
				Properties = {Size = UDim2.fromScale(0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 13, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left},
				Rules = {{Selector = "::UIFlexItem", Properties = {FlexMode = Enum.UIFlexMode.Fill}}},
			},
		},
	},
	{
		Selector = ".Problem >.Button",
		Priority = 3,
		Properties = {Size = UDim2.fromOffset(0, 22)},
		Rules = {
			{Selector = ">.Label", Properties = {TextSize = 12}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)}},
		},
	},
	{Selector = ".Problem.Error", Priority = 2, Rules = {{Selector = ">.ProblemText", Properties = {TextColor3 = "$Danger"}}}},
	{Selector = ".Problem.Caution", Priority = 2, Rules = {{Selector = ">.ProblemText", Properties = {TextColor3 = "$Caution"}}}},
	{
		Selector = ".InsertPreview",
		Properties = {
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			RichText = true,
			FontFace = "$Editor",
			TextSize = 12,
			LineHeight = 1.5,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		},
		Rules = {{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14), PaddingTop = UDim.new(0, 9), PaddingBottom = UDim.new(0, 9)}}},
	},
	{Selector = ".InsertPreview.Placeholder", Priority = 2, Properties = {FontFace = "$Sans", TextSize = 13, LineHeight = 1, TextColor3 = "$Placeholder"}},
} :: {Style.Rule}

const function BuildGrip(): TextButton
	const Dots: {Instance} = {}

	for _ = 1, 6 do
		table.insert(Dots, Builder.Create(Instance.new("Frame"), "GripDot"))
	end

	return Builder.Create(Instance.new("TextButton"), "Grip", Dots)
end

const function BuildChip(Name: string, Kind: string?, Missing: boolean, OnRemove: () -> ()): Frame
	const Label = Builder.Create(Instance.new("TextLabel"), "DepName")
	const Parts = {Label} :: {Instance}

	Label.Text = if Missing then `<s>{Text.Escape(Name)}</s>` else Text.Escape(Name)

	if Kind then
		const KindLabel = Builder.Create(Instance.new("TextLabel"), "DepKind")

		KindLabel.Text = Kind
		table.insert(Parts, KindLabel)
	end

	table.insert(Parts, IconButton.Create("Close", OnRemove, "Small"))

	const Chip = Builder.Create(Instance.new("Frame"), if Missing then "Dep Missing" else "Dep", Parts)

	if Missing then
		Tooltip.Attach(Chip, `{Name} no longer exists`)
	end

	return Chip
end

const function Create(Options: Options): Card
	const Settings = Options.Settings
	const Drafts = Options.Drafts
	const Draft = Options.Draft
	const Imports = Builder.Create(Instance.new("Frame"), "Deps")
	const Aliases = Builder.Create(Instance.new("Frame"), "Deps")
	const ProblemList = Builder.Create(Instance.new("Frame"), "ProblemList")
	const Preview = Builder.Create(Instance.new("TextLabel"), "InsertPreview")
	const Grip = BuildGrip()
	const GapLine = Builder.Create(Instance.new("Frame"), "GapLine")
	const GapToggle = Builder.Create(Instance.new("TextButton"), "GapToggle")
	const Gap = Builder.Create(Instance.new("Frame"), "Gap", {GapLine, GapToggle})
	const GapResize = Motion.Channel(Gap, Motion.Fast)
	const Chips: {Instance} = {}
	const Fixes: {Analysis.Fix} = {}
	-- What the chips, problem lines, preview and gap were last drawn from; Sync redraws a part only when it changed.
	local DrawnChips = ""
	local DrawnProblems = ""
	local DrawnPreview: string? = nil
	local DrawnSpaced: boolean? = nil
	local Holding: thread? = nil
	local Pressed = false
	local Held = false
	local PressY = 0
	local PointerY = 0

	const function SelfKey(): string
		return Names.DefinitionKey(Draft.Name)
	end

	const function ValidateName(Value: string): string
		const Trimmed = Text.Trim(Value)

		for _, Alias in Draft.Aliases do
			if string.lower(Alias) == string.lower(Trimmed) then
				return `{Trimmed} is already an alias of this definition.`
			end
		end

		return Names.Problem(Settings, Value, SelfKey())
	end

	const function OnName(Value: string)
		if Value ~= Draft.Name then
			Options.Renames[Draft.Name] = Draft
			Options.Renames[Value] = nil
			Draft.Name = Value
			Options.Changed()
		end
	end

	-- Aliases share the name rules, and may not repeat the definition's own name or other aliases.
	const function ValidateAlias(Value: string): string
		const Trimmed = Text.Trim(Value)
		const Lower = string.lower(Trimmed)

		if Trimmed == "" then
			return ""
		elseif string.lower(Draft.Name) == Lower then
			return `{Draft.Name} already answers to {Trimmed}.`
		end

		for _, Alias in Draft.Aliases do
			if string.lower(Alias) == Lower then
				return `{Draft.Name} already answers to {Trimmed}.`
			end
		end

		return Names.Problem(Settings, Value, SelfKey())
	end

	const NameInput = ValidatedInput.Create({
		Value = Draft.Name,
		Placeholder = "DefinitionName",
		Tags = "ValueInput Code",
		Validate = ValidateName,
		OnCommit = OnName,
	})

	const function OnAlias(Value: string)
		if Value ~= "" then
			table.insert(Draft.Aliases, Value)
			Options.Changed()
		end
	end

	const AliasInput = ValidatedInput.Create({
		Value = "",
		Placeholder = "Add alias",
		Tags = "AliasInput",
		Validate = ValidateAlias,
		OnCommit = OnAlias,
	})

	const function OnDescription(Value: string)
		if Value ~= Draft.Detail then
			Draft.Detail = Value
			Options.Changed()
		end
	end

	const DescriptionInput = ValidatedInput.Create({
		Value = Draft.Detail,
		Placeholder = "Shown next to the completion",
		Tags = "ValueInput",
		OnCommit = OnDescription,
	})

	-- The expression and type are taken while typing (below), so their commits have nothing left to do.
	const function Ignore(Value: string) end

	-- Expression and type update every card while typing (other definitions may import this one).
	const ExpressionInput = ValidatedInput.Create({Value = Draft.Expression, Placeholder = "Players.LocalPlayer", Tags = "ValueInput Code", OnCommit = Ignore})
	const KindInput = ValidatedInput.Create({Value = Draft.Kind, Placeholder = "None", Tags = "ValueInput Code", OnCommit = Ignore})

	ExpressionInput:GetPropertyChangedSignal("Text"):Connect(function()
		const Value = Text.Trim(ExpressionInput.Text)

		if Value ~= Draft.Expression then
			Draft.Expression = Value
			Options.Typed()
		end
	end)
	KindInput:GetPropertyChangedSignal("Text"):Connect(function()
		const Value = Text.Trim(KindInput.Text)

		if Value ~= Draft.Kind then
			Draft.Kind = Value
			Options.Typed()
		end
	end)

	const ClientCheck = Checkbox.Create("Client", Draft.Client, function(Value: boolean)
		Draft.Client = Value
		Options.Changed()
	end)
	const ServerCheck = Checkbox.Create("Server", Draft.Server, function(Value: boolean)
		Draft.Server = Value
		Options.Changed()
	end)
	const PluginCheck = Checkbox.Create("Plugins", Draft.Plugin, function(Value: boolean)
		Draft.Plugin = Value
		Options.Changed()
	end)

	const function SyncInputs()
		NameInput.Text = Draft.Name
		Builder.SetTag(NameInput, "Invalid", false)
		DescriptionInput.Text = Draft.Detail
		ExpressionInput.Text = Draft.Expression
		KindInput.Text = Draft.Kind
		ClientCheck.Set(Draft.Client)
		ServerCheck.Set(Draft.Server)
		PluginCheck.Set(Draft.Plugin)
	end

	const function OnReset()
		if const Builtin = Draft.Builtin then
			if const Default = SettingsDefinitions.BuiltinDraft(Builtin, Draft.Spaced) then
				if Default.Name ~= Draft.Name then
					Options.Renames[Draft.Name] = Draft
					Options.Renames[Default.Name] = nil
				end

				Draft.Name = Default.Name
				Draft.Identity = Default.Identity
				Draft.Detail = Default.Detail
				Draft.Expression = Default.Expression
				Draft.Kind = Default.Kind
				Draft.Client = Default.Client
				Draft.Server = Default.Server
				Draft.Plugin = Default.Plugin
				Draft.Imports = Default.Imports
				Draft.Aliases = Default.Aliases
				SyncInputs()
				Options.Changed()
			end
		end
	end

	const ResetButton = Button.Create("Reset", "Default", OnReset)
	const Actions = {ResetButton} :: {Instance}

	if Draft.Builtin then
		const BuiltinTag = Builder.Create(Instance.new("TextLabel"), "EntryTag")

		BuiltinTag.Text = "Built-in"
		table.insert(Actions, 1, BuiltinTag)
	else
		table.insert(Actions, DeleteButton.Create(Options.OnDelete))
	end

	const ProblemRow = ValueRow.Create({Label = "Problems", Value = ProblemList, Tags = "Tall"})

	const function OnToggle()
		if Held then
			Held = false
		else
			Options.OnToggle()
		end
	end

	const View = EntryCard.Create({
		Open = Options.Open,
		OnToggle = OnToggle,
		Actions = Actions,
		Rows = {
			ValueRow.Create({Label = "Name", Value = NameInput}).Instance,
			ValueRow.Create({Label = "Aliases", Value = Aliases}).Instance,
			ValueRow.Create({Label = "Description", Value = DescriptionInput}).Instance,
			ValueRow.Create({Label = "Imports", Value = Imports}).Instance,
			ValueRow.Create({Label = "Expression", Value = ExpressionInput}).Instance,
			ValueRow.Create({Label = "Type", Value = KindInput}).Instance,
			ValueRow.Create({
				Label = "Available in",
				Value = Builder.Create(Instance.new("Frame"), "Checks", {ClientCheck.Instance, ServerCheck.Instance, PluginCheck.Instance}),
			}).Instance,
			ProblemRow.Instance,
			ValueRow.Create({Label = "Preview", Value = Preview, Tags = "Tall"}).Instance,
		},
	})
	const Body = Builder.Create(Instance.new("Frame"), "DefinitionBody")
	const Holder = Builder.Create(Instance.new("Frame"), "DefinitionHolder", {Body})
	const Slot = Builder.Create(Instance.new("Frame"), "DefinitionSlot", {Gap, Holder})
	const Wrapper = Collapse.Create(View.Instance, not Options.Entering)
	const Shift = Motion.Channel(Body, Motion.Smooth)

	-- The card goes into the finished slot, so its instances move once.
	Wrapper.Instance.Parent = Body

	const function PickImport(Picked: Picker.Item<Import>)
		table.insert(Draft.Imports, {Kind = Picked.Value.Kind, Name = Picked.Value.Name})

		if Draft.Expression == "" then
			Draft.Expression = Picked.Value.Name
		end

		SyncInputs()
		Options.Changed()
	end

	-- Other definitions and every service; the picker orders them itself.
	const function AddImport()
		const Choices: {Picker.Item<Import>} = {}

		for _, Other in Drafts do
			if Other ~= Draft then
				const Taken = Analysis.Imported(Draft, Other.Name) ~= nil

				table.insert(Choices, {
					Name = Other.Name,
					Detail = if Other.Detail ~= "" then Other.Detail else Other.Expression,
					Tag = if Taken then "Imported" else "Definition",
					Disabled = Taken,
					Value = {Kind = "Definition", Name = Other.Name} :: Import,
				})
			end
		end

		for Service, Info in Dictionary.Services do
			const Taken = Analysis.Imported(Draft, Service) ~= nil

			table.insert(Choices, {
				Name = Service,
				Detail = Info.Detail,
				Tag = if Taken then "Imported" else "Service",
				Disabled = Taken,
				Value = {Kind = "Service", Name = Service} :: Import,
			})
		end

		Picker.Open({
			Title = `Add import to {Draft.Name}`,
			Placeholder = "Search definitions and services...",
			ActionLabel = "Import",
			Items = Choices,
			OnPick = PickImport,
		})
	end

	const AddButton = Button.Create("Add", "Default", AddImport, "Plus")

	-- Chips remove by name: a redraw is skipped while the names read the same, even when the import tables were
	-- replaced (a reset).
	const function RemoveImport(Name: string)
		for Index, Import in Draft.Imports do
			if Import.Name == Name then
				table.remove(Draft.Imports, Index)

				break
			end
		end

		Options.Changed()
	end

	const function RemoveAlias(Alias: string)
		table.remove(Draft.Aliases, table.find(Draft.Aliases, Alias) :: number)
		Options.Changed()
	end

	const function SyncChips()
		const Parts: {string} = {}

		-- A committed alias became a chip; text left in the box after a rejected commit is dropped on the next redraw.
		if not AliasInput:IsFocused() then
			AliasInput.Text = ""
		end

		for _, Import in Draft.Imports do
			table.insert(Parts, `{Import.Kind} {Import.Name} {Import.Kind == "Definition" and not Analysis.Find(Drafts, Import.Name)}`)
		end

		table.insert(Parts, "Aliases")
		table.move(Draft.Aliases, 1, #Draft.Aliases, #Parts + 1, Parts)

		const Drawn = table.concat(Parts, "\n")

		if Drawn == DrawnChips then
			return
		end

		DrawnChips = Drawn

		for _, Chip in Chips do
			Chip:Destroy()
		end

		table.clear(Chips)

		for Index, Import in Draft.Imports do
			const Name = Import.Name
			const Missing = Import.Kind == "Definition" and not Analysis.Find(Drafts, Name)

			const function Remove()
				RemoveImport(Name)
			end

			const Chip = BuildChip(Name, if Import.Kind == "Service" then "service" else "definition", Missing, Remove)

			Chip.LayoutOrder = Index
			Chip.Parent = Imports
			table.insert(Chips, Chip)
		end

		for Index, Alias in Draft.Aliases do
			const function Remove()
				RemoveAlias(Alias)
			end

			const Chip = BuildChip(Alias, nil, false, Remove)

			Chip.LayoutOrder = Index
			Chip.Parent = Aliases
			table.insert(Chips, Chip)
		end

		AddButton.LayoutOrder = #Draft.Imports + 1
		AliasInput.LayoutOrder = #Draft.Aliases + 1
	end

	-- Problem lines are rebuilt only when their text changes; a fix button runs the newest fix at its place in Fixes.
	const function SyncProblems(Result: Analysis.Result)
		const Groups = {{Level = "Error", Problems = Result.Errors}, {Level = "Caution", Problems = Result.Cautions}}
		const Parts: {string} = {}

		table.clear(Fixes)

		for _, Group in Groups do
			table.insert(Parts, Group.Level)

			for _, Problem in Group.Problems do
				const Fix = Problem.Fix

				table.insert(Parts, if Fix then `{Problem.Text}\t{Fix.Label}` else Problem.Text)

				if Fix then
					table.insert(Fixes, Fix)
				end
			end
		end

		const Drawn = table.concat(Parts, "\n")

		if Drawn == DrawnProblems then
			return
		end

		DrawnProblems = Drawn
		ProblemList:ClearAllChildren()

		const Lines: {Instance} = {}
		local FixCount = 0

		for _, Group in Groups do
			for _, Problem in Group.Problems do
				const Label = Builder.Create(Instance.new("TextLabel"), "ProblemText")
				const LineParts = {Label} :: {Instance}

				Label.Text = Problem.Text

				if const Fix = Problem.Fix then
					FixCount += 1

					const FixIndex = FixCount

					const function Run()
						Fixes[FixIndex].Run()
						Options.Fixed()
					end

					table.insert(LineParts, Button.Create(Fix.Label, "Default", Run))
				end

				table.insert(Lines, Builder.Create(Instance.new("Frame"), `Problem {Group.Level}`, LineParts))
			end
		end

		Builder.Create(ProblemList, "", Lines)
	end

	const function PaintPreview()
		if const Source = DrawnPreview then
			Preview.Text = Syntax.Highlight(Source)
			Builder.SetTag(Preview, "Placeholder", false)
		else
			Preview.Text = NoPreview
			Builder.SetTag(Preview, "Placeholder", true)
		end
	end

	const function SyncGap(Instant: boolean)
		const Spaced = Draft.Spaced

		if Spaced == DrawnSpaced then
			return
		end

		const Height = UDim2.new(1, 0, 0, if Spaced then SpacedGapHeight else GapHeight)

		if DrawnSpaced == nil or Instant then
			GapResize:Stop()
			Gap.Size = Height
		else
			GapResize:To({Size = Height})
		end

		DrawnSpaced = Spaced
		Builder.SetTag(Gap, "Spaced", Spaced)
		GapToggle.Text = if Spaced then "Blank line  ×" else "+ Blank line"
		Tooltip.SetText(GapToggle, if Spaced then "Remove the empty line between these definitions" else "Separate these definitions with an empty line")
	end

	const function Sync(Query: string, GapHidden: boolean)
		const Result = Analysis.Analyze(Settings, Drafts, Draft, Options.Renames)
		const HasProblems = #Result.Errors + #Result.Cautions > 0
		const Default = if Draft.Builtin then SettingsDefinitions.BuiltinDraft(Draft.Builtin, Draft.Spaced) else nil
		const Source = if Result.Lines then table.concat(Result.Lines, "\n") else nil

		View.Name.Text = Text.Highlight(Draft.Name, Query)
		View.Detail.Text = Text.Highlight(if Draft.Detail ~= "" then Draft.Detail else Draft.Expression, Query)
		View.Tag.Visible = HasProblems
		View.Tag.Text = if #Result.Errors > 0 then "Error" else "Warning"
		Builder.SetTag(View.Tag, "Error", #Result.Errors > 0)
		Builder.SetTag(View.Tag, "Caution", #Result.Errors == 0)
		ResetButton.Visible = Default ~= nil and not SettingsDefinitions.IsSameDraft(Draft, Default)
		ProblemRow.Instance.Visible = HasProblems
		SyncChips()
		SyncProblems(Result)

		if Source ~= DrawnPreview then
			DrawnPreview = Source
			PaintPreview()
		end

		Gap.Visible = not GapHidden
		Grip.Visible = Query == ""
		SyncGap(false)
	end

	const function SnapGap()
		SyncGap(true)
	end

	const function MeasureGap(): number
		return if Gap.Visible then Gap.AbsoluteSize.Y else 0
	end

	-- Syntax colors are literal RichText colors, so the preview repaints when Studio's editor colors change.
	const StopWatching = Syntax.WatchColors(PaintPreview)

	const function CancelHold()
		Pressed = false

		if const Pending = Holding then
			Holding = nil
			task.cancel(Pending)
		end
	end

	-- Starts the drag of a press still held.
	const function PickUp()
		if Pressed then
			CancelHold()
			Held = Options.OnHold(PointerY)
		end
	end

	-- A press on Target becomes a drag once held, moved or taken outside Target; released before that, it is a click.
	const function WatchHold(Target: GuiObject)
		Target.InputBegan:Connect(function(Input: InputObject)
			if Input.UserInputType == Enum.UserInputType.MouseButton1 then
				CancelHold()
				Held = false
				Pressed = true
				PressY = Input.Position.Y
				PointerY = Input.Position.Y
				Holding = task.delay(HoldSeconds, function()
					Holding = nil
					PickUp()
				end)
			end
		end)
		Target.InputChanged:Connect(function(Input: InputObject)
			if Input.UserInputType == Enum.UserInputType.MouseMovement then
				PointerY = Input.Position.Y

				if math.abs(PointerY - PressY) >= DragDistance then
					PickUp()
				end
			end
		end)
		Target.InputEnded:Connect(function(Input: InputObject)
			if Input.UserInputType == Enum.UserInputType.MouseButton1 then
				CancelHold()
				Options.OnRelease()
			end
		end)
		Target.MouseLeave:Connect(PickUp)
	end

	const function Destroy()
		CancelHold()
		StopWatching()
		GapResize:Destroy()
		Shift:Destroy()
	end

	const function Place(Offset: number)
		Shift:Stop()
		Body.Position = UDim2.fromOffset(0, Offset)
	end

	const function Slide(By: number)
		Place(Body.Position.Y.Offset + By)
		Shift:To({Position = UDim2.new()})
	end

	const function Lift(Lifted: boolean)
		Slot.ZIndex = if Lifted then 2 else 1
		Builder.SetTag(View.Instance, "Dragging", Lifted)
	end

	Tooltip.Attach(ResetButton, "Restore the built-in definition")
	Tooltip.Attach(Grip, "Drag the header to reorder, or hover here and press Up or Down")
	Tooltip.Attach(GapToggle, "")
	Grip.LayoutOrder = 0
	Grip.Parent = View.Header
	AddButton.Parent = Imports
	AliasInput.Parent = Aliases
	Grip.InputBegan:Connect(function(Input: InputObject)
		if Input.KeyCode == Enum.KeyCode.Up or Input.KeyCode == Enum.KeyCode.Down then
			Options.OnStep(if Input.KeyCode == Enum.KeyCode.Up then -1 else 1)
		end
	end)
	WatchHold(Grip)
	WatchHold(View.Header)
	Body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		Holder.Size = UDim2.new(1, 0, 0, Body.AbsoluteSize.Y)
	end)
	Holder.Size = UDim2.fromScale(1, 0)
	GapToggle.Activated:Connect(function()
		Draft.Spaced = not Draft.Spaced
		Options.Changed()
	end)
	Hover.Track(Gap)
	PaintPreview()

	return {
		Instance = Slot,
		Body = Body,
		Wrapper = Wrapper,
		View = View,
		NameInput = NameInput,
		Sync = Sync,
		SnapGap = SnapGap,
		GapHeight = MeasureGap,
		SyncInputs = SyncInputs,
		Place = Place,
		Slide = Slide,
		Lift = Lift,
		Destroy = Destroy,
	}
end

return {
	Create = Create,
	Rules = Rules,
}
