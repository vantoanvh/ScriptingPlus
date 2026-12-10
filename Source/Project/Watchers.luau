--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Tracks project descendants and converts hierarchy or tag changes into dirty candidate groups.

    Invariants:
        - Each changed object is reported at most once per consumed dirty group.
        - A fully dirty group reports no individual changes.
        - An object's module count is one for the object itself when it is a watched module, plus one per child
          watched for modules; the path above a module is therefore watched exactly while a module lies below it.
        - An object keeps its signal connections while either of its counts is above zero.

    Owned State:
        Owns the Roblox connections used for watched roots and disconnects them during teardown.

    Side Effects:
        Subscribes to descendant, ancestry, name, custom-name attribute, and configured-tag signals.
]]

const ReferenceTree = require("./ReferenceTree")

export type TagSource = {
	GetInstanceAddedSignal: (TagSource, string) -> RBXScriptSignal,
	GetInstanceRemovedSignal: (TagSource, string) -> RBXScriptSignal,
}

export type DirtyGroup = "Modules" | "References" | "Definitions"

export type Controller = {
	IsDirty: (Controller, DirtyGroup) -> boolean,
	IsFullDirty: (Controller, DirtyGroup) -> boolean,
	HasDirty: (Controller) -> boolean,
	MarkDirty: (Controller, DirtyGroup) -> (),
	ClearDirty: (Controller, DirtyGroup) -> (),
	ConsumeChanges: (Controller, DirtyGroup) -> {Instance},
	BindTag: (Controller, string) -> (),
	BindAttribute: (Controller, string) -> (),
	BindRoots: (Controller, {Instance}, {Instance}) -> (),
	Destroy: (Controller) -> (),
}

type ObjectGroup = "Modules" | "References"

type GroupState = {
	Dirty: boolean,
	Full: boolean,
	Changes: {[Instance]: boolean},
}

type NameWatch = {
	Modules: number,
	References: number,
	NameConnection: RBXScriptConnection,
	AttributeConnection: RBXScriptConnection,
}

type RootGroups = {
	Modules: boolean,
	References: boolean,
}

type ControllerData = Controller & {
	Groups: {[DirtyGroup]: GroupState},
	Tag: string,
	-- The attribute that overrides an object's import name.
	Attribute: string,
	TagConnections: {RBXScriptConnection},
	Connections: {RBXScriptConnection},
	NameWatches: {[Instance]: NameWatch},
	OnDirty: (() -> ())?,
	TagSource: TagSource,
}

const function NewGroupState(): GroupState
	return {
		Dirty = false,
		Full = false,
		Changes = {},
	}
end

const function MarkChanged(Data: ControllerData, Group: ObjectGroup, Object: Instance)
	const State = Data.Groups[Group]
	const WasDirty = State.Dirty

	State.Dirty = true

	if not State.Full then
		State.Changes[Object] = true
	end

	if not WasDirty and Data.OnDirty then
		Data.OnDirty()
	end
end

const function MarkSubtreeChanged(Data: ControllerData, Object: Instance)
	MarkChanged(Data, "Modules", Object)
	MarkChanged(Data, "References", Object)

	for _, Child in Object:GetDescendants() do
		MarkChanged(Data, "Modules", Child)
		MarkChanged(Data, "References", Child)
	end
end

const function ClearTagBinding(Data: ControllerData)
	for _, Connection in Data.TagConnections do
		Connection:Disconnect()
	end

	table.clear(Data.TagConnections)
end

const function DisconnectWatch(Watch: NameWatch)
	Watch.NameConnection:Disconnect()
	Watch.AttributeConnection:Disconnect()
end

-- Connects the object's name and attribute signals with both counts at zero.
const function NewWatch(Data: ControllerData, Object: Instance): NameWatch
	local Watch: NameWatch

	-- One handler serves both signals: a Name change passes nothing, an attribute change passes its name.
	const function OnChanged(Attribute: string?)
		if Attribute == nil then
			-- A name is part of the path of every module and reference below the object.
			if Watch.Modules > 0 then
				if Object:IsA("ModuleScript") then
					MarkChanged(Data, "Modules", Object)
				end

				for _, Module in Object:QueryDescendants("ModuleScript") do
					MarkChanged(Data, "Modules", Module)
				end
			end

			if Watch.References > 0 then
				const Descendants: {Instance} = {}

				ReferenceTree.Collect(Object, Descendants)
				MarkChanged(Data, "References", Object)

				for _, Descendant in Descendants do
					MarkChanged(Data, "References", Descendant)
				end
			end
		elseif Attribute == Data.Attribute then
			-- The custom-name attribute only renames the object's own import.
			if Watch.Modules > 0 and Object:IsA("ModuleScript") then
				MarkChanged(Data, "Modules", Object)
			end

			if Watch.References > 0 then
				MarkChanged(Data, "References", Object)
			end
		end
	end

	Watch = {
		Modules = 0,
		References = 0,
		NameConnection = Object:GetPropertyChangedSignal("Name"):Connect(OnChanged),
		AttributeConnection = Object.AttributeChanged:Connect(OnChanged),
	}
	Data.NameWatches[Object] = Watch

	return Watch
end

-- Adds one watcher of the group to the object; returns whether it is the group's first on the object.
const function WatchName(Data: ControllerData, Object: Instance, Group: ObjectGroup): boolean
	const Watch = Data.NameWatches[Object] or NewWatch(Data, Object)

	if Group == "Modules" then
		Watch.Modules += 1

		return Watch.Modules == 1
	end

	Watch.References += 1

	return Watch.References == 1
end

-- Removes one watcher of the group from the object; returns whether it was the group's last on the object.
const function UnwatchName(Data: ControllerData, Object: Instance, Group: ObjectGroup): boolean
	const Watch = Data.NameWatches[Object]

	if not Watch then
		return false
	end

	local Remaining: number

	if Group == "Modules" then
		if Watch.Modules == 0 then
			return false
		end

		Watch.Modules -= 1
		Remaining = Watch.Modules
	else
		if Watch.References == 0 then
			return false
		end

		Watch.References -= 1
		Remaining = Watch.References
	end

	if Remaining > 0 then
		return false
	elseif Watch.Modules == 0 and Watch.References == 0 then
		DisconnectWatch(Watch)
		Data.NameWatches[Object] = nil
	end

	return true
end

-- Watches the module and, up to the first one already watched, the objects between it and the root.
const function WatchModulePath(Data: ControllerData, Root: Instance, Object: Instance)
	local Current: Instance? = Object

	while Current and Current ~= Root and WatchName(Data, Current, "Modules") do
		Current = Current.Parent
	end
end

-- Releases the module and, while they lose their last watched child, the objects between it and the root.
const function UnwatchModulePath(Data: ControllerData, Root: Instance, Object: Instance)
	local Current: Instance? = Object

	while Current and Current ~= Root and UnwatchName(Data, Current, "Modules") do
		Current = Current.Parent
	end
end

const function WatchRootSubtree(Data: ControllerData, Root: Instance, Groups: RootGroups)
	if Groups.Modules then
		WatchName(Data, Root, "Modules")

		for _, Object in Root:QueryDescendants("ModuleScript") do
			WatchModulePath(Data, Root, Object)
		end
	end

	if Groups.References then
		const References: {Instance} = {}

		ReferenceTree.Collect(Root, References)
		WatchName(Data, Root, "References")

		for _, Object in References do
			WatchName(Data, Object, "References")
		end
	end
end

const function WatchAndMark(Data: ControllerData, Root: Instance, Object: Instance, Groups: RootGroups)
	if Groups.Modules and Object:IsA("ModuleScript") then
		WatchModulePath(Data, Root, Object)
		MarkChanged(Data, "Modules", Object)
	end

	if Groups.References and not Object:IsA("ModuleScript") and ReferenceTree.IsReferencePath(Root, Object) then
		WatchName(Data, Object, "References")
		MarkChanged(Data, "References", Object)
	end
end

const function MarkAndUnwatch(Data: ControllerData, Root: Instance, Object: Instance, Groups: RootGroups)
	if Groups.Modules and Object:IsA("ModuleScript") then
		MarkChanged(Data, "Modules", Object)
		UnwatchModulePath(Data, Root, Object)
	end

	if Groups.References and not Object:IsA("ModuleScript") and ReferenceTree.IsReferencePath(Root, Object) then
		MarkChanged(Data, "References", Object)
		UnwatchName(Data, Object, "References")
	end
end

const function BindRoot(Data: ControllerData, Root: Instance, Groups: RootGroups)
	WatchRootSubtree(Data, Root, Groups)

	Data.Connections[#Data.Connections + 1] = Root.DescendantAdded:Connect(function(Object: Instance)
		WatchAndMark(Data, Root, Object, Groups)
	end)

	Data.Connections[#Data.Connections + 1] = Root.DescendantRemoving:Connect(function(Object: Instance)
		MarkAndUnwatch(Data, Root, Object, Groups)
	end)
end

const function ClearBindings(Data: ControllerData)
	for _, Connection in Data.Connections do
		Connection:Disconnect()
	end

	table.clear(Data.Connections)

	for _, Watch in Data.NameWatches do
		DisconnectWatch(Watch)
	end

	table.clear(Data.NameWatches)
end

const function IsDirty(self: Controller, Group: DirtyGroup): boolean
	return (self :: ControllerData).Groups[Group].Dirty
end

const function IsFullDirty(self: Controller, Group: DirtyGroup): boolean
	return (self :: ControllerData).Groups[Group].Full
end

const function HasDirty(self: Controller): boolean
	const Groups = (self :: ControllerData).Groups

	return Groups.Modules.Dirty or Groups.References.Dirty or Groups.Definitions.Dirty
end

const function MarkDirty(self: Controller, Group: DirtyGroup)
	const Data = self :: ControllerData
	const State = Data.Groups[Group]
	const WasDirty = State.Dirty

	State.Dirty = true
	State.Full = true
	table.clear(State.Changes)

	if not WasDirty and Data.OnDirty then
		Data.OnDirty()
	end
end

const function ClearDirty(self: Controller, Group: DirtyGroup)
	const State = (self :: ControllerData).Groups[Group]

	State.Dirty = false
	State.Full = false
	table.clear(State.Changes)
end

const function ConsumeChanges(self: Controller, Group: DirtyGroup): {Instance}
	const Changes = (self :: ControllerData).Groups[Group].Changes
	const Output: {Instance} = {}

	for Object in Changes do
		Output[#Output + 1] = Object
	end

	table.clear(Changes)

	return Output
end

const function BindTag(self: Controller, Tag: string)
	const Data = self :: ControllerData

	if Data.Tag == Tag then
		return
	end

	ClearTagBinding(Data)
	Data.Tag = Tag

	if Tag == "" then
		return
	end

	const function OnTagChanged(Object: Instance)
		MarkSubtreeChanged(Data, Object)
	end

	Data.TagConnections[#Data.TagConnections + 1] = Data.TagSource:GetInstanceAddedSignal(Tag):Connect(OnTagChanged)
	Data.TagConnections[#Data.TagConnections + 1] = Data.TagSource:GetInstanceRemovedSignal(Tag):Connect(OnTagChanged)
end

const function BindAttribute(self: Controller, Attribute: string)
	(self :: ControllerData).Attribute = Attribute
end

const function BindRoots(self: Controller, ModuleRoots: {Instance}, ReferenceRoots: {Instance})
	const Data = self :: ControllerData
	const Roots: {[Instance]: RootGroups} = {}

	ClearBindings(Data)

	for _, Root in ModuleRoots do
		Roots[Root] = {Modules = true, References = false}
	end

	for _, Root in ReferenceRoots do
		if const Groups = Roots[Root] then
			Groups.References = true
		else
			Roots[Root] = {Modules = false, References = true}
		end
	end

	for Root, Groups in Roots do
		BindRoot(Data, Root, Groups)
	end
end

const function Destroy(self: Controller)
	const Data = self :: ControllerData

	ClearBindings(Data)
	ClearTagBinding(Data)

	for _, State in Data.Groups do
		State.Dirty = false
		State.Full = false
		table.clear(State.Changes)
	end

	Data.OnDirty = nil
end

const function Build(Source: TagSource?, OnDirty: (() -> ())?): Controller
	return {
		Groups = {
			Modules = NewGroupState(),
			References = NewGroupState(),
			Definitions = NewGroupState(),
		},
		Tag = "",
		Attribute = "",
		TagConnections = {},
		Connections = {},
		NameWatches = {},
		OnDirty = OnDirty,
		TagSource = Source or (game:GetService("CollectionService") :: TagSource),
		IsDirty = IsDirty,
		IsFullDirty = IsFullDirty,
		HasDirty = HasDirty,
		MarkDirty = MarkDirty,
		ClearDirty = ClearDirty,
		ConsumeChanges = ConsumeChanges,
		BindTag = BindTag,
		BindAttribute = BindAttribute,
		BindRoots = BindRoots,
		Destroy = Destroy,
	}
end

return Build
