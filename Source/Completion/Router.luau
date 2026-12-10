--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Maps a provider kind to its provider function, withholding providers whose project index is stale.
]]

const ProvidersReferences = require("./Providers/References")
const ProvidersDefinitions = require("./Providers/Definitions")
const ProvidersServices = require("./Providers/Services")
const ProvidersModules = require("./Providers/Modules")
const ProvidersStatic = require("./Providers/Static")

const CompletionContext = require("./Context")
const CompletionSession = require("./Session")

const ProjectIndex = require("@Project/Index")

type Provider = (CompletionSession.Session) -> ()

const Providers = {
	Static = ProvidersStatic,
	Service = ProvidersServices,
	Module = ProvidersModules,
	Reference = ProvidersReferences,
	Definition = ProvidersDefinitions,
}

const DirtyGroups = {
	Definition = "Definitions",
	Module = "Modules",
	Reference = "References",
}

const function GetProvider(Project: ProjectIndex.Index, Kind: CompletionContext.ProviderKind): Provider?
	const Group = DirtyGroups[Kind]

	if Group and Project:IsGroupDirty(Group) then
		return nil
	end

	return Providers[Kind]
end

return GetProvider
