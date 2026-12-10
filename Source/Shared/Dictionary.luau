--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Defines canonical service, definition, directive, and snippet metadata.
        Keeps static completion data independent from runtime state and UI code.
]]

export type ServiceInfo = {
	Detail: string,
	Tags: { Enum.CompletionItemTag }?,
}

export type DefinitionContext = {
	Client: boolean,
	Server: boolean,
	Plugin: boolean,
}

export type DefinitionImportKind = "Service" | "Definition"

export type DefinitionImport = {
	Kind: DefinitionImportKind,
	Name: string,
}

export type DefinitionInfo = {
	Detail: string,
	Expression: string,
	Context: DefinitionContext,
	Kind: string?,
	Identity: string?,
	Aliases: { string }?,
	Order: number?,
	Imports: { DefinitionImport },
}

export type Dictionary = {
	Directives: { [string]: string },
	Attributes: { [string]: string },
	Linting: { [string]: string },
	Definitions: { [string]: DefinitionInfo },
	Snippets: { [string]: string },
	Services: { [string]: ServiceInfo },
}

const Data = {
	Directives = {
		["strict"] = "Enables strict type checking for this file.",
		["nonstrict"] = "Uses non-strict type checking for this file. This is the default mode.",
		["nocheck"] = "Disables Luau type checking for this file.",
		["nolint"] = "Disables all lint warnings for this file. Add a lint name after it to disable only that warning.",
		["native"] = "Requests native code generation for this file when native compilation is available.",

		["optimize 0"] = "Disables Luau compiler optimizations for this file.",
		["optimize 1"] = "Uses the standard Luau optimization level for this file.",
		["optimize 2"] = "Uses the highest Luau optimization level for this file.",
	},

	Attributes = {
		["checked"] = "Forces the annotated function to be type checked.",
		["deprecated"] = "Marks the annotated function as deprecated so callers receive a deprecation warning.",
		["native"] = "Requests native code generation for the annotated function when native compilation is available.",
		["noinline"] = "Prevents the compiler from inlining the annotated function into its callers.",
	},

	Linting = {
		UnknownGlobal = "Warns when code reads a global name that is not known to Luau.",
		DeprecatedGlobal = "Warns when code uses a deprecated global name.",
		GlobalUsedAsLocal = "Warns when a global assignment looks like it should be a local variable.",
		LocalShadow = "Warns when a local variable shadows another local or global name.",
		SameLineStatement = "Warns when multiple statements on one line make the code ambiguous or hard to read.",
		MultiLineStatement = "Warns when a statement split across lines may be parsed differently than intended.",
		LocalUnused = "Warns when a local variable is never used.",
		FunctionUnused = "Warns when a local function is never used.",
		ImportUnused = "Warns when a local assigned from require is never used.",
		BuiltinGlobalWrite = "Warns when code writes to a built-in global such as table or string.",
		PlaceholderRead = "Warns when the placeholder variable _ is read instead of only assigned.",
		UnreachableCode = "Warns when code can never execute.",
		UnknownType = "Warns when a string used as a type or class name is not recognized.",
		ForRange = "Warns when a numeric for loop range is likely wrong or runs an unexpected number of times.",
		UnbalancedAssignment = "Warns when an assignment has a mismatched number of variables and values.",
		ImplicitReturn = "Warns when a function returns values on some paths but falls through on others.",
		DuplicateLocal = "Warns when the same local name is declared more than once in one declaration.",
		FormatString = "Warns when a literal format or pattern string is invalid for the function using it.",
		TableLiteral = "Warns when a table literal has ignored or duplicate entries.",
		UninitializedLocal = "Warns when a local variable is used before any value is assigned to it.",
		DuplicateFunction = "Warns when the same function is declared more than once in the same scope.",
		DeprecatedApi = "Warns when code uses a deprecated API member.",
		TableOperations = "Warns when table library operations are used incorrectly or inefficiently.",
		DuplicateCondition = "Warns when the same condition is repeated in an if, elseif, and, or expression.",
		MisleadingAndOr = "Warns when an and-or expression behaves differently from a safe conditional expression.",
		CommentDirective = "Warns when a Luau comment directive is unknown or malformed.",
		IntegerParsing = "Warns when a string that should parse as an integer is invalid.",
		ComparisonPrecedence = "Warns when comparison or not precedence is likely different from the intended logic.",
	},

	Definitions = {
		Camera = {
			Detail = "References the current camera in the workspace.",
			Expression = "workspace.CurrentCamera",
			Context = {
				Client = true,
				Server = true,
				Plugin = true,
			},
			Kind = "Camera",
			Order = 1,
			Imports = {},
		},
		Parent = {
			Detail = "Stores a reference to the parent of the current script.",
			Expression = "script.Parent",
			Context = {
				Client = true,
				Server = true,
				Plugin = true,
			},
			Kind = "Instance",
			Order = 2,
			Imports = {},
		},
		Player = {
			Detail = "References the local player instance.",
			Expression = "<$1>.LocalPlayer",
			Context = {
				Client = true,
				Server = false,
				Plugin = false,
			},
			Kind = "Player",
			Identity = "Player",
			Aliases = {"LocalPlayer"},
			Order = 4,
			Imports = {
				{
					Kind = "Service",
					Name = "Players",
				},
			},
		},
		Character = {
			Detail = "References the local player's current character.",
			Expression = "<$1>.Character or <$1>.CharacterAdded:Wait()",
			Context = {
				Client = true,
				Server = false,
				Plugin = false,
			},
			Kind = "Model",
			Order = 5,
			Imports = {
				{
					Kind = "Definition",
					Name = "Player",
				},
			},
		},
		Humanoid = {
			Detail = "References the local character's humanoid.",
			Expression = '<$1>:WaitForChild("Humanoid")',
			Context = {
				Client = true,
				Server = false,
				Plugin = false,
			},
			Kind = "Humanoid",
			Order = 7,
			Imports = {
				{
					Kind = "Definition",
					Name = "Character",
				},
			},
		},
	},

	Snippets = {
		["clock"] = "os.clock",
		["sub"] = "string.sub",
		["gsub"] = "string.gsub",
		["match"] = "string.match",
		["lower"] = "string.lower",
		["random"] = "math.random",
		["clamp"] = "math.clamp",
		["floor"] = "math.floor",
		["round"] = "math.round",
		["lerp"] = "math.lerp",
		["rad"] = "math.rad",
		["sin"] = "math.sin",
		["cos"] = "math.cos",
		["tan"] = "math.tan",
		["deg"] = "math.deg",
		["magnitude"] = "vector.magnitude",
	},

	Services = {
		AdService = {
			Detail = "A class that allows the display of mobile video ads.",
		},
		AnalyticsService = {
			Detail = "Collection of methods that allows developers to track how users interact with their experiences.",
		},
		AnimationClipProvider = {
			Detail = "Provides functions to load and preview `AnimationClip`.",
		},
		AnimationFromVideoCreatorService = {
			Detail = "Internal service for creating, tracking, processing, and downloading animation-from-video jobs.",
		},
		AssetDeliveryProxy = {
			Detail = "Internal non-replicated service for configuring Roblox's asset delivery proxy.",
		},
		AssetService = {
			Detail = "A non-replicated service that handles asset-related queries to the Roblox web API.",
		},
		AvatarCreationService = {
			Detail = "A service to support developer avatar creators.",
		},
		AvatarEditorService = {
			Detail = "A service to support developer Avatar Editors.",
		},
		BadgeService = {
			Detail = "Provides information on badges and awards them.",
		},
		BrowserService = {
			Detail = "Internal non-replicated service for opening browser windows and native overlays, executing JavaScript, and exchanging browser commands.",
		},
		CacheableContentProvider = {
			Detail = "A variant of the `ContentProvider` that caches assets that have already been received. This service is not used directly, but it is used by the services that inherit from it.",
		},
		CaptureService = {
			Detail = "A service which provides control over screenshot and video capture features.",
		},
		ChangeHistoryService = {
			Detail = "Must be used by plugins to communicate to Studio how to undo and redo the changes which they make to the experience.",
		},
		Chat = {
			Detail = "Houses the Luau code responsible for running the legacy chat system.",
		},
		ClusterPacketCache = {
			Detail = "An internal service meant to cache cluster packets.",
		},
		CollectionService = {
			Detail = "A service which manages instance collections using assigned tags.",
		},
		CommerceService = {
			Detail = "Supports real-world purchases that you can bundle with digital benefits.",
		},
		ConfigService = {
			Detail = "A game service that gives access to in-experience configuration with updates in real time.",
		},
		ConfigureServerService = {
			Detail = "Internal Roblox service related to server configuration. It exposes no public members.",
		},
		ContentProvider = {
			Detail = "Service that is used to load content, or assets, into a game.",
		},
		ContextActionService = {
			Detail = "A service used to bind user input to contextual actions.",
		},
		ControllerService = {
			Detail = "Container class for the `HumanoidController` among other classes.",
		},
		CookiesService = {
			Detail = "A backend service used by Roblox to control HTTP cookies. Its functions are not available to developers.",
		},
		CoreGui = {
			Detail = "The CoreGui is a service used to store Guis created in-game by Roblox for the core user interface found in every game (such as the game menu, the playerlist, the backpack, etc.). It can also be used by `Plugin` in Roblox Studio.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		CoreScriptDebuggingManagerHelper = {
			Detail = "Internal helper service for CoreScript debugging management.",
		},
		CreatorStoreService = {
			Detail = "Studio service for retrieving Creator Store asset and product information and performing Creator Store purchases.",
		},
		DataStoreService = {
			Detail = "A game service that gives access to persistent data storage across places in a game.",
		},
		Debris = {
			Detail = "Allows scheduling the guaranteed destruction of an object without yielding. .",
		},
		DebugSettings = {
			Detail = "Collection of various developer-facing diagnostics information.",
		},
		DebuggerManager = {
			Detail = "Manages Studio debugger instances and debugger stepping, resume, and debugging state.",
			Tags = { Enum.CompletionItemTag.CommandLinePermissions },
		},
		DraftsService = {
			Detail = "Studio service for Team Create script drafts, including draft status, diffs, commits, restores, and updates.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		DraggerService = {
			Detail = "Studio service that controls dragger behavior, snapping, movement modes, hover visuals, collisions, and related tool settings.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		EncodingService = {
			Detail = "Service providing common encoding, hashing, and compression methods.",
		},
		ExperienceNotificationService = {
			Detail = "Service containing methods to validate users and prompt them to enable experience notifications.",
		},
		FeatureRestrictionManager = {
			Detail = "Internal service for surfacing feature restriction and timeout interventions.",
		},
		FlagStandService = {
			Detail = "An internal service responsible for handling the now deprecated `FlagStand` and `Flag` objects.",
		},
		FriendService = {
			Detail = "An internal service which is used to send, cancel, accept and decline connection requests in-game.",
		},
		GamePassService = {
			Detail = "A service associated with the legacy game pass system. Use `MarketplaceService` for all new work.",
		},
		GameSettings = {
			Detail = "A container for miscellaneous in-game options.",
		},
		GamepadService = {
			Detail = "The GamepadService is internally responsible for handling inputs from various controllers, such as Xbox One or PlayStation DualShock controllers.",
		},
		GenerationService = {
			Detail = "Service that allows developers to generate 3D objects from text prompts.",
		},
		GenericChallengeService = {
			Detail = "Internal service that signals the lifecycle of generic challenges, such as required, loaded, completed, abandoned, or invalidated.",
		},
		Geometry = {
			Detail = "An internal Roblox service which cannot be used by developers.",
		},
		GeometryService = {
			Detail = "Service containing geometric operations.",
		},
		GroupService = {
			Detail = "GroupService is a service that allows developers to fetch information about a Roblox group from within a game.",
		},
		GuiService = {
			Detail = "Offers numerous properties and methods for working with `GuiObject`, player preferences, and other UI‑related tasks.",
		},
		GuidRegistryService = {
			Detail = "An internal service, whose functionality is not accessible to developers.",
		},
		HSRDataContentProvider = {
			Detail = "Internal non-replicated content provider service for HSR data.",
		},
		HapticService = {
			Detail = "Provides haptic feedback to controllers and devices.",
		},
		HeapProfilerService = {
			Detail = "Internal profiling service for requesting Luau heap profiler data from the client or server.",
		},
		HeightmapImporterService = {
			Detail = "Studio service for validating, previewing, importing, pausing, and canceling terrain heightmap and colormap imports.",
		},
		Hopper = {
			Detail = "Hopper is the original name of the StarterPack service.",
		},
		HttpRbxApiService = {
			Detail = "An internal service whose functionality is not available to developers.",
		},
		HttpService = {
			Detail = "Allows sending HTTP requests and provides various web-related and JSON methods.",
		},
		ILegacyStudioBridge = {
			Detail = "Internal bridge service for legacy Roblox Studio integration.",
		},
		IncrementalPatchBuilder = {
			Detail = "Internal non-replicated service for configuring and building incremental patch bundles.",
		},
		InsertService = {
			Detail = "Used to insert assets from the Roblox website.",
		},
		InstanceExtensionsService = {
			Detail = "Internal service exposing additional Instance utility operations.",
		},
		JointsService = {
			Detail = "A service that stores joints created by surface connections.",
		},
		KeyboardService = {
			Detail = "Internal service associated with keyboard input handling. It exposes no public members.",
		},
		KeyframeSequenceProvider = {
			Detail = "Provides functions to load and preview `KeyframeSequence`.",
		},
		Lighting = {
			Detail = "The `Lighting` service controls global lighting in an experience. It includes a range of adjustable properties that you can use to change how lighting appears and interacts with other objects.",
		},
		LocalizationService = {
			Detail = "Handles automated translation.",
		},
		LogService = {
			Detail = "A service that allows you to read outputted text.",
		},
		LoginService = {
			Detail = "An internal service whose functionality is not available to developers.",
		},
		LuaSettings = {
			Detail = "Settings service for how Roblox handles Luau, exposed as Lua in Roblox Studio settings.",
		},
		LuaWebService = {
			Detail = "An internal service, which is responsible for retrieving HTTP data from websites. Used by a range of services, including `MarketplaceService`, `InsertService` and `HttpService`. Its functions cannot be accessed by developers.",
		},
		MLService = {
			Detail = "Internal non-replicated service for creating machine-learning sessions.",
		},
		MarketplaceService = {
			Detail = "The service responsible for in-experience transactions.",
		},
		MatchmakingService = {
			Detail = "The service responsible for managing custom matchmaking data.",
		},
		MaterialService = {
			Detail = "The game service responsible for managing materials.",
		},
		MemStorageService = {
			Detail = "Internal non-replicated in-memory storage and event binding service.",
		},
		MemoryStoreService = {
			Detail = "Exposes methods to access specific primitives within MemoryStore.",
		},
		MeshContentProvider = {
			Detail = "An internal Roblox service that is responsible for fetching, parsing and caching meshes. This service cannot be used by developers.",
		},
		MessagingService = {
			Detail = "Allows servers of the same experience to communicate with each other.",
		},
		MicroProfilerService = {
			Detail = "Internal service for controlling and dumping MicroProfiler captures.",
		},
		ModerationService = {
			Detail = "Internal service for creating and submitting reviewable content for moderation.",
		},
		MouseService = {
			Detail = "Studio service exposing mouse enter and leave events for the Studio viewport.",
		},
		NetworkClient = {
			Detail = "Service responsible for connecting a Roblox client to a server.",
		},
		NetworkServer = {
			Detail = "Service that stores network replicators and handles server network connections.",
		},
		NetworkSettings = {
			Detail = "Settings related to networked engine behaviors.",
		},
		NotificationService = {
			Detail = "An internal service which cannot be used by developers.",
		},
		PackageService = {
			Detail = "Internal non-replicated service related to package workflows. It exposes no public members.",
		},
		PatchBundlerFileWatch = {
			Detail = "Internal non-replicated service for watching files used by patch bundling.",
		},
		PathfindingService = {
			Detail = "Used to find logical paths between two points.",
		},
		PermissionsService = {
			Detail = "Internal service for querying and setting permissions for third-party assets, purchases, and teleports.",
		},
		PhysicsService = {
			Detail = "Service primarily used to manage collision groups and collision relationships between parts.",
		},
		PhysicsSettings = {
			Detail = "Settings service for viewing and configuring Roblox physics engine debugging features.",
		},
		PlacesService = {
			Detail = "Internal non-replicated service for starting and stopping Play Solo sessions.",
		},
		PlayerDataService = {
			Detail = "Internal non-replicated service for player data record configuration and load-failure behavior.",
		},
		PlayerViewService = {
			Detail = "Provides a way to get additional information about a player's view.",
		},
		Players = {
			Detail = "A service that contains presently connected `Player` objects.",
		},
		PluginDebugService = {
			Detail = "Internal non-replicated service used for plugin debugging.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		PluginGuiService = {
			Detail = "A service that stores `PluginGui` objects to be displayed in Roblox Studio.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		PluginManagementService = {
			Detail = "Internal non-replicated service for plugin management, including auto-update and OTA plugin version information.",
		},
		PointsService = {
			Detail = "This service controls the points award system used to showcase a player's achievements and participation throughout Roblox.",
		},
		PolicyService = {
			Detail = "Helps you query information regarding policy compliance for players around the world based on age range, location, and platform type.",
		},
		ProcessInstancePhysicsService = {
			Detail = "Internal service related to processing instance physics. It exposes no public members.",
		},
		ProximityPromptService = {
			Detail = "Allows developers to interact with `ProximityPrompt` objects in a global way.",
		},
		PublishService = {
			Detail = "Studio service for publishing assets, asset versions, descendant assets, and cage meshes.",
		},
		RecommendationService = {
			Detail = "A service that provides an interface for you to manage and display personalized content recommendations.",
		},
		ReflectionService = {
			Detail = "Service that lets scripts query engine API reflection data, including classes, properties, methods, events, and security metadata.",
		},
		RemoteCommandService = {
			Detail = "Internal service for executing remote commands and sending command progress updates.",
		},
		RemoteDebuggerServer = {
			Detail = "Internal non-replicated service backing the remote debugger server.",
		},
		RenderSettings = {
			Detail = "Settings service for debugging and configuring Roblox graphics engine rendering behavior.",
		},
		ReplicatedFirst = {
			Detail = "A container whose contents are replicated to all clients (but not back to the server) first before anything else.",
		},
		ReplicatedStorage = {
			Detail = "A container service for objects that are replicated to all clients.",
		},
		RunService = {
			Detail = "Service responsible for all runtime activity and progression of time.",
		},
		ScriptContext = {
			Detail = "Service that controls script execution and exposes internal script error, timeout, coverage, and heap-reporting APIs.",
		},
		ScriptEditorService = {
			Detail = "This service is used for interacting with `ScriptDocument` instances.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		ScriptProfilerService = {
			Detail = "Service for starting, stopping, requesting, saving, and deserializing script profiler data.",
		},
		ScriptService = {
			Detail = "An unimplemented service that has zero functionality, in a similar manner to the `LocalWorkspace` service.",
		},
		Selection = {
			Detail = "The Selection service controls the `Instance` that are selected in Roblox Studio.",
		},
		SelectionHighlightManager = {
			Detail = "Internal service for managing Studio selection highlights. It exposes no public members.",
		},
		SerializationService = {
			Detail = "Service for serializing and deserializing groups of instances.",
		},
		ServerScriptService = {
			Detail = "A container service for server-only `Script` objects.",
		},
		ServerStorage = {
			Detail = "A container whose contents are only accessible on the server. Objects descending from ServerStorage will not replicate to the client and will not be accessible from `LocalScript`.",
		},
		ServiceVisibilityService = {
			Detail = "Internal service for controlling and observing which services are visible in Studio.",
		},
		SessionCheckService = {
			Detail = "Internal service for session checks. It exposes no public members.",
		},
		SharedTableRegistry = {
			Detail = "Provides a global registry of named `Datatype.SharedTable` objects.",
		},
		SlimContentProvider = {
			Detail = "Internal content provider service for content memory data.",
		},
		SmoothVoxelsUpgraderService = {
			Detail = "Internal service for running, canceling, and monitoring smooth terrain voxel upgrade jobs.",
		},
		SocialService = {
			Detail = "Facilitates social functions that impact relationships made on the Roblox platform.",
		},
		SolidModelContentProvider = {
			Detail = "An internal service which serves no functionality to developers.",
		},
		SoundService = {
			Detail = "A service that determines various aspects of how `Sound` play in the experience.",
		},
		SpawnerService = {
			Detail = "An internal service that is responsible for the behavior of `SpawnLocation`. Its functionality is not accessible to developers.",
		},
		StarterGui = {
			Detail = "A container for `LayerCollector` objects to be copied into the `PlayerGui` of `Player`. Also provides a range of functions for interacting with the `CoreGui`.",
		},
		StarterPack = {
			Detail = "A service-level container whose contents are copied into each player's `Backpack` when the player spawns. It is generally used to hold `Tools`, but is sometimes used to hold `LocalScript|LocalScripts` to ensure that each player gets a copy.",
		},
		StarterPlayer = {
			Detail = "A service which allows the defaults of properties in the `Player` object to be set.",
		},
		StartupMessageService = {
			Detail = "Internal non-replicated service for retrieving Roblox startup messages.",
		},
		Stats = {
			Detail = "Performance metrics for a game.",
		},
		StopWatchReporter = {
			Detail = "Internal non-replicated service for tracking and reporting timed tasks.",
		},
		StreamingService = {
			Detail = "Internal service for streaming-related command execution.",
			Tags = { Enum.CompletionItemTag.CommandLinePermissions },
		},
		Studio = {
			Detail = "Studio-only settings service for Roblox Studio preferences and editor behavior.",
		},
		StudioService = {
			Detail = "Provides access to configuration of Roblox Studio and allows importing files from the user's file system.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		StudioDeviceSimulatorService = {
			Detail = "Studio service for controlling the Device Simulator from plugins, including device selection, resolution, pixel density, orientation, scaling, and custom device profiles.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		StudioTestService = {
			Detail = "Studio service allowing plugins to automate and customize Test and Run mode testing, including play, run, multiplayer tests, test arguments, and ending test sessions.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		StylingService = {
			Detail = "Internal non-replicated service for resolving applied styles and stylesheet information.",
		},
		TaskScheduler = {
			Detail = "Collection of settings for the _Task Scheduler_ feature.",
		},
		TeamCreateData = {
			Detail = "Internal service for Team Create data. It exposes no public members.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		TeamCreateService = {
			Detail = "Internal non-replicated service for Team Create permission and session handling.",
			Tags = { Enum.CompletionItemTag.PluginPermissions },
		},
		Teams = {
			Detail = "The Teams service holds a game's `Team` objects. `Team` objects must be parented to the Teams service.",
		},
		TeleportService = {
			Detail = "Enables transporting `Players` between places and servers.",
		},
		TestService = {
			Detail = "A service used by Roblox to run controlled tests of the engine. It is available for developers to use, to a limited degree.",
		},
		TextBoxService = {
			Detail = "Internal service associated with TextBox behavior. It exposes no public members.",
		},
		TextChatService = {
			Detail = "A service handling in-experience text chat.",
		},
		TextService = {
			Detail = "The TextService is a service internally responsible for handling the display of text in the game.",
		},
		TimerService = {
			Detail = "An internal service responsible for scheduling timed events. It is used by the `Debris` class. Its functionality can not be accessed by developers.",
		},
		TouchInputService = {
			Detail = "An internal service responsible for touch inputs on mobile devices.",
		},
		TweenService = {
			Detail = "Used to create `Tween` which interpolate, or tween, the properties of instances.",
		},
		UGCValidationService = {
			Detail = "Internal service for validating UGC assets, meshes, cages, textures, bounds, and related avatar metrics.",
		},
		UIDragDetectorService = {
			Detail = "Internal non-replicated service backing UIDragDetector behavior. It exposes no public members.",
		},
		UniqueIdLookupService = {
			Detail = "Internal service for looking up instances by RFC 4122 UniqueId strings and creating UniqueIds.",
		},
		UserGameSettings = {
			Detail = "The UserGameSettings is a singleton class found inside of the `UserSettings` singleton. It holds various persistent settings relating to how the user wants to control their camera, and their character.",
		},
		UserInputService = {
			Detail = "`UserInputService` is primarily used to detect the input types available on a user's device, as well as detect input events.",
		},
		UserService = {
			Detail = "A service that handles queries regarding users on the Roblox platform.",
		},
		VRService = {
			Detail = "Service responsible for handling interactions between Roblox and Virtual Reality (VR).",
		},
		VRStatusService = {
			Detail = "Internal service for VR status tracking. It exposes no public members.",
		},
		VersionControlService = {
			Detail = "Internal service exposing Studio version-control and script collaboration settings.",
			Tags = { Enum.CompletionItemTag.CommandLinePermissions },
		},
		VideoCaptureService = {
			Detail = "Service for discovering camera devices and monitoring video capture state.",
		},
		VideoScreenCaptureService = {
			Detail = "Internal service for video screen-capture support. It exposes no public members.",
		},
		VideoService = {
			Detail = "An internal service that offers no functionality to developers.",
		},
		VirtualInputManager = {
			Detail = "An internal service that offers no functionality to developers.",
		},
		VirtualUser = {
			Detail = "VirtualUser is a service that allows you to record the inputs of a user, and then play it back to a limited extent.",
		},
		VisibilityCheckDispatcher = {
			Detail = "Internal service for dispatching visibility checks. It exposes no public members.",
		},
		Visit = {
			Detail = "The Visit service is a backend service used by Roblox. Its functions are not accessible to developers in any form.",
		},
		VisualizationModeService = {
			Detail = "Internal service for Studio visualization modes. It exposes no public members.",
		},
		VoiceChatInternal = {
			Detail = "Internal service exposing low-level voice chat state, devices, participants, channels, and diagnostics.",
		},
		VoiceChatService = {
			Detail = "VoiceChatService is responsible for voice chat's high-level functionality.",
		},
		Workspace = {
			Detail = "Workspace houses 3D objects which are rendered to the 3D world. Objects not descending from it will not be rendered or physically interact with the world.",
		},
	},
}

return Data :: Dictionary
