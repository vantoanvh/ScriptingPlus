--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Classifies source containers and maps execution contexts to stable definition flags
        and per-context visibility.

    Invariants:
        - Definition flags remain a stable bitmask shared by indexing and completion.
]]

export type Kind = "Client" | "Server" | "Plugin" | "Unknown"

export type Visibility = {
	ShowsOnClient: boolean,
	ShowsOnServer: boolean,
	ShowsOnPlugin: boolean,
}

const DefinitionFlags = {
	Client = 1,
	Server = 2,
	Plugin = 4,
	All = 7,
}

const KindFlags = {
	Client = DefinitionFlags.Client,
	Server = DefinitionFlags.Server,
	Plugin = DefinitionFlags.Plugin,
	Unknown = DefinitionFlags.Server,
}

const function Read(Script: LuaSourceContainer?): Kind
	if not Script then
		return "Unknown"
	elseif Script:IsA("LocalScript") then
		return "Client"
	elseif Script:IsA("Script") then
		if Script.RunContext == Enum.RunContext.Client then
			return "Client"
		elseif Script.RunContext == Enum.RunContext.Plugin then
			return "Plugin"
		end
	end

	return "Server"
end

const function GetDefinitionFlag(Script: LuaSourceContainer?): number
	return KindFlags[Read(Script)]
end

-- Command bar input only runs as plugin code; modules run wherever they are required.
const function IsVisible(Visibility: Visibility, Script: LuaSourceContainer?, IsCommandBar: boolean): boolean
	if IsCommandBar then
		return Visibility.ShowsOnPlugin
	elseif Script and Script:IsA("ModuleScript") then
		return Visibility.ShowsOnClient or Visibility.ShowsOnServer or Visibility.ShowsOnPlugin
	end

	const Kind = Read(Script)

	if Kind == "Client" then
		return Visibility.ShowsOnClient
	elseif Kind == "Plugin" then
		return Visibility.ShowsOnPlugin
	end

	return Visibility.ShowsOnServer
end

return {
	DefinitionFlags = DefinitionFlags,
	GetDefinitionFlag = GetDefinitionFlag,
	IsVisible = IsVisible,
	Read = Read,
}
