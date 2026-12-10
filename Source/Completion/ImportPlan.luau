--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Builds the text edit that completes a selected candidate, service or definition, importing it when needed,
        and decides whether a candidate is already imported. Does not perform the final ScriptDocument write.

    Invariants:
        - Existing imports are reused when identities match.
        - The edit contains only changes required by the selected candidate and settings.
]]

const CompletionContext = require("./Context")
const DefinitionLines = require("./DefinitionLines")
const EditPlan = require("./EditPlan")
const ImportDeclarations = require("./ImportDeclarations")
const ImportEdit = require("./ImportEdit")
const ImportLines = require("./ImportLines")
const ImportSource = require("./ImportSource")

const ConfigAliases = require("@Project/ConfigAliases")
const ProjectCandidates = require("@Project/Candidates")
const DocumentRegistry = require("@Documents/Registry")
const DocumentStructure = require("@Documents/Structure")
const SettingsStore = require("@Settings/Store")
const ScriptContext = require("@Shared/ScriptContext")

type TextEdit = EditPlan.TextEdit
type Site = ImportDeclarations.Site

type CandidateEditRequest = {
	Settings: SettingsStore.Store,
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	Candidate: ProjectCandidates.Candidate,
}

type ServiceEditRequest = {
	Settings: SettingsStore.Store,
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	ServiceName: string,
	LocalName: string?,
}

const function ReadSite(Request: {Settings: SettingsStore.Store, Cache: DocumentRegistry.Cache, Context: CompletionContext.Result}): Site
	return {
		Settings = Request.Settings,
		Options = CompletionContext.BuildSourceOptions(Request.Settings, ScriptContext.Read(Request.Cache.Script)),
		Cache = Request.Cache,
		CursorLine = Request.Context.Position.Line,
	}
end

const function BuildDefinitionEdit(Request: CandidateEditRequest): TextEdit
	const Context = Request.Context
	const Candidate = Request.Candidate
	const Site = ReadSite(Request)

	if ImportDeclarations.HasVisibleBinding(Site, Candidate.ImportName) then
		return EditPlan.BuildReplaceEdit(Context, Candidate.ImportName)
	end

	const Lines, LocalName = DefinitionLines(Site, Candidate.Name, Candidate.ImportName)

	if #Lines == 0 then
		return EditPlan.BuildReplaceEdit(Context, LocalName)
	end

	return ImportEdit(Request, "Definition", table.concat(Lines, "\n"), LocalName)
end

const function HasVisibleCandidate(
	Cache: DocumentRegistry.Cache,
	Context: CompletionContext.Result,
	Candidate: ProjectCandidates.Candidate,
	HasVisibleKind: boolean?
): boolean
	const Structure = Cache.Structure

	if not Structure then
		return false
	end

	const CursorLine = Context.Position.Line

	if Structure:HasVisibleBinding(Candidate.ImportName, CursorLine) then
		return true
	end

	if (if HasVisibleKind == nil then Structure:HasVisibleImportKind(Candidate.Kind, CursorLine) else HasVisibleKind) then
		const Identity = ImportSource.BuildCandidateIdentity(Context.SourceOptions, Context.RequireAliases, Cache.Script, Candidate)

		return Identity ~= nil and Structure:GetVisibleImportByIdentity(Identity, CursorLine) ~= nil
	end

	return false
end

-- The import whose binding is visible at the usage line and already binds what importing the candidate would write.
const function FindExistingImport(Site: Site, Candidate: ProjectCandidates.Candidate, RequireSource: string?): DocumentStructure.ImportRecord?
	const Structure = Site.Cache.Structure
	const Source = ImportSource.BuildCandidateSource(Site.Options, Candidate, RequireSource)

	if not Structure or not Source then
		return nil
	end

	const Existing = Structure:GetVisibleImportByIdentity(DocumentStructure.GetSourceIdentity(Candidate.Kind, Source), Site.CursorLine)

	return if Existing and Structure:GetVisibleBindingLine(Existing.Name, Site.CursorLine) == Existing.Position.x then Existing else nil
end

const function BuildCandidateEdit(Request: CandidateEditRequest): TextEdit
	const Context = Request.Context
	const Candidate = Request.Candidate
	const Site = ReadSite(Request)
	const Options = Site.Options

	if Candidate.Kind == "Reference" and Context.ReferenceInlineDeclaration then
		const Path = ImportSource.ReadAccess(Options, Candidate).Path
		const Root = if #Path > 0 then ImportDeclarations.FindVisibleServiceAlias(Site, Path[1]) else nil
		const TypeName = if Candidate.Object then Candidate.Object.ClassName else nil
		const Declaration = ImportDeclarations.BuildDeclaration(
			Site.Settings,
			"Instance",
			Candidate.ImportName,
			ImportSource.BuildPathExpression(Options, Path, Root),
			TypeName
		)

		return EditPlan.BuildReplaceEdit(Context, Declaration)
	end

	if ImportDeclarations.HasVisibleBinding(Site, Candidate.ImportName) then
		return EditPlan.BuildReplaceEdit(Context, Candidate.ImportName)
	end

	const Script = Request.Cache.Script
	const Aliases = if Options.ConfigAliasRequires and Script then ConfigAliases.Read(Script) else nil
	const RequireSource = ImportSource.BuildRequireSource(Options, Aliases, Script, Candidate)

	if const Existing = FindExistingImport(Site, Candidate, RequireSource) then
		return EditPlan.BuildReplaceEdit(Context, Existing.Name)
	end

	const ImportLine = ImportLines(Site, Candidate, RequireSource)

	if not ImportLine then
		return EditPlan.BuildReplaceEdit(Context, Candidate.ImportName)
	end

	return ImportEdit(Request, Candidate.Kind, ImportLine, Candidate.ImportName)
end

const function BuildServiceEdit(Request: ServiceEditRequest): TextEdit
	const Context = Request.Context
	const ServiceName = Request.ServiceName
	const Alias = Request.LocalName or ServiceName
	const Site = ReadSite(Request)
	const Expression = ImportSource.BuildServiceExpression(Site.Options, ServiceName)

	if Context.ServiceInline then
		return EditPlan.BuildReplaceEdit(Context, Expression)
	end

	const Declaration = ImportDeclarations.BuildDeclaration(Site.Settings, "Service", Alias, Expression, ServiceName)

	if Context.ServiceInlineDeclaration then
		return EditPlan.BuildReplaceEdit(Context, Declaration)
	elseif const ExistingAlias = ImportDeclarations.FindVisibleServiceAlias(Site, ServiceName) then
		return EditPlan.BuildReplaceEdit(Context, ExistingAlias)
	elseif ImportDeclarations.IsNameTaken(Site, Alias) then
		return EditPlan.BuildReplaceEdit(Context, Expression)
	end

	return ImportEdit(Request, "Service", Declaration, Alias)
end

return {
	BuildCandidateEdit = BuildCandidateEdit,
	BuildDefinitionEdit = BuildDefinitionEdit,
	BuildServiceEdit = BuildServiceEdit,
	HasVisibleCandidate = HasVisibleCandidate,
}
