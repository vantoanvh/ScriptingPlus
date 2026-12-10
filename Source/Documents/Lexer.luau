--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Tracks per-line lexical state (code, string, long string, long comment, interpolated string) and whether
        each line holds code.
        Rewrites line text with comments and strings removed.

    Invariants:
        - Metadata buffers are indexed by line and always hold one entry per document line.
        - A line's end state is a function of its text and start state only, so updates stop once states settle.
        - An interpolated string is one string, including the code in its braces: a line that starts inside one
          holds no code until it closes, while a cursor in its braces is in code.
        - A plain code line starts in code and holds no string, comment or long bracket, so its code text is the
          line.

    Design Notes:
        An interpolated string can nest strings, comments and other interpolated strings in its braces, over
        several lines. Its nesting at a line boundary is a list of frames, interned so equal nestings share an id
        that the long-equals slot holds; the pool is shared by every document and only grows.
]]

const SpliceBuffer = require("./SpliceBuffer")

export type LineMeta = {
	StartStates: buffer,
	EndStates: buffer,
	StartLongEquals: buffer,
	EndLongEquals: buffer,
	-- Per line: NoCodeLine, MixedLine or PlainLine.
	LineKinds: buffer,
	LineCount: number,
}

const CodeState = 0
const CommentState = 2
const LongStringState = 3
const LongCommentState = 4
-- A quoted string that continues past the line break; the long-equals slot holds its quote byte.
const QuotedStringState = 5
-- An interpolated string that continues past the line break; the long-equals slot holds its interned nesting.
const TemplateState = 6
-- Frame kinds of an interpolated string's nesting, innermost last; a frame is Value * FrameKinds + Kind.
const TextFrame = 1
-- In the braces of an interpolation; Value counts the table braces opened inside them.
const CodeFrame = 2
-- In a quoted string continued past the line break inside braces; Value is its quote byte.
const QuotedFrame = 3
-- In a long string or long comment inside braces; Value is its number of equals signs.
const LongStringFrame = 4
const LongCommentFrame = 5
const FrameKinds = 8
const MaxContextId = 65535
-- Line kinds: no code, code mixed with strings or comments, and plain code.
const NoCodeLine = 0
const MixedLine = 1
const PlainLine = 2
-- Stands in for a string in code text: an operand, set apart so it never joins a neighbouring word.
const StringPlaceholder = " _ "
const BackslashByte = 92
const DoubleQuoteByte = 34
const SingleQuoteByte = 39
const BacktickByte = 96
const DashByte = 45
const LeftBracketByte = 91
const RightBracketByte = 93
const LeftBraceByte = 123
const RightBraceByte = 125
const EqualsByte = 61
-- The characters that can start a comment, a string or a long bracket; text between them is plain code. Scans
-- find the next with this pattern, which costs little when it is near.
const LexicalPattern = "[%-\"'`%[]"
-- The same characters plus the braces that nest inside an interpolation.
const InterpolationPattern = "[%-\"'`%[{}]"
-- The characters that end or escape each quoted string.
const QuoteStopPatterns = {
	[DoubleQuoteByte] = '[\\"]',
	[SingleQuoteByte] = "[\\']",
}

-- Every interpolated string nesting seen at a line boundary, by id, and the id of each.
const ContextFrames: {{number}} = {}
const ContextIds: {[string]: number} = {}
-- The nesting being scanned; scans never overlap, so one list serves them all.
const Frames: {number} = {}

-- Whether Text, starting in code, can hold a comment, a long bracket or (when asked) a quoted string. A bracket
-- opens a long one only before `[` or `=`, so a lone `[` is plain code. Plain searches for each are several times
-- faster than one search for LexicalPattern through text that holds none.
-- ReadLineState repeats these checks inline because a function call per line costs more than the scan.
const function HasLexicalMarker(Text: string, IncludeQuotes: boolean): boolean
	return string.find(Text, "--", 1, true) ~= nil
		or string.find(Text, "[[", 1, true) ~= nil
		or string.find(Text, "[=", 1, true) ~= nil
		or IncludeQuotes
			and (
				string.find(Text, '"', 1, true) ~= nil
				or string.find(Text, "'", 1, true) ~= nil
				or string.find(Text, "`", 1, true) ~= nil
			)
end

-- Returns the index after the closing long bracket and whether one was found.
const function ReadLongClose(Text: string, At: number, EqualsCount: number): (number, boolean)
	local Index = At

	while const BracketAt = string.find(Text, "]", Index, true) do
		local Matches = true

		for Offset = 1, EqualsCount do
			if string.byte(Text, BracketAt + Offset) ~= EqualsByte then
				Matches = false

				break
			end
		end

		if Matches and string.byte(Text, BracketAt + EqualsCount + 1) == RightBracketByte then
			return BracketAt + EqualsCount + 2, true
		end

		Index = BracketAt + 1
	end

	return #Text + 1, false
end

-- Returns the number of equals signs of a long bracket opening at At, or nil when none opens there.
const function ReadLongOpen(Text: string, At: number): number?
	if string.byte(Text, At) ~= LeftBracketByte then
		return nil
	end

	local Index = At + 1

	while string.byte(Text, Index) == EqualsByte do
		Index += 1
	end

	if string.byte(Text, Index) == LeftBracketByte then
		return Index - At - 1
	end

	return nil
end

-- Returns the index after the closing quote and whether one was found.
const function ReadQuotedClose(Text: string, At: number, QuoteByte: number): (number, boolean)
	const Pattern = QuoteStopPatterns[QuoteByte]
	local Index = At + 1

	while const Stop = string.find(Text, Pattern, Index) do
		if string.byte(Text, Stop) == QuoteByte then
			return Stop + 1, true
		end

		Index = Stop + 2
	end

	return math.max(Index, #Text + 1), false
end

-- Whether a quoted string left open at the end of Text continues on the next line: Text ends in an escaped line
-- break (an odd run of backslashes), or in `\z` followed only by whitespace.
const function ContinuesQuoted(Text: string): boolean
	if #(string.match(Text, "\\*$") or "") % 2 == 1 then
		return true
	end

	const Escapes = string.match(Text, "(\\+)z%s*$")

	return Escapes ~= nil and #Escapes % 2 == 1
end

-- Scans an interpolated string body after the backtick or `}` at At. Returns the index after the closing backtick
-- or the `{` that opens an interpolation, whether either was found, and whether it stopped at a `{`.
const function ReadTemplateClose(Text: string, At: number): (number, boolean, boolean)
	local Index = At + 1

	while Index <= #Text do
		const Byte = string.byte(Text, Index)

		if Byte == BackslashByte then
			Index += 2
		elseif Byte == BacktickByte then
			return Index + 1, true, false
		elseif Byte == LeftBraceByte then
			return Index + 1, true, true
		else
			Index += 1
		end
	end

	return Index, false, false
end

-- Returns the id of the nesting in Frames, interning it when new.
const function InternFrames(): number
	const Key = table.concat(Frames, ",")

	if const Id = ContextIds[Key] then
		return Id
	end

	const Id = #ContextFrames + 1

	assert(Id <= MaxContextId, "too many distinct interpolated string nestings")
	ContextFrames[Id] = table.clone(Frames)
	ContextIds[Key] = Id

	return Id
end

-- Sets Frames to the nesting with this id.
const function LoadFrames(Id: number)
	const Stored = ContextFrames[Id]

	table.clear(Frames)
	table.move(Stored, 1, #Stored, 1, Frames)
end

-- Scans an interpolated string from At in the nesting held by Frames until its outermost template closes.
-- Returns the index after the closing backtick, whether it closed, and, when it did not, whether the line end is
-- in code inside braces. Frames then holds the nesting the next line starts in; a string left open without an
-- escaped line break ends at the line end, as Luau rejects it, so Frames may be empty.
const function ScanTemplate(Text: string, At: number): (number, boolean, boolean)
	local Index = At

	while true do
		const Frame = Frames[#Frames]
		const Kind = Frame % FrameKinds
		const Value = Frame // FrameKinds

		if Kind == TextFrame then
			const NextIndex, Found, Interpolates = ReadTemplateClose(Text, Index - 1)

			if not Found then
				if not ContinuesQuoted(Text) then
					table.remove(Frames)
				end

				return #Text + 1, false, false
			end

			Index = NextIndex

			if Interpolates then
				Frames[#Frames + 1] = CodeFrame
			else
				table.remove(Frames)

				if #Frames == 0 then
					return Index, true, false
				end
			end
		elseif Kind == CodeFrame then
			const Special = string.find(Text, InterpolationPattern, Index)

			if not Special then
				return #Text + 1, false, true
			end

			const Byte = string.byte(Text, Special)

			Index = Special + 1

			if Byte == LeftBraceByte then
				Frames[#Frames] = Frame + FrameKinds
			elseif Byte == RightBraceByte then
				if Value == 0 then
					table.remove(Frames)
				else
					Frames[#Frames] = Frame - FrameKinds
				end
			elseif Byte == BacktickByte then
				Frames[#Frames + 1] = TextFrame
			elseif Byte == DoubleQuoteByte or Byte == SingleQuoteByte then
				const NextIndex, Closed = ReadQuotedClose(Text, Special, Byte)

				if not Closed then
					if ContinuesQuoted(Text) then
						Frames[#Frames + 1] = Byte * FrameKinds + QuotedFrame
					end

					return #Text + 1, false, false
				end

				Index = NextIndex
			elseif Byte == DashByte and string.byte(Text, Index) == DashByte then
				const OpenEquals = ReadLongOpen(Text, Index + 1)

				if not OpenEquals then
					return #Text + 1, false, false
				end

				const NextIndex, Closed = ReadLongClose(Text, Index + OpenEquals + 3, OpenEquals)

				if not Closed then
					Frames[#Frames + 1] = OpenEquals * FrameKinds + LongCommentFrame

					return #Text + 1, false, false
				end

				Index = NextIndex
			elseif const OpenEquals = if Byte == LeftBracketByte then ReadLongOpen(Text, Special) else nil then
				const NextIndex, Closed = ReadLongClose(Text, Special + OpenEquals + 2, OpenEquals)

				if not Closed then
					Frames[#Frames + 1] = OpenEquals * FrameKinds + LongStringFrame

					return #Text + 1, false, false
				end

				Index = NextIndex
			end
		elseif Kind == QuotedFrame then
			const NextIndex, Closed = ReadQuotedClose(Text, Index - 1, Value)

			if not Closed then
				if not ContinuesQuoted(Text) then
					table.remove(Frames)
				end

				return #Text + 1, false, false
			end

			table.remove(Frames)
			Index = NextIndex
		else
			const NextIndex, Closed = ReadLongClose(Text, Index, Value)

			if not Closed then
				return #Text + 1, false, false
			end

			table.remove(Frames)
			Index = NextIndex
		end
	end
end

-- ScanTemplate for an interpolated string whose opening backtick is just before At.
const function ScanOpenedTemplate(Text: string, At: number): (number, boolean, boolean)
	table.clear(Frames)
	Frames[1] = TextFrame

	return ScanTemplate(Text, At)
end

-- The state and long-equals slot of a line end that ScanTemplate left inside an interpolated string.
const function ReadOpenTemplateState(): (number, number)
	if #Frames == 0 then
		return CodeState, 0
	end

	return TemplateState, InternFrames()
end

-- Returns the state and long-bracket level a line ends in, and its line kind.
const function ReadLineState(Line: string, StartState: number, StartLongEquals: number): (number, number, number)
	if StartState == CodeState
		and not string.find(Line, "--", 1, true)
		and not string.find(Line, "[[", 1, true)
		and not string.find(Line, "[=", 1, true)
		and not string.find(Line, '"', 1, true)
		and not string.find(Line, "'", 1, true)
		and not string.find(Line, "`", 1, true)
	then
		return CodeState, 0, if string.find(Line, "[^ \t]") then PlainLine else NoCodeLine
	end

	local State = StartState
	local LongEquals = StartLongEquals
	local LineHasCode = false
	local Index = 1

	while Index <= #Line do
		if State == QuotedStringState then
			const NextIndex, Closed = ReadQuotedClose(Line, 0, LongEquals)

			if not Closed then
				if not ContinuesQuoted(Line) then
					State = CodeState
				end

				break
			end

			State = CodeState
			LongEquals = 0
			Index = NextIndex

			continue
		end

		if State == TemplateState then
			LoadFrames(LongEquals)

			const NextIndex, Closed = ScanTemplate(Line, Index)

			if not Closed then
				State, LongEquals = ReadOpenTemplateState()

				break
			end

			State = CodeState
			LongEquals = 0
			Index = NextIndex

			continue
		end

		if State == LongCommentState or State == LongStringState then
			const NextIndex, Closed = ReadLongClose(Line, Index, LongEquals)

			if not Closed then
				break
			end

			State = CodeState
			LongEquals = 0
			Index = NextIndex

			continue
		end

		const Special = string.find(Line, LexicalPattern, Index)

		if not LineHasCode then
			const First = string.find(Line, "[^ \t]", Index)

			LineHasCode = First ~= nil and (Special == nil or First < Special)
		end

		if not Special then
			break
		end

		Index = Special

		const Byte = string.byte(Line, Index)

		if Byte == DashByte and string.byte(Line, Index + 1) == DashByte then
			if const OpenEquals = ReadLongOpen(Line, Index + 2) then
				const NextIndex, Closed = ReadLongClose(Line, Index + OpenEquals + 4, OpenEquals)

				if not Closed then
					State = LongCommentState
					LongEquals = OpenEquals

					break
				end

				Index = NextIndex

				continue
			end

			State = CommentState

			break
		elseif Byte == BacktickByte then
			const NextIndex, Closed = ScanOpenedTemplate(Line, Index + 1)

			LineHasCode = true

			if not Closed then
				State, LongEquals = ReadOpenTemplateState()

				break
			end

			Index = NextIndex

			continue
		elseif Byte == DoubleQuoteByte or Byte == SingleQuoteByte then
			const NextIndex, Closed = ReadQuotedClose(Line, Index, Byte)

			LineHasCode = true

			if not Closed and ContinuesQuoted(Line) then
				State = QuotedStringState
				LongEquals = Byte

				break
			end

			Index = NextIndex

			continue
		elseif const OpenEquals = ReadLongOpen(Line, Index) then
			const NextIndex, Closed = ReadLongClose(Line, Index + OpenEquals + 2, OpenEquals)

			LineHasCode = true

			if not Closed then
				State = LongStringState
				LongEquals = OpenEquals
			end

			Index = NextIndex

			continue
		end

		-- A single dash, or a bracket that opens no long string.
		LineHasCode = true
		Index += 1
	end

	if State == CommentState then
		State = CodeState
	end

	if State == CodeState then
		LongEquals = 0
	end

	return State, LongEquals, if LineHasCode then MixedLine else NoCodeLine
end

-- Copies Text with every comment replaced by CommentReplacement and every long string by LongStringReplacement.
-- Quoted strings are replaced by QuoteReplacement when given, and kept verbatim otherwise. The rest of a string or
-- comment continued from an earlier line is replaced by CommentReplacement: its operand belongs to that line.
const function Rewrite(
	Text: string,
	StartState: number,
	StartLongEquals: number,
	CommentReplacement: string,
	LongStringReplacement: string,
	QuoteReplacement: string?
): string
	if StartState == CodeState and not HasLexicalMarker(Text, QuoteReplacement ~= nil) then
		return Text
	end

	const Output: {string} = {}
	local State = StartState
	local LongEquals = StartLongEquals
	local Index = 1
	local SegmentStart = 1

	while Index <= #Text do
		if State == QuotedStringState then
			const NextIndex, Closed = ReadQuotedClose(Text, 0, LongEquals)

			Output[#Output + 1] = CommentReplacement
			SegmentStart = NextIndex

			if not Closed then
				break
			end

			State = CodeState
			LongEquals = 0
			Index = NextIndex

			continue
		end

		if State == TemplateState then
			LoadFrames(LongEquals)

			const NextIndex, Closed = ScanTemplate(Text, Index)

			Output[#Output + 1] = CommentReplacement
			SegmentStart = NextIndex

			if not Closed then
				break
			end

			State = CodeState
			LongEquals = 0
			Index = NextIndex

			continue
		end

		if State == LongCommentState or State == LongStringState then
			Output[#Output + 1] = string.sub(Text, SegmentStart, Index - 1)
			Output[#Output + 1] = CommentReplacement

			const NextIndex, Closed = ReadLongClose(Text, Index, LongEquals)

			if not Closed then
				SegmentStart = #Text + 1

				break
			end

			State = CodeState
			LongEquals = 0
			Index = NextIndex
			SegmentStart = Index

			continue
		end

		const Special = string.find(Text, LexicalPattern, Index)

		if not Special then
			break
		end

		Index = Special

		const Byte = string.byte(Text, Index)

		if Byte == DashByte and string.byte(Text, Index + 1) == DashByte then
			Output[#Output + 1] = string.sub(Text, SegmentStart, Index - 1)
			Output[#Output + 1] = CommentReplacement
			SegmentStart = #Text + 1

			if const OpenEquals = ReadLongOpen(Text, Index + 2) then
				const NextIndex, Closed = ReadLongClose(Text, Index + OpenEquals + 4, OpenEquals)

				if Closed then
					Index = NextIndex
					SegmentStart = Index

					continue
				end
			end

			break
		elseif Byte == DoubleQuoteByte or Byte == SingleQuoteByte or Byte == BacktickByte then
			const NextIndex = if Byte == BacktickByte
				then ScanOpenedTemplate(Text, Index + 1)
				else ReadQuotedClose(Text, Index, Byte)

			if QuoteReplacement then
				Output[#Output + 1] = string.sub(Text, SegmentStart, Index - 1)
				Output[#Output + 1] = QuoteReplacement
				SegmentStart = NextIndex
			end

			Index = NextIndex
		elseif Byte == LeftBracketByte then
			if const OpenEquals = ReadLongOpen(Text, Index) then
				Output[#Output + 1] = string.sub(Text, SegmentStart, Index - 1)
				Output[#Output + 1] = LongStringReplacement

				const NextIndex, Closed = ReadLongClose(Text, Index + OpenEquals + 2, OpenEquals)

				if not Closed then
					SegmentStart = #Text + 1

					break
				end

				Index = NextIndex
				SegmentStart = Index
			else
				Index += 1
			end
		else
			Index += 1
		end
	end

	-- Brackets and quotes that needed no replacement leave the text as it was.
	if #Output == 0 then
		return Text
	elseif SegmentStart <= #Text then
		Output[#Output + 1] = string.sub(Text, SegmentStart)
	end

	return table.concat(Output)
end

-- Lexes Lines[FirstLine..] from the state the previous line ended in, rewriting the metadata in place.
-- Lines past NewEndLine stop the scan once their cached states already match. Returns the last line scanned.
const function Relex(Meta: LineMeta, Lines: {string}, FirstLine: number, NewEndLine: number): number
	const StartStates = Meta.StartStates
	const EndStates = Meta.EndStates
	const StartLongEquals = Meta.StartLongEquals
	const EndLongEquals = Meta.EndLongEquals
	const LineKinds = Meta.LineKinds
	local State = CodeState
	local LongEquals = 0

	if FirstLine > 1 then
		State = buffer.readu8(EndStates, FirstLine - 2)
		LongEquals = buffer.readu16(EndLongEquals, (FirstLine - 2) * 2)
	end

	for Line = FirstLine, #Lines do
		const NextState, NextLongEquals, LineKind = ReadLineState(Lines[Line], State, LongEquals)

		if Line > NewEndLine
			and buffer.readu8(StartStates, Line - 1) == State
			and buffer.readu8(EndStates, Line - 1) == NextState
			and buffer.readu16(StartLongEquals, (Line - 1) * 2) == LongEquals
			and buffer.readu16(EndLongEquals, (Line - 1) * 2) == NextLongEquals
			and buffer.readu8(LineKinds, Line - 1) == LineKind
		then
			return Line - 1
		end

		buffer.writeu8(StartStates, Line - 1, State)
		buffer.writeu8(EndStates, Line - 1, NextState)
		buffer.writeu16(StartLongEquals, (Line - 1) * 2, LongEquals)
		buffer.writeu16(EndLongEquals, (Line - 1) * 2, NextLongEquals)
		buffer.writeu8(LineKinds, Line - 1, LineKind)

		State = NextState
		LongEquals = NextLongEquals
	end

	return #Lines
end

const function Build(Lines: {string}): LineMeta
	const Meta = {
		StartStates = buffer.create(#Lines),
		EndStates = buffer.create(#Lines),
		StartLongEquals = buffer.create(#Lines * 2),
		EndLongEquals = buffer.create(#Lines * 2),
		LineKinds = buffer.create(#Lines),
		LineCount = #Lines,
	}

	Relex(Meta, Lines, 1, #Lines)

	return Meta
end

-- Re-lexes from FirstChangedLine through every inserted line, then until line states match the cached ones.
-- OldEndLine and OldLineCount describe the document before the edit. Returns the updated metadata (a new table
-- when the line count changed) and the last line whose state may have changed.
const function Update(
	Meta: LineMeta,
	Lines: {string},
	FirstChangedLine: number,
	OldEndLine: number,
	OldLineCount: number
): (LineMeta, number)
	const NewEndLine = OldEndLine + #Lines - OldLineCount

	if Meta.LineCount == #Lines then
		return Meta, Relex(Meta, Lines, FirstChangedLine, NewEndLine)
	end

	const RemoveCount = OldEndLine - FirstChangedLine + 1
	const InsertCount = NewEndLine - FirstChangedLine + 1
	const Resized = {
		StartStates = SpliceBuffer(Meta.StartStates, 1, FirstChangedLine, RemoveCount, InsertCount),
		EndStates = SpliceBuffer(Meta.EndStates, 1, FirstChangedLine, RemoveCount, InsertCount),
		StartLongEquals = SpliceBuffer(Meta.StartLongEquals, 2, FirstChangedLine, RemoveCount, InsertCount),
		EndLongEquals = SpliceBuffer(Meta.EndLongEquals, 2, FirstChangedLine, RemoveCount, InsertCount),
		LineKinds = SpliceBuffer(Meta.LineKinds, 1, FirstChangedLine, RemoveCount, InsertCount),
		LineCount = #Lines,
	}

	return Resized, Relex(Resized, Lines, FirstChangedLine, NewEndLine)
end

const function HasCode(Meta: LineMeta, Line: number): boolean
	return Line > 0 and Line <= Meta.LineCount and buffer.readu8(Meta.LineKinds, Line - 1) ~= NoCodeLine
end

-- Whether the line is plain code, which every rewrite of its text leaves as it is.
const function IsPlainLine(Meta: LineMeta, Line: number): boolean
	return buffer.readu8(Meta.LineKinds, Line - 1) == PlainLine
end

const function IsCodeStart(Meta: LineMeta, Line: number): boolean
	return Line > 0 and Line <= Meta.LineCount and buffer.readu8(Meta.StartStates, Line - 1) == CodeState
end

-- Whether the line ends outside any comment or string.
const function IsCodeEnd(Meta: LineMeta, Line: number): boolean
	return Line > 0 and Line <= Meta.LineCount and buffer.readu8(Meta.EndStates, Line - 1) == CodeState
end

const function ReadStartState(Meta: LineMeta, Line: number): (number, number)
	return buffer.readu8(Meta.StartStates, Line - 1), buffer.readu16(Meta.StartLongEquals, (Line - 1) * 2)
end

-- Whether the end of Text, a line prefix starting in StartState (code when nil), is in code rather than in a
-- comment or string. The braces of an interpolated string hold code, so their inside counts as code.
const function IsCodeAfter(Text: string, StartState: number?, StartLongEquals: number?): boolean
	local Index = 1

	if StartState == TemplateState and StartLongEquals then
		LoadFrames(StartLongEquals)

		const NextIndex, Closed, EndsInCode = ScanTemplate(Text, 1)

		if not Closed then
			return EndsInCode
		end

		Index = NextIndex
	elseif StartState == QuotedStringState and StartLongEquals then
		const NextIndex, Closed = ReadQuotedClose(Text, 0, StartLongEquals)

		if not Closed then
			return false
		end

		Index = NextIndex
	elseif StartLongEquals and (StartState == LongCommentState or StartState == LongStringState) then
		const NextIndex, Closed = ReadLongClose(Text, 1, StartLongEquals)

		if not Closed then
			return false
		end

		Index = NextIndex
	end

	while const Special = string.find(Text, LexicalPattern, Index) do
		const Byte = string.byte(Text, Special)

		if Byte == BacktickByte then
			const NextIndex, Closed, EndsInCode = ScanOpenedTemplate(Text, Special + 1)

			if not Closed then
				return EndsInCode
			end

			Index = NextIndex
		elseif Byte == DoubleQuoteByte or Byte == SingleQuoteByte then
			const NextIndex, Closed = ReadQuotedClose(Text, Special, Byte)

			if not Closed then
				return false
			end

			Index = NextIndex
		elseif Byte == DashByte and string.byte(Text, Special + 1) == DashByte then
			const OpenEquals = ReadLongOpen(Text, Special + 2)

			if not OpenEquals then
				return false
			end

			const NextIndex, Closed = ReadLongClose(Text, Special + OpenEquals + 4, OpenEquals)

			if not Closed then
				return false
			end

			Index = NextIndex
		elseif const OpenEquals = if Byte == LeftBracketByte then ReadLongOpen(Text, Special) else nil then
			const NextIndex, Closed = ReadLongClose(Text, Special + OpenEquals + 2, OpenEquals)

			if not Closed then
				return false
			end

			Index = NextIndex
		else
			Index = Special + 1
		end
	end

	return true
end

-- Text with each comment replaced by a space and each string by a placeholder token, so the code keeps one
-- operand where a string stood.
const function ReadCodeText(Text: string, StartState: number, StartLongEquals: number): string
	return Rewrite(Text, StartState, StartLongEquals, " ", StringPlaceholder, StringPlaceholder)
end

-- Text with comments and long strings removed; quoted strings stay.
const function StripComments(Text: string, StartState: number, StartLongEquals: number): string
	return Rewrite(Text, StartState, StartLongEquals, "", "", nil)
end

return {
	Build = Build,
	HasCode = HasCode,
	IsCodeStart = IsCodeStart,
	IsCodeEnd = IsCodeEnd,
	IsCodeAfter = IsCodeAfter,
	IsPlainLine = IsPlainLine,
	ReadCodeText = ReadCodeText,
	ReadStartState = ReadStartState,
	StripComments = StripComments,
	Update = Update,
}
