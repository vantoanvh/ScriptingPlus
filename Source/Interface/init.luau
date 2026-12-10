--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Builds the settings widget: its button on the plugin's toolbar, the window with every page, the overlay layer
        for floating controls, and the style sheet that styles all of it.

    Owned State:
        The widget, toolbar button, shell and style it creates.

    Side Effects:
        Pages write accepted values through the shared settings store.
]]

const Builder = require("@self/Builder")
const Controls = require("@self/Controls")
const Icons = require("@self/Icons")
const Overlay = require("@self/Controls/Overlay")
const Page = require("@self/Page")
const SettingLayout = require("@self/Pages/Settings/Layout")
const SettingsPage = require("@self/Pages/Settings")
const SettingsStore = require("@Settings/Store")
const Shell = require("@self/Shell")
const CustomServicesPage = require("@self/Pages/CustomServices")
const QuickAccessPage = require("@self/Pages/QuickAccess")
const SnippetsPage = require("@self/Pages/Snippets")
const CustomDefinitionsPage = require("@self/Pages/CustomDefinitions")
const AboutPage = require("@self/Pages/About")
const Style = require("@self/Style")
const ThemesPage = require("@self/Pages/Themes")

export type Controller = {
	Destroy: (Controller) -> (),
}

type ControllerData = Controller & {
	Widget: DockWidgetPluginGui,
	Button: PluginToolbarButton,
	Shell: Shell.Shell,
	Style: Style.Style,
}

const RootRules = {
	{Selector = ".Root", Properties = {Size = UDim2.fromScale(1, 1)}},
	{Selector = ".Layer", Properties = {Size = UDim2.fromScale(1, 1), ZIndex = 10}},
} :: {Style.Rule}

const function Destroy(self: Controller)
	const Data = self :: ControllerData

	Data.Shell.Destroy()
	Data.Style:Destroy()
	Overlay.SetLayer(nil)
	Data.Button:Destroy()
	Data.Widget:Destroy()
end

-- Setting tabs search as "Search <name> settings...".
const function SettingTab(Data: SettingLayout.Page): Page.Tab
	return {
		Id = Data.Id,
		Name = Data.Name,
		Tip = Data.Tip,
		SearchLabel = `{string.lower((string.gsub(Data.Name, "s$", "")))} settings`,
		Page = SettingsPage.Create(Data),
	}
end

const function Build(Plugin: Plugin, Toolbar: PluginToolbar, Settings: SettingsStore.Store): Controller
	const WidgetInfo = DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, false, 720, 560, 360, 360)
	const Button = Toolbar:CreateButton("Settings", "Open the Scripting+ settings.", Icons.Images.Plugin)
	const Widget = Plugin:CreateDockWidgetPluginGuiAsync("ScriptingPlusV2Settings", WidgetInfo)
	const Layer = Builder.Create(Instance.new("Frame"), "Layer")
	const Rules: {Style.Rule} = {}
	const SettingTabs: {Page.Tab} = {}

	const function QuickAccessBadge(): string
		return tostring(#Settings.QuickAccess)
	end

	const function CustomServicesBadge(): string
		return tostring(#Settings.CustomServices)
	end

	const function SnippetsBadge(): string
		return tostring(#Settings.Snippets)
	end

	const function CustomDefinitionsBadge(): string
		return tostring(#Settings.Definitions.List)
	end

	for _, Group in {
		Controls,
		Shell.Rules,
		SettingsPage.Rules,
		ThemesPage.Rules,
		QuickAccessPage.Rules,
		CustomServicesPage.Rules,
		SnippetsPage.Rules,
		CustomDefinitionsPage.Rules,
		AboutPage.Rules,
		RootRules,
	} do
		table.move(Group, 1, #Group, #Rules + 1, Rules)
	end

	for _, Data in SettingLayout.AutoComplete do
		table.insert(SettingTabs, SettingTab(Data))
	end

	Overlay.SetLayer(Layer)

	const Window = Shell.Create({
		{Caption = "Auto-complete", Tabs = SettingTabs},
		{
			Caption = "Settings",
			Tabs = {
				{Id = "Themes", Name = "Themes", Tip = "Full of VSCode code editor themes", Page = ThemesPage.Create()},
				SettingTab(SettingLayout.Formatter),
			},
		},
		{
			Caption = "Advanced",
			Tabs = {
				{
					Id = "QuickAccess",
					Name = "Quick-access",
					Tip = "Create customizable quick-access items",
					Page = QuickAccessPage.Create(),
					Badge = QuickAccessBadge,
				},
				{
					Id = "CustomServices",
					Name = "Custom services",
					Tip = "Set service filtering, overrides, and recognitions",
					Page = CustomServicesPage.Create(),
					Badge = CustomServicesBadge,
				},
				{Id = "Snippets", Name = "Snippets", Tip = "Manage reusable code snippets", Page = SnippetsPage.Create(), Badge = SnippetsBadge},
				{
					Id = "CustomDefinitions",
					Name = "Custom definitions",
					Tip = "Create customizable definitions for auto-complete",
					Page = CustomDefinitionsPage.Create(),
					Badge = CustomDefinitionsBadge,
				},
			},
		},
		{
			Caption = "Scripting+",
			Tabs = {{Id = "About", Name = "About", Tip = "Version, license, and resetting to defaults", Page = AboutPage.Create()}},
		},
	}, Settings)
	const Root = Builder.Create(Instance.new("Frame"), "Root", {Window.Instance, Layer})
	const Styling = Style(Root, Rules)

	Button.ClickableWhenViewportHidden = true
	Widget.Title = "Scripting+"
	Widget.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	Root.Parent = Widget
	Button.Click:Connect(function()
		Widget.Enabled = not Widget.Enabled
	end)
	Widget:GetPropertyChangedSignal("Enabled"):Connect(function()
		Button:SetActive(Widget.Enabled)
	end)

	return {
		Widget = Widget,
		Button = Button,
		Shell = Window,
		Style = Styling,
		Destroy = Destroy,
	}
end

return Build
