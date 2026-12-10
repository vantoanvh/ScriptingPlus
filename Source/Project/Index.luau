--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns the project candidate cache consumed by autocomplete providers.
        Hides roots, watchers, object maps, and refresh scheduling behind a small interface.

    Owned State:
        Owns candidate records, root watchers, and dirty-state transitions until destruction.

    Side Effects:
        Observes project instances and rebuilds only the candidate groups invalidated by those changes.
]]

const ObjectIndex = require("./ObjectIndex")
const Precompute = require("./Precompute")
const ProjectCandidates = require("./Candidates")
const ProjectWatchers = require("./Watchers")
const ProjectRoots = require("./Roots")
const ProjectWorld = require("./World")

const SettingsInvalidation = require("@Settings/Invalidation")
const SettingsStore = require("@Settings/Store")
const SettingsSnapshot = require("@Settings/Snapshot")

export type Index = {
	GetActiveScript: (Index) -> LuaSourceContainer?,
	IsGroupDirty: (Index, ProjectWatchers.DirtyGroup) -> boolean,
	ForEachModules: (Index, (ProjectCandidates.Candidate) -> boolean) -> (),
	ForEachMatchingModules: (Index, string, boolean?, (ProjectCandidates.Candidate) -> boolean) -> (),
	ForEachReferences: (Index, (ProjectCandidates.Candidate) -> boolean) -> (),
	ForEachMatchingReferences: (Index, string, boolean?, (ProjectCandidates.Candidate) -> boolean) -> (),
	ForEachDefinitions: (Index, (ProjectCandidates.Candidate) -> boolean) -> (),
	ApplyInvalidation: (Index, SettingsInvalidation.Result) -> (),
	SetActiveScript: (Index, LuaSourceContainer?) -> (),
	RefreshDirty: (Index) -> (),
	Destroy: (Index) -> (),
}

type IndexData = Index & {
	Settings: SettingsStore.Store,
	World: ProjectWorld.Adapter,
	ActiveScript: LuaSourceContainer?,
	Roots: ProjectRoots.Roots,
	Watchers: ProjectWatchers.Controller,
	Modules: ObjectIndex.ObjectIndex,
	References: ObjectIndex.ObjectIndex,
	Definitions: {ProjectCandidates.Candidate},
	RootConnections: {RBXScriptConnection},
	RootsDirty: boolean,
	RefreshScheduled: boolean,
	Destroyed: boolean,
}

const function ReadNoImportTag(Settings: SettingsStore.Store): string
	return SettingsSnapshot.GetOptionalString(Settings, "NoImportTag") or ""
end

const function ReadCustomNameAttribute(Settings: SettingsStore.Store): string
	return SettingsSnapshot.GetOptionalString(Settings, "CustomNameAttribute") or ""
end

const function MarkRootsDirty(Data: IndexData)
	Data.RootsDirty = true
	Data.Watchers:MarkDirty("Modules")
	Data.Watchers:MarkDirty("References")
end

const function RefreshRoots(Data: IndexData)
	const Roots = ProjectRoots.Resolve(Data.Settings, Data.ActiveScript, Data.World)

	if ProjectRoots.Equal(Data.Roots.Modules, Roots.Modules) and ProjectRoots.Equal(Data.Roots.References, Roots.References) then
		return
	end

	Data.Roots = Roots
	Data.Watchers:BindRoots(Roots.Modules, Roots.References)
	Data.Watchers:MarkDirty("Modules")
	Data.Watchers:MarkDirty("References")
end

const function RefreshObjects(
	Data: IndexData,
	Group: "Modules" | "References",
	Objects: ObjectIndex.ObjectIndex,
	Roots: {Instance},
	Options: Precompute.Options
)
	if Data.Watchers:IsFullDirty(Group) then
		Objects:Rebuild(Roots, Options)
	else
		Objects:Update(Data.Watchers:ConsumeChanges(Group), Roots, Options)
	end

	Data.Watchers:ClearDirty(Group)
end

const function RefreshDirty(self: Index)
	const Data = self :: IndexData

	if Data.Destroyed then
		return
	end

	if Data.RootsDirty then
		Data.RootsDirty = false
		RefreshRoots(Data)
	end

	if not Data.Watchers:HasDirty() then
		return
	end

	const Options = Precompute.ReadOptions(Data.Settings, Data.ActiveScript)

	if Data.Watchers:IsDirty("Modules") then
		RefreshObjects(Data, "Modules", Data.Modules, Data.Roots.Modules, Options)
	end

	if Data.Watchers:IsDirty("References") then
		RefreshObjects(Data, "References", Data.References, Data.Roots.References, Options)
	end

	if Data.Watchers:IsDirty("Definitions") then
		Data.Definitions = Precompute.BuildDefinitions(Options)
		Data.Watchers:ClearDirty("Definitions")
	end
end

const function ScheduleRefresh(Data: IndexData)
	if Data.Destroyed or Data.RefreshScheduled then
		return
	end

	Data.RefreshScheduled = true
	task.defer(function()
		Data.RefreshScheduled = false
		RefreshDirty(Data)
	end)
end

const function IsGroupDirty(self: Index, Group: ProjectWatchers.DirtyGroup): boolean
	const Data = self :: IndexData

	return Data.Watchers:IsDirty(Group)
end

const function GetActiveScript(self: Index): LuaSourceContainer?
	const Data = self :: IndexData

	return Data.ActiveScript
end

const function ForEachModules(self: Index, Visit: (ProjectCandidates.Candidate) -> boolean)
	const Data = self :: IndexData

	Data.Modules:ForEach(Visit)
end

const function ForEachMatchingModules(
	self: Index,
	SearchKey: string,
	AllowShortSearch: boolean?,
	Visit: (ProjectCandidates.Candidate) -> boolean
)
	const Data = self :: IndexData

	Data.Modules:ForEachMatching(SearchKey, AllowShortSearch, Visit)
end

const function ForEachReferences(self: Index, Visit: (ProjectCandidates.Candidate) -> boolean)
	const Data = self :: IndexData

	Data.References:ForEach(Visit)
end

const function ForEachMatchingReferences(
	self: Index,
	SearchKey: string,
	AllowShortSearch: boolean?,
	Visit: (ProjectCandidates.Candidate) -> boolean
)
	const Data = self :: IndexData

	Data.References:ForEachMatching(SearchKey, AllowShortSearch, Visit)
end

const function ForEachDefinitions(self: Index, Visit: (ProjectCandidates.Candidate) -> boolean)
	const Data = self :: IndexData

	for _, Candidate in Data.Definitions do
		if Visit(Candidate) then
			return
		end
	end
end

const function ApplyInvalidation(self: Index, Invalidation: SettingsInvalidation.Result)
	const Data = self :: IndexData

	if Data.Destroyed then
		return
	end

	const Tags = Invalidation.Tags

	if Tags.ModuleCandidates or Tags.ReferenceCandidates then
		Data.RootsDirty = true
		Data.Watchers:BindTag(ReadNoImportTag(Data.Settings))
		Data.Watchers:BindAttribute(ReadCustomNameAttribute(Data.Settings))
	end

	if Tags.ModuleCandidates then
		Data.Watchers:MarkDirty("Modules")
	end

	if Tags.ReferenceCandidates then
		Data.Watchers:MarkDirty("References")
	end

	if Tags.DefinitionCandidates then
		Data.Watchers:MarkDirty("Definitions")
	end
end

const function SetActiveScript(self: Index, Script: LuaSourceContainer?)
	const Data = self :: IndexData

	if Data.Destroyed then
		return
	end

	Data.ActiveScript = Script
	MarkRootsDirty(Data)
	Data.Watchers:MarkDirty("Definitions")
	RefreshDirty(self)
end

const function Destroy(self: Index)
	const Data = self :: IndexData

	if Data.Destroyed then
		return
	end

	Data.Destroyed = true
	Data.Watchers:Destroy()

	for _, Connection in Data.RootConnections do
		Connection:Disconnect()
	end

	Data.Modules:Clear()
	Data.References:Clear()
	Data.ActiveScript = nil
	table.clear(Data.Roots.Modules)
	table.clear(Data.Roots.References)
	table.clear(Data.Definitions)
	table.clear(Data.RootConnections)
end

const function Build(Settings: SettingsStore.Store, World: ProjectWorld.Adapter?, TagSource: ProjectWatchers.TagSource?): Index
	const ResolvedWorld = World or ProjectWorld()
	const Roots = ProjectRoots.Resolve(Settings, nil, ResolvedWorld)
	local Data: IndexData

	const Watchers = ProjectWatchers(TagSource, function()
		ScheduleRefresh(Data)
	end)

	Data = {
		Settings = Settings,
		World = ResolvedWorld,
		ActiveScript = nil,
		Roots = Roots,
		Watchers = Watchers,
		Modules = ObjectIndex("Modules"),
		References = ObjectIndex("References"),
		Definitions = {},
		RootConnections = {},
		RootsDirty = false,
		RefreshScheduled = false,
		Destroyed = false,
		GetActiveScript = GetActiveScript,
		IsGroupDirty = IsGroupDirty,
		ForEachModules = ForEachModules,
		ForEachMatchingModules = ForEachMatchingModules,
		ForEachReferences = ForEachReferences,
		ForEachMatchingReferences = ForEachMatchingReferences,
		ForEachDefinitions = ForEachDefinitions,
		ApplyInvalidation = ApplyInvalidation,
		SetActiveScript = SetActiveScript,
		RefreshDirty = RefreshDirty,
		Destroy = Destroy,
	} :: IndexData

	Watchers:BindTag(ReadNoImportTag(Settings))
	Watchers:BindAttribute(ReadCustomNameAttribute(Settings))
	Watchers:BindRoots(Roots.Modules, Roots.References)
	Watchers:MarkDirty("Modules")
	Watchers:MarkDirty("References")
	Watchers:MarkDirty("Definitions")

	if not World then
		const function OnRootChanged()
			MarkRootsDirty(Data)
		end

		Data.RootConnections[#Data.RootConnections + 1] = game.ChildAdded:Connect(OnRootChanged)
		Data.RootConnections[#Data.RootConnections + 1] = game.ChildRemoved:Connect(OnRootChanged)
	end

	return Data
end

return Build
