--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns source lines, character counts, size limits, and application of editor changes.
        Does not interpret Luau syntax or update project candidates.

    Invariants:
        - Character counts match the current line contents after every applied change.
]]

const Limits = require("./Limits")

export type Position = {
	line: number,
	character: number,
}

export type Range = {
	start: Position,
	["end"]: Position,
}

export type Change = {
	range: Range,
	text: string,
}

export type Changes = {Change}

export type Text = {
	Lines: {string},
	CharacterCount: number,
	Size: Limits.Size,
	ApplyChange: (Text, Change) -> (),
	Fork: (Text) -> Text,
}

const NewLine = "\n"

const function CountRemovedCharacters(Lines: {string}, Change: Change): number
	const StartPosition = Change.range.start
	const EndPosition = Change.range["end"]
	const StartLine = StartPosition.line
	const EndLine = EndPosition.line

	if StartLine == EndLine then
		return EndPosition.character - StartPosition.character
	end

	local Count = #(Lines[StartLine] or "") - StartPosition.character + 1

	Count += EndPosition.character - 1
	Count += EndLine - StartLine

	for Line = StartLine + 1, EndLine - 1 do
		Count += #(Lines[Line] or "")
	end

	return Count
end

const function ApplyChange(self: Text, Change: Change)
	const StartPosition = Change.range.start
	const EndPosition = Change.range["end"]
	const CurrentLines = self.Lines
	const StartLine = StartPosition.line
	const EndLine = EndPosition.line
	const RemovedCharacters = CountRemovedCharacters(CurrentLines, Change)
	const Prefix = string.sub(CurrentLines[StartLine] or "", 1, StartPosition.character - 1)
	const Suffix = string.sub(CurrentLines[EndLine] or "", EndPosition.character)

	self.CharacterCount += #Change.text - RemovedCharacters

	if StartLine == EndLine and not string.find(Change.text, NewLine, 1, true) then
		CurrentLines[StartLine] = `{Prefix}{Change.text}{Suffix}`

		return
	end

	const InsertLines = string.split(Change.text, NewLine)
	const InsertCount = #InsertLines
	const LineCount = #CurrentLines
	const NextLineCount = StartLine - 1 + InsertCount + math.max(0, LineCount - EndLine)

	-- The lines after the change move in place to follow the inserted ones; a shrinking text drops its last slots.
	if InsertCount ~= EndLine - StartLine + 1 then
		table.move(CurrentLines, EndLine + 1, LineCount, StartLine + InsertCount, CurrentLines)

		for Line = LineCount, NextLineCount + 1, -1 do
			CurrentLines[Line] = nil
		end
	end

	if InsertCount == 1 then
		CurrentLines[StartLine] = `{Prefix}{InsertLines[1]}{Suffix}`
	else
		CurrentLines[StartLine] = `{Prefix}{InsertLines[1]}`
		table.move(InsertLines, 2, InsertCount - 1, StartLine + 1, CurrentLines)
		CurrentLines[StartLine + InsertCount - 1] = `{InsertLines[InsertCount]}{Suffix}`
	end
end

-- An independent copy that changes apply to without touching this text.
const function Fork(self: Text): Text
	const Copy = table.clone(self)

	Copy.Lines = table.clone(self.Lines)

	return Copy
end

const function FromText(Text: string, Policy: Limits.Policy?): Text
	const Lines = string.split(Text, NewLine)

	return {
		Lines = Lines,
		CharacterCount = #Text,
		Size = Limits.Measure(Lines, #Text, Policy),
		ApplyChange = ApplyChange,
		Fork = Fork,
	}
end

return FromText
