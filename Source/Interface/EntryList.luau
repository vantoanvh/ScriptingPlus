--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The body shared by the list pages (quick-access, custom services, snippets, custom definitions): a scrolling
        stack of entries above an empty state, the shell bookkeeping after each change (search count, Create usage,
        sidebar badges), entries sliding in when created and out when removed, and saving after typing pauses.

    Design Notes:
        Each entry sits in its own Collapse (made by the page), which Enter opens and Delete closes before destroying.
        SaveLater coalesces saves while typing; Save, and Flush when the page closes, write any pending change at once.
]]

const Builder = require("@Interface/Builder")
const Collapse = require("@Interface/Controls/Collapse")
const Empty = require("@Interface/Controls/Empty")
const Motion = require("@Interface/Motion")
const Page = require("@Interface/Page")
const Scroll = require("@Interface/Controls/Scroll")

export type Options = {
	Host: GuiObject,
	Context: Page.Context,
	-- Shown when the list is empty and nothing is searched.
	NoItems: string,
	Icon: string,
	-- Writes the page's list to the settings store.
	Save: () -> (),
}

export type EntryList = {
	Area: ScrollingFrame,
	Stack: Frame,
	-- Empty state, search count ("Shown/Total"), Create usage and badges.
	Summarize: (Shown: number, Total: number, Used: number, Query: string) -> (),
	-- Slides a new entry open, scrolls to Target and selects Input's text for typing.
	Enter: (Wrapper: Collapse.Collapse, Target: GuiObject, Input: TextBox?) -> (),
	-- Takes Item out of Items and saves; its entry slides closed, then is destroyed and Gone runs.
	Delete: <T>(Items: {T}, Item: T, Wrapper: Collapse.Collapse, Gone: (() -> ())?) -> (),
	Save: () -> (),
	-- Saves once typing has paused.
	SaveLater: () -> (),
	-- Saves a pending SaveLater now; for when the page closes.
	Flush: () -> (),
}

const SaveDelay = 0.5

const function Create(Options: Options): EntryList
	const Context = Options.Context
	const Stack = Builder.Create(Instance.new("Frame"), "Stack")
	const Nothing = Empty.Create(Options.NoItems, Options.Icon)
	const Scrolling = Scroll.Create({Stack, Nothing.Instance})
	const Area = Scrolling.Area
	local SaveStamp = 0
	local SavePending = false

	const function Summarize(Shown: number, Total: number, Used: number, Query: string)
		Nothing.Instance.Visible = Shown == 0
		Nothing.Label.Text = if Query == "" then Options.NoItems else Empty.NoMatch
		Context.SetCount(`{Shown}/{Total}`)
		Context.SetCreateUsage(Used)
		Context.RefreshBadges()
	end

	const function Enter(Wrapper: Collapse.Collapse, Target: GuiObject, Input: TextBox?)
		task.defer(function()
			Wrapper.SetOpen(true)
			Scroll.Reveal(Area, Target)

			if Input then
				Input:CaptureFocus()
				Input.SelectionStart = 1
				Input.CursorPosition = #Input.Text + 1
			end
		end)
	end

	const function Save()
		SavePending = false
		Options.Save()
	end

	const function Delete<T>(Items: {T}, Item: T, Wrapper: Collapse.Collapse, Gone: (() -> ())?)
		table.remove(Items, table.find(Items, Item) :: number)
		Save()
		Wrapper.SetOpen(false)
		task.delay(Motion.Smooth.Time, function()
			Wrapper.Instance:Destroy()

			if Gone then
				Gone()
			end
		end)
	end

	const function SaveLater()
		SaveStamp += 1
		SavePending = true

		const Stamp = SaveStamp

		task.delay(SaveDelay, function()
			if SavePending and Stamp == SaveStamp then
				Save()
			end
		end)
	end

	const function Flush()
		if SavePending then
			Save()
		end
	end

	Nothing.Instance.LayoutOrder = 2
	Builder.Create(Options.Host, "", {Scrolling.Instance})

	return {
		Area = Area,
		Stack = Stack,
		Summarize = Summarize,
		Enter = Enter,
		Delete = Delete,
		Save = Save,
		SaveLater = SaveLater,
		Flush = Flush,
	}
end

return Create
