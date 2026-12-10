--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Offers dictionary-defined globals and helpers as completions that import the definition.
        Does not reparse the active document during autocomplete.
]]

const EditPlan = require("@Completion/EditPlan")
const CompletionItems = require("@Completion/Items")
const CompletionSession = require("@Completion/Session")

const DocumentRegistry = require("@Documents/Registry")
const ProjectCandidates = require("@Project/Candidates")
const NamePolicy = require("@Shared/NamePolicy")
const ScriptContext = require("@Shared/ScriptContext")
const MatchesQuery = require("@Shared/Search")
const SettingsDefinitions = require("@Settings/Definitions")

-- Whether the definition or a definition it imports reads `script`, which the command bar does not define.
const function ReadsScript(Catalog: SettingsDefinitions.Catalog, Name: string): boolean
	const Definition = Catalog.ByName[Name]

	if not Definition then
		return false
	elseif string.find(Definition.Expression, "%f[%w_]script%f[^%w_]") then
		return true
	end

	for _, Import in Definition.Imports do
		if Import.Kind == "Definition" and ReadsScript(Catalog, Import.Name) then
			return true
		end
	end

	return false
end

const function HasVisibleCandidateBinding(
	Cache: DocumentRegistry.Cache,
	Catalog: SettingsDefinitions.Catalog,
	Candidate: ProjectCandidates.Candidate,
	CursorLine: number,
	CaseMode: NamePolicy.CaseMode
): boolean
	const Structure = Cache.Structure

	if not Structure then
		return false
	end

	if Structure:HasVisibleBinding(Candidate.ImportName, CursorLine)
		or (Candidate.Name ~= Candidate.ImportName and Structure:HasVisibleBinding(Candidate.Name, CursorLine))
	then
		return true
	end

	const Definition = Catalog.ByName[Candidate.Name]

	if not Definition then
		return false
	end

	for _, Alias in Definition.Aliases do
		const CasedAlias = NamePolicy.ToImportAlias(Alias, CaseMode)

		if Structure:HasVisibleBinding(Alias, CursorLine)
			or (CasedAlias and Structure:HasVisibleBinding(CasedAlias, CursorLine))
		then
			return true
		end
	end

	return false
end

const function Provide(Session: CompletionSession.Session)
	const Cache = Session.Cache
	const Context = Session.Context

	if not Context.Options.DefinitionEnabled then
		return
	end

	const IsCommandBar = Cache.IsCommandBar
	const Catalog = Session.Settings.Definitions
	const ContextFlag = if IsCommandBar then ScriptContext.DefinitionFlags.Plugin else ScriptContext.GetDefinitionFlag(Cache.Script)
	const DefinitionCase = Context.Options.DefinitionCase

	const function Visit(Candidate: ProjectCandidates.Candidate): boolean
		if not bit32.btest(Candidate.Flags, ContextFlag)
			or (IsCommandBar and ReadsScript(Catalog, Candidate.Name))
			or not MatchesQuery(Candidate.SearchKey, Context.SearchKey, Context.IsExplicit)
			or not Session:CanAdd(Candidate.ImportName, Candidate.ImportName)
			or HasVisibleCandidateBinding(Cache, Catalog, Candidate, Context.Position.Line, DefinitionCase)
		then
			return false
		end

		return Session:Append(
			CompletionItems.FromCandidate(Candidate, Context, EditPlan.BuildReplaceEdit(Context, Candidate.ImportName), Candidate)
		)
	end

	Session.Project:ForEachDefinitions(Visit)
end

return Provide
