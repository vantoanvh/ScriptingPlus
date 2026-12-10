--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Collects every control's style rules, in one list for the widget's style sheet. Pages require the controls
        they use directly.
]]

const Button = require("@self/Button")
const Checkbox = require("@self/Checkbox")
const CodeEditor = require("@self/CodeEditor")
const Collapse = require("@self/Collapse")
const DeleteButton = require("@self/DeleteButton")
const Empty = require("@self/Empty")
const EntryCard = require("@self/EntryCard")
const IconButton = require("@self/IconButton")
const Menu = require("@self/Menu")
const Modal = require("@self/Modal")
const Picker = require("@self/Picker")
const Scroll = require("@self/Scroll")
const Section = require("@self/Section")
const Segmented = require("@self/Segmented")
const Style = require("@Interface/Style")
const Toggle = require("@self/Toggle")
const Tooltip = require("@self/Tooltip")
const ValidatedInput = require("@self/ValidatedInput")
const ValueRow = require("@self/ValueRow")

const Rules: {Style.Rule} = {}

-- Base controls first: a control's rules may restyle the controls it contains (Picker, EntryCard).
for _, Group in {
	Button.Rules,
	IconButton.Rules,
	DeleteButton.Rules,
	Toggle.Rules,
	Checkbox.Rules,
	Segmented.Rules,
	ValidatedInput.Rules,
	ValueRow.Rules,
	Collapse.Rules,
	Section.Rules,
	EntryCard.Rules,
	Scroll.Rules,
	Empty.Rules,
	Tooltip.Rules,
	Menu.Rules,
	Modal.Rules,
	Picker.Rules,
	CodeEditor.Rules,
} do
	table.move(Group, 1, #Group, #Rules + 1, Rules)
end

return Rules
