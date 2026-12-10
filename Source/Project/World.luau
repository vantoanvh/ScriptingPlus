--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Defines the project-index world seam.
        Production reads the Roblox hierarchy; tests supply an in-memory source or a fake adapter
        without changing root-resolution policy.
]]

export type Source = {
	Children: {Instance},
	Services: {[string]: Instance},
}

export type Adapter = {
	GetChildren: (Adapter) -> {Instance},
	FindService: (Adapter, string) -> Instance?,
	GetServerScriptService: (Adapter) -> Instance,
	GetReplicatedStorage: (Adapter) -> Instance,
	GetServerStorage: (Adapter) -> Instance,
}

type AdapterData = Adapter & {
	Source: Source?,
	ServerScriptService: Instance,
	ReplicatedStorage: Instance,
	ServerStorage: Instance,
}

const function GetChildren(self: Adapter): {Instance}
	if const Source = (self :: AdapterData).Source then
		return Source.Children
	end

	return game:GetChildren()
end

const function FindService(self: Adapter, Name: string): Instance?
	if const Source = (self :: AdapterData).Source then
		return Source.Services[Name]
	end

	return game:FindService(Name)
end

const function GetServerScriptService(self: Adapter): Instance
	return (self :: AdapterData).ServerScriptService
end

const function GetReplicatedStorage(self: Adapter): Instance
	return (self :: AdapterData).ReplicatedStorage
end

const function GetServerStorage(self: Adapter): Instance
	return (self :: AdapterData).ServerStorage
end

const function Build(Source: Source?): Adapter
	const Services = if Source then Source.Services else nil

	return {
		Source = Source,
		ServerScriptService = if Services then Services.ServerScriptService else game:GetService("ServerScriptService"),
		ReplicatedStorage = if Services then Services.ReplicatedStorage else game:GetService("ReplicatedStorage"),
		ServerStorage = if Services then Services.ServerStorage else game:GetService("ServerStorage"),
		GetChildren = GetChildren,
		FindService = FindService,
		GetServerScriptService = GetServerScriptService,
		GetReplicatedStorage = GetReplicatedStorage,
		GetServerStorage = GetServerStorage,
	}
end

return Build
