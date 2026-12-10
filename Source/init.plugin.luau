--!strict
--!optimize 2

--[[
    Scripting+
    Copyright (C) 2026 vantoanvh

    This Source Code Form is subject to the terms of the Mozilla Public
    License, v. 2.0. If a copy of the MPL was not distributed with this
    file, You can obtain one at https://mozilla.org/MPL/2.0/.

    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Composes the plugin: loads and persists settings, starts the editor integration, the settings interface and
        the Format button on the plugin's toolbar, and tears them down when the plugin unloads.
        Does nothing outside Studio edit mode.

    Side Effects:
        Writes the migrated settings to plugin storage after every accepted setting change.
]]

const RunService = game:GetService("RunService")

if not RunService:IsEdit() then
	return
end

const Editor = require("@self/Editor")
const FormatButton = require("@self/Formatter/Button")
const Interface = require("@self/Interface")
const SettingsInvalidation = require("@self/Settings/Invalidation")
const Migration = require("@self/Settings/Migration")
const SettingsStore = require("@self/Settings/Store")

const SettingKey = "ScriptingPlus"

const RawSettings = plugin:GetSetting(SettingKey)
const SavedSettings = if type(RawSettings) == "table" then RawSettings else nil
const Settings = SettingsStore(SavedSettings)
const EditorRuntime = Editor(Settings)

const SettingsConnection = Settings:OnChanged(function(_: string, Invalidation: SettingsInvalidation.Result)
	EditorRuntime:ApplySettings(Invalidation)
	plugin:SetSetting(SettingKey, Migration.Merge(SavedSettings, Settings:Export()))
end)

const Toolbar = plugin:CreateToolbar("Scripting+ v2")
const InterfaceController = Interface(plugin, Toolbar, Settings)
const RemoveFormatButton = FormatButton(plugin, Toolbar, Settings)

plugin.Unloading:Connect(function()
	-- The interface first: closing its pages may still save settings.
	InterfaceController:Destroy()
	RemoveFormatButton()
	Toolbar:Destroy()
	SettingsConnection:Disconnect()
	EditorRuntime:Destroy()
end)
