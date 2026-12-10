--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Finds and rewrites the root identifiers of a Luau expression: words outside string literals that are not
        member names after `.` or `:`. Definitions use it to swap import names for <$N> placeholders and to rename the
        definitions an expression reads.

    Design Notes:
        An unterminated string runs to the end of the expression.
]]

-- Quote characters mapped to the pattern that finds the next escape or closing character of such a string.
const StringEnds = {
	["\""] = "[\\\"]",
	["'"] = "[\\']",
	["`"] = "[\\`]",
}

-- Code outside strings with each root word replaced by Visit's result (kept when Visit returns nil).
const function MapCode(Code: string, Visit: (Word: string) -> string?): string
	const Parts: {string} = {}
	local Position = 1

	while true do
		const WordStart, WordEnd = string.find(Code, "[%w_]+", Position)

		if not WordStart or not WordEnd then
			break
		end

		const Word = string.sub(Code, WordStart, WordEnd)
		const Previous = string.sub(Code, WordStart - 1, WordStart - 1)
		const IsRoot = Previous ~= "." and Previous ~= ":" and string.find(Word, "^[%a_]") ~= nil

		Parts[#Parts + 1] = string.sub(Code, Position, WordStart - 1)
		Parts[#Parts + 1] = if IsRoot then Visit(Word) or Word else Word
		Position = WordEnd + 1
	end

	Parts[#Parts + 1] = string.sub(Code, Position)

	return table.concat(Parts)
end

-- Expression with each root identifier replaced by Visit's result (kept when Visit returns nil).
const function Map(Expression: string, Visit: (Word: string) -> string?): string
	const Parts: {string} = {}
	local Start = 1

	while const Open = string.find(Expression, "[\"'`]", Start) do
		const Pattern = StringEnds[string.sub(Expression, Open, Open)]
		local Close = Open

		while true do
			const Found = string.find(Expression, Pattern, Close + 1)

			if not Found then
				Close = #Expression

				break
			end

			Close = Found

			if string.sub(Expression, Found, Found) ~= "\\" then
				break
			end

			Close += 1
		end

		Parts[#Parts + 1] = MapCode(string.sub(Expression, Start, Open - 1), Visit)
		Parts[#Parts + 1] = string.sub(Expression, Open, Close)
		Start = Close + 1
	end

	Parts[#Parts + 1] = MapCode(string.sub(Expression, Start), Visit)

	return table.concat(Parts)
end

-- Expression with the root identifiers named in Replacements replaced.
const function Replace(Expression: string, Replacements: {[string]: string}): string
	const function Visit(Word: string): string?
		return Replacements[Word]
	end

	return Map(Expression, Visit)
end

-- The root identifiers Expression reads.
const function Roots(Expression: string): {[string]: boolean}
	const Found: {[string]: boolean} = {}

	const function Visit(Word: string): string?
		Found[Word] = true

		return nil
	end

	Map(Expression, Visit)

	return Found
end

return {
	Map = Map,
	Replace = Replace,
	Roots = Roots,
}
