--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
	Purpose:
		Owns one completion request's mutable assembly state.
		Providers use this seam without knowing how items are deduplicated or limited.

	Invariants:
		- Labels are unique within one session.
		- Existing host items are treated as already emitted.
		- Existing host items do not count toward the plugin item limit.
]]

const CompletionContext = require("./Context")
const Constants = require("./Constants")
const CompletionItems = require("./Items")

const DocumentRegistry = require("@Documents/Registry")
const ProjectIndex = require("@Project/Index")
const SettingsStore = require("@Settings/Store")

export type Session = {
	Settings: SettingsStore.Store,
	Project: ProjectIndex.Index,
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	Append: (Session, CompletionItems.Item) -> boolean,
	CanAdd: (Session, string, string?) -> boolean,
	GetItems: (Session) -> {CompletionItems.Item},
	IsFull: (Session) -> boolean,
}

type SessionData = Session & {
	Items: {CompletionItems.Item},
	BlockedLabels: {[string]: boolean},
}

const function CanAdd(self: Session, Label: string, InsertText: string?): boolean
	const Data = self :: SessionData

	return #Data.Items < Constants.ItemLimit
		and not Data.BlockedLabels[Label]
		and (InsertText == nil or InsertText == Label or not Data.BlockedLabels[InsertText])
end

-- Returns whether the item limit was reached.
const function Append(self: Session, Item: CompletionItems.Item): boolean
	const Data = self :: SessionData

	Data.BlockedLabels[Item.label] = true
	Data.Items[#Data.Items + 1] = Item

	return #Data.Items >= Constants.ItemLimit
end

const function GetItems(self: Session): {CompletionItems.Item}
	return (self :: SessionData).Items
end

const function IsFull(self: Session): boolean
	return #(self :: SessionData).Items >= Constants.ItemLimit
end

const function Build(
	Settings: SettingsStore.Store,
	Project: ProjectIndex.Index,
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	ExistingItems: {CompletionContext.ResponseItem}?
): Session
	const Existing: {[string]: boolean} = {}

	if ExistingItems then
		for _, Item in ExistingItems do
			Existing[Item.label] = true

			const Edit = Item.textEdit

			if Edit and Edit.newText ~= "" then
				Existing[Edit.newText] = true
			end
		end
	end

	return {
		Settings = Settings,
		Project = Project,
		Cache = Cache,
		Context = Context,
		Items = {},
		BlockedLabels = Existing,
		Append = Append,
		CanAdd = CanAdd,
		GetItems = GetItems,
		IsFull = IsFull,
	}
end

return Build
