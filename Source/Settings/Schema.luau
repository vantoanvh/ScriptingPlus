--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Defines setting defaults, value kinds, UI metadata, and invalidation ownership.
        Describes settings only; it does not read persisted values or mutate runtime state.

    Invariants:
        - Every declared setting has one canonical key, default, kind, and invalidation set.
]]

export type Variant = boolean | string | number | {Variant} | {[string]: Variant} | nil

export type Value = boolean | string | number | nil

export type ValueKind = "Boolean" | "Text" | "Number" | "Select"

-- Settings that hold a list of entries, edited on the Advanced pages.
export type ListKey = "QuickAccess" | "CustomServices" | "Snippets" | "Definitions"

export type InvalidationTag = "ServiceCandidates" | "ModuleCandidates" | "ReferenceCandidates" | "DefinitionCandidates" | "ImportRendering" | "DocumentStructure" | "CompletionRouting"

export type Option = {
	Key: string,
	Label: string,
}

export type Entry = {
	Key: string,
	Label: string,
	Description: string,
	Kind: ValueKind,
	Default: Value,
	Options: {Option}?,
	Invalidates: {InvalidationTag},
}

const CaseOptions = {
	{Key = "Automatic", Label = "Automatic"},
	{Key = "Pascal", Label = "PascalCase"},
	{Key = "Camel", Label = "camelCase"},
	{Key = "Snake", Label = "snake_case"},
}

const QuoteOptions = {
	{Key = "Double", Label = "\"Double\""},
	{Key = "Single", Label = "'Single'"},
}

const SortOptions = {
	{Key = "Alphabetical", Label = "Alphabetical"},
	{Key = "Descending", Label = "Descending"},
	{Key = "Ascending", Label = "Ascending"},
}

const SectionOrderOptions = {
	{Key = "Default", Label = "Default"},
	{Key = "Definitions Early", Label = "Definitions Early"},
	{Key = "References Early", Label = "References Early"},
	{Key = "Modules Early", Label = "Modules Early"},
}

const RequireOptions = {
	{Key = "Dynamic", Label = "Dynamic"},
	{Key = "Relative", Label = "Relative"},
	{Key = "Absolute", Label = "Absolute"},
}

const IndexOptions = {
	{Key = "WaitForChild", Label = "WaitForChild"},
	{Key = "FindFirstChild", Label = "FindFirstChild"},
	{Key = "Direct", Label = "Direct"},
}

const IndentTypeOptions = {
	{Key = "Tabs", Label = "Tabs"},
	{Key = "Spaces", Label = "Spaces"},
}

const QuoteStyleOptions = {
	{Key = "AutoPreferDouble", Label = "Prefer double"},
	{Key = "AutoPreferSingle", Label = "Prefer single"},
	{Key = "ForceDouble", Label = "Always double"},
	{Key = "ForceSingle", Label = "Always single"},
}

const CallParenthesesOptions = {
	{Key = "Always", Label = "Always"},
	{Key = "NoSingleString", Label = "Not for one string"},
	{Key = "NoSingleTable", Label = "Not for one table"},
	{Key = "None", Label = "Not for one string or table"},
	{Key = "Input", Label = "Keep as written"},
}

const CollapseOptions = {
	{Key = "Never", Label = "Never"},
	{Key = "FunctionOnly", Label = "Functions only"},
	{Key = "ConditionalOnly", Label = "Conditionals only"},
	{Key = "Always", Label = "Always"},
	{Key = "Input", Label = "Keep as written"},
}

const FunctionSpaceOptions = {
	{Key = "Never", Label = "Never"},
	{Key = "Definitions", Label = "Definitions"},
	{Key = "Calls", Label = "Calls"},
	{Key = "Always", Label = "Always"},
}

const BlockGapOptions = {
	{Key = "Never", Label = "Remove"},
	{Key = "Preserve", Label = "Keep"},
}

const Entries = {
	{
		Key = "QuoteType",
		Label = "String Quote",
		Description = "<b>Controls generated string quotes.</b>\n\nThis is used whenever Scripting+ writes a string literal for you.\nIt affects service names, child names, and string require paths.\n\n<i>Double example:</i> game:GetService(\"Players\").\n<i>Single example:</i> game:GetService('Players').",
		Kind = "Select",
		Default = "Double",
		Options = QuoteOptions,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServiceConst",
		Label = "Use const",
		Description = "<b>Chooses the binding keyword for service imports.</b>\n\nWhen enabled, generated service lines begin with const.\nWhen disabled, generated service lines begin with local.\n\n<i>Enabled:</i> const Players = game:GetService(\"Players\").\n<i>Disabled:</i> local Players = game:GetService(\"Players\").",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ModuleConst",
		Label = "Use const",
		Description = "<b>Chooses the binding keyword for module imports.</b>\n\nWhen enabled, generated require lines begin with const.\nWhen disabled, generated require lines begin with local.\n\n<i>Enabled:</i> const ProfileStore = require(script.Parent.ProfileStore).\n<i>Disabled:</i> local ProfileStore = require(script.Parent.ProfileStore).",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstanceConst",
		Label = "Use const",
		Description = "<b>Chooses the binding keyword for instance references.</b>\n\nWhen enabled, generated reference lines begin with const.\nWhen disabled, generated reference lines begin with local.\n\n<i>Enabled:</i> const Remotes = ReplicatedStorage:WaitForChild(\"Remotes\").\n<i>Disabled:</i> local Remotes = ReplicatedStorage:WaitForChild(\"Remotes\").",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "DefinitionConst",
		Label = "Use const",
		Description = "<b>Chooses the binding keyword for definition imports.</b>\n\nWhen enabled, generated definition lines begin with const.\nWhen disabled, generated definition lines begin with local.\n\n<i>Enabled:</i> const Value = SomeExpression.\n<i>Disabled:</i> local Value = SomeExpression.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "RelativeRequireByString",
		Label = "Relative require-by-string",
		Description = "<b>Uses string paths for relative module requires.</b>\n\nWhen enabled, Scripting+ tries to generate relative string paths first.\nWhen a string path cannot be built, it falls back to direct expressions.\n\n<i>String path example:</i> \"../Modules/ProfileStore\".\n<i>Fallback example:</i> script.Parent.Modules.ProfileStore.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "AbsoluteRequireByString",
		Label = "Absolute require-by-string",
		Description = "<b>Uses @game paths for absolute module requires.</b>\n\nWhen enabled, absolute imports are written as string paths.\nWhen disabled, absolute imports use instance expressions.\n\n<i>String path example:</i> @game/ReplicatedStorage/Packages/Promise.\n<i>Direct expression:</i> game.ReplicatedStorage.Packages.Promise.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ConfigAliasRequires",
		Label = "Config alias requires",
		Description = "<b>Requires a module through an @Alias path from the nearest .config ModuleScript whenever an alias reaches it, over relative and absolute paths.</b>",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "StarterGuiPlayerGui",
		Label = "StarterGui through PlayerGui",
		Description = "<b>Client scripts reach modules and instances under StarterGui through the local player's PlayerGui.</b>",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServerRequires",
		Label = "Server Scripts Require",
		Description = "<b>Chooses require path strategy for server scripts.</b>\n\nThis applies when the active script is not a client script.\nRelative prefers paths from the active script to the target module.\n\n<i>Relative path example:</i> \"../Modules/ProfileStore\".\n<i>Direct path example:</i> script.Parent.Modules.ProfileStore.",
		Kind = "Select",
		Default = "Dynamic",
		Options = RequireOptions,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ClientRequires",
		Label = "Client Scripts Require",
		Description = "<b>Chooses require path strategy for client scripts.</b>\n\nThis applies to LocalScripts and client RunContext scripts.\nRelative prefers paths from the active script to the target module.\n\n<i>Relative path example:</i> \"../Controllers/ProfileController\".\n<i>Direct path example:</i> script.Parent.Controllers.ProfileController.",
		Kind = "Select",
		Default = "Dynamic",
		Options = RequireOptions,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServerIndexing",
		Label = "Server Scripts",
		Description = "<b>Controls child access generated for server scripts.</b>\n\nThis applies when the active script is not a client script.\nDirect writes dot access for valid identifier child names.\n\n<i>Direct:</i> ServerStorage.Modules.ProfileStore.\n<i>WaitForChild:</i> ServerStorage:WaitForChild(\"Modules\").",
		Kind = "Select",
		Default = "Direct",
		Options = IndexOptions,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ClientIndexing",
		Label = "Client Scripts",
		Description = "<b>Controls child access generated for client scripts.</b>\n\nThis applies to LocalScripts and client RunContext scripts.\nWaitForChild writes calls that wait for replicated children.\n\n<i>WaitForChild:</i> PlayerGui:WaitForChild(\"Main\").\n<i>Direct:</i> PlayerGui.Main.",
		Kind = "Select",
		Default = "WaitForChild",
		Options = IndexOptions,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "MaxDocumentCharacters",
		Label = "Max Document Characters",
		Description = "<b>Disables Scripting+ document scanning above this character count.</b>",
		Kind = "Number",
		Default = 200000,
		Invalidates = {"DocumentStructure"},
	},
	{
		Key = "MaxDocumentLines",
		Label = "Max Document Lines",
		Description = "<b>Disables Scripting+ document scanning above this line count.</b>",
		Kind = "Number",
		Default = 15000,
		Invalidates = {"DocumentStructure"},
	},
	{
		Key = "ServicePrefix",
		Label = "Prefix",
		Description = "<b>Requires a typed prefix for service results.</b>\n\nWhen empty, service completions can appear from normal word input.\nWhen set, the current token must start with this prefix.\n\n<i>Example prefix:</i> svc.\n<i>Typed text:</i> svcPla can complete Players.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ModuleType",
		Label = "Prefix",
		Description = "<b>Requires a typed prefix for module results.</b>\n\nWhen empty, module completions can appear from normal word input.\nWhen set, the current token must start with this prefix.\n\n<i>Example prefix:</i> mod.\n<i>Typed text:</i> modPro can complete ProfileStore.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstancePrefix",
		Label = "Prefix",
		Description = "<b>Requires a typed prefix for instance results.</b>\n\nWhen empty, instance completions can appear from normal word input.\nWhen set, the current token must start with this prefix.\n\n<i>Example prefix:</i> ref.\n<i>Typed text:</i> refRem can complete Remotes.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "DefinitionPrefix",
		Label = "Prefix",
		Description = "<b>Requires a typed prefix for definition results.</b>\n\nWhen empty, definition completions can appear from normal word input.\nWhen set, the current token must start with this prefix.\n\n<i>Example prefix:</i> def.\n<i>Typed text:</i> defT can complete a matching definition.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServiceInlinePrefix",
		Label = "Inline Prefix",
		Description = "<b>Inserts the full GetService expression on the current line.</b>\n\nWhen this prefix is used, Scripting+ inserts game:GetService(...) directly instead of generating a service import above.\nIf it matches the normal service prefix exactly, inline mode is ignored.\n\n<i>Example prefix:</i> >:.\n<i>Typed text:</i> >:ReplicatedStorage becomes game:GetService(\"ReplicatedStorage\").",
		Kind = "Text",
		Default = ">:",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServiceInlineDeclarationPrefix",
		Label = "Inline Declaration Prefix",
		Description = "<b>Inserts a full service declaration on the current line.</b>\n\nWhen this prefix is used, Scripting+ writes the whole service local declaration instead of generating it above.\nIt still follows Use const, Casing, Type annotation, and Type assertion settings.\n\n<i>Example prefix:</i> >>:.\n<i>Typed text:</i> >>:ReplicatedStorage becomes const ReplicatedStorage = game:GetService(\"ReplicatedStorage\").",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstanceInlineDeclarationPrefix",
		Label = "Inline Declaration Prefix",
		Description = "<b>Inserts a full instance declaration on the current line.</b>\n\nWhen this prefix is used, Scripting+ writes the whole instance local declaration instead of generating it above.\nIt still follows Use const, Casing, Type annotation, Type assertion, and client or server indexing mode settings.\n\n<i>Example prefix:</i> >>.\n<i>Typed text:</i> >>Remotes becomes const Remotes = game:GetService(\"ReplicatedStorage\"):WaitForChild(\"Remotes\").",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "QuickAccessEnabled",
		Label = "Enable Quick Access",
		Description = "<b>Enables custom quick-access completions.</b>\n\nQuick Access entries come from the Advanced Quick Access pane.\nThey appear in normal autocomplete contexts when the typed word is short.\n\n<i>Example:</i> a saved Print entry can appear as Print().\n<i>Use case:</i> keep tiny personal utilities near normal completions.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "ModuleTypeAutocomplete",
		Label = "Show in type checking",
		Description = "<b>Shows module imports in type autocomplete contexts.</b>\n\nWhen enabled, not-yet-imported modules can appear while typing types.\nThis follows Roblox autocomplete type context signals.\n\n<i>Example:</i> ProfileStore can appear before its require exists.\n<i>Use case:</i> writing annotations and importing the backing module.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "CommandBarAutocomplete",
		Label = "Command Bar Autocomplete",
		Description = "<b>Allows Scripting+ completions in the command bar.</b>\n\nWhen enabled, the Studio command bar can receive Scripting+ results.\nThis includes service, module, instance, and definition completions.\n\n<i>Example:</i> typing a service prefix can offer Players.\n<i>Scope:</i> it only changes where completions are allowed.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "DefinitionEnabled",
		Label = "Enabled",
		Description = "<b>Enables built-in definition autocomplete entries.</b>\n\nDefinitions are curated entries shipped with Scripting+.\nThey can insert a generated line for common helper values.\n\n<i>Example:</i> a definition can add needed services first.\n<i>Scope:</i> only built-in definition results are controlled here.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "ServiceEnabled",
		Label = "Enabled",
		Description = "<b>Enables service results from normal word input.</b>\n\nWhen disabled, service prefixes still provide explicit service completions.\n\n<i>Enabled:</i> typing Pla can complete Players.\n<i>Disabled:</i> use the configured service prefix for Players.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "ModuleEnabled",
		Label = "Enabled",
		Description = "<b>Enables module results from normal word input.</b>\n\nWhen disabled, module prefixes still provide explicit module completions.\n\n<i>Enabled:</i> typing Pro can complete ProfileStore.\n<i>Disabled:</i> use the configured module prefix for ProfileStore.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "InstanceEnabled",
		Label = "Enabled",
		Description = "<b>Enables instance results from normal word input.</b>\n\nWhen disabled, instance prefixes still provide explicit instance completions.\n\n<i>Enabled:</i> typing Rem can complete Remotes.\n<i>Disabled:</i> use the configured instance prefix for Remotes.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"CompletionRouting"},
	},
	{
		Key = "ModuleRootServices",
		Label = "Root services",
		Description = "<b>Comma or newline separated service names used as module indexing roots.</b>",
		Kind = "Text",
		Invalidates = {"ModuleCandidates"},
	},
	{
		Key = "ReferenceRootServices",
		Label = "Root services",
		Description = "<b>Comma or newline separated service names used as reference indexing roots.</b>",
		Kind = "Text",
		Invalidates = {"ReferenceCandidates"},
	},
	{
		Key = "ServiceCase",
		Label = "Casing",
		Description = "<b>Controls generated service local names.</b>\n\nAutomatic keeps the Roblox service name by default.\nAdvanced Services aliases can override Automatic names.\n\n<i>Original:</i> ReplicatedStorage.\n<i>snake_case:</i> replicated_storage.",
		Kind = "Select",
		Default = "Automatic",
		Options = CaseOptions,
		Invalidates = {"ServiceCandidates", "ImportRendering"},
	},
	{
		Key = "ModuleCase",
		Label = "Casing",
		Description = "<b>Controls generated module local names.</b>\n\nAutomatic uses the module name or custom-name attribute.\nPascalCase uppercases the first character.\n\n<i>Original:</i> ProfileStore.\n<i>snake_case:</i> profile_store.",
		Kind = "Select",
		Default = "Automatic",
		Options = CaseOptions,
		Invalidates = {"ModuleCandidates", "ImportRendering"},
	},
	{
		Key = "InstanceCase",
		Label = "Casing",
		Description = "<b>Controls generated instance local names.</b>\n\nAutomatic uses the instance name or custom-name attribute.\nPascalCase uppercases the first character.\n\n<i>Original:</i> PlayerGui.\n<i>snake_case:</i> player_gui.",
		Kind = "Select",
		Default = "Automatic",
		Options = CaseOptions,
		Invalidates = {"ReferenceCandidates", "ImportRendering"},
	},
	{
		Key = "DefinitionCase",
		Label = "Casing",
		Description = "<b>Controls generated definition local names.</b>\n\nAutomatic keeps the definition name.\nPascalCase uppercases the first character.\n\n<i>Original:</i> SomeDefinition.\n<i>snake_case:</i> some_definition.",
		Kind = "Select",
		Default = "Automatic",
		Options = CaseOptions,
		Invalidates = {"DefinitionCandidates", "ImportRendering"},
	},
	{
		Key = "SkipFolders",
		Label = "Skip Folders",
		Description = "<b>Hides container-only instances from reference results.</b>\n\nWhen enabled, Folder and Configuration objects are skipped.\nTheir descendants can still be discovered when those descendants are valid.\n\n<i>Example:</i> Workspace.Config.Settings can skip Config.\n<i>Result:</i> Settings is easier to reach without importing Config first.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ReferenceCandidates"},
	},
	{
		Key = "ParenthesesEnabled",
		Label = "Use Parentheses",
		Description = "<b>Controls generated call syntax.</b>\n\nWhen enabled, generated method calls include parentheses.\nWhen disabled, generated calls can use Luau's bare string call form.\n\n<i>Enabled:</i> game:GetService(\"Players\").\n<i>Disabled:</i> game:GetService \"Players\".",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "SpaceInsideCallParens",
		Label = "Space Inside Call Parens",
		Description = "<b>Adds spaces inside generated function call parentheses.</b>\n\nThis affects generated calls such as game:GetService(...) and require(...).\nIt only changes code written by Scripting+.\n\n<i>Enabled:</i> game:GetService( \"Players\" ).\n<i>Disabled:</i> game:GetService(\"Players\").",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "SpaceInsideIndexBrackets",
		Label = "Space Inside Index Brackets",
		Description = "<b>Adds spaces inside generated bracket indexing.</b>\n\nThis affects direct indexing for names that cannot use dot syntax.\nIt only changes bracket-based generated access.\n\n<i>Enabled:</i> workspace[ \"My Part\" ].\n<i>Disabled:</i> workspace[\"My Part\"].",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "SectionOrderPreset",
		Label = "Section Order",
		Description = "<b>Chooses the generated import section preset.</b>\n\nThis changes the order of Services, References, Modules, and Definitions.\nModules Early automatically uses nested module imports so require lines stay valid.\n\n<i>Default:</i> Services > References > Modules > Definitions.\n<i>References Early:</i> Services > References > Definitions > Modules.\n<i>Definitions Early:</i> Services > Definitions > References > Modules.\n<i>Modules Early:</i> Services > Modules > References > Definitions.",
		Kind = "Select",
		Default = "Default",
		Options = SectionOrderOptions,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "SectionPadding",
		Label = "Section Padding",
		Description = "<b>Adds blank lines around generated import sections.</b>\n\nSections are rendered in service, instance, module, definition order.\nWhen enabled, separate sections are easier to scan.\n\n<i>Enabled:</i> service imports and module imports are separated.\n<i>Disabled:</i> generated sections sit directly next to each other.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "TrimImportTrailingBlanks",
		Label = "Trim Import Trailing Blanks",
		Description = "<b>Normalizes blank lines after generated imports.</b>\n\nWhen enabled, Scripting+ keeps the generated import block followed by one blank line before code.\nWhen disabled, existing blank lines after the managed import block are preserved.\n\n<i>Enabled:</i> imports end with one separator blank line.\n<i>Disabled:</i> extra blank lines under Main stay as they were.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "KeepTypedText",
		Label = "Keep Typed Text",
		Description = "<b>Keeps the selected completion text at the cursor after an import is added.</b>\n\nWhen enabled, importing ReplicatedStorage keeps ReplicatedStorage on the source line.\nWhen disabled, the typed completion text is removed after the import is generated.\n\n<i>Enabled:</i> the import and the typed ReplicatedStorage remain.\n<i>Disabled:</i> only the generated import remains.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "MainComments",
		Label = "Main Comments",
		Description = "<b>Adds a comment above the original code after generated imports.</b>\n\nThis is written after the last generated import section.\nThe text is normalized before it is written.\n\n<i>Example value:</i> Main.\n<i>Generated comment:</i> --Main.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServiceComments",
		Label = "Comments",
		Description = "<b>Adds a comment above generated service imports.</b>\n\nThe text is normalized before it is written.\nLeading and trailing whitespace are removed.\n\n<i>Example value:</i> Services.\n<i>Generated comment:</i> --Services.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ModuleComments",
		Label = "Comments",
		Description = "<b>Adds a comment above generated module imports.</b>\n\nThe text is normalized before it is written.\nLeading and trailing whitespace are removed.\n\n<i>Example value:</i> Modules.\n<i>Generated comment:</i> --Modules.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstanceComments",
		Label = "Comments",
		Description = "<b>Adds a comment above generated instance references.</b>\n\nThe text is normalized before it is written.\nLeading and trailing whitespace are removed.\n\n<i>Example value:</i> References.\n<i>Generated comment:</i> --References.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "DefinitionComments",
		Label = "Comments",
		Description = "<b>Adds a comment above generated definition imports.</b>\n\nThe text is normalized before it is written.\nLeading and trailing whitespace are removed.\n\n<i>Example value:</i> Definitions.\n<i>Generated comment:</i> --Definitions.",
		Kind = "Text",
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "NoImportTag",
		Label = "No-import Tag",
		Description = "<b>Skips tagged objects from generated imports.</b>\n\nScripting+ checks this tag while building project candidates.\nTagged instances are treated as not importable.\n\n<i>Example:</i> tag a private Folder with _NoImport.\n<i>Result:</i> its contents stop appearing as import candidates.",
		Kind = "Text",
		Default = "_NoImport",
		Invalidates = {"ModuleCandidates", "ReferenceCandidates"},
	},
	{
		Key = "CustomNameAttribute",
		Label = "Custom-Name Attribute",
		Description = "<b>Reads an attribute as the preferred import name.</b>\n\nThis applies to module and instance generated locals.\nServices use Advanced Services aliases instead.\n\n<i>Example:</i> CustomName set to PlayerGuiRoot.\n<i>Result:</i> Scripting+ can generate const PlayerGuiRoot = ...",
		Kind = "Text",
		Default = "CustomName",
		Invalidates = {"ModuleCandidates", "ReferenceCandidates", "ImportRendering"},
	},
	{
		Key = "ServiceSort",
		Label = "Sort order",
		Description = "<b>Controls service result and import order.</b>\n\nAlphabetical sorts by the generated service local name.\nAscending favors shorter names before longer names.\n\n<i>Example:</i> ReplicatedStorage can appear before Players.\n<i>Scope:</i> only the Services section uses this setting.",
		Kind = "Select",
		Default = "Descending",
		Options = SortOptions,
		Invalidates = {"ServiceCandidates", "ImportRendering"},
	},
	{
		Key = "ServiceType",
		Label = "Type annotation",
		Description = "<b>Adds a type annotation to service imports.</b>\n\nThe annotation is placed on the generated local variable.\nIt uses the Roblox service class name as the type.\n\n<i>Enabled:</i> const Players: Players = game:GetService(\"Players\").\n<i>Disabled:</i> const Players = game:GetService(\"Players\").",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ServiceAssert",
		Label = "Type assertion",
		Description = "<b>Adds a type assertion to service imports.</b>\n\nThe assertion is placed after the generated GetService expression.\nIt uses the Roblox service class name as the asserted type.\n\n<i>Enabled:</i> const Players = game:GetService(\"Players\") :: Players.\n<i>Disabled:</i> const Players = game:GetService(\"Players\").",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ModuleSort",
		Label = "Sort order",
		Description = "<b>Controls module result and import order.</b>\n\nSorting happens inside each module require group.\nAlphabetical sorts by the generated module local name.\n\n<i>Example:</i> ProfileController can sort before Net.\n<i>Scope:</i> only the Module section uses this setting.",
		Kind = "Select",
		Default = "Descending",
		Options = SortOptions,
		Invalidates = {"ModuleCandidates", "ImportRendering"},
	},
	{
		Key = "ModuleNested",
		Label = "Nested",
		Description = "<b>Builds module require paths from imported service roots.</b>\n\nWhen enabled, generated module imports still add the service import.\nThey stop generating intermediate instance references before require.\n\n<i>Enabled:</i> const ReplicatedStorage = game:GetService(\"ReplicatedStorage\"), then require(ReplicatedStorage.Shared.Module).\n<i>Disabled:</i> const Shared = ReplicatedStorage.Shared, then require(Shared.Module).",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "ModulePadding",
		Label = "Has padding",
		Description = "<b>Adds blank lines between module require groups.</b>\n\nGroups are based on how each require expression is built.\nDirect absolute imports are grouped together.\n\n<i>Example:</i> direct relative imports can be separated from string paths.\n<i>Related:</i> Section Padding controls spacing around whole sections.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstanceSort",
		Label = "Sort order",
		Description = "<b>Controls instance result and reference order.</b>\n\nSorting happens inside the reference grouping rules.\nAlphabetical sorts by the generated local name.\n\n<i>Example:</i> LongFolderName can appear before UI.\n<i>Scope:</i> only the Instances section uses this setting.",
		Kind = "Select",
		Default = "Descending",
		Options = SortOptions,
		Invalidates = {"ReferenceCandidates", "ImportRendering"},
	},
	{
		Key = "InstancePadding",
		Label = "Has padding",
		Description = "<b>Adds blank lines between instance reference groups.</b>\n\nGroups are based on reference roots and parent relationships.\nRelated children stay together when they share a parent.\n\n<i>Example:</i> Workspace references separate from ReplicatedStorage references.\n<i>Related:</i> Section Padding controls whole-section spacing.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstanceType",
		Label = "Type annotation",
		Description = "<b>Adds class annotations to instance references.</b>\n\nThe annotation is placed on the generated local variable.\nIt uses the instance ClassName as the type.\n\n<i>Enabled:</i> const Remotes: Folder = ReplicatedStorage:WaitForChild(\"Remotes\").\n<i>Disabled:</i> const Remotes = ReplicatedStorage:WaitForChild(\"Remotes\").",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "InstanceAssert",
		Label = "Type assertion",
		Description = "<b>Adds class assertions to instance references.</b>\n\nThe assertion is placed after the generated reference expression.\nIt uses the instance ClassName as the asserted type.\n\n<i>Enabled:</i> const Remotes = ReplicatedStorage:WaitForChild(\"Remotes\") :: Folder.\n<i>Disabled:</i> const Remotes = ReplicatedStorage:WaitForChild(\"Remotes\").",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "DefinitionType",
		Label = "Type annotation",
		Description = "<b>Adds type annotations to generated definitions.</b>\n\nThe annotation is placed on the generated local variable.\nIt is used only when the definition has a known type.\n\n<i>Enabled:</i> const Value: RBXScriptSignal = SomeExpression.\n<i>Disabled:</i> const Value = SomeExpression.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "DefinitionAssert",
		Label = "Type assertion",
		Description = "<b>Adds type assertions to generated definitions.</b>\n\nThe assertion is placed after the generated expression.\nIt is used only when the definition has a known type.\n\n<i>Enabled:</i> const Value = SomeExpression :: RBXScriptSignal.\n<i>Disabled:</i> const Value = SomeExpression.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {"ImportRendering"},
	},
	{
		Key = "FormatterColumnWidth",
		Label = "Column Width",
		Description = "<b>The line width the formatter fits code into.</b>\n\nLonger lines are split over several lines where the code allows it.\nTabs count as Indent Width columns.\n\n<i>Example:</i> 120 keeps lines at most 120 columns wide.",
		Kind = "Number",
		Default = 120,
		Invalidates = {},
	},
	{
		Key = "FormatterIndentType",
		Label = "Indent With",
		Description = "<b>Indents formatted code with tabs or spaces.</b>\n\n<i>Tabs:</i> one tab per level.\n<i>Spaces:</i> Indent Width spaces per level.",
		Kind = "Select",
		Default = "Tabs",
		Options = IndentTypeOptions,
		Invalidates = {},
	},
	{
		Key = "FormatterIndentWidth",
		Label = "Indent Width",
		Description = "<b>The width of one indentation level, in columns.</b>\n\nWith spaces, the number of spaces per level.\nWith tabs, how wide a tab counts toward Column Width.",
		Kind = "Number",
		Default = 4,
		Invalidates = {},
	},
	{
		Key = "FormatterQuoteStyle",
		Label = "String Quotes",
		Description = "<b>Chooses the quotes of formatted strings.</b>\n\nPrefer keeps the other quote when it saves escapes.\nAlways uses one quote and escapes as needed.\n\n<i>Prefer double:</i> \"Hello\", but 'Say \"Hi\"'.\n<i>Always double:</i> \"Say \\\"Hi\\\"\".",
		Kind = "Select",
		Default = "AutoPreferDouble",
		Options = QuoteStyleOptions,
		Invalidates = {},
	},
	{
		Key = "FormatterCallParentheses",
		Label = "Call Parentheses",
		Description = "<b>Chooses when calls with one string or table argument keep parentheses.</b>\n\n<i>Always:</i> require(\"Module\").\n<i>Not for one string:</i> require \"Module\".\n<i>Not for one table:</i> Create { Name = \"Part\" }.",
		Kind = "Select",
		Default = "Always",
		Options = CallParenthesesOptions,
		Invalidates = {},
	},
	{
		Key = "FormatterCollapseSimpleStatement",
		Label = "Collapse Simple Statements",
		Description = "<b>Puts short functions and conditionals on one line.</b>\n\nOnly a body of one simple statement that fits the column width collapses.\n\n<i>Collapsed:</i> if Done then return end.\n<i>Expanded:</i> the body on its own line.",
		Kind = "Select",
		Default = "Never",
		Options = CollapseOptions,
		Invalidates = {},
	},
	{
		Key = "FormatterSpaceAfterFunctionNames",
		Label = "Space After Function Names",
		Description = "<b>Adds a space between a function name and its parentheses.</b>\n\n<i>Definitions:</i> function Update (Delta).\n<i>Calls:</i> Update (Delta).",
		Kind = "Select",
		Default = "Never",
		Options = FunctionSpaceOptions,
		Invalidates = {},
	},
	{
		Key = "FormatterBlockNewlineGaps",
		Label = "Blank Lines At Block Edges",
		Description = "<b>Keeps or removes blank lines at the start and end of blocks.</b>\n\n<i>Remove:</i> a body starts right after its then or do.\n<i>Keep:</i> one blank line stays where you wrote one.",
		Kind = "Select",
		Default = "Never",
		Options = BlockGapOptions,
		Invalidates = {},
	},
	{
		Key = "FormatterSortRequires",
		Label = "Sort Requires",
		Description = "<b>Sorts runs of require and GetService lines by name.</b>\n\nRequires and services sort as separate runs; a blank line, a comment or another statement ends a run.\n\n<i>Before:</i> const B = require(...) above const A = require(...).\n<i>After:</i> A above B.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {},
	},
	{
		Key = "FormatterConst",
		Label = "Use const",
		Description = "<b>Turns locals that are never reassigned into const.</b>\n\nApplies to local declarations, local functions and condition bindings.\nA declaration with too few values for const stays local.\n\n<i>Before:</i> local Players = game:GetService(\"Players\").\n<i>After:</i> const Players = game:GetService(\"Players\").",
		Kind = "Boolean",
		Default = true,
		Invalidates = {},
	},
	{
		Key = "FormatterConditionBindings",
		Label = "Condition Bindings",
		Description = "<b>Moves a local that only feeds the next if or while into its condition.</b>\n\nThe local must not be used after the statement.\n\n<i>Before:</i> local Part = Find() followed by if Part then.\n<i>After:</i> if local Part = Find() then.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {},
	},
	{
		Key = "FormatterIfExpressions",
		Label = "If Expressions",
		Description = "<b>Turns a local set by every branch of the next if into an if expression.</b>\n\n<i>Before:</i> local Speed, then if Running then Speed = 24 else Speed = 16 end.\n<i>After:</i> local Speed = if Running then 24 else 16.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {},
	},
	{
		Key = "FormatterCompoundAssignments",
		Label = "Compound Assignments",
		Description = "<b>Shortens assignments that update a value with an operator.</b>\n\nOnly a target without calls is rewritten, so nothing runs twice or once less.\n\n<i>Before:</i> Count = Count + 1.\n<i>After:</i> Count += 1.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {},
	},
	{
		Key = "FormatterInterpolation",
		Label = "String Interpolation",
		Description = "<b>Turns joined strings into interpolated strings.</b>\n\nChains with comments, long strings or functions are left alone.\n\n<i>Before:</i> \"Hello, \" .. Name .. \"!\".\n<i>After:</i> `Hello, {Name}!`.",
		Kind = "Boolean",
		Default = false,
		Invalidates = {},
	},
	{
		Key = "FormatterTableUnpack",
		Label = "table.unpack",
		Description = "<b>Replaces the global unpack with table.unpack.</b>\n\nScripts that declare their own unpack or table are left alone.\n\n<i>Before:</i> unpack(Values).\n<i>After:</i> table.unpack(Values).",
		Kind = "Boolean",
		Default = true,
		Invalidates = {},
	},
	{
		Key = "FormatterPadding",
		Label = "Group Padding",
		Description = "<b>Separates groups of statements with a blank line.</b>\n\nDeclarations, functions, control statements, returns and other statements form groups.\nA blank line goes between two groups and after every function or control statement.\nGaps next to a comment are left as written.",
		Kind = "Boolean",
		Default = true,
		Invalidates = {},
	},
} :: {Entry}

const ByKey: {[string]: Entry} = {}

for _, Entry in Entries do
	ByKey[Entry.Key] = Entry
end

const function Get(Key: string): Entry?
	return ByKey[Key]
end

-- The caches each list feeds.
const ListInvalidates = {
	QuickAccess = {"CompletionRouting"},
	CustomServices = {"ServiceCandidates", "ModuleCandidates", "ReferenceCandidates", "ImportRendering"},
	Snippets = {"CompletionRouting"},
	Definitions = {"DefinitionCandidates", "ImportRendering", "DocumentStructure"},
} :: {[ListKey]: {InvalidationTag}}

-- Every list's key.
const ListKeys = {"QuickAccess", "CustomServices", "Snippets", "Definitions"} :: {ListKey}

return {
	Entries = Entries,
	Get = Get,
	ListInvalidates = ListInvalidates,
	ListKeys = ListKeys,
}
