--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns the mapping between ScriptDocuments and incremental document caches.

    Owned State:
        Owns document text, structure state, and hierarchy-path connections for tracked scripts.

    Side Effects:
        Subscribes to document and script hierarchy/name changes and disconnects them on close or destruction.

    Design Notes:
        Oversized documents remain registered as bounded text caches but are excluded from expensive scanning.
        Studio reports the changes of one edit last position first, each range in the text before the edit, so
        applying them in order keeps every range valid. ApplyChanges rebuilds from the supplied full text when
        changes arrive in any other order. Each change is narrowed to the lines it alters before it is applied.
]]

const DocumentStructure = require("./Structure")
const Buffer = require("./Buffer")
const Limits = require("./Limits")
const NarrowChange = require("./NarrowChange")
const SettingsDefinitions = require("@Settings/Definitions")
const SettingsStore = require("@Settings/Store")
const StringPath = require("@Shared/StringPath")

export type Cache = {
	Document: ScriptDocument,
	Script: LuaSourceContainer?,
	IsCommandBar: boolean,
	Text: Buffer.Text,
	ScriptPath: {string},
	Structure: DocumentStructure.Index?,
}

type CacheData = Cache & {
	Version: number,
	PathConnections: {RBXScriptConnection},
}

export type Change = Buffer.Change

export type Changes = Buffer.Changes

export type Registry = {
	Open: (Registry, ScriptDocument, LuaSourceContainer?, boolean, string) -> Cache,
	ApplyChanges: (Registry, ScriptDocument, Changes, string, ((Cache) -> ())?) -> Cache?,
	Close: (Registry, ScriptDocument) -> (),
	Get: (Registry, ScriptDocument) -> Cache?,
	GetByScript: (Registry, LuaSourceContainer) -> Cache?,
	ApplySettings: (Registry, SettingsStore.Store) -> (),
	Destroy: (Registry) -> (),
}

type RegistryData = Registry & {
	Documents: {[ScriptDocument]: CacheData},
	Scripts: {[LuaSourceContainer]: CacheData},
	Policy: Limits.Policy,
	-- The definitions document structures recognize; a changed catalog rebuilds them.
	DefinitionCatalog: SettingsDefinitions.Catalog,
}

const function DisconnectPath(Cache: CacheData)
	for _, Connection in Cache.PathConnections do
		Connection:Disconnect()
	end

	table.clear(Cache.PathConnections)
end

-- Rebuilds ScriptPath and keeps it current while the script is renamed or reparented.
const function BindPath(Cache: CacheData)
	DisconnectPath(Cache)
	Cache.ScriptPath = StringPath.BuildInstancePath(Cache.Script)

	const function Refresh()
		Cache.ScriptPath = StringPath.BuildInstancePath(Cache.Script)
	end

	const function Rebind()
		BindPath(Cache)
	end

	local Current = Cache.Script

	if Current then
		table.insert(Cache.PathConnections, Current.AncestryChanged:Connect(Rebind))
	end

	while Current do
		table.insert(Cache.PathConnections, Current:GetPropertyChangedSignal("Name"):Connect(Refresh))
		Current = Current.Parent
	end
end

const function RemoveCache(Data: RegistryData, Cache: CacheData)
	DisconnectPath(Cache)

	if const Script = Cache.Script then
		Data.Scripts[Script] = nil
	end
end

const function StoreCache(Data: RegistryData, Cache: CacheData)
	Data.Documents[Cache.Document] = Cache

	if const Script = Cache.Script then
		Data.Scripts[Script] = Cache
	end
end

const function BuildCache(
	Document: ScriptDocument,
	Script: LuaSourceContainer?,
	IsCommandBar: boolean,
	Text: string,
	Version: number,
	Policy: Limits.Policy,
	DefinitionCatalog: SettingsDefinitions.Catalog
): CacheData
	const Data = Buffer(Text, Policy)
	const Cache = {
		Document = Document,
		Script = Script,
		IsCommandBar = IsCommandBar,
		Version = Version,
		Text = Data,
		ScriptPath = {},
		PathConnections = {},
		Structure = if Data.Size.Oversized then nil else DocumentStructure.Build(Data, DefinitionCatalog),
	}

	BindPath(Cache)

	return Cache
end

const function Open(
	self: RegistryData,
	Document: ScriptDocument,
	Script: LuaSourceContainer?,
	IsCommandBar: boolean,
	Text: string
): Cache
	if const Existing = self.Documents[Document] then
		RemoveCache(self, Existing)
	end

	const Cache = BuildCache(Document, Script, IsCommandBar, Text, 1, self.Policy, self.DefinitionCatalog)

	if Script then
		const Previous = self.Scripts[Script]

		if Previous and Previous.Document ~= Document then
			RemoveCache(self, Previous)
			self.Documents[Previous.Document] = nil
		end
	end

	StoreCache(self, Cache)

	return Cache
end

-- Whether each change ends at or before the start of the one listed before it.
const function IsLastFirst(Changes: Changes): boolean
	for Index = 2, #Changes do
		const Previous = Changes[Index - 1].range.start
		const End = Changes[Index].range["end"]

		if End.line > Previous.line or End.line == Previous.line and End.character > Previous.character then
			return false
		end
	end

	return true
end

const function ApplyChanges(
	self: RegistryData,
	Document: ScriptDocument,
	Changes: Changes,
	Text: string,
	OnUpdated: ((Cache) -> ())?
): Cache?
	const Existing = self.Documents[Document]

	if not Existing then
		return nil
	end

	local Cache = Existing

	if IsLastFirst(Changes) then
		for _, ReportedChange in Changes do
			for _, Change in NarrowChange(Cache.Text.Lines, ReportedChange) do
				const Lines = Cache.Text.Lines
				const OldLineText = Lines[Change.range.start.line] or ""
				const OldLineCount = #Lines

				Cache.Text:ApplyChange(Change)

				if const Structure = Cache.Structure then
					if not pcall(Structure.ApplyChange, Structure, Cache.Text, Change, OldLineCount, OldLineText) then
						Cache.Structure = nil
					end
				end
			end
		end

		Cache.Version += 1
		Cache.Text.Size = Limits.Measure(Cache.Text.Lines, Cache.Text.CharacterCount, self.Policy)

		if Cache.Text.Size.Oversized then
			Cache.Structure = nil
		elseif not Cache.Structure then
			Cache.Structure = DocumentStructure.Build(Cache.Text, self.DefinitionCatalog)
		end
	else
		RemoveCache(self, Existing)
		Cache = BuildCache(Document, Existing.Script, Existing.IsCommandBar, Text, Existing.Version + 1, self.Policy, self.DefinitionCatalog)
		StoreCache(self, Cache)
	end

	if OnUpdated then
		OnUpdated(Cache)
	end

	return Cache
end

const function Close(self: RegistryData, Document: ScriptDocument)
	if const Cache = self.Documents[Document] then
		RemoveCache(self, Cache)
		self.Documents[Document] = nil
	end
end

const function Get(self: RegistryData, Document: ScriptDocument): Cache?
	return self.Documents[Document]
end

const function GetByScript(self: RegistryData, Script: LuaSourceContainer): Cache?
	return self.Scripts[Script]
end

const function ApplySettings(self: RegistryData, Settings: SettingsStore.Store)
	const Policy = Limits.ReadPolicy(Settings)
	const CatalogChanged = Settings.Definitions ~= self.DefinitionCatalog

	if Policy.MaxCharacters == self.Policy.MaxCharacters and Policy.MaxLines == self.Policy.MaxLines and not CatalogChanged then
		return
	end

	self.Policy = Policy
	self.DefinitionCatalog = Settings.Definitions

	for _, Cache in self.Documents do
		Cache.Text.Size = Limits.Measure(Cache.Text.Lines, Cache.Text.CharacterCount, Policy)

		if Cache.Text.Size.Oversized then
			Cache.Structure = nil
		elseif CatalogChanged or not Cache.Structure then
			Cache.Structure = DocumentStructure.Build(Cache.Text, self.DefinitionCatalog)
		end
	end
end

const function Destroy(self: RegistryData)
	for _, Cache in self.Documents do
		DisconnectPath(Cache)
	end

	table.clear(self.Documents)
	table.clear(self.Scripts)
end

const function Build(Settings: SettingsStore.Store): Registry
	return {
		Documents = {},
		Scripts = {},
		Policy = Limits.ReadPolicy(Settings),
		DefinitionCatalog = Settings.Definitions,
		Open = Open,
		ApplyChanges = ApplyChanges,
		Close = Close,
		Get = Get,
		GetByScript = GetByScript,
		ApplySettings = ApplySettings,
		Destroy = Destroy,
	} :: Registry
end

return Build
