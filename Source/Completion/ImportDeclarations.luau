--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Writes single import declarations as the settings ask (keyword, type annotation, assertion)
        and resolves the local names services and instances are bound to in a document.
        Does not decide which imports an edit needs.

    Invariants:
        - An existing import is reused only while its own binding is the one visible at the usage line.
        - A new declaration never takes a name already bound at the usage line or declared in the import block.
]]

const CompletionContext = require("./Context")
const ImportSource = require("./ImportSource")

const DocumentRegistry = require("@Documents/Registry")
const DocumentStructure = require("@Documents/Structure")
const SettingsStore = require("@Settings/Store")
const SettingsSnapshot = require("@Settings/Snapshot")
const NamePolicy = require("@Shared/NamePolicy")

-- Where an import is going: how to write it, the document it joins, and the usage line it must precede.
export type Site = {
	Settings: SettingsStore.Store,
	Options: CompletionContext.SourceOptions,
	Cache: DocumentRegistry.Cache,
	CursorLine: number,
}

type Group = "Service" | "Instance" | "Definition"

const GroupKeys = {
	Service = {Const = "ServiceConst", Type = "ServiceType", Assert = "ServiceAssert"},
	Instance = {Const = "InstanceConst", Type = "InstanceType", Assert = "InstanceAssert"},
	Definition = {Const = "DefinitionConst", Type = "DefinitionType", Assert = "DefinitionAssert"},
}

const function ReadKeyword(Settings: SettingsStore.Store, Key: string): string
	return if SettingsSnapshot.GetBoolean(Settings, Key, true) then "const" else "local"
end

const function ReadCaseMode(Settings: SettingsStore.Store, Key: string): NamePolicy.CaseMode
	return NamePolicy.NormalizeCaseMode(SettingsSnapshot.GetString(Settings, Key, "Automatic"))
end

-- The name cased by the setting, or unchanged when it cannot be cased.
const function ReadCasedAlias(Settings: SettingsStore.Store, CaseKey: string, Name: string): string
	return NamePolicy.ToImportAlias(Name, ReadCaseMode(Settings, CaseKey)) or Name
end

const function HasVisibleBinding(Site: Site, Name: string): boolean
	const Structure = Site.Cache.Structure

	return Structure ~= nil and Structure:HasVisibleBinding(Name, Site.CursorLine)
end

-- Whether a new declaration of Name would shadow a binding: one in scope at the usage line or one in the import block.
const function IsNameTaken(Site: Site, Name: string): boolean
	const Structure = Site.Cache.Structure

	if not Structure then
		return false
	elseif Structure:HasVisibleBinding(Name, Site.CursorLine) then
		return true
	end

	const StartLine, EndLine = Structure:GetImportBounds()
	local Taken = false

	const function Visit(Record: DocumentStructure.ImportRecord): boolean
		Taken = Record.Name == Name and StartLine <= Record.Position.x and Record.Position.x <= EndLine

		return Taken
	end

	Structure:ForEachImports(nil, Visit)

	return Taken
end

-- A declaration as the Const, Type and Assert settings of Group write it.
const function BuildDeclaration(Settings: SettingsStore.Store, Group: Group, Name: string, Expression: string, TypeName: string?): string
	const Keys = GroupKeys[Group]
	const Annotation = if TypeName and SettingsSnapshot.GetBoolean(Settings, Keys.Type, false) then `: {TypeName}` else ""
	const Assertion = if TypeName and SettingsSnapshot.GetBoolean(Settings, Keys.Assert, false) then ` :: {TypeName}` else ""

	return `{ReadKeyword(Settings, Keys.Const)} {Name}{Annotation} = {Expression}{Assertion}`
end

-- A require call drops its parentheses only around a string literal, as every call does.
const function BuildRequireDeclaration(Site: Site, Name: string, Argument: string): string
	return `{ReadKeyword(Site.Settings, "ModuleConst")} {Name} = {ImportSource.BuildCall(Site.Options, "require", Argument)}`
end

const function FindCustomServiceAlias(Settings: SettingsStore.Store, ServiceKey: string): string?
	for _, Entry in Settings.CustomServices do
		if Entry.ServiceKey == ServiceKey then
			return Entry.Alias
		end
	end

	return nil
end

-- The name a service is imported as: its custom alias, else its name in the service case; Workspace is read as the
-- `workspace` global (nil) unless it has an alias.
const function ReadServiceLocalName(Settings: SettingsStore.Store, ServiceName: string): string?
	const CustomAlias = FindCustomServiceAlias(Settings, string.lower(ServiceName))

	if ServiceName == "Workspace" and not CustomAlias then
		return nil
	end

	return CustomAlias or ReadCasedAlias(Settings, "ServiceCase", ServiceName)
end

-- The name a service is already usable by at the usage line: an import of it whose binding is not shadowed.
const function FindVisibleServiceAlias(Site: Site, ServiceName: string): string?
	const Structure = Site.Cache.Structure

	if not Structure then
		return nil
	end

	const ServiceKey = string.lower(ServiceName)
	local Alias: string?

	const function Visit(Record: DocumentStructure.ImportRecord): boolean
		if string.lower(Record.Source) == ServiceKey and Structure:GetVisibleBindingLine(Record.Name, Site.CursorLine) == Record.Position.x then
			Alias = Record.Name

			return true
		end

		return false
	end

	Structure:ForEachImports("Service", Visit)

	return Alias
end

-- The name of an import of the instance path (a reference, or a definition that is an instance root such as
-- `Players.LocalPlayer`) whose binding is the one visible at the usage line.
const function FindVisibleReferenceAlias(Site: Site, Source: string): string?
	const Structure = Site.Cache.Structure

	if not Structure then
		return nil
	end

	const Identity = DocumentStructure.GetSourceIdentity("Reference", Source)
	local Alias: string?

	-- A definition's identity is its name, so it is matched by its source.
	const function Visit(Record: DocumentStructure.ImportRecord): boolean
		const Matches = if Record.Kind == "Definition"
			then `Reference:{Record.Source}` == Identity
			else Record.Kind == "Reference" and Record.Identity == Identity

		if Matches and Structure:GetVisibleBindingLine(Record.Name, Site.CursorLine) == Record.Position.x then
			Alias = Record.Name

			return true
		end

		return false
	end

	Structure:ForEachImports(nil, Visit)

	return Alias
end

-- Returns the expression that reaches a service and the declaration to add, or nil when none is needed.
-- A service is declared under its custom alias or cased name; when that name is taken it is reached inline.
const function BuildServiceImport(Site: Site, ServiceName: string): (string, string?)
	if const VisibleAlias = FindVisibleServiceAlias(Site, ServiceName) then
		return VisibleAlias, nil
	end

	const LocalName = ReadServiceLocalName(Site.Settings, ServiceName)

	if not LocalName then
		return "workspace", nil
	end

	if IsNameTaken(Site, LocalName) then
		return ImportSource.BuildRootExpression(Site.Options, ServiceName), nil
	end

	return LocalName, BuildDeclaration(Site.Settings, "Service", LocalName, ImportSource.BuildServiceExpression(Site.Options, ServiceName), ServiceName)
end

return {
	BuildDeclaration = BuildDeclaration,
	BuildRequireDeclaration = BuildRequireDeclaration,
	BuildServiceImport = BuildServiceImport,
	FindVisibleReferenceAlias = FindVisibleReferenceAlias,
	FindVisibleServiceAlias = FindVisibleServiceAlias,
	HasVisibleBinding = HasVisibleBinding,
	IsNameTaken = IsNameTaken,
	ReadCaseMode = ReadCaseMode,
	ReadCasedAlias = ReadCasedAlias,
	ReadServiceLocalName = ReadServiceLocalName,
}
