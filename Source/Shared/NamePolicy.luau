--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Validates import identifiers and applies the configured casing policy.
        Is pure policy logic; it does not read settings or persist names.
]]

export type CaseMode = "Automatic" | "Pascal" | "Camel" | "Snake"

const Keywords = {
	["and"] = true,
	["break"] = true,
	["do"] = true,
	["else"] = true,
	["elseif"] = true,
	["end"] = true,
	["false"] = true,
	["for"] = true,
	["function"] = true,
	["if"] = true,
	["in"] = true,
	["local"] = true,
	["nil"] = true,
	["not"] = true,
	["or"] = true,
	["repeat"] = true,
	["return"] = true,
	["then"] = true,
	["true"] = true,
	["until"] = true,
	["while"] = true,
}

-- Globals an import binding must not shadow: later generated code reads them.
const ShadowedGlobals = {
	["game"] = true,
	["script"] = true,
	["workspace"] = true,
}

-- Members of Instance (every class has them) that a dot index would read instead of a child with the same name: every
-- property, method and event scripts can reach, as Studio's ReflectionService lists them for Instance.
const InstanceMembers = {
	AddTag = true,
	AncestryChanged = true,
	Archivable = true,
	AttributeChanged = true,
	Capabilities = true,
	Changed = true,
	ChildAdded = true,
	ChildRemoved = true,
	ClassName = true,
	ClearAllChildren = true,
	Clone = true,
	DescendantAdded = true,
	DescendantRemoving = true,
	Destroy = true,
	Destroying = true,
	FindFirstAncestor = true,
	FindFirstAncestorOfClass = true,
	FindFirstAncestorWhichIsA = true,
	FindFirstChild = true,
	FindFirstChildOfClass = true,
	FindFirstChildWhichIsA = true,
	FindFirstDescendant = true,
	GetActor = true,
	GetAttribute = true,
	GetAttributeChangedSignal = true,
	GetAttributes = true,
	GetChildren = true,
	GetDebugId = true,
	GetDescendants = true,
	GetFullName = true,
	GetPropertyChangedSignal = true,
	GetStyled = true,
	GetStyledPropertyChangedSignal = true,
	GetTags = true,
	HasTag = true,
	IsA = true,
	IsAncestorOf = true,
	IsDescendantOf = true,
	IsInSandbox = true,
	IsPropertyModified = true,
	Name = true,
	Parent = true,
	PredictionMode = true,
	QueryDescendants = true,
	Remove = true,
	RemoveTag = true,
	ResetPropertyToDefault = true,
	Sandboxed = true,
	SetAttribute = true,
	StyledPropertiesChanged = true,
	WaitForChild = true,
	["archivable"] = true,
	["childAdded"] = true,
	["children"] = true,
	["className"] = true,
	["clone"] = true,
	["destroy"] = true,
	["findFirstChild"] = true,
	["getChildren"] = true,
	["isA"] = true,
	["isDescendantOf"] = true,
	["numExpectedDirectChildren"] = true,
	["remove"] = true,
}

const function NormalizeCaseMode(Value: string?): CaseMode
	return if Value == "Pascal" or Value == "Camel" or Value == "Snake" then Value else "Automatic"
end

const function IsIdentifier(Name: string): boolean
	return string.find(Name, "^[%a_][%w_]*$") ~= nil
end

const function IsKeyword(Name: string): boolean
	return Keywords[Name] == true
end

-- Whether `.Name` indexes a child of that name: Name is an identifier, no keyword, and no Instance member.
const function IsDotName(Name: string): boolean
	return IsIdentifier(Name) and not Keywords[Name] and not InstanceMembers[Name]
end

-- A word starts at an uppercase letter after a lowercase letter or digit, or at the last capital of an acronym (`HTTPService`).
-- Neither rule can insert an underscore inside a match of the other, so the two passes see the same boundaries.
const function ToSnakeCase(Name: string): string
	const Words = string.gsub(Name, "([%l%d])(%u)", "%1_%2")
	const Acronyms = string.gsub(Words, "(%u)(%u%l)", "%1_%2")

	return string.lower(Acronyms)
end

const function ApplyCase(Name: string, Mode: CaseMode): string
	if Mode == "Pascal" then
		return `{string.upper(string.sub(Name, 1, 1))}{string.sub(Name, 2)}`
	elseif Mode == "Camel" then
		return `{string.lower(string.sub(Name, 1, 1))}{string.sub(Name, 2)}`
	elseif Mode == "Snake" then
		return ToSnakeCase(Name)
	end

	return Name
end

-- Returns Name when it is an identifier, or with spaces and dashes replaced by underscores when that makes it one.
const function ToIdentifier(Name: string): string?
	if IsIdentifier(Name) then
		return Name
	elseif string.find(Name, "^[%a_ %-][%w_ %-]*$") then
		const Identifier = string.gsub(Name, "[ %-]", "_")

		return Identifier
	end

	return nil
end

-- A cased alias that is a keyword or a shadowed global gets a trailing underscore, which no reserved name has.
const function ToImportAlias(Name: string, Mode: CaseMode): string?
	const Identifier = ToIdentifier(Name)

	if not Identifier then
		return nil
	end

	const Alias = ApplyCase(Identifier, Mode)

	return if Keywords[Alias] or ShadowedGlobals[Alias] then `{Alias}_` else Alias
end

return {
	IsDotName = IsDotName,
	IsIdentifier = IsIdentifier,
	IsKeyword = IsKeyword,
	NormalizeCaseMode = NormalizeCaseMode,
	ToIdentifier = ToIdentifier,
	ToImportAlias = ToImportAlias,
}
