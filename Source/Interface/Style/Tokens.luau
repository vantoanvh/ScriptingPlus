--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Defines the style tokens that rules reference as "$Name": theme colors and images for Studio's dark and light
        themes, plus fonts and the corner radius shared by both. Values match the HTML mockup (Mockups/NewUI/Style.css).

    Invariants:
        Dark and Light define the same names; the style sheet swaps between them when Studio's theme changes.
        Colors the mockup draws translucent are pre-blended over Surface, since Color3 has no alpha.
]]

const SansFamily = "rbxasset://fonts/families/SourceSansPro.json"
const MonoFamily = "rbxasset://fonts/families/Inconsolata.json"
const EditorFamily = "rbxasset://fonts/families/RobotoMono.json"
const Utility = "rbxasset://studio_svg_textures/Shared/Utility"

-- Theme colors.
export type Palette = {[string]: Color3}

return {
	Shared = {
		Radius = UDim.new(0, 3),
		-- Corners of pieces inside a card whose 1px border is drawn by padding (see Style's RoundTop/RoundBottom).
		RadiusInner = UDim.new(0, 2),
		Sans = Font.new(SansFamily),
		SansSemibold = Font.new(SansFamily, Enum.FontWeight.SemiBold),
		Mono = Font.new(MonoFamily, Enum.FontWeight.Bold),
		Editor = Font.new(EditorFamily),
		OnAccent = Color3.fromRGB(255, 255, 255),
	} :: {[string]: unknown},

	Dark = {
		Field = Color3.fromRGB(25, 26, 31),
		FieldHover = Color3.fromRGB(34, 35, 42),
		Base = Color3.fromRGB(27, 29, 33),
		Inset = Color3.fromRGB(32, 34, 39),
		InsetHover = Color3.fromRGB(35, 38, 43),
		Surface = Color3.fromRGB(39, 41, 48),
		Hover = Color3.fromRGB(45, 48, 56),
		Selection = Color3.fromRGB(27, 42, 92),
		Border = Color3.fromRGB(48, 51, 60),
		BorderHover = Color3.fromRGB(81, 86, 98),
		Text = Color3.fromRGB(222, 222, 222),
		Strong = Color3.fromRGB(220, 220, 220),
		Soft = Color3.fromRGB(190, 191, 193),
		Muted = Color3.fromRGB(150, 150, 150),
		Placeholder = Color3.fromRGB(105, 107, 115),
		Emphasis = Color3.fromRGB(255, 255, 255),
		Accent = Color3.fromRGB(71, 129, 255),
		AccentHover = Color3.fromRGB(86, 143, 255),
		AccentPress = Color3.fromRGB(58, 109, 218),
		Off = Color3.fromRGB(40, 41, 49),
		OffHover = Color3.fromRGB(55, 57, 66),
		OffPress = Color3.fromRGB(31, 32, 39),
		Danger = Color3.fromRGB(220, 72, 72),
		DangerText = Color3.fromRGB(236, 160, 160),
		Caution = Color3.fromRGB(230, 180, 80),
		Code = Color3.fromRGB(115, 211, 255),
		Thumb = Color3.fromRGB(106, 111, 129),
		Track = Color3.fromRGB(36, 38, 45),
		Icon = Color3.fromRGB(255, 255, 255),
		ThumbHover = Color3.fromRGB(122, 128, 148),
		SwatchBorder = Color3.fromRGB(65, 67, 73),
	} :: Palette,

	Light = {
		Field = Color3.fromRGB(255, 255, 255),
		FieldHover = Color3.fromRGB(247, 248, 250),
		Base = Color3.fromRGB(242, 243, 245),
		Inset = Color3.fromRGB(233, 235, 239),
		InsetHover = Color3.fromRGB(226, 229, 234),
		Surface = Color3.fromRGB(250, 250, 251),
		Hover = Color3.fromRGB(228, 232, 240),
		Selection = Color3.fromRGB(214, 228, 255),
		Border = Color3.fromRGB(214, 217, 223),
		BorderHover = Color3.fromRGB(170, 175, 186),
		Text = Color3.fromRGB(30, 32, 38),
		Strong = Color3.fromRGB(25, 27, 32),
		Soft = Color3.fromRGB(70, 70, 70),
		Muted = Color3.fromRGB(98, 103, 114),
		Placeholder = Color3.fromRGB(150, 154, 163),
		Emphasis = Color3.fromRGB(10, 12, 16),
		Accent = Color3.fromRGB(51, 112, 240),
		AccentHover = Color3.fromRGB(70, 128, 250),
		AccentPress = Color3.fromRGB(40, 94, 210),
		Off = Color3.fromRGB(205, 208, 215),
		OffHover = Color3.fromRGB(190, 194, 203),
		OffPress = Color3.fromRGB(215, 218, 224),
		Danger = Color3.fromRGB(205, 52, 52),
		DangerText = Color3.fromRGB(170, 36, 36),
		Caution = Color3.fromRGB(176, 112, 0),
		Code = Color3.fromRGB(0, 106, 196),
		Thumb = Color3.fromRGB(178, 183, 194),
		Track = Color3.fromRGB(226, 228, 233),
		Icon = Color3.fromRGB(38, 38, 38),
		ThumbHover = Color3.fromRGB(150, 156, 170),
		SwatchBorder = Color3.fromRGB(213, 213, 213),
	} :: Palette,

	-- Studio images that differ by theme, by theme name (the checkbox boxes of the Properties widget).
	Images = {
		Dark = {
			CheckOn = `{Utility}/Dark/Standard/CheckboxOn.png`,
			CheckOff = `{Utility}/Dark/Standard/CheckboxOff.png`,
		},
		Light = {
			CheckOn = `{Utility}/Light/Standard/CheckboxOn.png`,
			CheckOff = `{Utility}/Light/Standard/CheckboxOff.png`,
		},
	} :: {[string]: {[string]: string}},
}
