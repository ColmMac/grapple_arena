--!strict
--[[
	Every sound of the game by name. Our own sounds are files in assets/audio (made by tools/audio/synth.py). Roblox only
	plays uploaded sounds, so until somebody uploads them `id` is 0 and the fallback plays: a sound that comes with Roblox,
	pitched to fit. How to upload and where the ids go: tools/audio/upload.md.
]]
export type Sound = {
	id: number, -- the uploaded sound; 0 = not uploaded, play the fallback
	file: string, -- in assets/audio
	group: "Effects" | "Music" | "Interface",
	volume: number,
	vary: number?, -- pitch differs by up to this share each time, so that repeats do not sound like a machine
	crest: number?, -- seconds from the start to the loudest moment; swings are started so that it falls into the cut
	loop: boolean?,
	fallback: string?,
	fallbackSpeed: number?,
	fallbackVolume: number?, -- times volume
	cut: number?, -- the fallback is stopped after this many seconds
}

local JUMP = "rbxasset://sounds/action_jump.mp3" -- a short rush of air
local THUD = "rbxasset://sounds/action_jump_land.mp3"
local RUSTLE = "rbxasset://sounds/action_get_up.mp3"
local WIND = "rbxasset://sounds/action_falling.ogg" -- ten seconds of air going past
local BOOM = "rbxasset://sounds/impact_explosion_03.mp3"
local SPLASH = "rbxasset://sounds/impact_water.mp3"
local TICK = "rbxasset://sounds/volume_slider.ogg"

-- The ids of uploaded sounds go here, by the name of the file without .wav. Whatever is missing plays its fallback.
local IDS: { [string]: number } = {
	-- MusicMenu = 1234567890,
}

local Sounds: { [string]: Sound } = {}

local function add(name: string, group: "Effects" | "Music" | "Interface", volume: number, more: any)
	local sound = more :: Sound
	sound.id = IDS[name] or 0
	sound.file = `{name}.wav`
	sound.group = group
	sound.volume = volume
	Sounds[name] = sound
end

-- Weapons: <weapon>_<attack> as the blade moves, <weapon>_Hit and _HitHeavy where it lands ----------------------------
add("Greatsword_Light", "Effects", 0.5, { vary = 0.06, crest = 0.175, fallback = JUMP, fallbackSpeed = 0.62 })
add("Greatsword_Heavy", "Effects", 0.6, { vary = 0.05, crest = 0.3, fallback = JUMP, fallbackSpeed = 0.46, fallbackVolume = 1.2 })
add("Greatsword_Special", "Effects", 0.65, { crest = 0.6, fallback = RUSTLE, fallbackSpeed = 0.55 })
add("Greatsword_Hit", "Effects", 0.8, { vary = 0.07, fallback = THUD, fallbackSpeed = 0.72 })
add("Greatsword_HitHeavy", "Effects", 0.95, { vary = 0.05, fallback = BOOM, fallbackSpeed = 1.5, fallbackVolume = 0.6, cut = 0.6 })

add("DualDaggers_Light", "Effects", 0.4, { vary = 0.1, crest = 0.06, fallback = JUMP, fallbackSpeed = 1.75, fallbackVolume = 0.8 })
add("DualDaggers_Heavy", "Effects", 0.45, { vary = 0.08, crest = 0.15, fallback = JUMP, fallbackSpeed = 1.4 })
add("DualDaggers_Special", "Effects", 0.6, { crest = 0.075, fallback = JUMP, fallbackSpeed = 2.3 })
add("DualDaggers_Hit", "Effects", 0.75, { vary = 0.1, fallback = THUD, fallbackSpeed = 1.7 })
add("DualDaggers_HitHeavy", "Effects", 0.85, { vary = 0.07, fallback = THUD, fallbackSpeed = 1.3 })

add("Spear_Light", "Effects", 0.45, { vary = 0.07, crest = 0.1, fallback = JUMP, fallbackSpeed = 1.1 })
add("Spear_Heavy", "Effects", 0.55, { vary = 0.05, crest = 0.125, fallback = JUMP, fallbackSpeed = 0.85, fallbackVolume = 1.1 })
add("Spear_Special", "Effects", 0.65, { crest = 0.575, fallback = WIND, fallbackSpeed = 1.6, fallbackVolume = 0.9, cut = 1.1 })
add("Spear_Hit", "Effects", 0.8, { vary = 0.08, fallback = THUD, fallbackSpeed = 1 })
add("Spear_HitHeavy", "Effects", 0.9, { vary = 0.06, fallback = THUD, fallbackSpeed = 0.8, fallbackVolume = 1.2 })

add("BattleAxe_Light", "Effects", 0.55, { vary = 0.06, crest = 0.175, fallback = JUMP, fallbackSpeed = 0.74 })
add("BattleAxe_Heavy", "Effects", 0.6, { vary = 0.05, crest = 0.31, fallback = JUMP, fallbackSpeed = 0.54, fallbackVolume = 1.2 })
add("BattleAxe_Special", "Effects", 0.7, { crest = 0.8, fallback = RUSTLE, fallbackSpeed = 0.45 })
add("BattleAxe_Hit", "Effects", 0.75, { vary = 0.07, fallback = THUD, fallbackSpeed = 0.6, fallbackVolume = 1.2 })
add("BattleAxe_HitHeavy", "Effects", 0.9, { vary = 0.05, fallback = BOOM, fallbackSpeed = 1.9, fallbackVolume = 0.6, cut = 0.5 })

-- Defence and feedback -------------------------------------------------------------------------------------------------
add("Block", "Effects", 0.8, { vary = 0.06, fallback = THUD, fallbackSpeed = 2.1 })
add("Parry", "Effects", 1, { vary = 0.02, fallback = TICK, fallbackSpeed = 1.6, fallbackVolume = 1.5 })
add("GuardBreak", "Effects", 0.9, { fallback = SPLASH, fallbackSpeed = 1.9, cut = 0.7 })
add("HitConfirm", "Effects", 0.5, { vary = 0.04, fallback = TICK, fallbackSpeed = 2.4, fallbackVolume = 0.7, cut = 0.12 })
add("ChargeLoop", "Effects", 0.3, { loop = true })
add("ChargeReady", "Effects", 0.6, { fallback = TICK, fallbackSpeed = 1.9 })
add("Shockwave", "Effects", 1, { vary = 0.04, fallback = BOOM, fallbackSpeed = 0.95, cut = 1.1 })

-- Moving -------------------------------------------------------------------------------------------------------------------
add("Dash", "Effects", 0.5, { vary = 0.06, fallback = JUMP, fallbackSpeed = 1.3 })
add("Grapple", "Effects", 0.6, { vary = 0.05, fallback = JUMP, fallbackSpeed = 1.9 })
add("Jump", "Effects", 0.3, { vary = 0.08, fallback = JUMP, fallbackSpeed = 1 })
add("AirJump", "Effects", 0.5, { vary = 0.05, fallback = JUMP, fallbackSpeed = 1.55, fallbackVolume = 1.1 })
add("SlideLoop", "Effects", 0.45, { loop = true, fallback = WIND, fallbackSpeed = 1.7, fallbackVolume = 0.9 })
add("Land", "Effects", 0.35, { vary = 0.1, fallback = THUD, fallbackSpeed = 1.1 })
add("HardLand", "Effects", 0.8, { vary = 0.06, fallback = THUD, fallbackSpeed = 0.55, fallbackVolume = 1.4 })
add("Launch", "Effects", 0.6, { vary = 0.05, fallback = WIND, fallbackSpeed = 1.9, fallbackVolume = 0.9, cut = 0.6 })
add("Spawn", "Effects", 0.5, { fallback = RUSTLE, fallbackSpeed = 1.6 })
add("RingOut", "Effects", 0.9, { fallback = WIND, fallbackSpeed = 1.2, cut = 1.2 })
add("Elimination", "Effects", 0.9, { fallback = BOOM, fallbackSpeed = 1.25, fallbackVolume = 0.7, cut = 0.9 })

-- The arena -------------------------------------------------------------------------------------------------------------------
add("VentWarn", "Effects", 0.6, { fallback = WIND, fallbackSpeed = 0.8, cut = 1.2 })
add("Vent", "Effects", 0.9, { vary = 0.04, fallback = SPLASH, fallbackSpeed = 0.8, cut = 1.2 })
add("Pad", "Effects", 0.7, { vary = 0.03, fallback = JUMP, fallbackSpeed = 0.9, fallbackVolume = 1.6 })
add("Heal", "Effects", 0.75, { vary = 0.03, fallback = TICK, fallbackSpeed = 1.75, fallbackVolume = 1.3 })
add("PlankCrack", "Effects", 0.7, { vary = 0.1, fallback = THUD, fallbackSpeed = 1.9 })
add("PlankBreak", "Effects", 0.8, { vary = 0.08, fallback = BOOM, fallbackSpeed = 2.3, fallbackVolume = 0.5, cut = 0.5 })
add("PlatformShake", "Effects", 0.7, { fallback = BOOM, fallbackSpeed = 0.5, fallbackVolume = 0.4 })
add("PlatformFall", "Effects", 1, { fallback = BOOM, fallbackSpeed = 0.7 })
add("WindLoop", "Effects", 0.45, { loop = true, fallback = WIND, fallbackSpeed = 0.75, fallbackVolume = 0.9 })

-- The match -------------------------------------------------------------------------------------------------------------------
add("CountdownTick", "Interface", 0.7, { fallback = TICK, fallbackSpeed = 1 })
add("CountdownGo", "Interface", 0.8, { fallback = BOOM, fallbackSpeed = 1.7, fallbackVolume = 0.5, cut = 0.8 })
add("MatchStart", "Interface", 0.7, { fallback = RUSTLE, fallbackSpeed = 0.8 })
add("MatchEnd", "Interface", 0.8, { fallback = BOOM, fallbackSpeed = 0.8, fallbackVolume = 0.5 })
add("Victory", "Interface", 0.8, {})
add("Defeat", "Interface", 0.6, {})
add("EventWarning", "Interface", 0.7, { fallback = TICK, fallbackSpeed = 0.5, fallbackVolume = 1.3 })

-- The interface ----------------------------------------------------------------------------------------------------------------
add("UIHover", "Interface", 0.2, { fallback = TICK, fallbackSpeed = 2.6, fallbackVolume = 0.6, cut = 0.08 })
add("UIClick", "Interface", 0.45, { fallback = TICK, fallbackSpeed = 2, cut = 0.15 })
add("UIConfirm", "Interface", 0.5, { fallback = TICK, fallbackSpeed = 1.3 })
add("UIBack", "Interface", 0.45, { fallback = TICK, fallbackSpeed = 0.85 })
add("UIError", "Interface", 0.5, { fallback = THUD, fallbackSpeed = 0.7 })
add("Notice", "Interface", 0.45, { fallback = TICK, fallbackSpeed = 1.15 })
add("Reward", "Interface", 0.55, { fallback = TICK, fallbackSpeed = 1.5 })

-- Music: Roblox ships none, so there is silence until these two are uploaded --------------------------------------------------------
add("MusicMenu", "Music", 0.6, { loop = true })
add("MusicBattle", "Music", 0.5, { loop = true })

for name in IDS do
	if not Sounds[name] then
		warn(`[SoundConfig] there is an id for "{name}", but no sound of that name`)
	end
end

return Sounds
