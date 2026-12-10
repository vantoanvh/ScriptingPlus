--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Maps the interface's icon names to Studio's built-in images (the same files the mockup's Assets were copied
        from); the Scripting+ icons (the toolbar's, and the larger logo on the About page) are the only uploaded
        images. Style rules tint the glyphs per theme through ImageColor3; colored icons keep their colors.

    Invariants:
        Every name used by a control or page is listed in Images.
]]

const Svg = "rbxasset://studio_svg_textures"
const InsertableObjects = `{Svg}/Shared/InsertableObjects/Dark/Standard`
const Navigation = `{Svg}/Shared/Navigation/Dark/Standard`

return {
	Images = {
		About = `{Svg}/Lua/FileSync/Dark/Standard/Info.png`,
		AboutLogo = "rbxthumb://type=Asset&id=80069866672503&w=420&h=420",
		Chevron = `{Navigation}/Fwd.png`,
		Clear = `{Svg}/Lua/Explorer/Light/Standard/clearSearch.png`,
		Close = `{Navigation}/CloseWidget.png`,
		CustomDefinitions = `{InsertableObjects}/Snippet.png`,
		CustomServices = `{InsertableObjects}/Configuration.png`,
		DefinitionSettings = `{InsertableObjects}/TypeParameter.png`,
		Delete = `{Svg}/Shared/Ribbon/Dark/Standard/RibbonDeleteSmall.png`,
		Dropdown = `{Navigation}/DropdownArrow.png`,
		Formatter = `{InsertableObjects}/Tool.png`,
		General = `{Svg}/Shared/WidgetIcons/Dark/Standard/CommandBar.png`,
		Info = `{Svg}/Lua/FileSync/Dark/Standard/Info.png`,
		Instances = `{InsertableObjects}/Part.png`,
		Modules = `{InsertableObjects}/ModuleScript.png`,
		Plus = `{Svg}/Lua/AvatarSettings/Dark/Standard/plus-heavy-dark.png`,
		Plugin = "rbxassetid://82049782989423",
		QuickAccess = `{InsertableObjects}/Module.png`,
		Search = "rbxasset://textures/ui/SearchIcon.png",
		ServiceSettings = `{Svg}/Shared/InsertableObjects/Dark/Large/Service.png`,
		Snippets = `{InsertableObjects}/Script.png`,
		Themes = `{Svg}/Lua/StyleEditor/Dark/Standard/Typography.png`,
	} :: {[string]: string},
	-- Icons whose own colors carry meaning; the theme tint would wash them out.
	Colored = {
		AboutLogo = true,
		Modules = true,
	} :: {[string]: boolean},
}
