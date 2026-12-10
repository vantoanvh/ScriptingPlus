--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Advanced > Custom definitions: the ordered list of definitions autocomplete offers, built-ins first. Each is a
        collapsible card (see Card) with a blank-line strip above it; dragging (or holding) a card's header picks it up,
        folded to its header, to drag it elsewhere. Blank lines stay where they are when cards move. Create adds a
        custom definition below a blank line and focuses its name. Up or Down over a grip moves that card one place.

    Design Notes:
        The page edits drafts (see Settings/Definitions) and writes the whole list to the settings store after every
        change; the expression and type are saved once typing pauses (and when the page closes). Every edit syncs all
        cards, since problems and previews depend on the other definitions; each card rebuilds only what changed.
        Renames (for the "renamed import" problems) and the drafts live while the page is mounted; which cards are open
        lives as long as the tab.
        While a card is dragged, a transparent shield over the widget follows the mouse, so the drag keeps tracking over
        other controls (and hover is blocked). The release ends the drag wherever it is reported (to the pressed card or
        the shield), and so do leaving the widget and pressing again. The held card is drawn under the pointer and the
        cards it passes slide from where they were. Card heights, each place's blank-line strip and the spacing between
        cards are measured when the drag starts, the held card's as it will be folded, and the list's layout is worked
        out from them, since layout positions settle only after a frame.
        A blank line is stored as the Spaced of the definition below it; when cards change places each place keeps its
        Spaced, so the blank lines stay put.
        Reordering is off while searching, as the hidden cards' places would be ambiguous.
]]

const Analysis = require("@self/Analysis")
const Builder = require("@Interface/Builder")
const Card = require("@self/Card")
const EntryList = require("@Interface/EntryList")
const Hover = require("@Interface/Hover")
const Names = require("@Settings/Names")
const Overlay = require("@Interface/Controls/Overlay")
const Page = require("@Interface/Page")
const SettingsDefinitions = require("@Settings/Definitions")
const Style = require("@Interface/Style")
const Text = require("@Interface/Text")

type Draft = SettingsDefinitions.Draft

-- The list's layout as measured: each card's height, each place's blank-line strip, the space between cards and the
-- first card's top within the stack.
type Measures = {
	Heights: {[Draft]: number},
	Gaps: {number},
	Spacing: number,
	Start: number,
}

type Drag = {
	Draft: Draft,
	Shield: TextButton,
	Unblock: () -> (),
	-- Pointer height below the top of the held card.
	Grab: number,
	Measures: Measures,
}

const NoItems = "No definitions yet. Use Create to add one."

const Rules = {
	{Selector = ".DragShield", Properties = {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 100}},
	-- Each card's gap (8px, or 34px with a blank line) is the only space between cards.
	{Selector = ".Stack.DefinitionList", Priority = 2, Rules = {{Selector = "::UIListLayout", Properties = {Padding = UDim.new()}}}},
} :: {Style.Rule}

table.move(Card.Rules, 1, #Card.Rules, #Rules + 1, Rules)

const function Create(): Page.Page
	const Open: {[string]: boolean} = {}

	const function Mount(Host: GuiObject, Context: Page.Context): Page.Controller
		const Settings = Context.Settings
		const Drafts = SettingsDefinitions.ToDrafts(Settings.Definitions.List)
		const Renames: Analysis.Renames = {}
		const Cards: {[Draft]: Card.Card} = {}
		const OpenDrafts: {[Draft]: boolean} = {}
		local Query = ""
		local Dragging: Drag? = nil

		const function Save()
			Settings:SetDefinitions(SettingsDefinitions.FromDrafts(Drafts))
		end

		const List = EntryList({Host = Host, Context = Context, NoItems = NoItems, Icon = "CustomDefinitions", Save = Save})

		Builder.SetTag(List.Stack, "DefinitionList", true)

		const function Update()
			local Shown = 0
			local Custom = 0

			for Index, Draft in Drafts do
				const View = Cards[Draft]
				const Visible = Text.Matches(`{Draft.Name} {table.concat(Draft.Aliases, " ")} {Draft.Detail} {Draft.Expression}`, Query)

				View.Instance.LayoutOrder = Index
				View.Instance.Visible = Visible
				View.Sync(Query, Index == 1 or Query ~= "")
				Shown += if Visible then 1 else 0
				Custom += if Draft.Builtin then 0 else 1
			end

			List.Summarize(Shown, #Drafts, Custom, Query)
		end

		const function Changed()
			List.Save()
			Update()
		end

		const function Typed()
			List.SaveLater()
			Update()
		end

		-- A fix may rewrite other drafts' expressions too.
		const function Fixed()
			for _, Draft in Drafts do
				Cards[Draft].SyncInputs()
			end

			List.Save()
			Update()
		end

		const function MeasureList(): Measures
			const Heights: {[Draft]: number} = {}
			const Gaps: {number} = {}
			const First = Cards[Drafts[1]].Instance
			const Second = if Drafts[2] then Cards[Drafts[2]].Instance else nil

			for Index, Draft in Drafts do
				const View = Cards[Draft]

				Gaps[Index] = View.GapHeight()
				Heights[Draft] = View.Body.AbsoluteSize.Y
			end

			return {
				Heights = Heights,
				Gaps = Gaps,
				Spacing = if Second then Second.AbsolutePosition.Y - First.AbsolutePosition.Y - First.AbsoluteSize.Y else 0,
				Start = First.AbsolutePosition.Y - List.Stack.AbsolutePosition.Y,
			}
		end

		-- Each card's top within the stack (below its place's blank-line strip), in the current order.
		const function Layout(Measured: Measures): {[Draft]: number}
			const Tops: {[Draft]: number} = {}
			local Top = Measured.Start

			for Index, Draft in Drafts do
				Top += Measured.Gaps[Index]
				Tops[Draft] = Top
				Top += Measured.Heights[Draft] + Measured.Spacing
			end

			return Tops
		end

		-- Moves Draft to place Target; each place keeps its blank line, and the cards that moved (but Held, which is
		-- drawn elsewhere) slide from where they were. Returns the new layout.
		const function MoveTo(Measured: Measures, Draft: Draft, Target: number, Held: Draft?): {[Draft]: number}
			const Before = Layout(Measured)
			const Spaced: {boolean} = {}

			for Index, Other in Drafts do
				Spaced[Index] = Other.Spaced
			end

			table.remove(Drafts, table.find(Drafts, Draft) :: number)
			table.insert(Drafts, Target, Draft)

			for Index, Other in Drafts do
				Other.Spaced = Spaced[Index]
				Cards[Other].SnapGap()
			end

			Update()

			const After = Layout(Measured)

			for _, Other in Drafts do
				if Other ~= Held and Before[Other] ~= After[Other] then
					Cards[Other].Slide(Before[Other] - After[Other])
				end
			end

			return After
		end

		-- Moves the held card to where its middle is among the others, then draws it under the pointer (at height Y).
		const function DragTo(Active: Drag, Y: number)
			const Draft = Active.Draft
			const Heights = Active.Measures.Heights
			const Height = Heights[Draft]
			const Top = Y - Active.Grab - List.Stack.AbsolutePosition.Y
			local Tops = Layout(Active.Measures)
			local Target = 1

			for _, Other in Drafts do
				if Other ~= Draft and Top + Height / 2 > Tops[Other] + Heights[Other] / 2 then
					Target += 1
				end
			end

			if Target ~= table.find(Drafts, Draft) then
				Tops = MoveTo(Active.Measures, Draft, Target, Draft)
			end

			Cards[Draft].Place(Top - Tops[Draft])
		end

		const function EndDrag()
			if const Active = Dragging then
				const View = Cards[Active.Draft]

				Dragging = nil
				Active.Shield:Destroy()
				Active.Unblock()
				View.Lift(false)
				View.View.SetOpen(OpenDrafts[Active.Draft])
				View.Slide(0)
				List.Save()
			end
		end

		-- Picks the card up, folded to its header; returns whether the drag started.
		const function StartDrag(Draft: Draft, Y: number): boolean
			if Dragging or Query ~= "" then
				return false
			end

			const Held = Cards[Draft]
			const Measured = MeasureList()
			const Shield = Builder.Create(Instance.new("TextButton"), "DragShield")
			const Active = {
				Draft = Draft,
				Shield = Shield,
				Unblock = Hover.Block(),
				Grab = Y - Held.Body.AbsolutePosition.Y,
				Measures = Measured,
			}

			Measured.Heights[Draft] -= Held.View.Body.AbsoluteSize.Y

			Shield.InputChanged:Connect(function(Input: InputObject)
				if Input.UserInputType == Enum.UserInputType.MouseMovement then
					DragTo(Active, Input.Position.Y)
				end
			end)
			Shield.InputEnded:Connect(function(Input: InputObject)
				if Input.UserInputType == Enum.UserInputType.MouseButton1 then
					EndDrag()
				end
			end)
			Shield.InputBegan:Connect(function(Input: InputObject)
				if Input.UserInputType == Enum.UserInputType.MouseButton1 then
					EndDrag()
				end
			end)
			Shield.MouseLeave:Connect(EndDrag)
			Held.Lift(true)
			Held.View.SetOpen(false)
			Shield.Parent = Overlay.GetLayer()
			Dragging = Active

			return true
		end

		-- Swaps Draft with its neighbour Step places away; each slides from where it was.
		const function StepBy(Draft: Draft, Step: number)
			const Current = table.find(Drafts, Draft) :: number

			if Dragging or Query ~= "" or not Drafts[Current + Step] then
				return
			end

			MoveTo(MeasureList(), Draft, Current + Step, nil)
			List.Save()
		end

		-- Entering cards start collapsed to nothing, to slide in.
		const function BuildCard(Draft: Draft, IsOpen: boolean, Entering: boolean): Card.Card
			const function OnToggle()
				OpenDrafts[Draft] = not OpenDrafts[Draft]
				Cards[Draft].View.SetOpen(OpenDrafts[Draft])
			end

			const function OnDelete()
				const View = Cards[Draft]

				Cards[Draft] = nil
				OpenDrafts[Draft] = nil
				List.Delete(Drafts, Draft, View.Wrapper, function()
					View.Destroy()
					View.Instance:Destroy()
				end)
				Update()
			end

			const function OnHold(Y: number): boolean
				return StartDrag(Draft, Y)
			end

			const function OnStep(Step: number)
				StepBy(Draft, Step)
			end

			const View = Card.Create({
				Settings = Settings,
				Drafts = Drafts,
				Renames = Renames,
				Draft = Draft,
				Open = IsOpen,
				Entering = Entering,
				OnToggle = OnToggle,
				Changed = Changed,
				Typed = Typed,
				Fixed = Fixed,
				OnDelete = OnDelete,
				OnHold = OnHold,
				OnRelease = EndDrag,
				OnStep = OnStep,
			})

			OpenDrafts[Draft] = IsOpen
			Cards[Draft] = View
			View.Instance.Parent = List.Stack

			return View
		end

		const function CreateItem()
			const Draft = {
				Name = Names.Unique(Settings, "Definition"),
				Detail = "",
				Expression = "",
				Kind = "",
				Client = true,
				Server = true,
				Plugin = true,
				Imports = {},
				Aliases = {},
				Builtin = nil,
				Identity = nil,
				Spaced = true,
			} :: Draft

			table.insert(Drafts, Draft)
			List.Save()

			const View = BuildCard(Draft, true, true)

			Update()
			List.Enter(View.Wrapper, View.View.Instance, View.NameInput)
		end

		const function Filter(Next: string)
			Query = Next
			Update()
		end

		const function Destroy()
			EndDrag()
			List.Flush()
			table.clear(Open)

			for Draft, IsOpen in OpenDrafts do
				Open[Draft.Name] = IsOpen or nil
			end

			for _, View in Cards do
				View.Destroy()
			end
		end

		for _, Draft in Drafts do
			BuildCard(Draft, Open[Draft.Name] == true, false)
		end

		Update()

		return {Filter = Filter, Create = CreateItem, Destroy = Destroy}
	end

	return {HasCreate = true, Mount = Mount}
end

return {
	Create = Create,
	Rules = Rules,
}
