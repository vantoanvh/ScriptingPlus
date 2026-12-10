--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Owns the layer above the widget's content where floating controls live: dropdown menus, modals and the
        validation message. The interface sets the layer once when it builds the widget.

    Invariants:
        Floating controls are only created after SetLayer.
]]

local Layer: Frame? = nil

const function SetLayer(Frame: Frame?)
	Layer = Frame
end

const function GetLayer(): Frame
	return assert(Layer, "Overlay layer used before the interface set it")
end

-- Object's top-left corner in layer coordinates.
const function Offset(Object: GuiObject): Vector2
	return Object.AbsolutePosition - GetLayer().AbsolutePosition
end

return {
	SetLayer = SetLayer,
	GetLayer = GetLayer,
	Offset = Offset,
}
