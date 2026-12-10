--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Adapts Studio's script editor (open documents, the active script, the autocomplete callback)
        to the headless document, project, and completion runtimes.
        Does not own settings persistence or UI.

    Owned State:
        Owns the document registry, project indexes, completion runtime, pending import generations,
        and every Studio connection it creates.

    Side Effects:
        Registers an autocomplete callback, observes Studio documents and scripts, and applies deferred import edits.

    Design Notes:
        Leaves Roblox responses unchanged when Studio is not editable or required cache data is unavailable.
        Project refreshes are deferred outside the autocomplete callback so hierarchy changes cannot stall typing.
]]

const ScriptEditorService = game:GetService("ScriptEditorService")
const StudioService = game:GetService("StudioService")
const RunService = game:GetService("RunService")

const CompletionConstants = require("@Completion/Constants")
const Completion = require("@Completion")
const EditPlan = require("@Completion/EditPlan")
const DocumentRegistry = require("@Documents/Registry")
const ProjectIndex = require("@Project/Index")
const SettingsInvalidation = require("@Settings/Invalidation")
const SettingsStore = require("@Settings/Store")

type AutocompleteRequest = {
	position: {
		line: number,
		character: number,
	},
	textDocument: {
		document: ScriptDocument?,
		script: LuaSourceContainer?,
	}?,
}

type PendingGeneration = {
	Context: Completion.PendingContext,
	Groups: Completion.PendingGroups,
}

export type Editor = {
	ApplySettings: (Editor, SettingsInvalidation.Result) -> (),
	Destroy: (Editor) -> (),
}

type EditorData = Editor & {
	Settings: SettingsStore.Store,
	Documents: DocumentRegistry.Registry,
	Project: ProjectIndex.Index,
	CommandBarProject: ProjectIndex.Index?,
	CommandBarEnabled: boolean,
	Completion: Completion.Runtime,
	Connections: {RBXScriptConnection},
	ActiveScriptConnections: {RBXScriptConnection},
	PendingByDocument: {[ScriptDocument]: PendingGeneration},
	MissingCacheScripts: {[LuaSourceContainer]: boolean},
	AutocompleteRegistered: boolean,
	QueuePending: (DocumentRegistry.Cache, Completion.PendingContext, Completion.PendingGroups) -> (),
}

const function DisconnectAll(Connections: {RBXScriptConnection})
	for _, Connection in Connections do
		Connection:Disconnect()
	end

	table.clear(Connections)
end

const function DeregisterAutocomplete()
	pcall(ScriptEditorService.DeregisterAutocompleteCallback, ScriptEditorService, CompletionConstants.CallbackName)
end

const function IsUsableScript(Script: LuaSourceContainer): boolean
	return Script.Parent ~= nil and Script.Parent ~= game
end

const function ReadActiveScript(): LuaSourceContainer?
	const Script = StudioService.ActiveScript

	return if Script and Script:IsA("LuaSourceContainer") and IsUsableScript(Script) then Script else nil
end

const function ReadText(Document: ScriptDocument): (boolean, string)
	return pcall(function(): string
		return Document:GetText()
	end)
end

const function ClearCaches(Data: EditorData)
	table.clear(Data.PendingByDocument)
	table.clear(Data.MissingCacheScripts)
end

const function CloseDocument(Data: EditorData, Document: ScriptDocument)
	Data.PendingByDocument[Document] = nil
	Data.Documents:Close(Document)
end

const function DestroyCommandBarProject(Data: EditorData)
	if const Project = Data.CommandBarProject then
		Project:Destroy()
		Data.CommandBarProject = nil
	end
end

const function GetCommandBarProject(Data: EditorData): ProjectIndex.Index
	if const Existing = Data.CommandBarProject then
		return Existing
	end

	const Project = ProjectIndex(Data.Settings)

	Data.CommandBarProject = Project
	Project:RefreshDirty()

	return Project
end

const function IsTrackableDocument(Data: EditorData, Script: LuaSourceContainer?, IsCommandBar: boolean): boolean
	if IsCommandBar then
		return Data.CommandBarEnabled
	end

	return Script ~= nil and IsUsableScript(Script)
end

const function OpenDocument(Data: EditorData, Document: ScriptDocument): DocumentRegistry.Cache?
	if not RunService:IsEdit() then
		return nil
	end

	const CommandBarSuccess, IsCommandBar = pcall(Document.IsCommandBar, Document)
	const ScriptSuccess, Script = pcall(Document.GetScript, Document)
	const TextSuccess, Text = ReadText(Document)

	if not CommandBarSuccess or not ScriptSuccess or not TextSuccess then
		CloseDocument(Data, Document)

		return nil
	elseif not IsTrackableDocument(Data, Script, IsCommandBar) then
		Data.Documents:Close(Document)

		return nil
	end

	const Cache = Data.Documents:Open(Document, Script, IsCommandBar, Text)

	Data.PendingByDocument[Document] = nil

	if Script then
		Data.MissingCacheScripts[Script] = nil
	end

	if IsCommandBar then
		GetCommandBarProject(Data):RefreshDirty()
	end

	return Cache
end

-- Moves a position at or after the end of Change from the text before Change to the text after it.
const function MovePastChange(Change: DocumentRegistry.Change, Line: number, Character: number): (number, number)
	const End = Change.range["end"]
	const Start = Change.range.start
	const Text = Change.text
	local NewlineCount = 0
	local LastLineStart = 1

	while const Newline = string.find(Text, "\n", LastLineStart, true) do
		NewlineCount += 1
		LastLineStart = Newline + 1
	end

	const NewEndLine = Start.line + NewlineCount

	if Line ~= End.line then
		return Line + NewEndLine - End.line, Character
	end

	const LastLineLength = #Text - LastLineStart + 1
	const NewEndCharacter = if NewlineCount == 0 then Start.character + LastLineLength else LastLineLength + 1

	return NewEndLine, NewEndCharacter + Character - End.character
end

-- Applies the pending import when the edit that inserted its completion text reaches the document.
-- Studio lists one edit's changes last position first, each range in the text before the edit, so the changes
-- listed after the accepted one lie before it and move the accepted text in the updated cache. Changes in any
-- other order give no position to map, so the import is dropped.
const function ApplyPendingChange(
	Data: EditorData,
	Document: ScriptDocument,
	Cache: DocumentRegistry.Cache,
	Changes: DocumentRegistry.Changes
)
	const Generation = Data.PendingByDocument[Document]

	if not Generation then
		return
	end

	const Context = Generation.Context
	const StartLine = Context.Position.Line
	const StartCharacter = Context.Position.Character - Context.ReplaceLength

	for Index, Change in Changes do
		const Pending = Generation.Groups[Change.text]
		const Start = Change.range.start

		if not Pending or Start.line ~= StartLine or Start.character ~= StartCharacter then
			continue
		end

		local Line = StartLine
		local Character = StartCharacter

		Data.PendingByDocument[Document] = nil

		for Other = 2, #Changes do
			const End = Changes[Other].range["end"]
			const Later = Changes[Other - 1].range.start

			if End.line > Later.line or (End.line == Later.line and End.character > Later.character) then
				return
			elseif Other > Index then
				Line, Character = MovePastChange(Changes[Other], Line, Character)
			end
		end

		const MovedContext = table.clone(Context)

		MovedContext.Position = {
			Line = Line,
			Character = Character + Context.ReplaceLength,
		}

		if const Edit = Data.Completion:ApplyPending(Cache, MovedContext, Change.text, Pending) then
			const Success, Message = pcall(Document.MultiEditTextAsync, Document, {EditPlan.ToMultiEdit(Edit)})

			if not Success then
				warn(`Scripting+ could not apply the selected import: {Message}`)
			end
		end

		return
	end
end

const function UpdateDocument(Data: EditorData, Document: ScriptDocument, Changes: DocumentRegistry.Changes)
	if not RunService:IsEdit() then
		return
	end

	const Existing = Data.Documents:Get(Document)

	if not Existing then
		OpenDocument(Data, Document)

		return
	elseif not IsTrackableDocument(Data, Existing.Script, Existing.IsCommandBar) then
		CloseDocument(Data, Document)

		return
	end

	const Success, Text = ReadText(Document)

	if not Success then
		CloseDocument(Data, Document)

		return
	end

	if const Cache = Data.Documents:ApplyChanges(Document, Changes, Text) then
		ApplyPendingChange(Data, Document, Cache, Changes)
	else
		Data.Documents:Open(Document, Existing.Script, Existing.IsCommandBar, Text)
	end
end

const function EnsureScriptCache(Data: EditorData, Script: LuaSourceContainer): DocumentRegistry.Cache?
	if not IsUsableScript(Script) or Data.MissingCacheScripts[Script] then
		return nil
	elseif const Existing = Data.Documents:GetByScript(Script) then
		return Existing
	end

	const Success, Document = pcall(ScriptEditorService.FindScriptDocument, ScriptEditorService, Script)

	if Success and Document then
		const Cache = OpenDocument(Data, Document)

		if Cache and not Cache.IsCommandBar then
			return Cache
		end
	end

	Data.MissingCacheScripts[Script] = true

	return nil
end

const function OpenActiveDocument(Data: EditorData)
	const Script = StudioService.ActiveScript

	if Script and Script:IsA("LuaSourceContainer") then
		EnsureScriptCache(Data, Script)
	end
end

const function Complete(
	Data: EditorData,
	Request: AutocompleteRequest,
	Response: Completion.AutocompleteResponse
): Completion.AutocompleteResponse
	const TextDocument = Request.textDocument

	if not RunService:IsEdit() or not TextDocument then
		return Response
	end

	const Document = TextDocument.document
	local Cache = if Document then Data.Documents:Get(Document) else nil
	local Script = if Cache then Cache.Script else TextDocument.script
	local IsCommandBar = if Cache then Cache.IsCommandBar else false

	if Document and not Cache then
		const CommandBarSuccess, CommandBarValue = pcall(Document.IsCommandBar, Document)
		const ScriptSuccess, ScriptValue = pcall(Document.GetScript, Document)

		if not CommandBarSuccess or not ScriptSuccess then
			return Response
		end

		IsCommandBar = CommandBarValue
		Script = ScriptValue
	end

	local CommandBarProject: ProjectIndex.Index? = nil

	if Document and IsCommandBar then
		if not Data.CommandBarEnabled then
			return Response
		end

		CommandBarProject = GetCommandBarProject(Data)
	elseif Script ~= Data.Project:GetActiveScript() then
		return Response
	end

	if not Document and Script then
		Cache = EnsureScriptCache(Data, Script)
	elseif Document and IsCommandBar and not Cache then
		Cache = OpenDocument(Data, Document)
	end

	if not Cache or Cache.Text.Size.Oversized then
		return Response
	end

	local LineText = Cache.Text.Lines[Request.position.line] or ""

	if Document then
		const Success, LiveLineText = pcall(Document.GetLine, Document, Request.position.line)

		if not Success then
			CloseDocument(Data, Document)

			return Response
		end

		LineText = LiveLineText
	end

	const ContextRequest = {
		Position = {
			Line = Request.position.line,
			Character = Request.position.character,
		},
		LineText = LineText,
		ResponseItems = Response.items,
	}

	Data.PendingByDocument[Cache.Document] = nil

	return Data.Completion:Complete(Cache, ContextRequest, Response, CommandBarProject, Data.QueuePending)
end

const function RegisterAutocomplete(Data: EditorData)
	if not RunService:IsEdit() then
		return
	end

	DeregisterAutocomplete()

	if not Data.Project:GetActiveScript() and not Data.CommandBarEnabled then
		Data.AutocompleteRegistered = false

		return
	end

	ScriptEditorService:RegisterAutocompleteCallback(
		CompletionConstants.CallbackName,
		CompletionConstants.CallbackPriority,
		function(Request: AutocompleteRequest, Response: Completion.AutocompleteResponse)
			return Complete(Data, Request, Response)
		end
	)
	Data.AutocompleteRegistered = true
end

const function ConnectActiveScript(Data: EditorData)
	DisconnectAll(Data.ActiveScriptConnections)
	ClearCaches(Data)

	const Script = Data.Project:GetActiveScript()

	if not Script then
		return
	end

	if Script:IsA("Script") then
		Data.ActiveScriptConnections[#Data.ActiveScriptConnections + 1] = Script:GetPropertyChangedSignal("RunContext"):Connect(function()
			Data.Project:SetActiveScript(Data.Project:GetActiveScript())
		end)
	end

	Data.ActiveScriptConnections[#Data.ActiveScriptConnections + 1] = Script.AncestryChanged:Connect(function()
		ClearCaches(Data)
		Data.Project:SetActiveScript(ReadActiveScript())
		OpenActiveDocument(Data)
		RegisterAutocomplete(Data)
	end)
end

const function ApplySettings(self: Editor, Invalidation: SettingsInvalidation.Result)
	const Data = self :: EditorData
	const CommandBarEnabled = Data.Settings:Get("CommandBarAutocomplete") == true
	const RegistrationChanged = CommandBarEnabled ~= Data.CommandBarEnabled

	Data.CommandBarEnabled = CommandBarEnabled

	if not CommandBarEnabled then
		DestroyCommandBarProject(Data)
	end

	if Invalidation.Tags.DocumentStructure then
		Data.Documents:ApplySettings(Data.Settings)
	end

	Data.Project:ApplyInvalidation(Invalidation)
	Data.Completion:RefreshSettings(Data.Settings)

	if Data.CommandBarProject then
		Data.CommandBarProject:ApplyInvalidation(Invalidation)
	end

	ClearCaches(Data)

	if RegistrationChanged then
		RegisterAutocomplete(Data)
	end
end

const function Destroy(self: Editor)
	const Data = self :: EditorData

	DisconnectAll(Data.Connections)
	DisconnectAll(Data.ActiveScriptConnections)

	if Data.AutocompleteRegistered then
		DeregisterAutocomplete()
		Data.AutocompleteRegistered = false
	end

	Data.Project:Destroy()
	DestroyCommandBarProject(Data)
	Data.Documents:Destroy()
	ClearCaches(Data)
end

const function Build(Settings: SettingsStore.Store): Editor
	const Documents = DocumentRegistry(Settings)
	const Project = ProjectIndex(Settings)

	Project:SetActiveScript(ReadActiveScript())
	Project:RefreshDirty()

	local Data: EditorData

	const function QueuePending(
		Cache: DocumentRegistry.Cache,
		Context: Completion.PendingContext,
		Groups: Completion.PendingGroups
	)
		Data.PendingByDocument[Cache.Document] = {
			Context = Context,
			Groups = Groups,
		}
	end

	Data = {
		Settings = Settings,
		Documents = Documents,
		Project = Project,
		CommandBarProject = nil,
		CommandBarEnabled = Settings:Get("CommandBarAutocomplete") == true,
		Completion = Completion(Settings, Project),
		Connections = {},
		ActiveScriptConnections = {},
		PendingByDocument = {},
		MissingCacheScripts = {},
		AutocompleteRegistered = false,
		QueuePending = QueuePending,
		ApplySettings = ApplySettings,
		Destroy = Destroy,
	} :: EditorData

	Data.Connections[#Data.Connections + 1] = ScriptEditorService.TextDocumentDidOpen:Connect(function(Document: ScriptDocument)
		OpenDocument(Data, Document)
	end)

	Data.Connections[#Data.Connections + 1] = ScriptEditorService.TextDocumentDidChange:Connect(
		function(Document: ScriptDocument, Changes: DocumentRegistry.Changes)
			UpdateDocument(Data, Document, Changes)
		end
	)

	Data.Connections[#Data.Connections + 1] = ScriptEditorService.TextDocumentDidClose:Connect(function(Document: ScriptDocument)
		const Cache = Data.Documents:Get(Document)

		CloseDocument(Data, Document)

		if Cache and Cache.IsCommandBar then
			DestroyCommandBarProject(Data)
		end
	end)

	Data.Connections[#Data.Connections + 1] = StudioService:GetPropertyChangedSignal("ActiveScript"):Connect(function()
		if not RunService:IsEdit() then
			return
		end

		ClearCaches(Data)
		Data.Project:SetActiveScript(ReadActiveScript())
		ConnectActiveScript(Data)
		OpenActiveDocument(Data)
		RegisterAutocomplete(Data)
	end)

	ConnectActiveScript(Data)
	OpenActiveDocument(Data)
	RegisterAutocomplete(Data)

	return Data
end

return Build
