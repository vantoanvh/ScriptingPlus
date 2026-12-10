--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns normalized setting values and lists (quick access, custom services, snippets, definitions) and their
        change notifications.
        Does not persist through Roblox APIs; the plugin runtime supplies persistence.

    Owned State:
        Owns the normalized values, the lists with their saved form, and active change connections.

    Side Effects:
        Emits invalidation tags after accepted setting and list changes.

    Design Notes:
        Lists are read through the store's fields and replaced whole through their setters, which normalize them
        the same way a load does. A list that was never saved or set stays out of Export, so its defaults keep
        following the plugin's built-in ones; Reset returns every list to that state.
        Export returns a copy for persistence so callers cannot bypass the setters and their invalidation
        notifications by mutating the normalized values directly.
]]

const Definitions = require("./Definitions")
const Entries = require("./Entries")
const Migration = require("./Migration")
const Schema = require("./Schema")
const SettingsInvalidation = require("./Invalidation")

export type ChangedCallback = (Key: string, Invalidation: SettingsInvalidation.Result) -> ()

export type Connection = {
	Disconnect: (Connection) -> (),
}

export type Store = {
	CustomServices: {Entries.CustomServiceEntry},
	QuickAccess: {Entries.QuickAccessEntry},
	Snippets: {Entries.SnippetEntry},
	Definitions: Definitions.Catalog,
	Get: (Store, string) -> Schema.Value,
	Set: (Store, string, Schema.Value) -> SettingsInvalidation.Result,
	SetCustomServices: (Store, {Entries.CustomServiceEntry}) -> (),
	SetQuickAccess: (Store, {Entries.QuickAccessEntry}) -> (),
	SetSnippets: (Store, {Entries.SnippetEntry}) -> (),
	SetDefinitions: (Store, {Definitions.Definition}) -> (),
	GetVersion: (Store) -> number,
	Export: (Store) -> Migration.RawSettings,
	-- Every setting to its default and every list to the built-in defaults, notifying each change.
	Reset: (Store) -> (),
	OnChanged: (Store, ChangedCallback) -> Connection,
}

type StoreData = Store & {
	Values: {[string]: Schema.Value},
	-- Saved form of each list that was loaded or set.
	Lists: {[Schema.ListKey]: Schema.Variant},
	Version: number,
	Changed: {ChangedCallback},
}

type ConnectionData = Connection & {
	Changed: {ChangedCallback}?,
	Callback: ChangedCallback,
}

const function Disconnect(self: Connection)
	const Data = self :: ConnectionData

	if const Changed = Data.Changed then
		const Index = table.find(Changed, Data.Callback)

		if Index then
			table.remove(Changed, Index)
		end

		Data.Changed = nil
	end
end

const function Notify(Data: StoreData, Key: string, Invalidation: SettingsInvalidation.Result)
	Data.Version += 1

	for _, Callback in table.clone(Data.Changed) do
		Callback(Key, Invalidation)
	end
end

const function Get(self: Store, Key: string): Schema.Value
	return (self :: StoreData).Values[Key]
end

const function GetVersion(self: Store): number
	return (self :: StoreData).Version
end

const function Export(self: Store): Migration.RawSettings
	const Data = self :: StoreData
	const Exported = Migration.Serialize(Data.Values)

	for Key, Value in Data.Lists do
		Exported[Key] = Value
	end

	return Exported
end

const function Set(self: Store, Key: string, Value: Schema.Value): SettingsInvalidation.Result
	const Data = self :: StoreData
	const Entry = Schema.Get(Key)

	if not Entry then
		return SettingsInvalidation.Empty
	end

	const NormalizedValue = Migration.Normalize(Entry, Value)

	if Data.Values[Key] == NormalizedValue then
		return SettingsInvalidation.Empty
	end

	const Invalidation = SettingsInvalidation.FromSettingKey(Key)

	Data.Values[Key] = NormalizedValue
	Notify(Data, Key, Invalidation)

	return Invalidation
end

-- Reads a list from its saved form (or its defaults) into the store's field. Only that field is replaced, so
-- consumers holding the other lists keep them.
const function ReadList(Data: StoreData, Key: Schema.ListKey)
	const Saved = Data.Lists[Key]

	if Key == "QuickAccess" then
		Data.QuickAccess = Entries.ReadQuickAccess(Saved)
	elseif Key == "CustomServices" then
		Data.CustomServices = Entries.ReadCustomServices(Saved)
	elseif Key == "Snippets" then
		Data.Snippets = Entries.ReadSnippets(Saved)
	else
		Data.Definitions = Definitions.Index(Definitions.Read(Saved))
	end
end

const function SetList(Data: StoreData, Key: Schema.ListKey, Saved: Schema.Variant)
	Data.Lists[Key] = Saved
	ReadList(Data, Key)
	Notify(Data, Key, SettingsInvalidation.FromListKey(Key))
end

const function SetQuickAccess(self: Store, List: {Entries.QuickAccessEntry})
	SetList(self :: StoreData, "QuickAccess", Entries.WriteQuickAccess(List))
end

const function SetCustomServices(self: Store, List: {Entries.CustomServiceEntry})
	SetList(self :: StoreData, "CustomServices", Entries.WriteCustomServices(List))
end

const function SetSnippets(self: Store, List: {Entries.SnippetEntry})
	SetList(self :: StoreData, "Snippets", Entries.WriteSnippets(List))
end

const function SetDefinitions(self: Store, List: {Definitions.Definition})
	SetList(self :: StoreData, "Definitions", Definitions.Write(List))
end

const function OnChanged(self: Store, Callback: ChangedCallback): Connection
	const Data = self :: StoreData

	Data.Changed[#Data.Changed + 1] = Callback

	return {
		Changed = Data.Changed,
		Callback = Callback,
		Disconnect = Disconnect,
	}
end

const function Reset(self: Store)
	const Data = self :: StoreData

	for _, Entry in Schema.Entries do
		Set(self, Entry.Key, Entry.Default)
	end

	for _, Key in Schema.ListKeys do
		if Data.Lists[Key] ~= nil then
			Data.Lists[Key] = nil
			ReadList(Data, Key)
			Notify(Data, Key, SettingsInvalidation.FromListKey(Key))
		end
	end
end

const function Build(RawSettings: Migration.RawSettings?): Store
	const Raw = RawSettings or {}
	const Data = {
		Values = Migration.Migrate(Raw),
		Lists = {},
		Version = 0,
		Changed = {},
		Get = Get,
		Set = Set,
		SetCustomServices = SetCustomServices,
		SetQuickAccess = SetQuickAccess,
		SetSnippets = SetSnippets,
		SetDefinitions = SetDefinitions,
		GetVersion = GetVersion,
		Export = Export,
		Reset = Reset,
		OnChanged = OnChanged,
	} :: StoreData

	for _, Key in Schema.ListKeys do
		if type(Raw[Key]) == "table" then
			Data.Lists[Key] = Raw[Key]
		end

		ReadList(Data, Key)
	end

	return Data
end

return Build
