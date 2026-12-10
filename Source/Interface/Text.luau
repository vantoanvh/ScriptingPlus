--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Text helpers for labels and inputs: trimming, RichText escaping, search-match highlighting and
        case-insensitive matching.
]]

const Entities = {
	["&"] = "&amp;",
	["<"] = "&lt;",
	[">"] = "&gt;",
	['"'] = "&quot;",
	["'"] = "&apos;",
}

-- Search matches are marked with the accent at 30%, readable on both Studio themes.
const MarkOpen = `<mark color="#4781FF" transparency="0.7">`
const MarkClose = "</mark>"

const function Trim(Text: string): string
	return string.match(Text, "^%s*(.-)%s*$") or ""
end

const function Escape(Text: string): string
	return (string.gsub(Text, "[&<>\"']", Entities))
end

const function Matches(Haystack: string, Query: string): boolean
	return Query == "" or string.find(string.lower(Haystack), string.lower(Query), 1, true) ~= nil
end

-- Text as RichText with every case-insensitive occurrence of Query marked.
const function Highlight(Text: string, Query: string): string
	if Query == "" then
		return Escape(Text)
	end

	const LowerText = string.lower(Text)
	const LowerQuery = string.lower(Query)
	const Parts: {string} = {}
	local Position = 1

	while const Start = string.find(LowerText, LowerQuery, Position, true) do
		const Finish = Start + #Query - 1

		table.insert(Parts, Escape(string.sub(Text, Position, Start - 1)))
		table.insert(Parts, `{MarkOpen}{Escape(string.sub(Text, Start, Finish))}{MarkClose}`)
		Position = Finish + 1
	end

	table.insert(Parts, Escape(string.sub(Text, Position)))

	return table.concat(Parts)
end

return {
	Trim = Trim,
	Escape = Escape,
	Matches = Matches,
	Highlight = Highlight,
}
