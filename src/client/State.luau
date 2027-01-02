--!strict
--[[
	What this client knows, in one place. Net messages are written here once; controllers and UI read and listen.
	Keys: Match (Types.MatchInfo), Scoreboard ({ScoreRow}), Objective (Types.ObjectiveInfo), Profile (ProfileView), Results, ArenaEvent, Weapon (own weapon id: carried in a match, before that the one chosen last),
	Fighting (true while the own character is alive in a match), Device ("Keyboard" | "Touch" | "Gamepad"), MenuOpen (true while a
	menu needs the mouse), Settings (merged with defaults), Cooldowns ({Special = {start, length}, Dash = ..., Grapple = ...}, os.clock times),
	Hook (true while the grapple hook is ready and there is something in the middle of the screen to throw it at; "Fighter" if that is
	somebody else), HookFoe (the model of that fighter, or nil), Strike (true on the rope and just after it, while a held blow becomes a swing strike),
	ChoosingKey (true while the settings wait for a key to be pressed, which then must do nothing else),
	StrikeFoe (the model of the fighter a blow from the rope would go to now, or nil).
	Watching (the model of the fighter the camera stays with while the player is out of a round, or nil).
	Stage (behind the home screen: "Avatar" with the own fighter in the picture, "Empty" without; nil anywhere else).
	Events that are not state are signals: State.CombatFx, State.ArenaFx, State.Notify, State.KillFeed.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local State = {}
State.CombatFx = Signal.new()
State.ArenaFx = Signal.new()
State.Notify = Signal.new()
State.KillFeed = Signal.new()

State.DefaultSettings = {
	Sensitivity = 1,
	TouchSensitivity = 1,
	InvertY = false,
	FieldOfView = 74,
	CameraShake = 1,
	MasterVolume = 0.8,
	EffectsVolume = 1,
	MusicVolume = 0.5,
	InterfaceVolume = 0.8,
	DamageNumbers = true,
	ReducedEffects = false,
	-- looks for speed; the presets are in Quality.luau
	Shadows = true,
	GlowEffects = true,
	MapLights = "All", -- "Few", "Some", "All"
	SceneryDistance = "Far", -- "Near", "Medium", "Far"
	MapMotion = true,
	FullEffects = true,
	FarAnimation = true,
	QualityAsked = false, -- has the player been asked for a preset? UI/FirstQuality
	AutoSprint = true,
	SwingMode = "Mouse", -- "Mouse": the way the mouse moves; "Movement": the way you walk
	Keys = {}, -- action -> name of a key, only those the player changed: Keys.luau
	TouchScale = 1,
	TouchOpacity = 0.75,
	TouchLayout = {}, -- button name -> {x, y} offset, 0 to 1 of the screen
}

local values: { [string]: any } =
	{ Settings = table.clone(State.DefaultSettings), Cooldowns = {}, Scoreboard = {}, Device = "Keyboard", MenuOpen = false }
local changed: { [string]: any } = {}

function State.get(key: string): any
	return values[key]
end

function State.set(key: string, value: any)
	if values[key] == value and typeof(value) ~= "table" then
		return
	end
	values[key] = value
	if changed[key] then
		changed[key]:Fire(value)
	end
end

-- Calls handler on every change, and once now if there already is a value.
function State.on(key: string, handler: (value: any) -> ()): any
	changed[key] = changed[key] or Signal.new()
	if values[key] ~= nil then
		task.spawn(handler, values[key])
	end
	return changed[key]:Connect(handler)
end

function State.setting(name: string): any
	return values.Settings[name]
end

function State.init()
	for _, key in { "Match", "Scoreboard", "Results", "ArenaEvent", "Objective", "Queue", "RematchVotes" } do
		Net.on(key, function(value)
			State.set(key, value)
		end)
	end
	Net.on("Profile", function(profile)
		local settings = table.clone(State.DefaultSettings)
		for name, value in profile.settings or {} do
			if settings[name] ~= nil and typeof(value) == typeof(settings[name]) then
				settings[name] = value
			end
		end
		State.set("Settings", settings)
		if profile.weapon and not values.Weapon then -- later on this client knows better
			State.set("Weapon", profile.weapon)
		end
		State.set("Profile", profile)
	end)
	for _, name in { "CombatFx", "ArenaFx", "Notify", "KillFeed" } do
		Net.on(name, function(...)
			State[name]:Fire(...)
		end)
	end
end

return State
