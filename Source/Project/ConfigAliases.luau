--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Reads require aliases from the `.config` ModuleScripts above a script and formats `@Alias/Path` requires.
        Does not decide when an alias require is preferred over another require form.

    Invariants:
        - The nearest `.config` above the script that defines an alias wins; alias names ignore case.
        - A script never sees a `.config` among its own children.
        - Alias values are relative to the folder holding the `.config`, or start with `@game` or another alias.
        - An alias value starting with another alias resolves it from the `.config` defining the value and its
          ancestors, not from the configs the script sees.
        - Alias names hold only letters, digits, `-`, `_` and `.`; `self`, `game`, `.` and `..` are not aliases.
]]

const ConfigSource = require("./ConfigSource")

const StringPath = require("@Shared/StringPath")

const MaxAliasDepth = 8

export type Alias = {
	Name: string,
	Root: Instance,
	IsAbsolute: boolean,
}

type AliasValue = {
	Name: string,
	Value: string,
}

type ParsedConfig = {
	Source: string,
	Values: {[string]: AliasValue},
}

type VisibleValue = AliasValue & {
	Folder: Instance,
}

const ParsedConfigs: {[ModuleScript]: ParsedConfig} = {}

const function IsAliasName(Name: string): boolean
	const Key = string.lower(Name)

	return string.find(Name, "^[%w%-_%.]+$") ~= nil and Key ~= "." and Key ~= ".." and Key ~= "self" and Key ~= "game"
end

-- Maps each lowercased alias name in `luau.aliases` to its entry; a later field wins over an earlier one.
const function ParseAliases(Source: string): {[string]: AliasValue}
	const Aliases = ConfigSource.ReadField(ConfigSource.ReadField(ConfigSource.Parse(Source), "luau"), "aliases")
	const Values: {[string]: AliasValue} = {}

	if type(Aliases) ~= "table" then
		return Values
	end

	for _, Field in Aliases do
		if not IsAliasName(Field.Key) then
			continue
		end

		const Value = Field.Value

		Values[string.lower(Field.Key)] = if type(Value) == "string" then {Name = Field.Key, Value = Value} else nil
	end

	return Values
end

const function ReadConfig(Config: ModuleScript): {[string]: AliasValue}
	const Source = Config.Source
	const Cached = ParsedConfigs[Config]

	if Cached and Cached.Source == Source then
		return Cached.Values
	end

	const Values = ParseAliases(Source)

	ParsedConfigs[Config] = {Source = Source, Values = Values}

	return Values
end

-- Collects the aliases defined by the `.config` in Folder and in each of its ancestors, the nearest winning.
const function ReadVisibleValues(Folder: Instance?): {[string]: VisibleValue}
	const Visible: {[string]: VisibleValue} = {}
	local Current = Folder

	while Current do
		const Config = Current:FindFirstChild(".config")

		if Config and Config:IsA("ModuleScript") then
			for Key, Entry in ReadConfig(Config) do
				if not Visible[Key] then
					Visible[Key] = {Name = Entry.Name, Value = Entry.Value, Folder = Current}
				end
			end
		end

		Current = Current.Parent
	end

	return Visible
end

const function FindRoot(Object: Instance): Instance
	local Current = Object

	while const Parent = Current.Parent do
		Current = Parent
	end

	return Current
end

const function ResolveValue(Entry: VisibleValue, Depth: number): (Instance?, boolean)
	const Prefix, Remainder = string.match(Entry.Value, "^@([^/]+)/?(.*)$")
	local Current: Instance? = Entry.Folder
	local IsAbsolute = false
	local Rest = Entry.Value

	if Prefix and Remainder then
		const Key = string.lower(Prefix)

		if Key == "game" then
			Current = FindRoot(Entry.Folder)
			IsAbsolute = true
		elseif const Target = if Depth < MaxAliasDepth then ReadVisibleValues(Entry.Folder)[Key] else nil then
			Current, IsAbsolute = ResolveValue(Target, Depth + 1)
		else
			return nil, false
		end

		Rest = Remainder
	end

	for Segment in string.gmatch(Rest, "[^/]+") do
		if not Current then
			return nil, false
		elseif Segment == ".." then
			Current = Current.Parent
		elseif Segment ~= "." then
			Current = Current:FindFirstChild(Segment)
		end
	end

	return Current, IsAbsolute
end

const function IsBefore(Left: Alias, Right: Alias): boolean
	return Left.Name < Right.Name
end

--[=[
	Returns the aliases visible to `Script` with their resolved roots, sorted by name.
	Aliases whose value does not resolve to an instance are left out.
]=]
const function Read(Script: Instance): {Alias}
	const Aliases: {Alias} = {}

	for _, Entry in ReadVisibleValues(Script.Parent) do
		const Root, IsAbsolute = ResolveValue(Entry, 0)

		if Root then
			Aliases[#Aliases + 1] = {Name = Entry.Name, Root = Root, IsAbsolute = IsAbsolute}
		end
	end

	table.sort(Aliases, IsBefore)

	return Aliases
end

--[=[
	Formats the require string reaching `Target` through the alias with the deepest root.
	Aliases resolved through `@game` are skipped unless `AllowAbsolute` is true.
	There is none when every alias path holds a name that cannot be a require string segment.
]=]
const function Format(Aliases: {Alias}, Target: Instance, AllowAbsolute: boolean): string?
	local Best: string?
	local BestDepth = math.huge

	for _, Alias in Aliases do
		if Alias.IsAbsolute and not AllowAbsolute then
			continue
		end

		const Names: {string} = {}
		local Current: Instance? = Target

		while Current and Current ~= Alias.Root do
			table.insert(Names, 1, Current.Name)
			Current = Current.Parent
		end

		if not Current or #Names >= BestDepth then
			continue
		end

		if const Path = StringPath.JoinRequirePath(`@{Alias.Name}`, Names) then
			Best = Path
			BestDepth = #Names
		end
	end

	return Best
end

return {
	Format = Format,
	Read = Read,
}
