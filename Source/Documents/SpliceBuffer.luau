--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Resizes a per-line buffer when an edit replaces lines with a different number of lines.
        Values before and after the edited lines are kept; inserted values start zeroed.
]]

const function SpliceBuffer(
	Values: buffer,
	BytesPerValue: number,
	StartLine: number,
	RemoveCount: number,
	InsertCount: number
): buffer
	const OldCount = buffer.len(Values) // BytesPerValue
	const Next = buffer.create((OldCount - RemoveCount + InsertCount) * BytesPerValue)
	const PrefixCount = StartLine - 1
	const SuffixStart = StartLine + RemoveCount
	const SuffixCount = OldCount - SuffixStart + 1

	if PrefixCount > 0 then
		buffer.copy(Next, 0, Values, 0, PrefixCount * BytesPerValue)
	end

	if SuffixCount > 0 then
		buffer.copy(
			Next,
			(StartLine + InsertCount - 1) * BytesPerValue,
			Values,
			(SuffixStart - 1) * BytesPerValue,
			SuffixCount * BytesPerValue
		)
	end

	return Next
end

return SpliceBuffer
