--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Writes the source text that reaches a candidate: service, child and require expressions,
        and the identity those expressions are matched by against existing imports.
        Reads no settings or documents; every choice comes from `SourceOptions`.

    Invariants:
        - A client path under StarterGui is written through `Players.LocalPlayer.PlayerGui` when enabled.
        - A config alias that reaches the module beats every other require form.
]]

const CompletionContext = require("./Context")

const ConfigAliases = require("@Project/ConfigAliases")
const ProjectCandidates = require("@Project/Candidates")
const DocumentStructure = require("@Documents/Structure")
const NamePolicy = require("@Shared/NamePolicy")
const StringPath = require("@Shared/StringPath")

const LocalPlayerClassNames = {"Players", "Player", "PlayerGui"}

type SourceOptions = CompletionContext.SourceOptions
type Candidate = ProjectCandidates.Candidate

-- The path a script reaches a candidate through, and the instance behind each step (nil for rewritten steps).
export type Access = {
	Path: {string},
	Objects: {[number]: Instance},
}

-- Only a string literal argument may drop the parentheses; an instance path argument always keeps them.
const function BuildCall(Options: SourceOptions, Callee: string, Argument: string): string
	if Options.ParenthesesEnabled or not string.find(Argument, "^[\"']") then
		const Space = if Options.SpaceInsideCallParens then " " else ""

		return `{Callee}({Space}{Argument}{Space})`
	end

	return `{Callee} {Argument}`
end

const function BuildQuoted(Options: SourceOptions, Value: string): string
	const Quoted = string.format("%q", Value)

	if Options.QuoteType == "Single" then
		const Escaped = string.gsub(string.sub(Quoted, 2, -2), "'", "\\'")

		return `'{Escaped}'`
	end

	return Quoted
end

const function BuildChild(Options: SourceOptions, Expression: string, Name: string): string
	const Mode = Options.IndexMode

	if Mode == "Direct" and NamePolicy.IsDotName(Name) then
		return `{Expression}.{Name}`
	elseif Mode == "WaitForChild" then
		return BuildCall(Options, `{Expression}:WaitForChild`, BuildQuoted(Options, Name))
	elseif Mode == "FindFirstChild" then
		return BuildCall(Options, `{Expression}:FindFirstChild`, BuildQuoted(Options, Name))
	end

	const Space = if Options.SpaceInsideIndexBrackets then " " else ""

	return `{Expression}[{Space}{BuildQuoted(Options, Name)}{Space}]`
end

const function IsLocalPlayerPath(Path: {string}): boolean
	return Path[1] == "Players" and Path[2] == "LocalPlayer"
end

const function UsesPlayerGui(Options: SourceOptions, Path: {string}): boolean
	return Options.StarterGuiPlayerGui and Path[1] == "StarterGui" and #Path > 1
end

const function BuildServiceExpression(Options: SourceOptions, Name: string): string
	return BuildCall(Options, "game:GetService", BuildQuoted(Options, Name))
end

const function BuildRootExpression(Options: SourceOptions, Name: string): string
	return if Name == "Workspace" then "workspace" else BuildServiceExpression(Options, Name)
end

-- `LocalPlayer` is a property of `Players`, so it never goes through the indexing mode.
const function BuildStep(Options: SourceOptions, Expression: string, Path: {string}, Index: number): string
	return if Index == 2 and IsLocalPlayerPath(Path)
		then `{Expression}.LocalPlayer`
		else BuildChild(Options, Expression, Path[Index])
end

-- Reaches Path from Root, which stands for its first element and defaults to that element's root expression.
const function BuildPathExpression(Options: SourceOptions, Path: {string}, Root: string?): string
	if #Path == 0 then
		return "game"
	end

	local Expression = Root or BuildRootExpression(Options, Path[1])

	for Index = 2, #Path do
		Expression = BuildStep(Options, Expression, Path, Index)
	end

	return Expression
end

const function ReadAccessPath(Options: SourceOptions, Path: {string}): {string}
	if not UsesPlayerGui(Options, Path) then
		return Path
	end

	const AccessPath = table.clone(LocalPlayerClassNames)

	AccessPath[2] = "LocalPlayer"
	table.move(Path, 2, #Path, 4, AccessPath)

	return AccessPath
end

const function ReadAccess(Options: SourceOptions, Candidate: Candidate): Access
	const Path = ReadAccessPath(Options, Candidate.Path)
	const Chain = StringPath.BuildInstanceChain(Candidate.Object)
	const Offset = #Path - #Candidate.Path

	if Offset == 0 then
		return {Path = Path, Objects = Chain}
	end

	const Objects: {[number]: Instance} = {}

	for Index = 2, #Chain do
		Objects[Index + Offset] = Chain[Index]
	end

	return {Path = Path, Objects = Objects}
end

const function ReadClassName(Access: Access, Index: number): string?
	if const Object = Access.Objects[Index] then
		return Object.ClassName
	end

	return if IsLocalPlayerPath(Access.Path) then LocalPlayerClassNames[Index] else nil
end

const function BuildDirectRelative(Options: SourceOptions, UpCount: number, Names: {string}): string
	local Expression = `script{string.rep(".Parent", UpCount)}`

	for _, Name in Names do
		Expression = BuildChild(Options, Expression, Name)
	end

	return Expression
end

-- Returns the require argument for a module candidate when a string or script-relative form applies,
-- or nil when the module is reached through an instance path from its service.
const function BuildRequireSource(
	Options: SourceOptions,
	Aliases: {ConfigAliases.Alias}?,
	Script: LuaSourceContainer?,
	Candidate: Candidate
): string?
	if Candidate.Kind ~= "Module" then
		return nil
	end

	const Target = Candidate.Object
	const IsPlayerGui = UsesPlayerGui(Options, Candidate.Path)
	const AliasPath = if Aliases and Target then ConfigAliases.Format(Aliases, Target, not IsPlayerGui) else nil

	if AliasPath then
		return BuildQuoted(Options, AliasPath)
	end

	if Script and Target and Options.RequireMode ~= "Absolute" then
		const UpCount, Names = StringPath.BuildInstanceRelative(Script, Target)

		if Options.RequireMode == "Relative" or UpCount then
			const RelativePath = if Options.RelativeRequireByString
				then StringPath.BuildInstanceRequireString(Script, Target)
				else nil

			if RelativePath then
				return BuildQuoted(Options, RelativePath)
			elseif UpCount and Names then
				return BuildDirectRelative(Options, UpCount, Names)
			end
		end
	end

	if Options.AbsoluteRequireByString and not IsPlayerGui then
		const GamePath = StringPath.JoinRequirePath("@game", Candidate.Path)

		return if GamePath then BuildQuoted(Options, GamePath) else nil
	end

	return nil
end

-- The source a Module or Reference candidate is imported from: its require argument, else its instance path.
const function BuildCandidateSource(Options: SourceOptions, Candidate: Candidate, RequireSource: string?): string?
	if Candidate.Kind ~= "Module" and Candidate.Kind ~= "Reference" then
		return nil
	end

	return RequireSource or BuildPathExpression(Options, ReadAccessPath(Options, Candidate.Path))
end

-- Quoted the way `GetSourceIdentity` normalizes a string; callers guarantee the name holds no quote or backslash.
const function BuildIdentityQuoted(Name: string): string
	return `'{string.sub(string.format("%q", Name), 2, -2)}'`
end

-- Identity of an instance path without building the expression: what `GetSourceIdentity` makes of it, which
-- writes every child step the same way whatever the indexing mode.
const function BuildPathIdentity(Kind: string, Path: {string}): string
	if #Path == 0 then
		return `{Kind}:game`
	end

	local Source = `game:GetService{BuildIdentityQuoted(Path[1])}`

	for Index = 2, #Path do
		const Name = Path[Index]

		Source = if (Index == 2 and IsLocalPlayerPath(Path)) or NamePolicy.IsDotName(Name)
			then `{Source}.{Name}`
			else `{Source}[{BuildIdentityQuoted(Name)}]`
	end

	return `{Kind}:{Source}`
end

const function HasQuotedName(Path: {string}): boolean
	for _, Name in Path do
		if string.find(Name, "[\"'\\\\]") then
			return true
		end
	end

	return false
end

-- Identity of what importing the candidate would write, cached on the candidate when it is a plain instance path.
-- The path identity ignores the indexing mode, so the cache is keyed only by whether the path goes through PlayerGui.
const function BuildCandidateIdentity(
	Options: SourceOptions,
	Aliases: {ConfigAliases.Alias}?,
	Script: LuaSourceContainer?,
	Candidate: Candidate
): string?
	const Kind = Candidate.Kind
	const UsesPath = Kind == "Reference"
		or (Kind == "Module"
			and not Options.AbsoluteRequireByString
			and (not Script or not Candidate.Object or (Options.RequireMode == "Absolute" and not Aliases)))

	if UsesPath then
		const CacheKey = if UsesPlayerGui(Options, Candidate.Path) then "PlayerGui" else "Path"
		const Identities = Candidate.AbsoluteIdentities
		const Cached = if Identities then Identities[CacheKey] else nil

		-- Only a path without quoted names is cached, so a cached identity needs no check.
		if Cached then
			return Cached
		elseif not HasQuotedName(Candidate.Path) then
			const Identity = BuildPathIdentity(Kind, ReadAccessPath(Options, Candidate.Path))

			if Identities then
				Identities[CacheKey] = Identity
			else
				Candidate.AbsoluteIdentities = {[CacheKey] = Identity}
			end

			return Identity
		end
	end

	const Source = BuildCandidateSource(Options, Candidate, BuildRequireSource(Options, Aliases, Script, Candidate))

	return if Source then DocumentStructure.GetSourceIdentity(Kind, Source) else nil
end

return {
	BuildCall = BuildCall,
	BuildCandidateIdentity = BuildCandidateIdentity,
	BuildCandidateSource = BuildCandidateSource,
	BuildPathExpression = BuildPathExpression,
	BuildRequireSource = BuildRequireSource,
	BuildRootExpression = BuildRootExpression,
	BuildServiceExpression = BuildServiceExpression,
	BuildStep = BuildStep,
	ReadAccess = ReadAccess,
	ReadClassName = ReadClassName,
}
