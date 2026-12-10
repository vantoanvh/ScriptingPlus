--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Colors Luau source as RichText with Studio's own script editor colors (its current settings, so an applied
        theme or an edited color shows here too): comments, strings, numbers, keywords, Luau keywords, booleans,
        built-ins, function names, methods, properties and operators. Used by the snippet editor and the definition
        previews, which also take their text, background, caret, current line and indent guide colors from Colors.

    Design Notes:
        RichText needs literal colors, so callers repaint through WatchColors when Studio's colors may have changed.
        A name after "." is a property, or a method when called; after ":" only a call is a method, since ":" also
        starts a type annotation. Keywords and built-ins used as members stay members.
]]

const Text = require("@Interface/Text")

export type Colors = {
	Text: Color3,
	Background: Color3,
	Keyword: Color3,
	LuauKeyword: Color3,
	Bool: Color3,
	Builtin: Color3,
	Number: Color3,
	String: Color3,
	Comment: Color3,
	Operator: Color3,
	FunctionName: Color3,
	Method: Color3,
	Property: Color3,
	Whitespace: Color3,
	CurrentLine: Color3,
}

const Keywords = {
	["and"] = true,
	["break"] = true,
	["do"] = true,
	["else"] = true,
	["elseif"] = true,
	["end"] = true,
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
	["until"] = true,
	["while"] = true,
}

-- Keywords Luau added to Lua, which Studio colors apart.
const LuauKeywords = {
	["const"] = true,
	["continue"] = true,
	["export"] = true,
	["type"] = true,
}

const Bools = {
	["true"] = true,
	["false"] = true,
}

const Builtins = {
	["game"] = true,
	["workspace"] = true,
	["script"] = true,
	["plugin"] = true,
	["self"] = true,
	["shared"] = true,
	["math"] = true,
	["string"] = true,
	["table"] = true,
	["task"] = true,
	["os"] = true,
	["coroutine"] = true,
	["buffer"] = true,
	["bit32"] = true,
	["utf8"] = true,
	["vector"] = true,
	["debug"] = true,
	["Instance"] = true,
	["Vector2"] = true,
	["Vector3"] = true,
	["CFrame"] = true,
	["Color3"] = true,
	["UDim"] = true,
	["UDim2"] = true,
	["Enum"] = true,
	["TweenInfo"] = true,
	["Ray"] = true,
	["RaycastParams"] = true,
	["NumberRange"] = true,
	["NumberSequence"] = true,
	["ColorSequence"] = true,
	["BrickColor"] = true,
	["typeof"] = true,
	["print"] = true,
	["warn"] = true,
	["error"] = true,
	["assert"] = true,
	["next"] = true,
	["select"] = true,
	["pcall"] = true,
	["xpcall"] = true,
	["require"] = true,
	["tostring"] = true,
	["tonumber"] = true,
	["rawget"] = true,
	["rawset"] = true,
	["rawequal"] = true,
	["unpack"] = true,
}

-- Operators read as one token, so ".." is not taken for a member access.
const LongOperators = {"^%.%.%.", "^%.%.=?", "^::", "^[=~<>]=", "^//=?", "^%->", "^[%+%-%*/%%%^]="}

const function Colors(): Colors
	const Studio = settings().Studio

	return {
		Text = Studio["Text Color"],
		Background = Studio["Background Color"],
		Keyword = Studio["Keyword Color"],
		LuauKeyword = Studio["Luau Keyword Color"],
		Bool = Studio["Bool Color"],
		Builtin = Studio["Built-in Function Color"],
		Number = Studio["Number Color"],
		String = Studio["String Color"],
		Comment = Studio["Comment Color"],
		Operator = Studio["Operator Color"],
		FunctionName = Studio["Function Name Color"],
		Method = Studio["Method Color"],
		Property = Studio["Property Color"],
		Whitespace = Studio["Whitespace Color"],
		CurrentLine = Studio["Current Line Highlight Color"],
	}
end

-- Calls Callback when Studio's editor colors may have changed (a theme switch or an edited color); returns a
-- function that stops watching.
const function WatchColors(Callback: () -> ()): () -> ()
	const Studio = settings().Studio
	const Theme = Studio.ThemeChanged:Connect(Callback)
	const Edited = Studio.Changed:Connect(function(Name: string)
		if string.sub(Name, -5) == "Color" then
			Callback()
		end
	end)

	return function()
		Theme:Disconnect()
		Edited:Disconnect()
	end
end

const function Paint(Color: Color3, Source: string): string
	return `<font color="#{Color:ToHex()}">{Text.Escape(Source)}</font>`
end

-- End of the quoted string starting at Start (inclusive); single-quoted strings stop at a line break.
const function QuotedEnd(Source: string, Start: number, Quote: string): number
	local Position = Start + 1

	while Position <= #Source do
		const Character = string.sub(Source, Position, Position)

		if Character == "\\" then
			Position += 2
		elseif Character == Quote then
			return Position
		elseif Character == "\n" and Quote ~= "`" then
			return Position - 1
		else
			Position += 1
		end
	end

	return #Source
end

-- End of the long bracket ([[ ]], [==[ ]==]) whose opening brackets start at Start, or nil when Start opens none.
const function LongEnd(Source: string, Start: number): number?
	const Equals = string.match(Source, "^%[(=*)%[", Start)

	if not Equals then
		return nil
	end

	const Close = `]{Equals}]`
	const CloseStart = string.find(Source, Close, Start + #Equals + 2, true)

	return if CloseStart then CloseStart + #Close - 1 else #Source
end

-- Length of the operator starting at Index.
const function OperatorLength(Source: string, Index: number): number
	for _, Pattern in LongOperators do
		if const Operator = string.match(Source, Pattern, Index) then
			return #Operator
		end
	end

	return 1
end

-- The color of the name Word ending at Finish, given the token before it.
const function NameColor(Palette: Colors, Source: string, Word: string, Finish: number, Previous: string): Color3?
	const Called = string.match(Source, "^%s*[%({\"'`]", Finish + 1) ~= nil

	if Previous == "." or (Previous == ":" and Called) then
		return if Called then Palette.Method else Palette.Property
	elseif Keywords[Word] then
		return Palette.Keyword
	elseif LuauKeywords[Word] then
		return Palette.LuauKeyword
	elseif Bools[Word] then
		return Palette.Bool
	elseif Previous == "function" then
		return Palette.FunctionName
	elseif Builtins[Word] then
		return Palette.Builtin
	elseif Called then
		return Palette.FunctionName
	end

	return nil
end

const function Highlight(Source: string): string
	const Palette = Colors()
	const Parts: {string} = {}
	local Previous = ""
	local Index = 1

	while Index <= #Source do
		const Character = string.sub(Source, Index, Index)
		local Finish = Index
		local Color: Color3? = nil

		if string.match(Character, "%s") then
			Finish = Index + #(string.match(Source, "^%s+", Index) :: string) - 1
		elseif string.sub(Source, Index, Index + 1) == "--" then
			Finish = LongEnd(Source, Index + 2) or (string.find(Source, "\n", Index, true) or #Source + 1) - 1
			Color = Palette.Comment
		elseif Character == '"' or Character == "'" or Character == "`" then
			Finish = QuotedEnd(Source, Index, Character)
			Color = Palette.String
		elseif const LongFinish = LongEnd(Source, Index) then
			Finish = LongFinish
			Color = Palette.String
		elseif const Number = string.match(Source, "^%d[%w_%.]*", Index) or string.match(Source, "^%.%d[%w_]*", Index) then
			Finish = Index + #Number - 1
			Color = Palette.Number
		elseif const Word = string.match(Source, "^[%a_][%w_]*", Index) then
			Finish = Index + #Word - 1
			Color = NameColor(Palette, Source, Word, Finish, Previous)
		else
			Finish = Index + OperatorLength(Source, Index) - 1
			Color = Palette.Operator
		end

		const Token = string.sub(Source, Index, Finish)

		table.insert(Parts, if Color then Paint(Color, Token) else Text.Escape(Token))

		if not string.match(Character, "%s") then
			Previous = Token
		end

		Index = Finish + 1
	end

	return `<font color="#{Palette.Text:ToHex()}">{table.concat(Parts)}</font>`
end

return {
	Highlight = Highlight,
	Colors = Colors,
	WatchColors = WatchColors,
}
