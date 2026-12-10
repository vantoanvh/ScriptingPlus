--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Resolves which instances the project index scans for modules and for references.
        Combines default services, configured root services, and custom services, then hides
        server-only roots from client scripts.
]]

const ProjectWorld = require("./World")

const SettingsStore = require("@Settings/Store")
const SettingsSnapshot = require("@Settings/Snapshot")
const Entries = require("@Settings/Entries")
const ScriptContext = require("@Shared/ScriptContext")

const PluginDebugServiceName = "PluginDebugService"
const PluginDebugServiceKey = "plugindebugservice"

export type Roots = {
	Modules: {Instance},
	References: {Instance},
}

type Scope = {
	World: ProjectWorld.Adapter,
	Services: {[string]: Instance},
	IsClient: boolean,
	IsPluginDebug: boolean,
	ServerStorage: Instance,
	ServerScriptService: Instance?,
}

type RootSet = {
	Roots: {Instance},
	Seen: {[Instance]: boolean},
}

const function FindService(Scope: Scope, Name: string): Instance?
	if const Cached = Scope.Services[Name] then
		return Cached
	end

	const Service = Scope.World:FindService(Name)

	if Service then
		Scope.Services[Name] = Service
	end

	return Service
end

const function AddRoot(Set: RootSet, Root: Instance)
	if not Set.Seen[Root] then
		Set.Seen[Root] = true
		Set.Roots[#Set.Roots + 1] = Root
	end
end

const function CanAccessRoot(Scope: Scope, Root: Instance): boolean
	return not Scope.IsClient or (Root ~= Scope.ServerStorage and Root ~= Scope.ServerScriptService)
end

const function CanIndexDefaultModuleRoot(Scope: Scope, Root: Instance, ModuleServices: {[string]: boolean}): boolean
	const ServiceName = Root.ClassName

	if ServiceName == ""
		or (ServiceName == PluginDebugServiceName and not Scope.IsPluginDebug)
		or FindService(Scope, ServiceName) ~= Root
		or Entries.IsAutocompleteLocked(ServiceName)
	then
		return false
	end

	return ModuleServices[string.lower(ServiceName)] ~= false
end

-- Adds the accessible services named in a comma or whitespace separated setting value.
const function AddConfiguredServices(Set: RootSet, Scope: Scope, Text: string)
	for ServiceName in string.gmatch(Text, "[^,%s]+") do
		if ServiceName == PluginDebugServiceName and not Scope.IsPluginDebug then
			continue
		end

		const Service = FindService(Scope, ServiceName)

		if Service and CanAccessRoot(Scope, Service) then
			AddRoot(Set, Service)
		end
	end
end

const function Resolve(Settings: SettingsStore.Store, ActiveScript: LuaSourceContainer?, World: ProjectWorld.Adapter): Roots
	const Context = ScriptContext.Read(ActiveScript)
	const IsClient = Context == "Client"
	const Scope = {
		World = World,
		Services = {},
		IsClient = IsClient,
		IsPluginDebug = false,
		ServerStorage = World:GetServerStorage(),
		ServerScriptService = if IsClient then World:GetServerScriptService() else nil,
	}
	const Modules = {Roots = {}, Seen = {}}
	const References = {Roots = {}, Seen = {}}
	const ModuleServices: {[string]: boolean} = {}
	const InstanceServices: {[string]: boolean} = {}
	const CustomServiceObjects: {[string]: Instance} = {}

	const PluginDebugService = FindService(Scope, PluginDebugServiceName)

	Scope.IsPluginDebug = Context == "Plugin"
		or (ActiveScript ~= nil and PluginDebugService ~= nil and ActiveScript:IsDescendantOf(PluginDebugService))

	for _, Entry in Settings.CustomServices do
		ModuleServices[Entry.ServiceKey] = Entry.ModuleAutocomplete
		InstanceServices[Entry.ServiceKey] = Entry.InstanceAutocomplete

		if const Service = FindService(Scope, Entry.Service) then
			CustomServiceObjects[Entry.ServiceKey] = Service
		end
	end

	for _, Root in World:GetChildren() do
		if CanAccessRoot(Scope, Root) and CanIndexDefaultModuleRoot(Scope, Root, ModuleServices) then
			AddRoot(Modules, Root)
		end
	end

	const ReplicatedStorage = World:GetReplicatedStorage()

	if InstanceServices.replicatedstorage ~= false and CanAccessRoot(Scope, ReplicatedStorage) then
		AddRoot(References, ReplicatedStorage)
	end

	if InstanceServices.serverstorage ~= false and CanAccessRoot(Scope, Scope.ServerStorage) then
		AddRoot(References, Scope.ServerStorage)
	end

	if Scope.IsPluginDebug
		and PluginDebugService
		and InstanceServices[PluginDebugServiceKey] ~= false
		and CanAccessRoot(Scope, PluginDebugService)
	then
		AddRoot(References, PluginDebugService)
	end

	AddConfiguredServices(Modules, Scope, SettingsSnapshot.GetString(Settings, "ModuleRootServices", ""))
	AddConfiguredServices(References, Scope, SettingsSnapshot.GetString(Settings, "ReferenceRootServices", ""))

	for _, Entry in Settings.CustomServices do
		const Service = CustomServiceObjects[Entry.ServiceKey]

		if Service
			and (Entry.ServiceKey ~= PluginDebugServiceKey or Scope.IsPluginDebug)
			and CanAccessRoot(Scope, Service)
		then
			if Entry.ModuleAutocomplete then
				AddRoot(Modules, Service)
			end

			if Entry.InstanceAutocomplete then
				AddRoot(References, Service)
			end
		end
	end

	return {
		Modules = Modules.Roots,
		References = References.Roots,
	}
end

const function Equal(Left: {Instance}, Right: {Instance}): boolean
	if #Left ~= #Right then
		return false
	end

	for Index, Root in Left do
		if Right[Index] ~= Root then
			return false
		end
	end

	return true
end

return {
	Equal = Equal,
	Resolve = Resolve,
}
