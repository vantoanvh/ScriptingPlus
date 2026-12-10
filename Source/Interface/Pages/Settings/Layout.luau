--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Where each setting is shown: the auto-complete pages and the Formatter page, their collapsible sections and
        the setting keys in each, in display order. Labels, descriptions, kinds and defaults come from the settings
        schema.

    Invariants:
        Every schema setting appears exactly once.
]]

export type Section = {
	Name: string,
	Keys: {string},
}

export type Page = {
	Id: string,
	Name: string,
	Tip: string,
	-- Shown above the sections, outside search results (rich text).
	Note: string?,
	Sections: {Section},
}

-- Studio's Builder Icons font: an icon's name in it renders as the icon.
const IconFamily = "rbxasset://LuaPackages/Packages/_Index/BuilderIcons/BuilderIcons/BuilderIcons.json"

-- Rich text drawing the Builder icon Name.
const function Glyph(Name: string): string
	return `<font family="{IconFamily}">{Name}</font>`
end

const AutoComplete = {
	{
		Id = "General",
		Name = "General",
		Tip = "Completion behavior, code style, and import layout",
		Sections = {
			{Name = "Completion", Keys = {"QuickAccessEnabled", "CommandBarAutocomplete", "KeepTypedText"}},
			{Name = "Code style", Keys = {"QuoteType", "ParenthesesEnabled", "SpaceInsideCallParens", "SpaceInsideIndexBrackets"}},
			{Name = "Import layout", Keys = {"SectionOrderPreset", "SectionPadding", "TrimImportTrailingBlanks", "MainComments"}},
			{Name = "Project indexing", Keys = {"SkipFolders", "NoImportTag", "CustomNameAttribute"}},
			{Name = "Limits", Keys = {"MaxDocumentCharacters", "MaxDocumentLines"}},
		},
	},
	{
		Id = "ServiceSettings",
		Name = "Services",
		Tip = "Service completions and generated GetService imports",
		Sections = {
			{Name = "Completion", Keys = {"ServiceEnabled", "ServicePrefix", "ServiceInlinePrefix", "ServiceInlineDeclarationPrefix"}},
			{Name = "Imports", Keys = {"ServiceConst", "ServiceSort", "ServiceCase", "ServiceComments"}},
			{Name = "Types", Keys = {"ServiceType", "ServiceAssert"}},
		},
	},
	{
		Id = "Modules",
		Name = "Modules",
		Tip = "Module completions and generated require paths",
		Sections = {
			{Name = "Completion", Keys = {"ModuleEnabled", "ModuleType", "ModuleTypeAutocomplete"}},
			{Name = "Imports", Keys = {"ModuleConst", "ModuleSort", "ModuleCase", "ModuleNested", "ModulePadding", "ModuleComments"}},
			{
				Name = "Require paths",
				Keys = {"ServerRequires", "ClientRequires", "RelativeRequireByString", "AbsoluteRequireByString", "ConfigAliasRequires", "StarterGuiPlayerGui"},
			},
			{Name = "Indexing", Keys = {"ModuleRootServices"}},
		},
	},
	{
		Id = "Instances",
		Name = "Instances",
		Tip = "Instance reference completions and child access",
		Sections = {
			{Name = "Completion", Keys = {"InstanceEnabled", "InstancePrefix", "InstanceInlineDeclarationPrefix"}},
			{Name = "Imports", Keys = {"InstanceConst", "InstanceSort", "InstanceCase", "InstancePadding", "InstanceComments"}},
			{Name = "Child access", Keys = {"ClientIndexing", "ServerIndexing", "ReferenceRootServices"}},
			{Name = "Types", Keys = {"InstanceType", "InstanceAssert"}},
		},
	},
	{
		Id = "DefinitionSettings",
		Name = "Definitions",
		Tip = "Definition completions and generated imports",
		Sections = {
			{Name = "Completion", Keys = {"DefinitionEnabled", "DefinitionPrefix"}},
			{Name = "Imports", Keys = {"DefinitionConst", "DefinitionCase", "DefinitionComments"}},
			{Name = "Types", Keys = {"DefinitionType", "DefinitionAssert"}},
		},
	},
} :: {Page}

const Formatter = {
	Id = "Formatter",
	Name = "Formatter",
	Tip = "Format scripts with StyLua's rules and optional rewrites",
	Note = `Format the open script from the toolbar, or give it a keyboard shortcut: open <b>Customize Shortcuts</b> in Studio's File menu and search for <b>Scripting+: Format</b>.\nRecommended: <b>Shift + Alt + F</b> on Windows, <b>{Glyph("key-shift")} Shift + {Glyph("key-alt")} Option + F</b> on macOS.`,
	Sections = {
		{
			Name = "Layout",
			Keys = {
				"FormatterColumnWidth",
				"FormatterIndentType",
				"FormatterIndentWidth",
				"FormatterCollapseSimpleStatement",
				"FormatterBlockNewlineGaps",
				"FormatterPadding",
			},
		},
		{
			Name = "Style",
			Keys = {"FormatterQuoteStyle", "FormatterCallParentheses", "FormatterSpaceAfterFunctionNames", "FormatterSortRequires"},
		},
		{
			Name = "Rewrites",
			Keys = {
				"FormatterConst",
				"FormatterConditionBindings",
				"FormatterIfExpressions",
				"FormatterCompoundAssignments",
				"FormatterInterpolation",
				"FormatterTableUnpack",
			},
		},
	},
} :: Page

return {
	AutoComplete = AutoComplete,
	Formatter = Formatter,
}
