--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Builds the text edit that completes the typed word and converts edits to the document's multi-edit shape.

    Side Effects:
        BuildReplaceEdit stores the typed word's range on the context, so every edit of one request shares it.
]]

const CompletionContext = require("./Context")

export type TextEdit = CompletionContext.TextEdit

type MultiEdit = {
	NewText: string,
	StartLine: number,
	StartCharacter: number,
	EndLine: number,
	EndCharacter: number,
}

const function BuildReplaceEdit(Context: CompletionContext.Result, Text: string): TextEdit
	const Range = Context.ReplaceRange or {
		["start"] = {
			["line"] = Context.Position.Line,
			["character"] = Context.Position.Character - Context.ReplaceLength,
		},
		["end"] = {
			["line"] = Context.Position.Line,
			["character"] = Context.Position.Character,
		},
	}

	Context.ReplaceRange = Range

	return {
		["newText"] = Text,
		["replace"] = Range,
	}
end

const function ToMultiEdit(Edit: TextEdit): MultiEdit
	const Range = Edit.replace

	return {
		NewText = Edit.newText,
		StartLine = Range.start.line,
		StartCharacter = Range.start.character,
		EndLine = Range["end"].line,
		EndCharacter = Range["end"].character,
	}
end

return {
	BuildReplaceEdit = BuildReplaceEdit,
	ToMultiEdit = ToMultiEdit,
}
