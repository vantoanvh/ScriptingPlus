--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Reads and writes Studio's Script Editor colors: applies a palette (switching the editor to its Custom preset)
        and tells whether a palette is the one currently applied.

    Side Effects:
        Apply rewrites every Script Editor color setting the palette names; Studio can freeze briefly while it does.
]]

const Palettes = require("./Palettes")

type StudioColors = Studio & {[string]: Color3 | Enum.StudioScriptEditorColorPresets}

-- Colors compared to recognize the applied palette; together they tell every theme apart.
const IdentityKeys = {"Background Color", "Text Color", "Keyword Color", "String Color", "Comment Color", "Number Color"}

const function Apply(Palette: Palettes.Palette)
	const Studio = settings().Studio :: StudioColors

	Studio["Script Editor Color Preset"] = Enum.StudioScriptEditorColorPresets.Custom

	for Name, Hex in Palette do
		Studio[Name] = Color3.fromHex(Hex)
	end
end

const function IsApplied(Palette: Palettes.Palette): boolean
	const Studio = settings().Studio :: StudioColors

	for _, Key in IdentityKeys do
		const Hex = Palette[Key]
		const Current = Studio[Key]

		if Hex and typeof(Current) == "Color3" and Current:ToHex() ~= Color3.fromHex(Hex):ToHex() then
			return false
		end
	end

	return true
end

return {
	Apply = Apply,
	IsApplied = IsApplied,
}
