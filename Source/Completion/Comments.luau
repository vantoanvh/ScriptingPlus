--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Normalizes configured import comments for planning and rendering.
        Does not decide where comments are inserted in a document.

    Invariants:
        - A configured line that starts with `--` is written exactly as typed, apart from surrounding whitespace;
          any other line gets `--` in front.
        - A comment is compared in its normalized form, so `-- Services` and `--Services` are the same comment.
]]

const SettingsStore = require("@Settings/Store")
const SettingsSnapshot = require("@Settings/Snapshot")

const SectionKeys = {
	Service = "ServiceComments",
	Reference = "InstanceComments",
	Module = "ModuleComments",
	Definition = "DefinitionComments",
}

const MainKey = "MainComments"

const function Trim(Text: string): string
	return string.match(Text, "^%s*(.-)%s*$") or ""
end

-- The text of a comment without its leading dashes and spaces.
const function ReadContent(Text: string): string
	local Content = Trim(Text)

	while string.sub(Content, 1, 2) == "--" do
		Content = Trim(string.sub(Content, 3))
	end

	return Content
end

-- Each line of the setting with text as the comment it writes.
const function ReadComments(Text: string): {string}
	const Comments: {string} = {}

	for Line in string.gmatch(Text, "[^\n]+") do
		const Trimmed = Trim(Line)

		if ReadContent(Trimmed) ~= "" then
			Comments[#Comments + 1] = if string.sub(Trimmed, 1, 2) == "--" then Trimmed else `--{Trimmed}`
		end
	end

	return Comments
end

-- A document or setting line in the normalized form of a managed comment, or nil when it is no `--` comment
-- with text.
const function Normalize(Text: string): string?
	const Trimmed = Trim(Text)
	const Content = ReadContent(Trimmed)

	return if string.sub(Trimmed, 1, 2) == "--" and Content ~= "" then `--{Content}` else nil
end

-- The comment lines that open a section of the given kind, or nil when none are configured.
const function GetLines(Settings: SettingsStore.Store, Kind: string): {string}?
	const Lines = ReadComments(SettingsSnapshot.GetString(Settings, SectionKeys[Kind] or SectionKeys.Definition, ""))

	return if #Lines > 0 then Lines else nil
end

-- The comment that closes the import block as one text, or nil when none is configured.
const function GetMain(Settings: SettingsStore.Store): string?
	const Lines = ReadComments(SettingsSnapshot.GetString(Settings, MainKey, ""))

	return if #Lines > 0 then table.concat(Lines, "\n") else nil
end

-- The normalized form of every comment line any section or the main comment can produce.
const function BuildManagedSet(Settings: SettingsStore.Store): {[string]: boolean}
	const Comments: {[string]: boolean} = {}

	for _, Key in SectionKeys do
		for _, Comment in ReadComments(SettingsSnapshot.GetString(Settings, Key, "")) do
			Comments[Normalize(Comment) :: string] = true
		end
	end

	for _, Comment in ReadComments(SettingsSnapshot.GetString(Settings, MainKey, "")) do
		Comments[Normalize(Comment) :: string] = true
	end

	return Comments
end

return {
	BuildManagedSet = BuildManagedSet,
	GetLines = GetLines,
	GetMain = GetMain,
	Normalize = Normalize,
	Trim = Trim,
}
