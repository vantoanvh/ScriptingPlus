--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Coordinates cached context, providers, deduplication, and pending selection state.
        Does not rebuild document or project caches inside the autocomplete callback.

    Side Effects:
        Returns Roblox completion items and queues deferred import work through the caller-owned callback.

    Design Notes:
        Returns the original Roblox response when context, cache, or provider output is unavailable.
]]

const CompletionContext = require("@self/Context")
const EditPlan = require("@self/EditPlan")
const CompletionItems = require("@self/Items")
const ImportPlan = require("@self/ImportPlan")
const GetProvider = require("@self/Router")
const CompletionSession = require("@self/Session")

const DocumentRegistry = require("@Documents/Registry")
const SettingsStore = require("@Settings/Store")
const ProjectIndex = require("@Project/Index")
const NamePolicy = require("@Shared/NamePolicy")

const ProviderOrder = {
	"Static",
	"Service",
	"Module",
	"Reference",
	"Definition",
}

export type AutocompleteResponse = {
	items: {CompletionContext.ResponseItem}?,
}

export type Pending = CompletionItems.Pending

export type PendingContext = CompletionContext.Result

export type PendingGroups = {[string]: CompletionItems.Pending}

type QueuePending = (DocumentRegistry.Cache, CompletionContext.Result, PendingGroups) -> ()

export type Runtime = {
	Complete: (
		Runtime,
		DocumentRegistry.Cache,
		CompletionContext.Request,
		AutocompleteResponse,
		ProjectIndex.Index?,
		QueuePending?
	) -> AutocompleteResponse,
	ApplyPending: (Runtime, DocumentRegistry.Cache, CompletionContext.Result, string, CompletionItems.Pending) -> EditPlan.TextEdit?,
	RefreshSettings: (Runtime, SettingsStore.Store) -> (),
}

type RuntimeData = Runtime & {
	Settings: SettingsStore.Store,
	Project: ProjectIndex.Index,
	Options: CompletionContext.Options,
}

const function HasResponseItems(Items: {CompletionContext.ResponseItem}?): boolean
	if not Items then
		return false
	end

	const Count = #Items

	return Count > 1 or (Count == 1 and Items[1].kind ~= Enum.CompletionItemKind.Keyword)
end

-- Passive completion stays quiet unless the host offered items and the cursor follows a non-keyword word;
-- `continue` counts as a keyword here though it is a valid name.
const function IsSuppressed(Context: CompletionContext.Result, HostItems: {CompletionContext.ResponseItem}?): boolean
	if not Context.IsExplicit
		and (
			not HasResponseItems(HostItems)
			or Context.Word == ""
			or (not Context.IsTypeContext and (NamePolicy.IsKeyword(Context.Word) or Context.Word == "continue"))
		)
	then
		return true
	end

	return (Context.IsGeneratedDeclaration and not Context.IsTypeContext) or Context.IsUnsafeIndexing
end

-- The request context moved to just after Text, which the accepted item inserted over the typed word.
const function BuildPendingContext(
	Cache: DocumentRegistry.Cache,
	RequestContext: CompletionContext.Result,
	Text: string
): CompletionContext.Result
	const Context = table.clone(RequestContext)

	Context.Position = {
		Line = RequestContext.Position.Line,
		Character = RequestContext.Position.Character - RequestContext.ReplaceLength + #Text,
	}
	Context.LineText = Cache.Text.Lines[RequestContext.Position.Line] or ""
	Context.ReplaceLength = #Text
	Context.ReplaceRange = nil

	return Context
end

-- Context locates the text the edit replaces: the typed word, or the accepted item text once it was inserted.
const function BuildPendingEdit(
	Settings: SettingsStore.Store,
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	Pending: CompletionItems.Pending
): EditPlan.TextEdit
	if Pending.Kind == "PendingService" then
		return ImportPlan.BuildServiceEdit({
			Settings = Settings,
			Cache = Cache,
			Context = Context,
			ServiceName = Pending.ServiceName,
			LocalName = Pending.LocalName,
		})
	elseif Pending.Kind == "Definition" then
		return ImportPlan.BuildDefinitionEdit({
			Settings = Settings,
			Cache = Cache,
			Context = Context,
			Candidate = Pending,
		})
	end

	return ImportPlan.BuildCandidateEdit({
		Settings = Settings,
		Cache = Cache,
		Context = Context,
		Candidate = Pending,
	})
end

const function GetPendingIdentity(Pending: CompletionItems.Pending): string
	if Pending.Kind == "PendingService" then
		return `Service:{Pending.ServiceName}:{Pending.LocalName or Pending.ServiceName}`
	end

	return Pending.Identity
end

const function RunProviders(
	Settings: SettingsStore.Store,
	Project: ProjectIndex.Index,
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	HostItems: {CompletionContext.ResponseItem}?
): {CompletionItems.Item}
	const Session = CompletionSession(Settings, Project, Cache, Context, if Context.IsExplicit then nil else HostItems)

	for _, ProviderKind in ProviderOrder do
		if Session:IsFull() then
			break
		end

		if not Context.IsExplicit and #Context.SearchKey < 3 and ProviderKind ~= "Static" then
			continue
		end

		if not CompletionContext.HasProvider(Context.ProviderMask, ProviderKind) then
			continue
		end

		if const Provider = GetProvider(Project, ProviderKind) then
			Provider(Session)
		end
	end

	return Session:GetItems()
end

-- Queues each insert text that maps to one pending import. Items whose insert text is shared by different imports
-- cannot be resolved later, so they are returned as ambiguous and finish their edit immediately.
const function GroupPending(Output: {CompletionItems.Item}): (PendingGroups, {[CompletionItems.Pending]: boolean}?)
	const Groups: PendingGroups = {}
	local AmbiguousTexts: {[string]: boolean}? = nil
	local AmbiguousPending: {[CompletionItems.Pending]: boolean}? = nil

	for _, Item in Output do
		const Pending = Item.Pending
		const Edit = Item.textEdit

		if not Pending or not Edit then
			continue
		end

		const Text = Edit.newText
		const Existing = Groups[Text]

		if AmbiguousTexts and AmbiguousTexts[Text] then
			AmbiguousPending = AmbiguousPending or {}
			AmbiguousPending[Pending] = true
		elseif not Existing then
			Groups[Text] = Pending
		elseif GetPendingIdentity(Existing) ~= GetPendingIdentity(Pending) then
			AmbiguousPending = AmbiguousPending or {}
			AmbiguousPending[Existing] = true
			AmbiguousPending[Pending] = true
			AmbiguousTexts = AmbiguousTexts or {}
			AmbiguousTexts[Text] = true
			Groups[Text] = nil
		end
	end

	return Groups, AmbiguousPending
end

const function Complete(
	self: Runtime,
	Cache: DocumentRegistry.Cache,
	Request: CompletionContext.Request,
	Response: AutocompleteResponse,
	ProjectOverride: ProjectIndex.Index?,
	QueuePending: QueuePending?
): AutocompleteResponse
	const Data = self :: RuntimeData
	const Context = CompletionContext.Build(Data.Settings, Cache, {
		Position = Request.Position,
		LineText = Request.LineText,
		ResponseItems = Response.items,
	}, Data.Options)

	if not Context or IsSuppressed(Context, Response.items) then
		return Response
	end

	const Output = RunProviders(Data.Settings, ProjectOverride or Data.Project, Cache, Context, Response.items)

	if #Output == 0 then
		return Response
	end

	local Groups: PendingGroups? = nil
	local AmbiguousPending: {[CompletionItems.Pending]: boolean}? = nil

	if QueuePending then
		Groups, AmbiguousPending = GroupPending(Output)
	end

	if Context.IsExplicit and Response.items then
		table.clear(Response.items)
	end

	const ResponseItems: {CompletionContext.ResponseItem} = Response.items or {}

	Response.items = ResponseItems

	for _, Item in Output do
		const Pending = Item.Pending

		if not Pending then
			continue
		end

		const Edit = Item.textEdit

		if Edit and (not QueuePending or (AmbiguousPending and AmbiguousPending[Pending])) then
			Item.textEdit = BuildPendingEdit(Data.Settings, Cache, Context, Pending)
		end

		Item.Pending = nil
	end

	table.move(Output :: {CompletionContext.ResponseItem}, 1, #Output, #ResponseItems + 1, ResponseItems)

	if QueuePending and Groups and next(Groups) then
		QueuePending(Cache, Context, Groups)
	end

	return Response
end

const function RefreshSettings(self: Runtime, Settings: SettingsStore.Store)
	const Data = self :: RuntimeData

	Data.Settings = Settings
	Data.Options = CompletionContext.BuildOptions(Settings)
end

const function ApplyPending(
	self: Runtime,
	Cache: DocumentRegistry.Cache,
	RequestContext: CompletionContext.Result,
	Text: string,
	Pending: CompletionItems.Pending
): EditPlan.TextEdit?
	const Data = self :: RuntimeData
	const Edit = BuildPendingEdit(Data.Settings, Cache, BuildPendingContext(Cache, RequestContext, Text), Pending)
	const Line = RequestContext.Position.Line
	const StartCharacter = RequestContext.Position.Character - RequestContext.ReplaceLength
	const Range = Edit.replace

	if Edit.newText == Text
		and Range.start.line == Line
		and Range.start.character == StartCharacter
		and Range["end"].line == Line
		and Range["end"].character == StartCharacter + #Text
	then
		return nil
	end

	return Edit
end

const function Build(Settings: SettingsStore.Store, Project: ProjectIndex.Index): Runtime
	return {
		Settings = Settings,
		Project = Project,
		Options = CompletionContext.BuildOptions(Settings),
		Complete = Complete,
		ApplyPending = ApplyPending,
		RefreshSettings = RefreshSettings,
	} :: RuntimeData
end

return Build
