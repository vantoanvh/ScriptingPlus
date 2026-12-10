--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Converts persisted settings into the current schema and serializes normalized values back.
        Does not decide runtime behavior beyond schema normalization.

    Design Notes:
        Invalid or unsupported persisted values fall back to the schema default.
]]

const Schema = require("./Schema")

const LegacyCaseValues = {
	PascalCase = "Pascal",
	["camelCase"] = "Camel",
	["snake_case"] = "Snake",
}

const LegacySectionOrderValues = {
	DefinitionsEarly = "Definitions Early",
	ReferencesEarly = "References Early",
	ModulesEarly = "Modules Early",
}

const LegacyCaseKeys = {
	ServiceCase = true,
	ModuleCase = true,
	InstanceCase = true,
	DefinitionCase = true,
}

const PersistedCaseValues = {
	Pascal = "PascalCase",
	Camel = "camelCase",
	Snake = "snake_case",
}

export type RawSettings = {[string]: Schema.Variant}

export type MigratedSettings = {[string]: Schema.Value}

const function IsOption(Entry: Schema.Entry, Value: string): boolean
	if not Entry.Options then
		return false
	end

	for _, Option in Entry.Options do
		if Option.Key == Value then
			return true
		end
	end

	return false
end

const function Normalize(Entry: Schema.Entry, Value: Schema.Variant): Schema.Value
	if Value == nil then
		return Entry.Default
	elseif Entry.Kind == "Boolean" then
		return if type(Value) == "boolean" then Value else Entry.Default
	elseif Entry.Kind == "Number" then
		return if type(Value) == "number" and math.isfinite(Value) then Value else Entry.Default
	elseif Entry.Kind == "Text" then
		-- Empty text means unset when the entry has no default, so it is stored as the default.
		return if type(Value) == "string" and (Value ~= "" or Entry.Default ~= nil) then Value else Entry.Default
	elseif type(Value) == "string" then
		const CanonicalValue = LegacyCaseValues[Value] or LegacySectionOrderValues[Value] or Value

		return if IsOption(Entry, CanonicalValue) then CanonicalValue else Entry.Default
	end

	return Entry.Default
end

const function SerializeValue(Key: string, Value: Schema.Value): Schema.Variant
	if LegacyCaseKeys[Key] and type(Value) == "string" then
		return PersistedCaseValues[Value] or Value
	end

	return Value
end

const function Migrate(RawSettings: RawSettings?): MigratedSettings
	const Migrated: MigratedSettings = {}

	for _, Entry in Schema.Entries do
		Migrated[Entry.Key] = Normalize(Entry, if RawSettings then RawSettings[Entry.Key] else nil)
	end

	return Migrated
end

-- The values in their saved form.
const function Serialize(Values: MigratedSettings): RawSettings
	const Serialized: RawSettings = {}

	for Key, Value in Values do
		Serialized[Key] = SerializeValue(Key, Value)
	end

	return Serialized
end

-- The saved settings with Exported written over them. Every setting and list key is the store's, so it is taken
-- from Exported (absent there means absent: a setting whose saved form is nil, or a list back on its defaults);
-- keys only the saved settings know are kept.
const function Merge(RawSettings: RawSettings?, Exported: RawSettings): RawSettings
	const Merged: RawSettings = if RawSettings then table.clone(RawSettings) else {}

	for _, Entry in Schema.Entries do
		Merged[Entry.Key] = nil
	end

	for _, Key in Schema.ListKeys do
		Merged[Key] = nil
	end

	for Key, Value in Exported do
		Merged[Key] = Value
	end

	return Merged
end

return {
	Merge = Merge,
	Migrate = Migrate,
	Normalize = Normalize,
	Serialize = Serialize,
}
