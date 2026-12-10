--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Formats Luau source as the Formatter settings choose: StyLua's layout with its options, and each Luau-idiom
        rewrite on or off.

    Design Notes:
        Source is parsed (Syntax), rewritten (Rewrites), laid out (Layout), optionally padded into statement groups
        (Rewrites/Padding, which reads the laid-out tree) and printed. Source that does not parse is refused with
        the parser's `line:col: problem` error.
]]

const Layout = require("@self/Layout")
const Padding = require("@self/Rewrites/Padding")
const Parse = require("@self/Syntax/Parser")
const Rewrite = require("@self/Rewrites")
const SettingsStore = require("@Settings/Store")
const Tree = require("@self/Syntax/Tree")

export type Options = {
	Layout: Layout.Options,
	Rewrites: Rewrite.Choices,
	Padding: boolean,
}

-- Reads the Formatter settings; widths below one column count as one.
const function Read(Settings: SettingsStore.Store): Options
	return {
		Layout = {
			ColumnWidth = math.max(1, Settings:Get("FormatterColumnWidth") :: number),
			IndentType = Settings:Get("FormatterIndentType") :: index<Layout.Options, "IndentType">,
			IndentWidth = math.max(1, Settings:Get("FormatterIndentWidth") :: number),
			QuoteStyle = Settings:Get("FormatterQuoteStyle") :: index<Layout.Options, "QuoteStyle">,
			CallParentheses = Settings:Get("FormatterCallParentheses") :: index<Layout.Options, "CallParentheses">,
			CollapseSimpleStatement = Settings:Get("FormatterCollapseSimpleStatement") :: index<Layout.Options, "CollapseSimpleStatement">,
			SpaceAfterFunctionNames = Settings:Get("FormatterSpaceAfterFunctionNames") :: index<Layout.Options, "SpaceAfterFunctionNames">,
			PreserveBlockNewlineGaps = Settings:Get("FormatterBlockNewlineGaps") == "Preserve",
			SortRequires = Settings:Get("FormatterSortRequires") == true,
		},
		Rewrites = {
			ConditionBindings = Settings:Get("FormatterConditionBindings") == true,
			IfExpressions = Settings:Get("FormatterIfExpressions") == true,
			CompoundAssignments = Settings:Get("FormatterCompoundAssignments") == true,
			Interpolation = Settings:Get("FormatterInterpolation") == true,
			TableUnpack = Settings:Get("FormatterTableUnpack") == true,
			Const = Settings:Get("FormatterConst") == true,
		},
		Padding = Settings:Get("FormatterPadding") == true,
	}
end

-- Raises `line:col: problem` when Source does not parse.
const function Format(Source: string, Options: Options): string
	const Formatted = Layout(Rewrite(Parse(Source), Options.Rewrites), Options.Layout)

	return Tree.Print(if Options.Padding then Padding(Formatted) else Formatted)
end

return {
	Read = Read,
	Format = Format,
}
