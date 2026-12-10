--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        The contract between the shell and its pages: the sidebar groups and tabs, what a page mounts, and the shell
        services a page may use (search count, toolbar actions, the Create button, sidebar badges, settings).
]]

const SettingsStore = require("@Settings/Store")

export type Context = {
	Settings: SettingsStore.Store,
	-- Text at the right edge of the search bar, such as "3/12".
	SetCount: (Text: string) -> (),
	-- Replaces the page's toolbar controls between the search bar and Create.
	SetActions: (Actions: {Instance}) -> (),
	-- Disables Create once Used reaches the entry limit and explains why on hover.
	SetCreateUsage: (Used: number) -> (),
	RefreshBadges: () -> (),
}

export type Controller = {
	-- Filters the page by the search text; a page without it shows no search bar.
	Filter: ((Query: string) -> ())?,
	Create: (() -> ())?,
	Destroy: (() -> ())?,
}

export type Page = {
	HasCreate: boolean,
	Mount: (Host: GuiObject, Context: Context) -> Controller,
}

export type Tab = {
	Id: string,
	Name: string,
	Tip: string,
	SearchLabel: string?,
	Page: Page,
	Badge: (() -> string)?,
}

export type Group = {
	Caption: string,
	Tabs: {Tab},
}

return nil
