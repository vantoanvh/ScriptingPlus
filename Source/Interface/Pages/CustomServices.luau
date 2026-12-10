--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Advanced > Custom services: Create opens a searchable picker of Roblox services (with the script contexts to
        add the picked one for); each added service is a collapsible entry card with its alias, the contexts it is
        offered in, and the autocomplete sources it feeds. Services Roblox does not let plugins index are "Locked" out
        of autocomplete sources; services needing plugin permissions are added for plugins only.

    Design Notes:
        The page edits its own copy of the list and writes the whole list to the settings store after every change.
        Aliases share one namespace with definitions and snippets (Settings/Names). Each card sits in its own Collapse
        so it can slide in when added and out when removed. Which cards are open lives as long as the tab.
]]

const Builder = require("@Interface/Builder")
const Checkbox = require("@Interface/Controls/Checkbox")
const Collapse = require("@Interface/Controls/Collapse")
const DeleteButton = require("@Interface/Controls/DeleteButton")
const Dictionary = require("@Shared/Dictionary")
const EntryCard = require("@Interface/Controls/EntryCard")
const EntryList = require("@Interface/EntryList")
const Names = require("@Settings/Names")
const Page = require("@Interface/Page")
const Picker = require("@Interface/Controls/Picker")
const SettingsEntries = require("@Settings/Entries")
const Style = require("@Interface/Style")
const Text = require("@Interface/Text")
const Tooltip = require("@Interface/Controls/Tooltip")
const ValidatedInput = require("@Interface/Controls/ValidatedInput")
const ValueRow = require("@Interface/Controls/ValueRow")

type Entry = SettingsEntries.CustomServiceEntry

type Card = {
	Wrapper: Collapse.Collapse,
	View: EntryCard.EntryCard,
}

const NoItems = "No services yet. Use Create to add one."
const LockedTip = "Roblox does not let plugins index this service."

const Rules = {
	{
		Selector = ".PickerChecks",
		-- A fixed height like the buttons beside it: the footer sizes to its children, so a share of it would feed back.
		Properties = {Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X},
		Rules = {
			{
				Selector = "::UIListLayout",
				Properties = {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 16),
				},
			},
		},
	},
} :: {Style.Rule}

const function Detail(Service: string): string
	const Info = Dictionary.Services[Service]

	return if Info then Info.Detail else ""
end

const function Create(): Page.Page
	const Open: {[string]: boolean} = {}

	const function Mount(Host: GuiObject, Context: Page.Context): Page.Controller
		const Settings = Context.Settings
		const Items: {Entry} = {}
		const Cards: {[Entry]: Card} = {}
		local Query = ""

		for _, Item in Settings.CustomServices do
			table.insert(Items, table.clone(Item))
		end

		const function Save()
			Settings:SetCustomServices(Items)
		end

		const List = EntryList({Host = Host, Context = Context, NoItems = NoItems, Icon = "CustomServices", Save = Save})

		-- Header: the alias as it appears in code, plus the real service name when they differ.
		const function SyncHeader(Item: Entry)
			const View = Cards[Item].View

			View.Name.Text = Text.Highlight(Item.Alias, Query)
			View.Detail.Text = if Item.Alias == Item.Service then Text.Escape(Detail(Item.Service)) else Text.Highlight(Item.Service, Query)
		end

		const function Update()
			local Shown = 0

			for Index, Item in Items do
				const Card = Cards[Item]
				const Visible = Text.Matches(`{Item.Service} {Item.Alias}`, Query)

				Card.Wrapper.Instance.LayoutOrder = Index
				Card.Wrapper.Instance.Visible = Visible
				SyncHeader(Item)
				Shown += if Visible then 1 else 0
			end

			List.Summarize(Shown, #Items, #Items, Query)
		end

		-- Entering cards start collapsed to nothing, to slide in.
		const function BuildCard(Item: Entry, IsOpen: boolean, Entering: boolean): Card
			const Locked = SettingsEntries.IsAutocompleteLocked(Item.Service)
			const SelfKey = Names.ServiceKey(Item.Service)

			const function Validate(Value: string): string
				return Names.Problem(Settings, Value, SelfKey, Item.Service)
			end

			const function OnAlias(Value: string)
				if Value ~= Item.Alias then
					Item.Alias = Value
					Item.AliasKey = string.lower(Value)
					List.Save()
					Update()
				end
			end

			-- A checkbox showing Value (unchecked while Disabled); a change is written by Write and saved.
			const function Flag(Label: string, Value: boolean, Disabled: boolean, Write: (Value: boolean) -> ()): Instance
				const function OnChange(Next: boolean)
					Write(Next)
					List.Save()
				end

				return Checkbox.Create(Label, Value and not Disabled, OnChange, Disabled).Instance
			end

			const function OnToggle()
				Open[Item.Service] = not Open[Item.Service]
				Cards[Item].View.SetOpen(Open[Item.Service])
			end

			const function OnRemove()
				const Card = Cards[Item]

				Cards[Item] = nil
				Open[Item.Service] = nil
				List.Delete(Items, Item, Card.Wrapper)
				Update()
			end

			const Alias = ValidatedInput.Create({
				Value = Item.Alias,
				Placeholder = Item.Service,
				Tags = "ValueInput Code",
				Validate = Validate,
				OnCommit = OnAlias,
			})
			const View = EntryCard.Create({
				Open = IsOpen,
				OnToggle = OnToggle,
				Actions = {DeleteButton.Create(OnRemove)},
				Rows = {
					ValueRow.Create({Label = "Alias", Value = Alias}).Instance,
					ValueRow.Create({
						Label = "Available in",
						Value = Builder.Create(Instance.new("Frame"), "Checks", {
							Flag("Client", Item.ShowsOnClient, false, function(Value: boolean)
								Item.ShowsOnClient = Value
							end),
							Flag("Server", Item.ShowsOnServer, false, function(Value: boolean)
								Item.ShowsOnServer = Value
							end),
							Flag("Plugins", Item.ShowsOnPlugin, false, function(Value: boolean)
								Item.ShowsOnPlugin = Value
							end),
						}),
					}).Instance,
					ValueRow.Create({
						Label = "Autocomplete",
						Value = Builder.Create(Instance.new("Frame"), "Checks", {
							Flag("Modules", Item.ModuleAutocomplete, Locked, function(Value: boolean)
								Item.ModuleAutocomplete = Value
							end),
							Flag("Instances", Item.InstanceAutocomplete, Locked, function(Value: boolean)
								Item.InstanceAutocomplete = Value
							end),
						}),
					}).Instance,
				},
			})
			const Card = {Wrapper = Collapse.Create(View.Instance, not Entering), View = View}

			Open[Item.Service] = IsOpen
			View.Tag.Text = "Locked"
			View.Tag.Visible = Locked
			Tooltip.Attach(View.Tag, LockedTip)
			Tooltip.Attach(View.Header, Detail(Item.Service))
			Cards[Item] = Card
			Card.Wrapper.Instance.Parent = List.Stack

			return Card
		end

		const function Add(Service: string, Client: boolean, Server: boolean)
			const Alias = if Names.IsOwned(Settings, Service) then Names.Unique(Settings, Service) else Service
			const Item = SettingsEntries.NewCustomService(Service, Alias, Client, Server)

			table.insert(Items, Item)
			List.Save()

			const Card = BuildCard(Item, true, true)

			Update()
			List.Enter(Card.Wrapper, Card.View.Instance)
		end

		-- Service picker (it orders the services itself); Client and Server are rebuilt per highlighted service, since
		-- services needing plugin permissions are plugin-only.
		const function OpenCreate()
			const Taken: {[string]: boolean} = {}
			const Choices: {Picker.Item<string>} = {}
			const Contexts = {Client = true, Server = true}
			const Options = Builder.Create(Instance.new("Frame"), "PickerChecks")
			const Note = Builder.Create(Instance.new("TextLabel"), "PickerNote")

			for _, Item in Settings.CustomServices do
				Taken[Item.Service] = true
			end

			for Service, Info in Dictionary.Services do
				table.insert(Choices, {
					Name = Service,
					Detail = Info.Detail,
					Tag = if Taken[Service] then "Added" elseif SettingsEntries.IsAutocompleteLocked(Service) then "Locked" else nil,
					Disabled = Taken[Service] == true,
					Value = Service,
				})
			end

			const function SetClient(Value: boolean)
				Contexts.Client = Value
			end

			const function SetServer(Value: boolean)
				Contexts.Server = Value
			end

			const function OnActivate(Item: Picker.Item<string>?)
				const Restricted = Item ~= nil and SettingsEntries.IsPluginOnly(Item.Value)

				Options:ClearAllChildren()
				Builder.Create(Options, "", {
					Checkbox.Create("Client", Contexts.Client and not Restricted, SetClient, Restricted).Instance,
					Checkbox.Create("Server", Contexts.Server and not Restricted, SetServer, Restricted).Instance,
				})
				Note.Text = if not Item
					then ""
					elseif Item.Disabled then `{Item.Name} is already added.`
					elseif Restricted then "Plugin-only: needs plugin permissions."
					else ""
			end

			const function OnPick(Item: Picker.Item<string>)
				Add(Item.Value, Contexts.Client, Contexts.Server)
			end

			Picker.Open({
				Title = "Add service",
				Placeholder = "Search services...",
				ActionLabel = "Add",
				Items = Choices,
				Footer = {Options, Note},
				OnActivate = OnActivate,
				OnPick = OnPick,
			})
		end

		const function Filter(Next: string)
			Query = Next
			Update()
		end

		for _, Item in Items do
			BuildCard(Item, Open[Item.Service] == true, false)
		end

		Update()

		return {Filter = Filter, Create = OpenCreate}
	end

	return {HasCreate = true, Mount = Mount}
end

return {
	Create = Create,
	Rules = Rules,
}
