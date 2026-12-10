--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Writes the declarations a catalog definition needs: the services and other definitions it
        reads (each declared once, before its readers) and the definition itself.

    Invariants:
        - A definition already bound at the usage line, by name or by an import of the same instance, is reused, never declared again.
        - Every reference to a definition inside an expression uses the local name that definition ends up with.
        - A service whose name is taken by another binding is reached inline.
]]

const ImportDeclarations = require("./ImportDeclarations")
const ImportSource = require("./ImportSource")

const Identifiers = require("@Shared/Identifiers")
const SettingsDefinitions = require("@Settings/Definitions")

type Site = ImportDeclarations.Site
type Definition = SettingsDefinitions.Definition

type State = {
	Site: Site,
	Visited: {[string]: boolean},
	IdentityToName: {[string]: string},
	Lines: {string},
}

-- Rewrites each definition name (and alias) in an expression to the local name its definition was given.
const function RewriteDefinitionNames(State: State, Expression: string): string
	const Replacements: {[string]: string} = {}
	const ByIdentity = State.Site.Settings.Definitions.ByIdentity

	for Identity, LocalName in State.IdentityToName do
		if const Group = ByIdentity[Identity] then
			for _, Definition in Group do
				if LocalName == Definition.Name then
					continue
				end

				Replacements[Definition.Name] = LocalName

				for _, Alias in Definition.Aliases do
					Replacements[Alias] = LocalName
				end
			end
		end
	end

	return if next(Replacements) == nil then Expression else Identifiers.Replace(Expression, Replacements)
end

-- The name or alias of a definition that is already bound at the usage line, in its own or the configured case.
const function FindVisibleDefinitionName(Site: Site, Name: string): string?
	if ImportDeclarations.HasVisibleBinding(Site, Name) then
		return Name
	end

	const CasedName = ImportDeclarations.ReadCasedAlias(Site.Settings, "DefinitionCase", Name)

	if CasedName ~= Name and ImportDeclarations.HasVisibleBinding(Site, CasedName) then
		return CasedName
	end

	return nil
end

const function FindVisibleDefinitionAlias(Site: Site, Name: string): string?
	if const Visible = FindVisibleDefinitionName(Site, Name) then
		return Visible
	end

	if const Definition = Site.Settings.Definitions.ByName[Name] then
		for _, Alias in Definition.Aliases do
			if const Visible = FindVisibleDefinitionName(Site, Alias) then
				return Visible
			end
		end
	end

	return nil
end

-- The definition's expression with every import written out from its service, as an instance path is matched by.
const function ReadDefinitionSource(Site: Site, Name: string): string?
	const Definition = Site.Settings.Definitions.ByName[Name]

	if not Definition then
		return nil
	end

	const Sources: {[string]: string} = {}

	for Index, Dependency in Definition.Imports do
		const Source = if Dependency.Kind == "Service"
			then ImportSource.BuildServiceExpression(Site.Options, Dependency.Name)
			else ReadDefinitionSource(Site, Dependency.Name)

		if Source then
			Sources[tostring(Index)] = Source
		end
	end

	return (string.gsub(Definition.Expression, "<%$(%d+)>", Sources))
end

-- The local name a definition is already bound to at the usage line: its own name or alias, or an import of the same instance.
const function FindExistingDefinition(Site: Site, Name: string): string?
	if const Visible = FindVisibleDefinitionAlias(Site, Name) then
		return Visible
	end

	const Source = ReadDefinitionSource(Site, Name)

	return if Source then ImportDeclarations.FindVisibleReferenceAlias(Site, Source) else nil
end

const function ReadDependencyName(State: State, Dependency: SettingsDefinitions.Import): string
	const Site = State.Site

	if Dependency.Kind == "Service" then
		return State.IdentityToName[`Service:{Dependency.Name}`] or (ImportDeclarations.BuildServiceImport(Site, Dependency.Name))
	end

	const Definition = Site.Settings.Definitions.ByName[Dependency.Name]
	const Identity = if Definition then Definition.Identity else Dependency.Name

	return State.IdentityToName[Identity]
		or FindExistingDefinition(Site, Dependency.Name)
		or ImportDeclarations.ReadCasedAlias(Site.Settings, "DefinitionCase", Dependency.Name)
end

const function RenderExpression(State: State, Definition: Definition): string
	if not string.find(Definition.Expression, "<$", 1, true) then
		return RewriteDefinitionNames(State, Definition.Expression)
	end

	const Names: {[string]: string} = {}

	for Index, Dependency in Definition.Imports do
		Names[tostring(Index)] = ReadDependencyName(State, Dependency)
	end

	return (string.gsub(Definition.Expression, "<%$(%d+)>", Names))
end

-- Declares a definition after the services and definitions it reads, each at most once.
const function AddLines(State: State, Name: string, LocalName: string)
	if State.Visited[Name] then
		return
	end

	State.Visited[Name] = true

	const Site = State.Site
	const Definition = Site.Settings.Definitions.ByName[Name]

	if not Definition then
		return
	end

	const IdentityToName = State.IdentityToName
	const Lines = State.Lines

	for _, Dependency in Definition.Imports do
		if Dependency.Kind == "Service" then
			const ServiceIdentity = `Service:{Dependency.Name}`

			if not IdentityToName[ServiceIdentity] then
				const Alias, Declaration = ImportDeclarations.BuildServiceImport(Site, Dependency.Name)

				IdentityToName[ServiceIdentity] = Alias

				if Declaration then
					Lines[#Lines + 1] = Declaration
				end
			end
		elseif const DependencyDefinition = Site.Settings.Definitions.ByName[Dependency.Name] then
			const Identity = DependencyDefinition.Identity

			if IdentityToName[Identity] then
				continue
			elseif const ExistingName = FindExistingDefinition(Site, Dependency.Name) then
				IdentityToName[Identity] = ExistingName
			else
				AddLines(State, Dependency.Name, ImportDeclarations.ReadCasedAlias(Site.Settings, "DefinitionCase", Dependency.Name))
			end
		end
	end

	IdentityToName[Definition.Identity] = LocalName
	Lines[#Lines + 1] = ImportDeclarations.BuildDeclaration(Site.Settings, "Definition", LocalName, RenderExpression(State, Definition), Definition.Kind)
end

-- The declaration lines that bind the named definition and the name it is bound to: an existing binding
-- (with no lines) when there is one, else LocalName.
const function Build(Site: Site, Name: string, LocalName: string): ({string}, string)
	if const ExistingName = FindExistingDefinition(Site, Name) then
		return {}, ExistingName
	end

	const State = {
		Site = Site,
		Visited = {},
		IdentityToName = {},
		Lines = {},
	}

	AddLines(State, Name, LocalName)

	return State.Lines, LocalName
end

return Build
