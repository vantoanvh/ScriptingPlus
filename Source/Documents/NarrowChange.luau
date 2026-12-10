--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Narrows a change to the lines it alters, as changes that give the same text. Does not apply changes.

    Invariants:
        - Applying the returned changes in order to Lines gives the text the change gives.
        - The returned changes run last position first, each range in the text before any of them.

    Design Notes:
        An edit that rewrites a long span mostly writes lines back unchanged: an import edit must reach from the
        import block to the cursor, and a formatter rewrites the whole document. Lines the span keeps at its start
        and just above its last line drop out, and its last line, where the edit usually ends in changed text,
        becomes a change of its own, so applying the result costs what the edit alters rather than its span.
]]

const Buffer = require("./Buffer")

type Change = Buffer.Change

const function BuildChange(StartLine: number, StartCharacter: number, EndLine: number, EndCharacter: number, Text: string): Change
	return {
		["range"] = {
			["start"] = {["line"] = StartLine, ["character"] = StartCharacter},
			["end"] = {["line"] = EndLine, ["character"] = EndCharacter},
		},
		["text"] = Text,
	}
end

-- The change replacing old lines First..Last with NewLines From..To, either side possibly empty; Last is above the
-- last line of the document.
const function ReplaceLines(Lines: {string}, First: number, Last: number, NewLines: {string}, From: number, To: number): Change?
	if Last < First and To < From then
		return nil
	elseif Last < First then
		return BuildChange(First, 1, First, 1, `{table.concat(NewLines, "\n", From, To)}\n`)
	elseif To < From then
		return BuildChange(First, 1, Last + 1, 1, "")
	end

	return BuildChange(First, 1, Last, #Lines[Last] + 1, table.concat(NewLines, "\n", From, To))
end

const function NarrowChange(Lines: {string}, Change: Change): {Change}
	const Range = Change.range
	const StartLine = Range.start.line
	const EndLine = Range["end"].line

	if StartLine == EndLine or not string.find(Change.text, "\n", 1, true) then
		return {Change}
	end

	const EndText = Lines[EndLine] or ""
	const NewLines = string.split(Change.text, "\n")
	const Count = #NewLines

	NewLines[1] = `{string.sub(Lines[StartLine] or "", 1, Range.start.character - 1)}{NewLines[1]}`
	NewLines[Count] = `{NewLines[Count]}{string.sub(EndText, Range["end"].character)}`

	-- Kept lines leave out both last lines, which are compared on their own.
	const Limit = math.min(Count, EndLine - StartLine + 1) - 1
	local KeptAbove = 0
	local KeptBelow = 0

	while KeptAbove < Limit and NewLines[KeptAbove + 1] == Lines[StartLine + KeptAbove] do
		KeptAbove += 1
	end

	while KeptAbove + KeptBelow < Limit and NewLines[Count - 1 - KeptBelow] == Lines[EndLine - 1 - KeptBelow] do
		KeptBelow += 1
	end

	const Changes: {Change} = {}

	if NewLines[Count] ~= EndText then
		Changes[1] = BuildChange(EndLine, 1, EndLine, #EndText + 1, NewLines[Count])
	end

	if const Above = ReplaceLines(Lines, StartLine + KeptAbove, EndLine - 1 - KeptBelow, NewLines, KeptAbove + 1, Count - 1 - KeptBelow) then
		Changes[#Changes + 1] = Above
	end

	return Changes
end

return NarrowChange
