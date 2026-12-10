--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Offers Roblox services and user-defined services as completions that import the service.
        Does not scan the project; service names come from the dictionary and settings.

    Owned State:
        Service records and their import aliases are precomputed once per case mode, then sorted per sort order.
]]

const EditPlan = require("@Completion/EditPlan")
const ImportPlan = require("@Completion/ImportPlan")
const ImportSource = require("@Completion/ImportSource")
const CompletionItems = require("@Completion/Items")
const CompletionSession = require("@Completion/Session")

const DocumentRegistry = require("@Documents/Registry")
const Entries = require("@Settings/Entries")
const SettingsSnapshot = require("@Settings/Snapshot")
const Dictionary = require("@Shared/Dictionary")
const NamePolicy = require("@Shared/NamePolicy")
const MatchesQuery = require("@Shared/Search")
const ScriptContext = require("@Shared/ScriptContext")

type ServiceRecord = {
	ServiceName: string,
	SearchKey: string,
	Tags: {Enum.CompletionItemTag}?,
	LocalNames: {[string]: string},
	LocalKeys: {[string]: string},
}

const DefaultDetail = "Roblox service."

const CaseModes = {"Automatic", "Pascal", "Camel", "Snake"}

const Records: {ServiceRecord} = {}

for Name, Info in Dictionary.Services do
	const LocalNames: {[string]: string} = {}
	const LocalKeys: {[string]: string} = {}

	for _, Mode in CaseModes do
		-- The Workspace service may take the `workspace` global's name: both stand for the same instance.
		const LocalName = if Name == "Workspace" and (Mode == "Camel" or Mode == "Snake")
			then "workspace"
			else NamePolicy.ToImportAlias(Name, Mode) or Name

		LocalNames[Mode] = LocalName
		LocalKeys[Mode] = string.lower(LocalName)
	end

	Records[#Records + 1] = {
		ServiceName = Name,
		SearchKey = string.lower(Name),
		Tags = Info.Tags,
		LocalNames = LocalNames,
		LocalKeys = LocalKeys,
	}
end

table.sort(Records, function(Left: ServiceRecord, Right: ServiceRecord): boolean
	return Left.ServiceName < Right.ServiceName
end)

-- Direction orders names by length, shortest first when positive.
const function SortByLength(Direction: number): {ServiceRecord}
	const Sorted = table.clone(Records)

	table.sort(Sorted, function(Left: ServiceRecord, Right: ServiceRecord): boolean
		const LengthDifference = #Left.ServiceName - #Right.ServiceName

		if LengthDifference ~= 0 then
			return LengthDifference * Direction < 0
		end

		return Left.ServiceName < Right.ServiceName
	end)

	return Sorted
end

const SortedRecords = {
	Alphabetical = Records,
	Ascending = SortByLength(1),
	Descending = SortByLength(-1),
}

const function IsPluginDebugContext(Script: LuaSourceContainer?): boolean
	if ScriptContext.Read(Script) == "Plugin" then
		return true
	end

	const Service = game:FindService("PluginDebugService")

	return Script ~= nil and Service ~= nil and Script:IsDescendantOf(Service)
end

const function CanUse(Entry: Entries.CustomServiceEntry, Cache: DocumentRegistry.Cache): boolean
	if Entry.ServiceKey == "plugindebugservice" then
		return Entry.ShowsOnPlugin and IsPluginDebugContext(Cache.Script)
	end

	return ScriptContext.IsVisible(Entry, Cache.Script, Cache.IsCommandBar)
end

const function AppendService(
	Session: CompletionSession.Session,
	ServiceName: string,
	LocalName: string,
	Tags: {Enum.CompletionItemTag}?
)
	const Cache = Session.Cache
	const Context = Session.Context

	if not Session:CanAdd(ServiceName, LocalName) then
		return
	end

	if Cache.Structure
		and (
			Cache.Structure:HasVisibleBinding(LocalName, Context.Position.Line)
			or Cache.Structure:GetVisibleImportBySource("Service", ServiceName, Context.Position.Line) ~= nil
		)
	then
		return
	end

	const IsInline = Context.ServiceInline or Context.ServiceInlineDeclaration
	const Edit = if IsInline
		then ImportPlan.BuildServiceEdit({
			Settings = Session.Settings,
			Cache = Cache,
			Context = Context,
			ServiceName = ServiceName,
			LocalName = LocalName,
		})
		else EditPlan.BuildReplaceEdit(Context, LocalName)
	const Info = Dictionary.Services[ServiceName]

	Session:Append(
		CompletionItems.FromService(
			ServiceName,
			LocalName,
			if Info then Info.Detail else DefaultDetail,
			Tags,
			Edit,
			if Context.ServiceInlineDeclaration
				then Edit.newText
				else ImportSource.BuildServiceExpression(Context.SourceOptions, ServiceName),
			IsInline
		)
	)
end

const function Provide(Session: CompletionSession.Session)
	const Settings = Session.Settings
	const Context = Session.Context
	const CustomNames: {[string]: boolean} = {}
	const OrderedRecords = SortedRecords[Context.Options.ServiceSort]
	const ServiceCase = NamePolicy.NormalizeCaseMode(SettingsSnapshot.GetString(Settings, "ServiceCase", "Automatic"))

	for _, Entry in Settings.CustomServices do
		if Session:IsFull() then
			break
		end

		CustomNames[Entry.ServiceKey] = true

		if CanUse(Entry, Session.Cache)
			and (
				MatchesQuery(Entry.AliasKey, Context.SearchKey, Context.IsExplicit)
				or MatchesQuery(Entry.ServiceKey, Context.SearchKey, Context.IsExplicit)
			)
		then
			AppendService(Session, Entry.Service, Entry.Alias, nil)
		end
	end

	for _, Record in OrderedRecords do
		if Session:IsFull() then
			break
		end

		if CustomNames[Record.SearchKey]
			or not (
				MatchesQuery(Record.SearchKey, Context.SearchKey, Context.IsExplicit)
				or MatchesQuery(Record.LocalKeys[ServiceCase], Context.SearchKey, Context.IsExplicit)
			)
			or (Record.ServiceName == "PluginDebugService" and not IsPluginDebugContext(Session.Cache.Script))
		then
			continue
		end

		AppendService(Session, Record.ServiceName, Record.LocalNames[ServiceCase], Record.Tags)
	end
end

return Provide
