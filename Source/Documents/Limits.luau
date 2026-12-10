--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Defines the document size policy and decides whether a document is oversized.
        Oversized documents keep their text but are excluded from structure indexing.
]]

const SettingsStore = require("@Settings/Store")
const Schema = require("@Settings/Schema")

export type Size = {
	Characters: number,
	Lines: number,
	Oversized: boolean,
}

export type Policy = {
	MaxCharacters: number,
	MaxLines: number,
}

-- The settings schema owns the default limits.
const function ReadDefault(Key: string): number
	const Entry = Schema.Get(Key)
	const Default = if Entry then Entry.Default else nil

	if type(Default) ~= "number" then
		error(`Setting {Key} needs a number default`)
	end

	return Default
end

const DefaultPolicy = {
	MaxCharacters = ReadDefault("MaxDocumentCharacters"),
	MaxLines = ReadDefault("MaxDocumentLines"),
}

const function ReadNumber(Value: Schema.Value, Fallback: number): number
	return if type(Value) == "number" and math.isfinite(Value) and Value >= 0 then Value else Fallback
end

const function ReadPolicy(Settings: SettingsStore.Store): Policy
	return {
		MaxCharacters = ReadNumber(Settings:Get("MaxDocumentCharacters"), DefaultPolicy.MaxCharacters),
		MaxLines = ReadNumber(Settings:Get("MaxDocumentLines"), DefaultPolicy.MaxLines),
	}
end

const function Measure(Lines: {string}, Characters: number, Policy: Policy?): Size
	const ActivePolicy = Policy or DefaultPolicy

	return {
		Characters = Characters,
		Lines = #Lines,
		Oversized = Characters > ActivePolicy.MaxCharacters or #Lines > ActivePolicy.MaxLines,
	}
end

return {
	Measure = Measure,
	ReadPolicy = ReadPolicy,
}
