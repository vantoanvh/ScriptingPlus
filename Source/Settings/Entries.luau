--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Normalizes the persisted list settings (quick access, snippets, custom services) into typed entries and
        writes them back. Drops malformed or duplicate records and decides which services are locked from autocomplete.
]]

const Dictionary = require("@Shared/Dictionary")
const NamePolicy = require("@Shared/NamePolicy")
const Schema = require("./Schema")

-- Services plugins cannot index. Some (CorePackages, RobloxPluginGuiService) are not in the dictionary, so they
-- never become custom services, but they exist in a live game and must stay out of project roots.
const LockedServices = {
	CoreGui = true,
	CorePackages = true,
	PluginGuiService = true,
	RobloxPluginGuiService = true,
}

const StandardInstanceServices = {
	ReplicatedStorage = true,
	ServerStorage = true,
}

const PluginDebugServiceName = "PluginDebugService"

-- Default quick-access functions that take no arguments, so the cursor does not land inside their parentheses.
const NoArgumentFunctions = {
	["os.clock"] = true,
}

export type QuickAccessEntry = {
	Expression: string,
	SearchKey: string,
	Parameters: boolean,
}

export type SnippetEntry = {
	Name: string,
	SearchKey: string,
	Description: string,
	Source: string,
	ShowsOnClient: boolean,
	ShowsOnServer: boolean,
	ShowsOnPlugin: boolean,
}

export type CustomServiceEntry = {
	Service: string,
	ServiceKey: string,
	Alias: string,
	AliasKey: string,
	ShowsOnClient: boolean,
	ShowsOnServer: boolean,
	ShowsOnPlugin: boolean,
	InstanceAutocomplete: boolean,
	ModuleAutocomplete: boolean,
}

type Record = {[string]: Schema.Variant}

const function Trim(Text: string): string
	return string.match(Text, "^%s*(.-)%s*$") or ""
end

-- Services that need plugin or command-line permissions, so scripts other than plugins cannot use them.
const function IsPluginOnly(ServiceName: string): boolean
	const Info = Dictionary.Services[ServiceName]

	if not Info or not Info.Tags then
		return false
	end

	for _, Tag in Info.Tags do
		if Tag == Enum.CompletionItemTag.PluginPermissions or Tag == Enum.CompletionItemTag.CommandLinePermissions then
			return true
		end
	end

	return false
end

-- Two or more identifiers joined by single dots (`os.clock`).
const function IsDottedIdentifier(Text: string): boolean
	if string.find(Text, "..", 1, true) or string.byte(Text, 1) == 46 or string.byte(Text, #Text) == 46 then
		return false
	end

	local SegmentCount = 0

	for Segment in string.gmatch(Text, "[^%.]+") do
		if not NamePolicy.IsIdentifier(Segment) then
			return false
		end

		SegmentCount += 1
	end

	return SegmentCount >= 2
end

const function IsExpressionBefore(Left: QuickAccessEntry, Right: QuickAccessEntry): boolean
	return Left.Expression < Right.Expression
end

const function ReadRecords(Value: Schema.Variant): {Record}
	const Records: {Record} = {}

	if type(Value) == "table" then
		for _, Raw in Value do
			if type(Raw) == "table" then
				Records[#Records + 1] = Raw
			end
		end
	end

	return Records
end

const function ReadText(Fields: Record, Field: string): string?
	const Value = Fields[Field]

	return if type(Value) == "string" then Trim(Value) else nil
end

const function IsAutocompleteLocked(ServiceName: string): boolean
	return ServiceName ~= PluginDebugServiceName and (LockedServices[ServiceName] == true or IsPluginOnly(ServiceName))
end

const function ReadQuickAccess(Value: Schema.Variant): {QuickAccessEntry}
	const Entries: {QuickAccessEntry} = {}

	if type(Value) ~= "table" then
		for _, Expression in Dictionary.Snippets do
			if IsDottedIdentifier(Expression) then
				Entries[#Entries + 1] = {
					Expression = Expression,
					SearchKey = string.lower(Expression),
					Parameters = not NoArgumentFunctions[Expression],
				}
			end
		end

		table.sort(Entries, IsExpressionBefore)

		return Entries
	end

	const Seen: {[string]: boolean} = {}

	for _, Item in ReadRecords(Value) do
		const Expression = ReadText(Item, "Expression")

		if not Expression or not IsDottedIdentifier(Expression) then
			continue
		end

		const Key = string.lower(Expression)

		if Seen[Key] then
			continue
		end

		Seen[Key] = true
		Entries[#Entries + 1] = {
			Expression = Expression,
			SearchKey = Key,
			Parameters = Item.Parameters == true,
		}
	end

	return Entries
end

const function ReadSnippets(Value: Schema.Variant): {SnippetEntry}
	const Entries: {SnippetEntry} = {}
	const Seen: {[string]: boolean} = {}

	for _, Item in ReadRecords(Value) do
		const Name = ReadText(Item, "Name")

		if not Name or not NamePolicy.IsIdentifier(Name) then
			continue
		end

		const Key = string.lower(Name)

		if Seen[Key] then
			continue
		end

		Seen[Key] = true
		Entries[#Entries + 1] = {
			Name = Name,
			SearchKey = Key,
			Description = if type(Item.Description) == "string" then Item.Description else "",
			Source = if type(Item.Source) == "string" then Item.Source else "",
			ShowsOnClient = Item.ShowsOnClient ~= false,
			ShowsOnServer = Item.ShowsOnServer ~= false,
			ShowsOnPlugin = Item.ShowsOnPlugin ~= false,
		}
	end

	return Entries
end

const function ReadCustomServices(Value: Schema.Variant): {CustomServiceEntry}
	const Entries: {CustomServiceEntry} = {}
	const SeenServices: {[string]: boolean} = {}
	const SeenAliases: {[string]: boolean} = {}

	for _, Item in ReadRecords(Value) do
		const Service = ReadText(Item, "Service")
		const Alias = ReadText(Item, "Alias")

		if not Service or not Alias or not NamePolicy.IsIdentifier(Service) or not NamePolicy.IsIdentifier(Alias) or not Dictionary.Services[Service] then
			continue
		end

		const ServiceKey = string.lower(Service)
		const AliasKey = string.lower(Alias)

		if SeenServices[ServiceKey] or SeenAliases[AliasKey] then
			continue
		end

		SeenServices[ServiceKey] = true
		SeenAliases[AliasKey] = true

		const PluginDefault = IsPluginOnly(Service)
		const Locked = IsAutocompleteLocked(Service)
		const InstanceSetting = Item.InstanceAutocomplete

		Entries[#Entries + 1] = {
			Service = Service,
			ServiceKey = ServiceKey,
			Alias = Alias,
			AliasKey = AliasKey,
			ShowsOnClient = if PluginDefault then Item.ShowsOnClient == true else Item.ShowsOnClient ~= false,
			ShowsOnServer = if PluginDefault then Item.ShowsOnServer == true else Item.ShowsOnServer ~= false,
			ShowsOnPlugin = Item.ShowsOnPlugin ~= false,
			InstanceAutocomplete = if Locked
				then false
				elseif InstanceSetting == nil
				then StandardInstanceServices[Service] == true or Service == PluginDebugServiceName
				else InstanceSetting == true,
			ModuleAutocomplete = if Locked then false else Item.ModuleAutocomplete ~= false,
		}
	end

	return Entries
end

-- A newly added custom service under Alias: plugin-only services stay out of client and server scripts, and locked
-- ones out of autocomplete.
const function NewCustomService(Service: string, Alias: string, Client: boolean, Server: boolean): CustomServiceEntry
	const PluginOnly = IsPluginOnly(Service)
	const Locked = IsAutocompleteLocked(Service)

	return {
		Service = Service,
		ServiceKey = string.lower(Service),
		Alias = Alias,
		AliasKey = string.lower(Alias),
		ShowsOnClient = Client and not PluginOnly,
		ShowsOnServer = Server and not PluginOnly,
		ShowsOnPlugin = true,
		InstanceAutocomplete = not Locked and (StandardInstanceServices[Service] == true or Service == PluginDebugServiceName),
		ModuleAutocomplete = not Locked,
	}
end

const function WriteQuickAccess(Entries: {QuickAccessEntry}): {Schema.Variant}
	const Records: {Schema.Variant} = {}

	for _, Entry in Entries do
		table.insert(Records, {Expression = Entry.Expression, Parameters = Entry.Parameters} :: Record)
	end

	return Records
end

const function WriteSnippets(Entries: {SnippetEntry}): {Schema.Variant}
	const Records: {Schema.Variant} = {}

	for _, Entry in Entries do
		table.insert(Records, {
			Name = Entry.Name,
			Description = Entry.Description,
			Source = Entry.Source,
			ShowsOnClient = Entry.ShowsOnClient,
			ShowsOnServer = Entry.ShowsOnServer,
			ShowsOnPlugin = Entry.ShowsOnPlugin,
		} :: Record)
	end

	return Records
end

const function WriteCustomServices(Entries: {CustomServiceEntry}): {Schema.Variant}
	const Records: {Schema.Variant} = {}

	for _, Entry in Entries do
		table.insert(Records, {
			Service = Entry.Service,
			Alias = Entry.Alias,
			ShowsOnClient = Entry.ShowsOnClient,
			ShowsOnServer = Entry.ShowsOnServer,
			ShowsOnPlugin = Entry.ShowsOnPlugin,
			InstanceAutocomplete = Entry.InstanceAutocomplete,
			ModuleAutocomplete = Entry.ModuleAutocomplete,
		} :: Record)
	end

	return Records
end

return {
	IsAutocompleteLocked = IsAutocompleteLocked,
	IsPluginOnly = IsPluginOnly,
	NewCustomService = NewCustomService,
	ReadCustomServices = ReadCustomServices,
	ReadQuickAccess = ReadQuickAccess,
	ReadSnippets = ReadSnippets,
	WriteCustomServices = WriteCustomServices,
	WriteQuickAccess = WriteQuickAccess,
	WriteSnippets = WriteSnippets,
}
