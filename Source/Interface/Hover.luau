--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Hover for elements styled through a "Hovered" tag (those whose child controls would take the engine's hover
        state), and blocking: while a menu, a modal or a drag floats over the widget, nothing under it lights up.

    Design Notes:
        MouseEnter and MouseLeave fire even under a covering control, so whether the pointer is inside an element is
        tracked throughout and the tag is shown only while nothing blocks; when the last block lifts, the elements
        still under the pointer light again. The engine's own hover state already stops at the covering control.
]]

const Inside: {[GuiObject]: boolean} = {}
local Blocks = 0

-- Tags Object "Hovered" while the pointer is over it and nothing blocks hover.
const function Track(Object: GuiObject)
	Object.MouseEnter:Connect(function()
		Inside[Object] = true

		if Blocks == 0 then
			Object:AddTag("Hovered")
		end
	end)
	Object.MouseLeave:Connect(function()
		Inside[Object] = nil
		Object:RemoveTag("Hovered")
	end)
	Object.Destroying:Connect(function()
		Inside[Object] = nil
	end)
end

-- Blocks hover until the returned function is called; calling it again does nothing.
const function Block(): () -> ()
	local Released = false

	Blocks += 1

	if Blocks == 1 then
		for Object in Inside do
			Object:RemoveTag("Hovered")
		end
	end

	return function()
		if Released then
			return
		end

		Released = true
		Blocks -= 1

		if Blocks == 0 then
			for Object in Inside do
				Object:AddTag("Hovered")
			end
		end
	end
end

return {
	Track = Track,
	Block = Block,
}
