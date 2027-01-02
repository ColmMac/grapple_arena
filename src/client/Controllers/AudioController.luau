--!strict
--[[
	Everything you hear. Sounds are pooled: a voice is taken from the pool, tuned and played, and goes back when it is done.
	When all voices are busy the least important one gives way, so a crowded fight stays clear and cheap.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Roster = require(script.Parent.Effects.Roster)
local SceneController = require(script.Parent.SceneController)
local SoundConfig = require(Shared.SoundConfig)
local State = require(script.Parent.Parent.State)
local Verdict = require(Shared.Util.Verdict)
local WeaponConfig = require(Shared.WeaponConfig)

local VOICES = 24 -- sounds in the world at once
local FLAT = 10 -- and sounds without a place
local SAME = 4 -- of one name at once
local NEAR, FAR = 14, 170 -- studs: full volume, silence
local TOGETHER = 0.035 -- seconds in which the same sound twice is heard as one, only louder
local SWELL = 0.8 -- seconds for music to fade

type Voice = {
	sound: Sound,
	place: Attachment?,
	name: string,
	busyUntil: number, -- os.clock
	weight: number, -- what it is worth when voices run out
	serial: number, -- counts its uses, so that an old "stop" cannot hit the next sound
	held: boolean, -- plays until it is let go
}

local AudioController = {}

local groups: { [string]: SoundGroup } = {}
local world: { Voice } = {}
local flat: { Voice } = {}
local lastPlayed: { [string]: number } = {}
local random = Random.new()
local listener = Vector3.zero
local tracks: { [string]: Sound } = {}
local playing: string? = nil

-- voices ------------------------------------------------------------------------------------------------------------
local home: Instance

local function makeVoice(positional: boolean): Voice
	local sound = Instance.new("Sound")
	local place: Attachment? = nil
	if positional then
		local attachment = Instance.new("Attachment")
		attachment.Name = "Voice"
		attachment.Parent = workspace.Terrain
		place = attachment
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = NEAR
		sound.RollOffMaxDistance = FAR
		sound.Parent = attachment
	else
		sound.Parent = home
	end
	return { sound = sound, place = place, name = "", busyUntil = 0, weight = 0, serial = 0, held = false }
end

-- A free voice, or the least important one if the new sound matters more
local function take(pool: { Voice }, limit: number, name: string, weight: number, now: number): Voice?
	local free: Voice?, weakest: Voice? = nil, nil
	local same = 0
	for _, voice in pool do
		if not voice.held and now >= voice.busyUntil then
			-- one that has this sound loaded already starts without a hitch
			if not free or voice.name == name then
				free = voice
			end
		else
			if voice.name == name then
				same += 1
			end
			if not voice.held and (not weakest or voice.weight < weakest.weight) then
				weakest = voice
			end
		end
	end
	if same >= SAME then
		return nil
	elseif free then
		return free
	elseif #pool < limit then
		local voice = makeVoice(pool == world)
		table.insert(pool, voice)
		return voice
	elseif weakest and weakest.weight < weight then
		return weakest
	end
	return nil
end

local function stopLater(voice: Voice, seconds: number)
	local serial = voice.serial
	task.delay(seconds, function()
		if voice.serial == serial then
			voice.sound:Stop()
			voice.busyUntil = 0
		end
	end)
end

local function begin(voice: Voice, name: string, volume: number, speed: number, weight: number, now: number)
	local config = SoundConfig[name]
	local sound = voice.sound
	local own = config.id > 0
	local asset = if own then `rbxassetid://{config.id}` else config.fallback :: string
	local vary = config.vary or 0
	local pace = speed * (if own then 1 else config.fallbackSpeed or 1) * (1 + random:NextNumber(-vary, vary))
	voice.serial += 1
	if voice.name ~= name then
		voice.name = name
		sound.Name = name
		sound.SoundGroup = groups[config.group]
		sound.Looped = config.loop == true
		sound.SoundId = asset
	end
	sound.Volume = config.volume * volume * (if own then 1 else config.fallbackVolume or 1)
	sound.PlaybackSpeed = pace
	sound.TimePosition = 0
	voice.weight = weight
	-- how long it lasts is not known until it has loaded; two seconds is longer than nearly all of them
	local length = if sound.TimeLength > 0 then sound.TimeLength / pace else 2
	if not own and config.cut then
		length = math.min(length, config.cut)
		stopLater(voice, config.cut)
	end
	voice.busyUntil = now + length
	sound:Play()
end

local function known(name: string): boolean
	local config = SoundConfig[name]
	return config ~= nil and (config.id > 0 or config.fallback ~= nil) and groups[config.group] ~= nil
end

-- Interface and own sounds, by name from SoundConfig
function AudioController.play(name: string, volume: number?, speed: number?)
	if not known(name) then
		return
	end
	local now = os.clock()
	if now - (lastPlayed[name] or -1) < TOGETHER then
		return
	end
	local voice = take(flat, FLAT, name, 1, now)
	if voice then
		lastPlayed[name] = now
		begin(voice, name, volume or 1, speed or 1, 1, now)
	end
end

function AudioController.playAt(name: string, position: Vector3, volume: number?, speed: number?)
	if not known(name) or position ~= position then
		return
	end
	local distance = (position - listener).Magnitude
	if distance > FAR then
		return
	end
	local now = os.clock()
	local loud = volume or 1
	local weight = loud * SoundConfig[name].volume * math.clamp(1 - distance / FAR, 0, 1)
	local voice = take(world, VOICES, name, weight, now)
	if voice then
		(voice.place :: Attachment).WorldPosition = position
		begin(voice, name, loud, speed or 1, weight, now)
	end
end

-- Sounds that last until they are stopped, one per key. They follow their fighter.
type Loop = { voice: Voice, id: number? }
local loops: { [string]: Loop } = {}

function AudioController.hold(key: string, name: string, fighterId: number?, volume: number?)
	if loops[key] or not known(name) then
		return
	end
	local now = os.clock()
	local pool, limit = flat, FLAT
	if fighterId then
		pool, limit = world, VOICES
		local entry = Roster.get(fighterId)
		if not entry or (entry.root.Position - listener).Magnitude > FAR then
			return
		end
	end
	local voice = take(pool, limit, name, 2, now)
	if voice then
		voice.held = true
		begin(voice, name, volume or 1, 1, 2, now)
		loops[key] = { voice = voice, id = fighterId }
	end
end

-- Speed of a sound that is being held; 1 is as it is
function AudioController.tune(key: string, speed: number)
	local loop = loops[key]
	if loop then
		local config = SoundConfig[loop.voice.name]
		loop.voice.sound.PlaybackSpeed = speed * (if config.id > 0 then 1 else config.fallbackSpeed or 1)
	end
end

function AudioController.release(key: string)
	local loop = loops[key]
	if loop then
		loops[key] = nil
		loop.voice.held = false
		loop.voice.busyUntil = 0
		loop.voice.serial += 1
		loop.voice.sound:Stop()
	end
end

-- nil fades out
function AudioController.music(name: string?)
	if name == playing then
		return
	end
	local before = playing and tracks[playing]
	playing = name
	if before then
		local fade = TweenService:Create(before, TweenInfo.new(SWELL), { Volume = 0 })
		fade.Completed:Once(function()
			-- it may have been wanted again in the meantime
			if not playing or tracks[playing] ~= before then
				before:Pause()
			end
		end)
		fade:Play()
	end
	if not name or not known(name) then
		return
	end
	local config = SoundConfig[name]
	local track = tracks[name]
	if not track then
		track = Instance.new("Sound")
		track.Name = name
		track.SoundId = if config.id > 0 then `rbxassetid://{config.id}` else config.fallback :: string
		track.Looped = true
		track.Volume = 0
		track.SoundGroup = groups.Music
		track.Parent = home
		tracks[name] = track
	end
	if not track.IsPlaying then
		track:Resume()
		if not track.IsPlaying then
			track:Play()
		end
	end
	TweenService:Create(track, TweenInfo.new(SWELL), { Volume = config.volume }):Play()
end

-- fights ----------------------------------------------------------------------------------------------------------------
local me = 0
-- The swing a fighter is making: a cancelled one must not be heard any more
local swings: { [number]: number } = {}

local function where(id: number?): Vector3?
	local entry = Roster.get(id)
	return if entry then entry.root.Position else nil
end

-- The rush of air of a swing. EffectsController calls this once per swing, predicted or not, so it is never heard twice.
function AudioController.swing(id: number, info: any)
	local weapon, attack = info.weapon, info.attack
	local name =
		`{weapon}_{if attack == "Charged" or attack == "Strike" then "Heavy" elseif attack == "RopeMove" then "Special" else attack}`
	if not known(name) then
		return
	end
	local config = SoundConfig[name]
	local def = WeaponConfig.attack(weapon, attack, info.charge)
	local speed = if attack == "Charged" then 0.9 else 1 + 0.05 * ((info.combo or 1) - 1)
	-- start so early that the loudest moment falls into the cut
	local cut = info.t0 + def.windup + def.active * 0.4 - workspace:GetServerTimeNow()
	local token = (swings[id] or 0) + 1
	swings[id] = token
	task.delay(math.max(0, cut - (config.crest or 0) / speed), function()
		local position = where(id)
		if swings[id] == token and position then
			AudioController.playAt(name, position, if id == me then 1 else 0.8, speed)
		end
	end)
end

function AudioController.silence(id: number)
	swings[id] = (swings[id] or 0) + 1
	AudioController.release(`Charge{id}`)
end

local COMBAT: { [string]: (fx: any) -> () } = {
	Hit = function(fx)
		if fx.stun > 0 then
			AudioController.silence(fx.to)
		end
		if fx.damage <= 0 then
			return -- pulled in by a hook, which has a sound of its own
		end
		if fx.blocked then
			AudioController.playAt("Block", fx.pos)
		elseif fx.weapon then
			local heavy = fx.attack ~= "Light" and fx.attack ~= nil
			AudioController.playAt(`{fx.weapon}_{if heavy then "HitHeavy" else "Hit"}`, fx.pos)
			if heavy and fx.stun > 0.25 then
				AudioController.playAt("Launch", fx.pos, 0.7)
			end
		else
			AudioController.playAt("HardLand", fx.pos, 0.6)
		end
		if fx.from == me and not fx.blocked then
			AudioController.play("HitConfirm", 1, 1 + math.min(fx.damage, 40) / 100)
		end
	end,
	Parry = function(fx)
		AudioController.silence(fx.against)
		AudioController.playAt("Parry", fx.pos, if fx.by == me or fx.against == me then 1.2 else 0.8)
	end,
	GuardBreak = function(fx)
		AudioController.playAt("GuardBreak", fx.pos)
	end,
	Charge = function(fx)
		local key = `Charge{fx.id}`
		AudioController.release(key)
		AudioController.hold(key, "ChargeLoop", fx.id, if fx.id == me then 0.8 else 1)
		local token = swings[fx.id] or 0
		local full = fx.t0 + GameConfig.Fighter.ChargeFull - workspace:GetServerTimeNow()
		task.delay(math.max(0, full), function()
			local position = where(fx.id)
			if (swings[fx.id] or 0) == token and position then
				AudioController.playAt("ChargeReady", position, if fx.id == me then 1 else 0.7)
			end
		end)
		-- a charge that never ends (the message got lost, its owner left) must not hum for ever
		task.delay(GameConfig.Fighter.ChargeMax + 0.6, function()
			if (swings[fx.id] or 0) == token then
				AudioController.release(key)
			end
		end)
	end,
	Swing = function(fx)
		AudioController.release(`Charge{fx.id}`)
	end,
	Cancel = function(fx)
		AudioController.silence(fx.id)
	end,
	Dash = function(fx)
		AudioController.silence(fx.id)
		local position = where(fx.id)
		if position then
			AudioController.playAt("Dash", position)
		end
	end,
	Slide = function(fx)
		local key = `Slide{fx.id}`
		if fx.on then
			AudioController.hold(key, "SlideLoop", fx.id, if fx.id == me then 1 else 0.6)
		else
			AudioController.release(key)
		end
	end,
	AirJump = function(fx)
		local position = where(fx.id)
		if position then
			AudioController.playAt("AirJump", position, if fx.id == me then 1 else 0.6)
		end
	end,
	Grapple = function(fx)
		local position = where(fx.id)
		if position then
			AudioController.playAt("Grapple", position, if fx.id == me then 1 else 0.7)
		end
	end,
	Hooked = function(fx)
		if fx.how == "Blocked" then
			AudioController.playAt("Block", fx.pos)
		end
	end,
	Shock = function(fx)
		AudioController.playAt(
			"Shockwave",
			fx.pos,
			if fx.weapon == "Greatsword" then 1 else 0.7,
			if fx.weapon == "Greatsword" then 1 else 1.25
		)
	end,
	Elim = function(fx)
		AudioController.silence(fx.victim)
		if fx.cause == "RingOut" then
			-- they are far below by now: let it be heard at the edge
			AudioController.playAt("RingOut", fx.pos + Vector3.new(0, 30, 0))
		end
		if fx.killer == me or fx.victim == me then
			AudioController.play("Elimination")
		else
			AudioController.playAt("Elimination", fx.pos, 0.7)
		end
	end,
	Spawn = function(fx)
		AudioController.playAt("Spawn", fx.pos)
	end,
}

-- the arena ----------------------------------------------------------------------------------------------------------------
local function partOf(folder: string, name: string): BasePart?
	local arena = workspace:FindFirstChild("Arena")
	local group = arena and arena:FindFirstChild(folder)
	local model = group and group:FindFirstChild(name)
	return if model and model:IsA("Model") then model.PrimaryPart else nil
end

local ARENA: { [string]: (fx: any) -> () } = {
	Heal = function(fx)
		local pad = partOf("HealthPads", fx.pad)
		if pad then
			AudioController.playAt("Heal", pad.Position, if fx.id == me then 1 else 0.6)
		end
	end,
	Pad = function(fx)
		local pad = partOf("Pads", fx.pad)
		if pad then
			AudioController.playAt("Pad", pad.Position)
		end
	end,
	Plank = function(fx)
		local arena = workspace:FindFirstChild("Arena")
		local bridges = arena and arena:FindFirstChild("Bridges")
		local bridge = bridges and bridges:FindFirstChild(fx.bridge)
		local plank = bridge and bridge:FindFirstChild(fx.plank)
		if plank and plank:IsA("Model") and fx.state ~= "Restore" then
			AudioController.playAt(if fx.state == "Break" then "PlankBreak" else "PlankCrack", plank:GetPivot().Position)
		end
	end,
	Vent = function(fx)
		local vent = partOf("Vents", fx.vent)
		if vent then
			AudioController.playAt(if fx.state == "Erupt" then "Vent" else "VentWarn", vent.Position)
		end
	end,
	Platform = function(fx)
		local part = partOf("High", fx.name) or partOf("Core", fx.name)
		if part and fx.state ~= "Restore" then
			AudioController.playAt(if fx.state == "Fall" then "PlatformFall" else "PlatformShake", part.Position)
		end
	end,
}

-- the match -------------------------------------------------------------------------------------------------------------------
local phase = ""
local phaseSerial = 0

local function onMatch(match: any)
	local fighting = match.inMatch and (match.phase == "Countdown" or match.phase == "Active")
	AudioController.music(if fighting then "MusicBattle" elseif match.phase == "Ending" then nil else "MusicMenu")
	if match.phase == phase then
		return
	end
	local before = phase
	phase = match.phase
	phaseSerial += 1
	if not match.inMatch then
		return
	end
	if phase == "WeaponSelect" then
		AudioController.play("MatchStart")
	elseif phase == "Countdown" and match.endsAt then
		local serial = phaseSerial
		for left = 3, 1, -1 do
			local wait = match.endsAt - left - workspace:GetServerTimeNow()
			if wait > -0.2 then
				task.delay(math.max(0, wait), function()
					if phaseSerial == serial then
						AudioController.play("CountdownTick", 1, 1 + 0.06 * (3 - left))
					end
				end)
			end
		end
	elseif phase == "Active" and before == "Countdown" then
		AudioController.play("CountdownGo")
	elseif phase == "Ending" then
		AudioController.play("MatchEnd")
	end
end

local function onResults(results: any)
	local mine = results.mine
	if mine then
		local side = Verdict.ofResults(results, Players.LocalPlayer.UserId)
		local well = side == "Drawn" or side == "Placed" and mine.placement <= 3
		AudioController.play(if side == "Won" then "Victory" elseif well then "Reward" else "Defeat")
	end
end

-- Matches go on while somebody is in the menu, and there nobody should hear them
local function wind()
	local info = State.get("ArenaEvent")
	if info and info.phase == "Active" and info.id == "WindSurge" and SceneController.playing() then
		AudioController.hold("Wind", "WindLoop")
	else
		AudioController.release("Wind")
	end
end

local function onEvent(info: any)
	if info.phase == "Warning" and SceneController.playing() then
		AudioController.play("EventWarning")
	end
	wind()
end

local function volumes(settings: any)
	local master = settings.MasterVolume or 1
	groups.Effects.Volume = master * (settings.EffectsVolume or 1)
	groups.Music.Volume = master * (settings.MusicVolume or 1)
	groups.Interface.Volume = master * (settings.InterfaceVolume or 1)
end

-- the listener is where the action is: at the own fighter if there is one, else at the camera
local function follow()
	local entry = Roster.get(me)
	local camera = workspace.CurrentCamera
	if entry then
		listener = entry.root.Position
	elseif camera then
		listener = camera.CFrame.Position
	end
	for key, loop in loops do
		if loop.id then
			local at = where(loop.id)
			if at and loop.voice.place then
				loop.voice.place.WorldPosition = at
			else
				AudioController.release(key)
			end
		end
	end
end

function AudioController.init()
	me = Players.LocalPlayer.UserId
	local folder = Instance.new("Folder")
	folder.Name = "GameAudio"
	folder.Parent = SoundService
	home = folder
	for _, name in { "Effects", "Music", "Interface" } do
		local group = Instance.new("SoundGroup")
		group.Name = name
		group.Parent = folder
		groups[name] = group
	end
	State.on("Settings", volumes)
	State.CombatFx:Connect(function(fx)
		local react = COMBAT[fx.k]
		if react then
			react(fx)
		end
	end)
	State.ArenaFx:Connect(function(fx)
		local react = ARENA[fx.k]
		if react then
			react(fx)
		end
	end)
end

function AudioController.start()
	State.on("Match", onMatch)
	State.on("Results", onResults)
	State.on("ArenaEvent", onEvent)
	State.on("Match", wind)
	local waited = 0
	RunService.Heartbeat:Connect(function(dt)
		waited += dt
		if waited >= 0.05 or next(loops) then
			waited = 0
			follow()
		end
	end)
end

return AudioController
