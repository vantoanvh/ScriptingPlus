--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Text box validated as you type: Validate returns why the text is invalid ("" when valid), shown as a red
        outline and, while the box has focus, a message under it. Commits on focus loss or Enter only when valid
        (trimmed); invalid text stays so it can be fixed.

    Design Notes:
        Tags pick the look: "ValueInput" fills a row's value cell (pages may style their own, such as "AliasInput");
        "Code" uses the mono font and "Expression" the code color. Focus has no style state, so the box carries a
        "Focused" tag while focused. One message label is shared by every input, since only the focused one shows it.
]]

const Builder = require("@Interface/Builder")
const Overlay = require("./Overlay")
const Style = require("@Interface/Style")
const Text = require("@Interface/Text")

export type Options = {
	Value: string,
	Placeholder: string?,
	Tags: string,
	Validate: ((Text: string) -> string)?,
	OnCommit: (Text: string) -> (),
}

const MessageGap = 4
const MessageMinWidth = 220

const Rules = {
	{
		Selector = ".ValueInput",
		Properties = {Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = "$Strong", TextTruncate = Enum.TextTruncate.AtEnd},
		Rules = {
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14)}},
			{
				Selector = "::UIStroke",
				Properties = {Color = "$Accent", Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border},
				Transitions = {Transparency = "$Fast", Color = "$Fast"},
			},
		},
	},
	{Selector = ".ValueInput.Focused", Priority = 3, Rules = {{Selector = "::UIStroke", Properties = {Transparency = 0}}}},
	{Selector = ".Invalid", Priority = 4, Rules = {{Selector = "::UIStroke", Properties = {Color = "$Danger", Transparency = 0}}}},
	{Selector = ".Code", Priority = 2, Properties = {FontFace = "$Mono"}},
	{Selector = ".Expression", Priority = 2, Properties = {TextColor3 = "$Code"}},
	{
		Selector = ".FieldMessage",
		Properties = {
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundTransparency = 0,
			BackgroundColor3 = "$Danger",
			TextColor3 = "$OnAccent",
			TextSize = 12,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 50,
		},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4)}},
		},
	},
} :: {Style.Rule}

local Message: TextLabel? = nil
-- Keeps the shown message under its input while the input moves (a new entry opens and scrolls into view).
local Follow: RBXScriptConnection? = nil

-- The shared message label, recreated when the overlay layer it lived in was replaced.
const function GetMessage(): TextLabel
	if const Existing = Message then
		if Existing.Parent then
			return Existing
		end
	end

	const Label = Builder.Create(Instance.new("TextLabel"), "FieldMessage")

	Label.Parent = Overlay.GetLayer()
	Message = Label

	return Label
end

const function PlaceMessage(Label: TextLabel, Input: TextBox)
	const Offset = Overlay.Offset(Input)

	Label.Position = UDim2.fromOffset(Offset.X, Offset.Y + Input.AbsoluteSize.Y + MessageGap)
end

const function HideMessage()
	if const Connection = Follow then
		Connection:Disconnect()
		Follow = nil
	end

	if const Label = Message then
		Label.Visible = false
	end
end

const function ShowMessage(Input: TextBox, Problem: string)
	if Problem == "" then
		HideMessage()

		return
	end

	const Label = GetMessage()
	const Constraint = Label:FindFirstChildOfClass("UISizeConstraint") or Instance.new("UISizeConstraint")

	Constraint.MaxSize = Vector2.new(math.max(Input.AbsoluteSize.X, MessageMinWidth), math.huge)
	Constraint.Parent = Label
	Label.Text = Problem
	Label.Visible = true
	PlaceMessage(Label, Input)

	if not Follow then
		Follow = Input:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
			PlaceMessage(Label, Input)
		end)
	end
end

const function Create(Options: Options): TextBox
	const Input = Builder.Create(Instance.new("TextBox"), Options.Tags)
	const Validate = Options.Validate

	const function Check(): boolean
		const Problem = if Validate then Validate(Input.Text) else ""

		Builder.SetTag(Input, "Invalid", Problem ~= "")

		if Input:IsFocused() then
			ShowMessage(Input, Problem)
		end

		return Problem == ""
	end

	Input.Text = Options.Value
	Input.PlaceholderText = Options.Placeholder or ""
	Input:GetPropertyChangedSignal("Text"):Connect(function()
		Check()
	end)
	Input.Focused:Connect(function()
		Builder.SetTag(Input, "Focused", true)
		Check()
	end)
	Input.FocusLost:Connect(function()
		Builder.SetTag(Input, "Focused", false)
		HideMessage()

		if Check() then
			Input.Text = Text.Trim(Input.Text)
			Options.OnCommit(Input.Text)
		end
	end)

	return Input
end

return {
	Create = Create,
	Rules = Rules,
}
