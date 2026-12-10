--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Builds Roblox completion items for each provider, including the pending import
        that finishes an item's edit once the user accepts it.
        Does not decide which items to offer or how imports are planned.
]]

const CompletionContext = require("./Context")
const EditPlan = require("./EditPlan")

const ProjectCandidates = require("@Project/Candidates")

type TextEdit = EditPlan.TextEdit

export type ServicePending = {
	Kind: "PendingService",
	ServiceName: string,
	LocalName: string?,
}

export type Pending = ProjectCandidates.Candidate | ServicePending

export type Item = CompletionContext.ResponseItem & {
	Pending: Pending?,
}

const function GetCandidateLabel(Candidate: ProjectCandidates.Candidate): string
	return if Candidate.Object then Candidate.Object.Name else Candidate.ImportName
end

const function FromText(
	Label: string,
	Detail: string,
	InsertText: string,
	Context: CompletionContext.Result,
	Kind: Enum.CompletionItemKind,
	Tags: {Enum.CompletionItemTag}?,
	CodeSample: string?
): Item
	return {
		["label"] = Label,
		["detail"] = Detail,
		["kind"] = Kind,
		["textEdit"] = EditPlan.BuildReplaceEdit(Context, InsertText),
		["documentation"] = if Detail ~= "" then {["value"] = Detail} else nil,
		["codeSample"] = CodeSample,
		["tags"] = Tags,
	}
end

-- Pending is the import finished after acceptance; inline edits already include it.
const function FromCandidate(
	Candidate: ProjectCandidates.Candidate,
	Context: CompletionContext.Result,
	Edit: TextEdit,
	Pending: Pending?
): Item
	return {
		["label"] = GetCandidateLabel(Candidate),
		["detail"] = if Candidate.Object then Candidate.Object.Name else Candidate.Name,
		["kind"] = if Context.IsExplicit then Enum.CompletionItemKind.Text else Enum.CompletionItemKind.Snippet,
		["textEdit"] = Edit,
		["documentation"] = if Candidate.Detail ~= "" then {["value"] = Candidate.Detail} else nil,
		Pending = Pending,
	}
end

const function FromService(
	ServiceName: string,
	LocalName: string?,
	Documentation: string,
	Tags: {Enum.CompletionItemTag}?,
	Edit: TextEdit,
	CodeSample: string,
	IsInline: boolean
): Item
	return {
		["label"] = ServiceName,
		["detail"] = ServiceName,
		["kind"] = Enum.CompletionItemKind.Text,
		["textEdit"] = Edit,
		["documentation"] = if Documentation ~= "" then {["value"] = Documentation} else nil,
		["codeSample"] = CodeSample,
		["tags"] = Tags,
		Pending = if IsInline then nil else {Kind = "PendingService", ServiceName = ServiceName, LocalName = LocalName},
	}
end

return {
	FromCandidate = FromCandidate,
	FromService = FromService,
	FromText = FromText,
	GetCandidateLabel = GetCandidateLabel,
}
