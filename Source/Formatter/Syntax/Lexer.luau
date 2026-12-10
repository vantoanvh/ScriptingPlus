--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Splits Luau source into tokens, each with the trivia (whitespace and comments) around it, the way
        full-moon does, so that printing the tokens gives back the source and StyLua's layout reads the same trivia.
        Raises "line:column: problem" for source full-moon would refuse to tokenize.

    Design Notes:
        Trivia rules: a token's trailing trivia runs up to and including the first whitespace holding a new line;
        everything after that is leading trivia of the next token. A whitespace run starts at a space, tab or
        carriage return, takes following spaces and tabs, and ends after one new line, so indentation is always a
        separate piece from the new line before it. Interpolated strings switch modes through a brace stack: a
        `}` closing an interpolation reads the next string section.
        Bytes are scanned directly: every character with meaning is ASCII, so UTF-8 continuation bytes never match
        one, and any non-ASCII character outside strings and comments is refused, as full-moon does.
]]

const Tree = require("./Tree")

type Token = Tree.Token
type Trivia = Tree.Trivia
type TokenKind = Tree.TokenKind
type TriviaKind = Tree.TriviaKind

const Keywords = {
	["and"] = true,
	["break"] = true,
	["do"] = true,
	["else"] = true,
	["elseif"] = true,
	["end"] = true,
	["false"] = true,
	["for"] = true,
	["function"] = true,
	["if"] = true,
	["in"] = true,
	["local"] = true,
	["nil"] = true,
	["not"] = true,
	["or"] = true,
	["repeat"] = true,
	["return"] = true,
	["then"] = true,
	["true"] = true,
	["until"] = true,
	["while"] = true,
}

const NewLine = 10
const CarriageReturn = 13
const Space = 32
const Tab = 9
const Backslash = 92
const LeftBrace = 123
const RightBrace = 125
const Backtick = 96
const LeftBracket = 91
const RightBracket = 93
const Equals = 61
const Dot = 46
const Minus = 45
const Hash = 35

-- The 1-based line and column of a zero-based byte offset; columns count characters.
const function Locate(Source: string, Offset: number): (number, number)
	local Line = 1
	local LineStart = 1
	local Search = 1

	while true do
		const Found = string.find(Source, "\n", Search, true)

		if not Found or Found > Offset then
			break
		end

		Line += 1
		LineStart = Found + 1
		Search = Found + 1
	end

	return Line, (utf8.len(string.sub(Source, LineStart, Offset)) or Offset - LineStart + 1) + 1
end

const function Refuse(Source: string, Offset: number, Problem: string): never
	const Line, Column = Locate(Source, Offset)

	error(`{Line}:{Column}: {Problem}`, 0)
end

-- Scans one Source; Index is the 1-based position of the next byte.
const function Tokenize(Source: string): {Token}
	const Valid, InvalidAt = utf8.len(Source)

	if not Valid then
		Refuse(Source, (InvalidAt :: number) - 1, "invalid UTF-8")
	end

	const Length = #Source
	const Tokens: {Token} = {}
	const Braces: {boolean} = {}
	local Index = 1
	local Line = 1

	-- The end of a long bracket opened at Open (on the `[`), or nil when it is not one; Level counts the `=`.
	-- The last byte of the run Pattern matches at From (From - 1 for an empty run).
	const function RunEnd(Pattern: string, From: number): number
		return From + #(string.match(Source, Pattern, From) :: string) - 1
	end

	const function LongBracketEnd(Open: number): (number?, number)
		local Cursor = Open + 1

		while string.byte(Source, Cursor) == Equals do
			Cursor += 1
		end

		if string.byte(Source, Cursor) ~= LeftBracket then
			return nil, 0
		end

		const Level = Cursor - Open - 1
		const Closer = `]{string.rep("=", Level)}]`
		const Found = string.find(Source, Closer, Cursor + 1, true)

		if not Found then
			return Refuse(Source, Open - 1, "unclosed long bracket"), Level
		end

		return Found + #Closer - 1, Level
	end

	-- The end of a quoted string whose quote is at Open.
	const function QuotedStringEnd(Open: number): number
		const Quote = string.byte(Source, Open)
		local Cursor = Open + 1
		local Escaped = false
		local LineEscaped = false

		while Cursor <= Length do
			const Byte = string.byte(Source, Cursor)

			if Escaped then
				Escaped = false
				LineEscaped = true
			elseif Byte == Backslash then
				Escaped = true
			elseif Byte == NewLine or Byte == CarriageReturn then
				if not LineEscaped then
					break
				end

				LineEscaped = false
			elseif Byte == Quote then
				return Cursor
			end

			Cursor += 1
		end

		return Refuse(Source, Open - 1, "unclosed string")
	end

	-- The end of an interpolated string section starting at Open (a backtick or `}`), and whether it opens an
	-- interpolation.
	const function SectionEnd(Open: number): (number, boolean)
		local Cursor = Open + 1
		local Escaped = false
		local LineEscaped = false

		while Cursor <= Length do
			const Byte = string.byte(Source, Cursor)

			if not Escaped and not LineEscaped and (Byte == NewLine or Byte == CarriageReturn) then
				break
			end

			if Escaped then
				-- full-moon keeps the escape open after `\z`
				Escaped = Byte == 122
				LineEscaped = true
			elseif Byte == Backslash then
				if string.byte(Source, Cursor + 1) == 117 then
					Cursor += 1

					if string.byte(Source, Cursor + 1) == LeftBrace then
						Cursor += 1

						while Cursor + 2 <= Length and string.byte(Source, Cursor + 2) ~= RightBrace do
							Cursor += 1
						end
					end
				else
					Escaped = true
				end
			elseif Byte == NewLine or Byte == CarriageReturn then
				LineEscaped = false
			elseif Byte == LeftBrace then
				table.insert(Braces, true)

				return Cursor, true
			elseif Byte == Backtick then
				return Cursor, false
			end

			Cursor += 1
		end

		return Refuse(Source, Open - 1, "unclosed string"), false
	end

	-- The end of a number starting at Start (a digit, or a `.` before one).
	const function NumberEnd(Start: number): number
		const First = string.byte(Source, Start)
		const Second = string.byte(Source, Start + 1)

		if First == 48 and (Second == 120 or Second == 88) then
			const Last = RunEnd("^[%x_]*", Start + 2)

			if Last == Start + 1 then
				Refuse(Source, Start - 1, "invalid number")
			end

			return Last
		elseif First == 48 and (Second == 98 or Second == 66) then
			const Last = RunEnd("^[01_]*", Start + 2)

			if Last == Start + 1 then
				Refuse(Source, Start - 1, "invalid number")
			end

			return Last
		end

		-- A leading `.` does not count as the decimal point, as in full-moon.
		local Decimal = false
		local Cursor = Start + 1

		while Cursor <= Length do
			const Byte = string.byte(Source, Cursor)

			if (Byte >= 48 and Byte <= 57) or Byte == 95 then
				Cursor += 1
			elseif Byte == Dot then
				if Decimal then
					Refuse(Source, Start - 1, "invalid number")
				end

				Decimal = true
				Cursor += 1
			elseif Byte == 101 or Byte == 69 then
				Cursor += 1

				const Sign = string.byte(Source, Cursor)

				if Sign == 43 or Sign == Minus then
					Cursor += 1
				end

				if not string.find(Source, "^%d", Cursor) then
					Refuse(Source, Start - 1, "invalid number")
				end

				return RunEnd("^[%d_]*", Cursor)
			else
				break
			end
		end

		return Cursor - 1
	end

	-- The end of a comment whose `--` starts at Start, and whether it is a block comment.
	const function CommentEnd(Start: number): (number, boolean)
		if string.byte(Source, Start + 2) == LeftBracket then
			const Close = LongBracketEnd(Start + 2)

			if Close then
				return Close, true
			end
		end

		const NextLine = string.find(Source, "\n", Start + 2, true)

		return if NextLine then NextLine - 1 else Length, false
	end

	-- The end of the whitespace starting at Start: spaces and tabs after a space, tab or carriage return, then
	-- at most one new line (`\n` or `\r\n`); a lone `\n` is a piece of its own.
	const function WhitespaceEnd(Start: number): number
		if string.byte(Source, Start) == NewLine then
			return Start
		end

		const After = RunEnd("^[ \t]*", Start + 1) + 1
		const Byte = string.byte(Source, After)

		if Byte == NewLine then
			return After
		elseif Byte == CarriageReturn and string.byte(Source, After + 1) == NewLine then
			return After + 1
		end

		return After - 1
	end

	-- Reads the trivia piece at Index, if one starts there: its kind and last byte.
	const function ReadTrivia(): (TriviaKind?, number)
		const Byte = string.byte(Source, Index)

		if Byte == Space or Byte == Tab or Byte == CarriageReturn or Byte == NewLine then
			return "Whitespace", WhitespaceEnd(Index)
		elseif Byte == Minus and string.byte(Source, Index + 1) == Minus then
			const Last, Block = CommentEnd(Index)

			return if Block then "BlockComment" else "Comment", Last
		end

		return nil, 0
	end

	-- Reads the token at Index: its kind and last byte.
	const function ReadToken(): (TokenKind, number)
		const Byte = string.byte(Source, Index)

		if (Byte >= 97 and Byte <= 122) or (Byte >= 65 and Byte <= 90) or Byte == 95 then
			const Last = RunEnd("^[%w_]*", Index + 1)
			const Word = string.sub(Source, Index, Last)

			return if Keywords[Word] then "Symbol" else "Identifier", Last
		elseif Byte >= 48 and Byte <= 57 then
			return "Number", NumberEnd(Index)
		elseif Byte == 34 or Byte == 39 then
			return "String", QuotedStringEnd(Index)
		elseif Byte == Backtick then
			return "Interpolated", (SectionEnd(Index))
		elseif Byte == LeftBracket then
			const Next = string.byte(Source, Index + 1)

			if Next == LeftBracket or Next == Equals then
				const Close = LongBracketEnd(Index)

				if Close then
					return "String", Close
				end
			end

			return "Symbol", Index
		elseif Byte == LeftBrace then
			table.insert(Braces, false)

			return "Symbol", Index
		elseif Byte == RightBrace then
			if table.remove(Braces) == true then
				return "Interpolated", (SectionEnd(Index))
			end

			return "Symbol", Index
		elseif Byte == Dot then
			if string.byte(Source, Index + 1) == Dot then
				const Third = string.byte(Source, Index + 2)

				return "Symbol", if Third == Dot or Third == Equals then Index + 2 else Index + 1
			elseif string.find(Source, "^%d", Index + 1) then
				return "Number", NumberEnd(Index)
			end

			return "Symbol", Index
		elseif Byte == Minus then
			const Next = string.byte(Source, Index + 1)

			return "Symbol", if Next == Equals or Next == 62 then Index + 1 else Index
		elseif Byte == 126 then
			if string.byte(Source, Index + 1) ~= Equals then
				Refuse(Source, Index - 1, "invalid symbol ~")
			end

			return "Symbol", Index + 1
		elseif Byte == 47 then
			if string.byte(Source, Index + 1) == 47 then
				return "Symbol", if string.byte(Source, Index + 2) == Equals then Index + 2 else Index + 1
			end

			return "Symbol", if string.byte(Source, Index + 1) == Equals then Index + 1 else Index
		elseif Byte == 58 then
			return "Symbol", if string.byte(Source, Index + 1) == 58 then Index + 1 else Index
		elseif Byte == Equals or Byte == 60 or Byte == 62 or Byte == 43 or Byte == 42 or Byte == 37 or Byte == 94 then
			return "Symbol", if string.byte(Source, Index + 1) == Equals then Index + 1 else Index
		elseif
			Byte == 40
			or Byte == 41
			or Byte == RightBracket
			or Byte == 44
			or Byte == 59
			or Byte == Hash
			or Byte == 38
			or Byte == 124
			or Byte == 63
			or Byte == 64
		then
			return "Symbol", Index
		end

		const Character = string.match(Source, utf8.charpattern, Index) or string.char(Byte)

		return Refuse(Source, Index - 1, `unexpected character {Character}`), Index
	end

	const function CountLines(First: number, Last: number)
		for _ in string.gmatch(string.sub(Source, First, Last), "\n") do
			Line += 1
		end
	end

	const function TakeTrivia(Kind: TriviaKind, Last: number): Trivia
		const Piece = {Kind = Kind, Text = string.sub(Source, Index, Last), Start = Index - 1, End = Last}

		CountLines(Index, Last)
		Index = Last + 1

		return Piece
	end

	local Leading: {Trivia} = {}

	if string.byte(Source, 1) == Hash and string.byte(Source, 2) == 33 then
		const NextLine = string.find(Source, "\n", 1, true)

		table.insert(Leading, TakeTrivia("Shebang", if NextLine then NextLine - 1 else Length))
	end

	while true do
		while Index <= Length do
			const Kind, Last = ReadTrivia()

			if not Kind then
				break
			end

			table.insert(Leading, TakeTrivia(Kind, Last))
		end

		if Index > Length then
			table.insert(Tokens, {
				Kind = "Eof",
				Text = "",
				Leading = Leading,
				Trailing = {} :: {Trivia},
				Start = Length,
				End = Length,
				Line = Line,
				EndLine = Line,
			} :: Token)

			return Tokens
		end

		const Kind, Last = ReadToken()
		const StartLine = Line

		CountLines(Index, Last)

		const Token = {
			Kind = Kind,
			Text = string.sub(Source, Index, Last),
			Leading = Leading,
			Trailing = {} :: {Trivia},
			Start = Index - 1,
			End = Last,
			Line = StartLine,
			EndLine = Line,
		} :: Token

		Index = Last + 1

		-- Trailing trivia: horizontal whitespace and comments, up to and including the first new line.
		while Index <= Length do
			const TriviaKind, TriviaLast = ReadTrivia()

			if not TriviaKind then
				break
			end

			const Piece = TakeTrivia(TriviaKind, TriviaLast)

			table.insert(Token.Trailing, Piece)

			if TriviaKind == "Whitespace" and string.find(Piece.Text, "\n", 1, true) then
				break
			end
		end

		table.insert(Tokens, Token)
		Leading = {}
	end
end

return {
	Tokenize = Tokenize,
	Locate = Locate,
}
