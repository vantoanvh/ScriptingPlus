--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Hover tips: once the mouse rests on an object for half a second, its tip shows beside it in the overlay layer,
        toward the middle of the widget. Pressing the object or leaving it hides the tip.

    Design Notes:
        One tip label is shared by every object; an object's text lives in an attribute so it can change while shown.
]]

const Builder = require("@Interface/Builder")
const Overlay = require("./Overlay")
const Style = require("@Interface/Style")

const ShowDelay = 0.5
const Gap = 4
const TextAttribute = "Tooltip"

const Rules = {
	{
		Selector = ".Tooltip",
		Properties = {
			Size = UDim2.new(),
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundTransparency = 0,
			BackgroundColor3 = "$Surface",
			TextSize = 13,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 50,
		},
		Rules = {
			{Selector = "::UICorner", Properties = {CornerRadius = "$Radius"}},
			{Selector = "::UIStroke", Properties = {Color = "$Border", ApplyStrokeMode = Enum.ApplyStrokeMode.Border}},
			{Selector = "::UIPadding", Properties = {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4)}},
			{Selector = "::UISizeConstraint", Properties = {MaxSize = Vector2.new(260, math.huge)}},
		},
	},
} :: {Style.Rule}

local Label: TextLabel? = nil
local Owner: GuiObject? = nil
local Stamp = 0

const function Hide()
	Stamp += 1
	Owner = nil

	if Label then
		Label.Visible = false
	end
end

const function Show(Object: GuiObject)
	const Text = Object:GetAttribute(TextAttribute)

	if type(Text) ~= "string" or Text == "" then
		return
	end

	const Layer = Overlay.GetLayer()
	const Tip = if Label and Label.Parent == Layer then Label else Builder.Create(Instance.new("TextLabel"), "Tooltip")
	const Offset = Overlay.Offset(Object)
	const Size = Object.AbsoluteSize
	const Right = Offset.X + Size.X / 2 > Layer.AbsoluteSize.X / 2
	const Below = Offset.Y + Size.Y / 2 < Layer.AbsoluteSize.Y / 2

	Label = Tip
	Tip.Text = Text
	Tip.AnchorPoint = Vector2.new(if Right then 1 else 0, if Below then 0 else 1)
	Tip.Position = UDim2.fromOffset(if Right then Offset.X + Size.X else Offset.X, if Below then Offset.Y + Size.Y + Gap else Offset.Y - Gap)
	Tip.Visible = true
	Tip.Parent = Layer
end

-- Changes Object's tip, including while it is shown; an empty text shows none.
const function SetText(Object: GuiObject, Text: string)
	Object:SetAttribute(TextAttribute, Text)

	if Owner == Object and Label and Label.Visible then
		if Text == "" then
			Hide()
		else
			Label.Text = Text
		end
	end
end

const function Attach(Object: GuiObject, Text: string)
	SetText(Object, Text)
	Object.MouseEnter:Connect(function()
		Hide()

		const Current = Stamp

		Owner = Object
		task.delay(ShowDelay, function()
			if Stamp == Current and Owner == Object then
				Show(Object)
			end
		end)
	end)
	Object.MouseLeave:Connect(function()
		if Owner == Object then
			Hide()
		end
	end)
	Object.InputBegan:Connect(function(Input: InputObject)
		if Owner == Object and Input.UserInputType == Enum.UserInputType.MouseButton1 then
			Hide()
		end
	end)
	Object.Destroying:Connect(function()
		if Owner == Object then
			Hide()
		end
	end)
end

return {
	Attach = Attach,
	SetText = SetText,
	Rules = Rules,
}
