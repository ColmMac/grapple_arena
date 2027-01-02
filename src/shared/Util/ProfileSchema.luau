--!strict
--[[
	Pure: default profile, checking and upgrading saved data. No services, no state kept here, so the tests can run it alone.

	Nothing read from the data store is used as it is: `clean` copies the fields it knows, one by one, into a fresh profile, and
	falls back to the default for anything of the wrong kind. The same function runs before saving, so a mistake elsewhere in
	the code cannot store something unreadable either.
]]
local Shared = script.Parent.Parent
local DuelRules = require(script.Parent.DuelRules)
local ProgressionConfig = require(Shared.ProgressionConfig)
local WeaponConfig = require(Shared.WeaponConfig)

local ProfileSchema = {}

ProfileSchema.VERSION = 1
ProfileSchema.MAX_RECEIPTS = 100
ProfileSchema.Stats =
	{ "matches", "wins", "eliminations", "ringOuts", "assists", "deaths", "damage", "bestStreak", "playTime" } :: { string }

export type Profile = {
	version: number,
	currency: number,
	owned: { [string]: boolean }, -- cosmetic id -> true
	equipped: { [string]: string }, -- slot -> cosmetic id
	mastery: { [string]: { xp: number } }, -- weapon id -> experience; the level follows from it
	stats: { [string]: number }, -- see Stats; playTime in seconds
	settings: { [string]: any }, -- only what the player changed; the client fills in its defaults
	challenges: { day: number, progress: { [string]: number }, paid: { [string]: boolean } },
	duels: { [string]: { rating: number, wins: number, losses: number } }, -- rated duels, by how many are on a side
	lastWeapon: string?,
	tutorial: boolean, -- done or skipped
	receipts: { string }, -- purchases already handed over, newest last
	saving: boolean, -- not stored: false while this is a stand-in for a save that could not be loaded
}

-- Upgrades: Migrations[n] turns saved data of version n into version n + 1. Never change one that has been released.
ProfileSchema.Migrations = {} :: { [number]: (data: any) -> any }

local MAX_NUMBER = 1e12 -- far above anything real, far below where numbers stop being whole
local MAX_ID = 40
local MAX_ENTRIES = 500

local function whole(value: any, max: number): number
	if typeof(value) ~= "number" or value ~= value then
		return 0
	end
	return math.floor(math.clamp(value, 0, max))
end

local function group(value: any): { [any]: any }
	return if typeof(value) == "table" then value else {}
end

local function isId(value: any): boolean
	return typeof(value) == "string" and #value > 0 and #value <= MAX_ID
end

-- { id = true }. Ids that are no longer in the configuration are kept: an item may come back, and it was paid for.
local function flags(value: any): { [string]: boolean }
	local result: { [string]: boolean } = {}
	local count = 0
	for id, on in group(value) do
		if on == true and isId(id) and count < MAX_ENTRIES then
			result[id] = true
			count += 1
		end
	end
	return result
end

--[[
	Settings a client may save. This mirrors State.DefaultSettings in src/client/State.luau, which the server cannot see: a new
	setting has to be added in both places. Ranges are a little wider than the sliders need.
]]
type SettingRule =
	{ kind: "number", low: number, high: number }
	| { kind: "boolean" }
	| { kind: "choice", choices: { string } }
	| { kind: "layout" }
	| { kind: "words" }
ProfileSchema.Settings = {
	Sensitivity = { kind = "number", low = 0.05, high = 10 },
	TouchSensitivity = { kind = "number", low = 0.05, high = 10 },
	InvertY = { kind = "boolean" },
	FieldOfView = { kind = "number", low = 40, high = 120 },
	CameraShake = { kind = "number", low = 0, high = 2 },
	MasterVolume = { kind = "number", low = 0, high = 1 },
	EffectsVolume = { kind = "number", low = 0, high = 1 },
	MusicVolume = { kind = "number", low = 0, high = 1 },
	InterfaceVolume = { kind = "number", low = 0, high = 1 },
	DamageNumbers = { kind = "boolean" },
	ReducedEffects = { kind = "boolean" },
	Shadows = { kind = "boolean" },
	GlowEffects = { kind = "boolean" },
	MapLights = { kind = "choice", choices = { "Few", "Some", "All" } },
	SceneryDistance = { kind = "choice", choices = { "Near", "Medium", "Far" } },
	MapMotion = { kind = "boolean" },
	FullEffects = { kind = "boolean" },
	FarAnimation = { kind = "boolean" },
	QualityAsked = { kind = "boolean" },
	AutoSprint = { kind = "boolean" },
	SwingMode = { kind = "choice", choices = { "Mouse", "Movement" } },
	Keys = { kind = "words" },
	TouchScale = { kind = "number", low = 0.4, high = 2.5 },
	TouchOpacity = { kind = "number", low = 0, high = 1 },
	TouchLayout = { kind = "layout" },
} :: { [string]: SettingRule }
local MAX_BUTTONS = 24
local ROUNDING = 1e-3 -- a slider at its end can land a hair outside

local function inside(value: any, low: number, high: number): number?
	if typeof(value) == "number" and value == value and value >= low - ROUNDING and value <= high + ROUNDING then
		return math.clamp(value, low, high)
	end
	return nil
end

-- button name -> { x, y }, each a share of the screen. One bad entry spoils only itself.
local function layout(value: any): { [string]: { number } }?
	if typeof(value) ~= "table" then
		return nil
	end
	local result: { [string]: { number } } = {}
	local count = 0
	for name, at in value do
		if isId(name) and typeof(at) == "table" and count < MAX_BUTTONS then
			local x, y = inside(at[1], -1, 1), inside(at[2], -1, 1)
			if x and y then
				result[name] = { x, y }
				count += 1
			end
		end
	end
	return result
end

-- name -> name. What the names mean is the client's business, it checks them before it uses them.
local function words(value: any): { [string]: string }?
	if typeof(value) ~= "table" then
		return nil
	end
	local result: { [string]: string } = {}
	local count = 0
	for name, word in value do
		if isId(name) and isId(word) and count < MAX_BUTTONS then
			result[name] = word
			count += 1
		end
	end
	return result
end

-- The acceptable part of a settings table; everything else is left out
function ProfileSchema.settings(value: any): { [string]: any }
	local result: { [string]: any } = {}
	local given = group(value)
	for name, rule in ProfileSchema.Settings do
		local setting = given[name]
		if setting ~= nil then
			if rule.kind == "number" then
				result[name] = inside(setting, rule.low, rule.high)
			elseif rule.kind == "boolean" then
				result[name] = if typeof(setting) == "boolean" then setting else nil
			elseif rule.kind == "choice" then
				result[name] = if typeof(setting) == "string" and table.find(rule.choices, setting) then setting else nil
			elseif rule.kind == "words" then
				result[name] = words(setting)
			else
				result[name] = layout(setting)
			end
		end
	end
	return result
end

-- A fresh profile made from whatever is usable in `raw`. nil gives the default one.
function ProfileSchema.clean(raw: any): Profile
	local from = group(raw)
	local profile: Profile = {
		version = ProfileSchema.VERSION,
		currency = whole(from.currency, 1e9),
		owned = flags(from.owned),
		equipped = {},
		mastery = {},
		stats = {},
		settings = ProfileSchema.settings(from.settings),
		challenges = { day = 0, progress = {}, paid = {} },
		lastWeapon = if typeof(from.lastWeapon) == "string" and (WeaponConfig.Weapons :: any)[from.lastWeapon]
			then from.lastWeapon
			else nil,
		tutorial = from.tutorial == true or whole(group(from.stats).matches, MAX_NUMBER) > 0, -- saves from before there was one
		duels = {},
		receipts = {},
		saving = false,
	}
	local equipped, mastery, stats = group(from.equipped), group(from.mastery), group(from.stats)
	for _, slot in ProgressionConfig.Slots do
		if isId(equipped[slot]) then
			profile.equipped[slot] = equipped[slot]
		end
	end
	for _, weapon in WeaponConfig.Order do
		profile.mastery[weapon] = { xp = whole(group(mastery[weapon]).xp, 1e9) }
	end
	for _, name in ProfileSchema.Stats do
		profile.stats[name] = whole(stats[name], MAX_NUMBER)
	end
	local duels = group(from.duels)
	for _, size in { "1", "2", "3" } do
		local had = group(duels[size])
		profile.duels[size] = {
			rating = if had.rating == nil then DuelRules.Start else math.max(whole(had.rating, 1e5), DuelRules.Least),
			wins = whole(had.wins, 1e9),
			losses = whole(had.losses, 1e9),
		}
	end
	local challenges = group(from.challenges)
	profile.challenges.day = whole(challenges.day, 1e6)
	local progress = group(challenges.progress)
	for _, challenge in ProgressionConfig.Challenges do
		local done = whole(progress[challenge.id], challenge.goal)
		if done > 0 then
			profile.challenges.progress[challenge.id] = done
		end
	end
	profile.challenges.paid = flags(challenges.paid)

	local receipts = {}
	for _, receipt in group(from.receipts) do
		if typeof(receipt) == "string" and #receipt <= 200 then
			table.insert(receipts, receipt)
		end
	end
	local extra = math.max(#receipts - ProfileSchema.MAX_RECEIPTS, 0)
	profile.receipts = table.move(receipts, extra + 1, #receipts, 1, {})
	return profile
end

-- What goes into the data store: a separate copy, without the fields that only matter while playing
function ProfileSchema.stored(profile: Profile): any
	local copy: any = ProfileSchema.clean(profile)
	copy.saving = nil
	return copy
end

-- Brings saved data up to the current version. Errors when a step is missing or fails; the caller must then not save.
function ProfileSchema.migrate(data: any, steps: { [number]: (any) -> any }, version: number): any
	while data.version < version do
		local step = steps[data.version]
		if not step then
			error(`no upgrade from version {data.version}`, 0)
		end
		local from = data.version
		data = step(data)
		data.version = from + 1
	end
	return data
end

--[[
	Reads what a data store returned.
	  "ok"       the profile, new or upgraded
	  "newer"    written by a later version of the game than this server runs (it happens while an update rolls out)
	  "corrupt"  not a save at all, or an upgrade failed
	The last two return no profile, and what is stored must stay as it is.
]]
function ProfileSchema.read(raw: any, steps: { [number]: (any) -> any }?, version: number?): (string, Profile?)
	if raw == nil then
		return "ok", ProfileSchema.clean(nil)
	elseif typeof(raw) ~= "table" then
		return "corrupt", nil
	end
	local target = version or ProfileSchema.VERSION
	local saved = raw.version
	if typeof(saved) ~= "number" or saved ~= saved or saved < 1 or saved % 1 ~= 0 then
		return "corrupt", nil
	elseif saved > target then
		return "newer", nil
	end
	local ok, data = pcall(ProfileSchema.migrate, table.clone(raw), steps or ProfileSchema.Migrations, target)
	if not ok or typeof(data) ~= "table" then
		return "corrupt", nil
	end
	return "ok", ProfileSchema.clean(data)
end

return ProfileSchema
