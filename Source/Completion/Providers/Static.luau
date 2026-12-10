--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Offers directive, nolint, and attribute completions after their explicit prefixes,
        and quick access and snippet completions while typing ordinary code.
]]

const CompletionContext = require("@Completion/Context")
const CompletionItems = require("@Completion/Items")
const CompletionSession = require("@Completion/Session")

const Dictionary = require("@Shared/Dictionary")
const MatchesQuery = require("@Shared/Search")
const ScriptContext = require("@Shared/ScriptContext")

type StaticRecord = {
	Label: string,
	Detail: string,
	InsertText: string,
	SearchKey: string,
	Kind: CompletionContext.StaticKind,
}

const Records: {StaticRecord} = {}
const QuickTags = {
	Enum.CompletionItemTag.AddParens,
	Enum.CompletionItemTag.PutCursorInParens,
}
const QuickNoParameterTags = {
	Enum.CompletionItemTag.AddParens,
}

const function AddRecords(
	Source: {[string]: string},
	InsertPrefix: string,
	Kind: CompletionContext.StaticKind,
	LabelPrefix: string?
)
	for Name, Detail in Source do
		Records[#Records + 1] = {
			Label = if LabelPrefix then `{LabelPrefix}{Name}` else Name,
			Detail = Detail,
			InsertText = `{InsertPrefix}{Name}`,
			SearchKey = string.lower(Name),
			Kind = Kind,
		}
	end
end

AddRecords(Dictionary.Directives, "--!", "Directive")
AddRecords(Dictionary.Linting, "--!nolint ", "Lint")
AddRecords(Dictionary.Attributes, "@", "Attribute", "@")

table.sort(Records, function(Left: StaticRecord, Right: StaticRecord): boolean
	return Left.Label < Right.Label
end)

const function Provide(Session: CompletionSession.Session)
	const Settings = Session.Settings
	const Cache = Session.Cache
	const Context = Session.Context
	const WordLength = #Context.Word

	if const StaticKind = Context.StaticKind then
		for _, Record in Records do
			if Session:IsFull() then
				break
			end

			if Record.Kind == StaticKind
				and MatchesQuery(Record.SearchKey, Context.SearchKey, true)
				and Session:CanAdd(Record.Label, Record.InsertText)
			then
				Session:Append(
					CompletionItems.FromText(Record.Label, Record.Detail, Record.InsertText, Context, Enum.CompletionItemKind.Snippet)
				)
			end
		end

		return
	end

	if Context.Options.QuickAccessEnabled and WordLength >= 2 and WordLength <= 5 then
		for _, Record in Settings.QuickAccess do
			if Session:IsFull() then
				break
			end

			if MatchesQuery(Record.SearchKey, Context.SearchKey, true) and Session:CanAdd(Record.Expression, Record.Expression) then
				Session:Append(
					CompletionItems.FromText(
						Record.Expression,
						"Quick access completion.",
						Record.Expression,
						Context,
						Enum.CompletionItemKind.Function,
						if Record.Parameters then QuickTags else QuickNoParameterTags,
						Record.Expression
					)
				)
			end
		end
	end

	if WordLength >= 2 then
		for _, Record in Settings.Snippets do
			if Session:IsFull() then
				break
			end

			if string.find(Record.Source, "%S") ~= nil
				and ScriptContext.IsVisible(Record, Cache.Script, Cache.IsCommandBar)
				and MatchesQuery(Record.SearchKey, Context.SearchKey, true)
				and Session:CanAdd(Record.Name, Record.Source)
			then
				Session:Append(
					CompletionItems.FromText(
						Record.Name,
						Record.Description,
						Record.Source,
						Context,
						Enum.CompletionItemKind.Snippet,
						nil,
						Record.Source
					)
				)
			end
		end
	end
end

return Provide
