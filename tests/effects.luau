--[[
	lune run tests/effects <part>      parts: shows, limits, sounds, game
	The real client with invented events: every kind of CombatFx and ArenaFx, every weapon and elimination style. What it
	proves: nothing errors, trails are on only while a blade can hit, pools never outgrow their caps, the right sounds
	play. What it cannot prove: how any of it looks or sounds. That is in the Studio checklist of docs/TESTING.md.
]]
local process = require("@lune/process")
local PARTS = { "shows", "limits", "sounds", "game" }
local part = process.args[1]
if part == nil then
	local failed = false
	for _, each in PARTS do
		print(`== {each}`)
		local result = process.exec("lune", { "run", "tests/effects", each }, { stdio = "inherit" })
		failed = failed or not result.ok
	end
	process.exit(if failed then 1 else 0)
end
assert(table.find(PARTS, part), `no such part: {part}. Parts: {table.concat(PARTS, ", ")}`)

local H = require("./harness") :: any
local Engine, check, group = H.Engine, H.check, H.group
local V, CF, TAU = Engine.Vector3.new, Engine.CFrame, math.pi * 2
-- music has no fallback, so for the test it gets an id
H.boot({
	fast = false,
	poses = if part == "game" then 1 else nil, -- one test that has everything on as in the real game
	patch = {
		SoundConfig = "Sounds.MusicMenu.id = 1 Sounds.MusicBattle.id = 2 Sounds.ChargeLoop.id = 3",
		ProgressionConfig = "ProgressionConfig.Cosmetics.TestTrail = { id = 'TestTrail', kind = 'Trail', name = '', description = '', "
			.. "colors = { Color3.new(1, 0, 0), Color3.new(0, 0, 1) } } "
			.. "ProgressionConfig.Cosmetics.TestOut = { id = 'TestOut', kind = 'ElimEffect', name = '', description = '', style = 'Frost', colors = { Color3.new(0, 1, 1) } }",
	},
})
local Instance = Engine.serverEnv.Instance
local ann = H.join("Ann", { scripts = true })
H.clean("the client starts")
local State, Effects = ann:module("State"), ann:module("Controllers", "EffectsController")
local Pieces = ann:module("Controllers", "Effects", "Pieces")
local Eliminations = ann:module("Controllers", "Effects", "Eliminations")
local Workspace = Engine.service("Workspace")

-- a weapon as WeaponService makes it: a blade with Base and Tip
local function arm(f: any)
	if f.model:FindFirstChild("Tip", true) then
		return -- the real one
	end
	for _, hand in if f.weapon == "DualDaggers" then { "RightHand", "LeftHand" } else { "RightHand" } do
		local model = Instance.new("Model")
		model.Name = if hand == "LeftHand" then "Offhand" else "Weapon"
		local handle = Instance.new("Part")
		handle.Name, handle.Size, handle.CanCollide, handle.Massless = "Handle", V(0.4, 5, 0.4), false, true
		handle.CFrame = f.model[hand].CFrame
		for name, y in { Base = 1, Tip = 5 } do
			local at = Instance.new("Attachment")
			at.Name, at.Position = name, V(0, y, 0)
			at.Parent = handle
		end
		handle.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1, weld.Parent = f.model[hand], handle, handle
		model.Parent = f.model
	end
end
local fighters = {}
for i, weapon in H.Weapons.Order do
	local f = if i == 1 then H.barePlayer(ann, 0, 0, weapon) else H.bare(-i, i * 7, 0, weapon)
	arm(f)
	fighters[i] = f
end
Engine.run(0.4)
local function show(fx: any)
	ann:with(function()
		State.CombatFx:Fire(fx)
	end)
end
local function arena(fx: any)
	ann:with(function()
		State.ArenaFx:Fire(fx)
	end)
end
local function swing(f: any, attack: string, more: any?): any
	local fx = {
		k = "Swing",
		id = f.id,
		weapon = f.weapon,
		attack = attack,
		angle = 0.4,
		yaw = 0,
		pitch = 0,
		t0 = Engine.serverTime(),
		charge = 1,
		combo = 1,
	}
	for key, value in more or {} do
		fx[key] = value
	end
	return fx
end
local function trails(f: any): (number, number)
	local on, all = 0, 0
	ann:with(function()
		for _, d in f.model:GetDescendants() do
			if d.Name == "WideTrail" then
				all += 1
				on += if d.Enabled then 1 else 0
			end
		end
	end)
	return on, all
end
local function localEffects(): any
	return ann:with(function()
		return Workspace:FindFirstChild("LocalEffects")
	end)
end
local function countLocal(): number
	return ann:with(function()
		return #localEffects():GetDescendants()
	end)
end
local function everything(i: number)
	local f, g = fighters[(i - 1) % 4 + 1], fighters[i % 4 + 1]
	local p = f.root.Position
	for _, attack in { "Light", "Heavy", "Charged", "Special" } do
		show(swing(f, attack))
	end
	show({ k = "Charge", id = f.id, t0 = Engine.serverTime() })
	for _, attack in { "Light", "Heavy", "Special" } do
		show({
			k = "Hit",
			from = f.id,
			to = g.id,
			damage = 20,
			pos = p,
			dir = V(1, 0, 0),
			attack = attack,
			weapon = f.weapon,
			blocked = false,
			stun = 0.4,
		})
	end
	show({
		k = "Hit",
		from = f.id,
		to = g.id,
		damage = 5,
		pos = p,
		dir = V(0, 1, 0),
		attack = "Light",
		weapon = f.weapon,
		blocked = true,
		stun = 0,
	})
	show({ k = "Hit", to = g.id, damage = 9, pos = p, dir = V(0, 1, 0), blocked = false, stun = 0 }) -- a vent
	show({ k = "Parry", by = g.id, against = f.id, pos = p })
	show({ k = "GuardBreak", id = g.id, pos = p })
	show({ k = "Dash", id = f.id, dir = V(0, 0, 1), t0 = Engine.serverTime() })
	show({ k = "Dash", id = f.id, dir = V(0, 0, 0), t0 = Engine.serverTime() })
	show({
		k = "Grapple",
		id = f.id,
		part = Workspace.Arena:FindFirstChildWhichIsA("BasePart", true),
		at = V(0, 1, 0),
		t0 = Engine.serverTime(),
	})
	show({ k = "Grapple", id = g.id, part = nil, at = V(0, 0, 0), t0 = Engine.serverTime() }) -- this client does not have the part
	show({ k = "GrappleEnd", id = g.id })
	show({ k = "Slide", id = f.id, on = true })
	show({ k = "AirJump", id = g.id })
	show({ k = "Slide", id = f.id, on = false })
	show({ k = "Shock", id = f.id, weapon = f.weapon, pos = p - V(0, 3, 0), radius = 19 })
	show({ k = "Cancel", id = g.id })
	show({ k = "Spawn", id = f.id, pos = p })
	for _, effect in { "", "Shatter", "Embers", "Petals", "Lightning", "Frost", "Confetti", "TestOut", "Nonsense" } do
		show({
			k = "Elim",
			victim = 12345,
			killer = f.id,
			cause = "RingOut",
			pos = p - V(0, 50, 0),
			effect = if effect == "" then nil else effect,
		})
	end
end
local function everyArenaFx()
	local map = Workspace.Arena
	for _, pad in map.Pads:GetChildren() do
		arena({ k = "Pad", pad = pad.Name, id = fighters[2].id })
	end
	for _, bridge in map.Bridges:GetChildren() do
		for _, state in { "Crack", "Break", "Restore" } do
			arena({ k = "Plank", bridge = bridge.Name, plank = bridge:GetChildren()[2].Name, state = state })
		end
	end
	for _, vent in map.Vents:GetChildren() do
		arena({ k = "Vent", vent = vent.Name, state = "Warn", at = Engine.serverTime() + 1.4 })
		arena({ k = "Vent", vent = vent.Name, state = "Erupt", at = Engine.serverTime() })
	end
	for _, name in { "High1", "Core1", "Nowhere" } do
		for _, state in { "Shake", "Fall", "Restore" } do
			arena({ k = "Platform", name = name, state = state, at = Engine.serverTime() })
		end
	end
	arena({ k = "Pad", pad = "Nowhere", id = 5 })
	arena({ k = "Vent", vent = "Nowhere", state = "Warn", at = 0 })
	arena({ k = "Plank", bridge = "Nowhere", plank = "None", state = "Break" })
end

if part == "shows" then
	group("trails", { "EffectsController" }, function()
		for _, f in fighters do
			for _, attack in { "Light", "Heavy", "Charged", "Special" } do
				local def = Engine.require(H.Shared.WeaponConfig).attack(f.weapon, attack, 1)
				show(swing(f, attack))
				local from, till = nil, nil
				local began = Engine.now()
				while Engine.now() - began < def.windup + def.active + 0.3 do
					Engine.step()
					local on, all = trails(f)
					if on > 0 then
						from = from or Engine.now() - began
						till = Engine.now() - began
						if all ~= (if f.weapon == "DualDaggers" then 2 else 1) then
							check(`{f.weapon}: a trail for each blade`, false, all)
						end
					end
				end
				check(
					`{f.weapon} {attack}: the trail is on exactly while the blade cuts`,
					from and math.abs(from - def.windup) < 0.06 and math.abs(till - def.windup - def.active) < 0.06,
					`{from} to {till}, cut from {def.windup} to {def.windup + def.active}`
				)
			end
		end
		local f = fighters[2]
		show(swing(f, "Light"))
		Engine.run(0.15)
		show({ k = "Cancel", id = f.id })
		Engine.run(0.05)
		check("a cancelled swing leaves no trail", (trails(f)) == 0, (trails(f)))
		-- a cosmetic trail
		f.model:SetAttribute("Trail", "TestTrail")
		show(swing(f, "Light"))
		Engine.run(0.02)
		local color = ann:with(function()
			return f.model:FindFirstChild("WideTrail", true).Color.Keypoints[1].Value
		end)
		check("the trail worn gives the colour", color.R == 1 and color.G == 0, color)
		Engine.run(1)
	end)
	group("the own swing", { "EffectsController" }, function()
		local me = fighters[1]
		local function heard(): number
			local n = 0
			for _, sound in Engine.services.sounds do
				n += if sound.name == "Greatsword_Light" then 1 else 0
			end
			return n
		end
		local before = heard()
		local info = swing(me, "Light")
		ann:with(function()
			Effects.swing(me.id, info)
		end)
		Engine.run(0.1)
		show(swing(me, "Light", { t0 = info.t0 + 0.04 }))
		Engine.run(1)
		check("predicted and confirmed, heard once", heard() - before == 1, heard() - before)
		-- the pop at the start of a Flashstep would be seen twice
		info = swing(me, "Special", { weapon = "DualDaggers" })
		ann:with(function()
			Effects.swing(me.id, info)
		end)
		Engine.run(0.1)
		local particles = Engine.services.emitted
		show(swing(me, "Special", { weapon = "DualDaggers", t0 = info.t0 + 0.04 }))
		check("and shown once", Engine.services.emitted == particles, Engine.services.emitted - particles)
		Engine.run(1)
		show(swing(me, "Light"))
		Engine.run(1)
		check("one that was not predicted is shown when the server says so", heard() - before == 2, heard() - before)
	end)
	group("everything once", { "EffectsController" }, function()
		for i = 1, 4 do
			everything(i)
			everyArenaFx()
			Engine.run(0.5)
			H.clean(`round {i}`)
		end
		for _, id in { "LowGravity", "WindSurge", "DoubleImpact", "FallingPlatforms", "CentralCollapse" } do
			for _, phase in { "Warning", "Active", "Over" } do
				ann:with(function()
					State.set("ArenaEvent", { id = id, name = id, phase = phase, endsAt = Engine.serverTime() + 5, detail = "" })
				end)
				Engine.run(0.5)
			end
		end
		check("particles were made", Engine.services.emitted > 500, Engine.services.emitted)
	end)
	group("protection, landing, bodies", { "EffectsController" }, function()
		local f = fighters[3]
		local function bubble(): boolean
			return ann:with(function()
				for _, d in localEffects():GetChildren() do
					if d.Name == "Bubble" and (d.Position - f.root.Position).Magnitude < 1 then
						return true
					end
				end
				return false
			end)
		end
		Engine.run(1)
		H.S.Fighter.protect(f, 1.5)
		Engine.run(0.4)
		check("a protected fighter shimmers", bubble())
		Engine.run(2)
		check("until it is over", not bubble())
		-- a fall from high up
		local before = #Engine.services.sounds
		H.place(f, V(20, H.STAND + 45, 12), 0)
		Engine.run(1.5)
		local landed = false
		for i = before + 1, #Engine.services.sounds do
			landed = landed or Engine.services.sounds[i].name == "HardLand"
		end
		check("a hard landing is heard", landed)
		show({ k = "Elim", victim = f.id, killer = fighters[1].id, cause = "Health", pos = f.root.Position, effect = "Shatter" })
		Engine.run(1)
		local hidden = ann:with(function()
			return f.model.Head.LocalTransparencyModifier
		end)
		check("an eliminated body dissolves", hidden == 1, hidden)
		check("on this screen only: the server's body is untouched", f.model.Head.Transparency == 0)
	end)
end

if part == "limits" then
	group("a crowd cannot outgrow the pools", { "EffectsController" }, function()
		for i = 1, 40 do
			everything(i)
			everyArenaFx()
			Engine.run(0.12)
		end
		local peak = countLocal()
		local voices = ann:with(function()
			return #Workspace.Terrain:GetChildren()
		end)
		for i = 1, 60 do
			everything(i)
			everyArenaFx()
			Engine.run(0.12)
		end
		local later = countLocal()
		print(`  {later} instances for all effects at most, {voices} positional voices`)
		check("the number of instances does not grow", later == peak, `{peak} -> {later}`)
		check("and is small", later < 900, later)
		local kinds = {}
		ann:with(function()
			for _, d in localEffects():GetChildren() do
				kinds[d.Name] = (kinds[d.Name] or 0) + 1
			end
		end)
		for name, cap in Pieces.Cap do
			local n = if name == "Ghost" then kinds.GhostHead else kinds[if name == "Flash" then "Highlight" else name]
			check(`{name}: at most {cap}`, (n or 0) <= cap, n)
		end
		check("voices are limited", voices <= 24, voices)
		Engine.run(H.Game.Grapple.MaxTime + 2) -- a rope whose end nobody reported is taken down 1.5 seconds after it should have ended
		local busy = ann:with(function()
			local n = 0
			for _, d in localEffects():GetDescendants() do
				if (d:IsA("Beam") or d:IsA("Highlight") or d:IsA("ParticleEmitter")) and d.Enabled then
					n += 1
				end
			end
			return n
		end)
		check("when it is quiet nothing is left switched on", busy == 0, busy)
		H.clean("a hundred rounds")
	end)
	group("the cost of a frame", { "EffectsController" }, function()
		local quiet = Engine.profile(ann, 3)
		local busy = Engine.profile(ann, 6, function(i)
			if i % 6 == 0 then
				local f, g = fighters[i // 6 % 4 + 1], fighters[(i // 6 + 1) % 4 + 1]
				show(swing(f, "Light"))
				show({
					k = "Hit",
					from = f.id,
					to = g.id,
					damage = 20,
					pos = g.root.Position,
					dir = V(1, 0, 0),
					attack = "Heavy",
					weapon = f.weapon,
					blocked = false,
					stun = 0.4,
				})
				show({ k = "Dash", id = g.id, dir = V(0, 0, 1), t0 = Engine.serverTime() })
			end
		end)
		local function ours(spent: any): number
			return assert(spent.EffectsController, "effects are not running") + assert(spent.AudioController, "audio is not running")
		end
		print(string.format("  effects and audio per frame under Lune: %.3f ms when quiet, %.3f ms in a crowd", ours(quiet), ours(busy)))
		check("effects stay cheap", ours(busy) < 3, ours(busy))
	end)
	group("reduced effects", { "EffectsController" }, function()
		local function measure(): number
			local before = Engine.services.emitted
			for i = 1, 8 do
				everything(i)
				Engine.run(0.2)
			end
			return Engine.services.emitted - before
		end
		local full = measure()
		ann:with(function()
			local settings = table.clone(State.get("Settings"))
			settings.ReducedEffects = true
			State.set("Settings", settings)
		end)
		Engine.run(1)
		local less = measure()
		check("far fewer particles", less < full * 0.5, `{full} -> {less}`)
		local flashing = false
		everything(1)
		ann:with(function()
			for _, d in localEffects():GetDescendants() do
				flashing = flashing or (d.ClassName == "Highlight" and d.Enabled)
			end
		end)
		check("and no flashing bodies", not flashing)
	end)
end

if part == "sounds" then
	local config = Engine.require(H.Shared.SoundConfig)
	local fs = require("@lune/fs")
	group("the list of sounds", { "SoundConfig" }, function()
		local shipped = {
			"action_falling.ogg",
			"action_footsteps_plastic.mp3",
			"action_get_up.mp3",
			"action_jump.mp3",
			"action_jump_land.mp3",
			"action_swim.mp3",
			"impact_explosion_03.mp3",
			"impact_water.mp3",
			"oof.ogg",
			"ouch.ogg",
			"volume_slider.ogg",
		}
		for name, sound in config do
			check(`{name}: the file exists`, fs.isFile(`assets/audio/{sound.file}`), sound.file)
			check(`{name}: volume makes sense`, sound.volume > 0 and sound.volume <= 1)
			if sound.fallback then
				local file = sound.fallback:match("^rbxasset://sounds/(.+)$")
				check(`{name}: the fallback comes with Roblox`, file ~= nil and table.find(shipped, file) ~= nil, sound.fallback)
			else
				check(
					`{name}: only loops and fanfares may be silent before the upload`,
					sound.loop or name == "Victory" or name == "Defeat"
				)
			end
		end
		for _, weapon in H.Weapons.Order do
			for _, kind in { "Light", "Heavy", "Special", "Hit", "HitHeavy" } do
				check(`{weapon}_{kind} exists`, config[`{weapon}_{kind}`] ~= nil)
			end
		end
		for _, name in { "UIHover", "UIClick", "UIConfirm", "UIBack", "UIError", "Notice", "Reward" } do
			check(`{name} exists`, config[name] ~= nil and config[name].group == "Interface")
		end
	end)
	group("what is heard when", { "AudioController" }, function()
		local sounds = Engine.services.sounds
		local function hear(name: string, f: () -> (), wait: number?): number
			local from = #sounds
			f()
			Engine.run(wait or 0.1)
			local n = 0
			for i = from + 1, #sounds do
				n += if sounds[i].name == name then 1 else 0
			end
			return n
		end
		local f, g = fighters[2], fighters[3]
		local function hit(from: any, to: any, more: any): any
			local fx = {
				k = "Hit",
				from = from.id,
				to = to.id,
				damage = 20,
				pos = to.root.Position,
				dir = V(1, 0, 0),
				attack = "Light",
				weapon = from.weapon,
				blocked = false,
				stun = 0.3,
			}
			for key, value in more do
				fx[key] = value
			end
			return fx
		end
		Engine.run(2)
		check("a hit", hear("DualDaggers_Hit", function()
			show(hit(f, g, {}))
		end) == 1)
		check("a blocked hit", hear("Block", function()
			show(hit(f, g, { blocked = true, stun = 0 }))
		end) == 1)
		check("others' hits are not confirmed to me", hear("HitConfirm", function()
			show(hit(f, g, {}))
		end) == 0)
		check("mine are", hear("HitConfirm", function()
			show(hit(fighters[1], g, {}))
		end) == 1)
		Engine.run(1)
		local began = Engine.now()
		local def = H.Weapons.Weapons.Spear.light
		show(swing(g, "Light"))
		local at
		Engine.untilTrue(1, function()
			local last = sounds[#sounds]
			if last.name == "Spear_Light" and last.t >= began then
				at = last.t - began
				return true
			end
			return false
		end)
		check(
			"a swing is loudest while it cuts",
			at and at + config.Spear_Light.crest > def.windup and at + config.Spear_Light.crest < def.windup + def.active + 0.02,
			at
		)
		check("a cancelled swing is not heard", hear("Spear_Heavy", function()
			show(swing(g, "Heavy"))
			Engine.run(0.05)
			show({ k = "Cancel", id = g.id })
		end, 1) == 0)
		-- the hum of a charge
		local function humming(): boolean
			return ann:with(function()
				for _, d in Workspace.Terrain:GetDescendants() do
					if d.ClassName == "Sound" and d.Name == "ChargeLoop" and d.IsPlaying then
						return true
					end
				end
				return false
			end)
		end
		show({ k = "Charge", id = g.id, t0 = Engine.serverTime() })
		Engine.run(0.3)
		check("a charge hums", humming())
		show(swing(g, "Charged"))
		Engine.run(0.1)
		check("until it is let go", not humming())
		show({ k = "Charge", id = g.id, t0 = Engine.serverTime() })
		Engine.run(H.Game.Fighter.ChargeMax + 1)
		check("or for ever if the message about its end is lost: no", not humming())
		check("too far away is silent", hear("Parry", function()
			show({ k = "Parry", by = g.id, against = f.id, pos = V(400, 100, 0) })
		end) == 0)
		check("the same sound ten times at once is played a few times", hear("Parry", function()
			for _ = 1, 10 do
				show({ k = "Parry", by = g.id, against = f.id, pos = g.root.Position })
			end
		end) <= 4)
	end)
	group("match and music", { "AudioController" }, function()
		local sounds = Engine.services.sounds
		local serial = 0
		local function phase(name: string, seconds: number?, inMatch: boolean?)
			serial += 1
			ann:with(function()
				State.set("Match", {
					phase = name,
					endsAt = seconds and Engine.serverTime() + seconds,
					joined = 2,
					needed = 2,
					inMatch = inMatch ~= false,
					matchId = serial,
				})
			end)
		end
		local function count(name: string, from: number): number
			local n = 0
			for i = from + 1, #sounds do
				n += if sounds[i].name == name then 1 else 0
			end
			return n
		end
		local function track(name: string): any
			return ann:with(function()
				return Engine.service("SoundService"):FindFirstChild("GameAudio"):FindFirstChild(name, true)
			end)
		end
		phase("Waiting", nil, false)
		Engine.run(1.5)
		check(
			"music in the menu",
			ann:with(function()
				return track("MusicMenu") ~= nil and track("MusicMenu").IsPlaying
			end)
		)
		phase("Countdown", 4)
		local from = #sounds
		Engine.run(4.05)
		check("three ticks", count("CountdownTick", from) == 3, count("CountdownTick", from))
		phase("Active", 100)
		Engine.run(1.5)
		check("and go", count("CountdownGo", from) == 1)
		check(
			"battle music takes over",
			ann:with(function()
				return track("MusicBattle").IsPlaying and not track("MusicMenu").IsPlaying
			end)
		)
		phase("Ending", 4)
		Engine.run(1.5)
		check(
			"silence at the end",
			ann:with(function()
				return not track("MusicBattle").IsPlaying
			end)
		)
		check("with a gong", count("MatchEnd", from) == 1)
		ann:with(function()
			local settings = table.clone(State.get("Settings"))
			settings.MasterVolume, settings.MusicVolume, settings.EffectsVolume = 0.5, 0, 1
			State.set("Settings", settings)
		end)
		Engine.run(0.1)
		local groups = Engine.service("SoundService")
		check(
			"volumes follow the settings",
			ann:with(function()
				local g = groups:FindFirstChild("GameAudio")
				return g.Music.Volume == 0 and g.Effects.Volume == 0.5
			end)
		)
	end)
end
-- No invented events here: a real client in a real match with the real weapons and the real arena
if part == "game" then
	local NEEDS = { "EffectsController", "DevService", "MatchService", "SpawnService", "WeaponService", "ArenaService", "BotService" }
	group("a real fight", NEEDS, function()
		H.removeAll()
		local function say(line: string): string
			Workspace:SetAttribute("DevAnswer", nil)
			Workspace:SetAttribute("Dev", line)
			Engine.untilTrue(40, function()
				return Workspace:GetAttribute("DevAnswer") ~= nil
			end)
			return Workspace:GetAttribute("DevAnswer") or ""
		end
		say("bots 2; freeze on; phase Active")
		check("the match runs", H.phase() == "Active", H.phase())
		Engine.untilTrue(8, function()
			local f = H.fighter(ann)
			return f ~= nil and f.alive and not f.root.Anchored
		end)
		for _, weapon in H.Weapons.Order do
			say("weapon " .. weapon)
			say("god on; place 0 103.2 0 0")
			Engine.run(2.5)
			local f = H.fighter(ann)
			if not check(`{weapon}: in the hands`, f ~= nil and f.weapon == weapon and f.model:FindFirstChild("Weapon") ~= nil) then
				continue
			end
			local from, seen, wrong = #Engine.services.sounds, 0, 0
			ann:button("MouseButton1", true)
			Engine.run(0.05)
			ann:button("MouseButton1", false)
			local def = H.Weapons.Weapons[weapon].light
			for _ = 1, math.ceil((def.windup + def.active + 0.4) * 60) do
				Engine.step()
				local on, all = trails(f)
				seen += if on > 0 then 1 else 0
				wrong = if all ~= (if weapon == "DualDaggers" then 2 else 1) then all else wrong
			end
			local heard = false
			for i = from + 1, #Engine.services.sounds do
				heard = heard or Engine.services.sounds[i].name == `{weapon}_Light`
			end
			check(`{weapon}: a click leaves a trail on the real blade`, seen >= 3, `{seen} frames`)
			check(`{weapon}: one trail for each blade`, wrong == 0, wrong)
			check(`{weapon}: and is heard`, heard)
		end
		-- a hit on a real opponent
		say("dummy Spear 5")
		Engine.run(0.5)
		local particles, from = Engine.services.emitted, #Engine.services.sounds
		ann:button("MouseButton1", true)
		Engine.run(0.05)
		ann:button("MouseButton1", false)
		Engine.run(1)
		local hit = false
		for i = from + 1, #Engine.services.sounds do
			hit = hit or Engine.services.sounds[i].name:find("_Hit") ~= nil
		end
		check("a hit is heard", hit)
		check("and throws sparks", Engine.services.emitted - particles > 8, Engine.services.emitted - particles)
	end)
	group("the real arena", NEEDS, function()
		-- a renamed model would silently switch an effect off: every name in the layout has to lead to something
		local function made(fx: any): boolean
			local before = Engine.services.emitted
			arena(fx)
			Engine.run(0.05)
			return Engine.services.emitted > before
		end
		local map = Workspace.Arena
		local at = Engine.serverTime()
		ann:with(function()
			Workspace.CurrentCamera.CFrame = CF.new(0, 130, 0)
		end)
		for _, pad in map.Pads:GetChildren() do
			check(`{pad.Name} shows`, made({ k = "Pad", pad = pad.Name, id = 1 }))
		end
		for _, vent in map.Vents:GetChildren() do
			check(`{vent.Name} shows`, made({ k = "Vent", vent = vent.Name, state = "Erupt", at = at }))
		end
		for _, folder in { map.High, map.Core } do
			for _, platform in folder:GetChildren() do
				if platform.ClassName == "Model" then
					check(`{platform.Name} shows`, made({ k = "Platform", name = platform.Name, state = "Fall", at = at }))
				end
			end
		end
		for _, bridge in map.Bridges:GetChildren() do
			local plank = bridge:FindFirstChildWhichIsA("Model")
			check(`{bridge.Name} shows`, plank ~= nil and made({ k = "Plank", bridge = bridge.Name, plank = plank.Name, state = "Break" }))
			Engine.run(0.3) -- the pool of splinters is small on purpose
		end
		H.clean("the arena")
	end)
end
H.done()
