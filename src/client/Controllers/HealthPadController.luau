--!strict
--[[
	How the health pads look on this screen. Ready: a green disc that breathes, a full bar round it and a turning cross. Used: the
	disc goes dark, the cross is gone, and the bar fills up again until the server time in the attribute `ReadyAt`. That is all
	there is to know, so whoever joins late sees the same. The burst when one is used: EffectsController.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArenaConfig = require(Shared.ArenaConfig)
local ArenaPlaces = require(Shared.Util.ArenaPlaces)

local AudioController = require(script.Parent.AudioController)
local Pieces = require(script.Parent.Effects.Pieces)

local HealthPadController = {}

local GREEN, BRIGHT = Color3.fromRGB(60, 235, 115), Color3.fromRGB(130, 255, 170)
local DARK = Color3.fromRGB(26, 29, 33) -- the disc while it recharges
local EMPTY = Color3.fromRGB(74, 79, 86) -- what is still missing of the bar
local BREATH, TURN, BOB = 2.6, 1.5, 0.22 -- radians a second, and studs
local SEEN = 220 -- studs from which on nothing moves

type Pad = {
	hit: BasePart,
	disc: BasePart,
	light: PointLight?,
	ring: { BasePart },
	cross: { [BasePart]: CFrame },
	model: Instance,
	ready: boolean?, -- as shown; nil: not shown yet
	filled: number, -- segments that are shown full
}

local pads: { Pad } = {}
local known: { [Instance]: Pad } = {} -- also those of maps that are away: where a cross hangs can be read off only once

local function neon(part: BasePart, on: boolean, color: Color3)
	part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = color
end

local function read(model: Instance): Pad?
	local hit, disc, folder = model:WaitForChild("Hit", 10), model:WaitForChild("Disc", 10), model:WaitForChild("Ring", 10)
	if not hit or not disc or not folder then
		return nil
	end
	local ring: { BasePart } = {}
	for i = 1, 24 do
		local segment = folder:WaitForChild(tostring(i), 10)
		if not segment then
			return nil
		end
		ring[i] = segment :: BasePart
	end
	local cross: { [BasePart]: CFrame } = {}
	for _, name in { "CrossUp", "CrossOver" } do
		local arm = model:WaitForChild(name, 10) :: BasePart?
		if arm then
			cross[arm] = arm.CFrame
		end
	end
	return {
		hit = hit :: BasePart,
		disc = disc :: BasePart,
		light = disc:FindFirstChildOfClass("PointLight"),
		ring = ring,
		cross = cross,
		model = model,
		ready = nil,
		filled = -1,
	}
end

-- Between ready and used
local function switch(pad: Pad, ready: boolean, near: boolean)
	if ready and pad.ready == false and near then
		local top = pad.hit.Position + Vector3.new(0, 0.5, 0)
		Pieces.ring({ at = CFrame.new(top), from = 1, to = pad.hit.Size.Z / 2 + 2, life = 0.5, width = 0.7, color = GREEN })
		AudioController.playAt("ChargeReady", top, 0.7)
	end
	pad.ready = ready
	neon(pad.disc, ready, if ready then GREEN else DARK)
	if pad.light then
		pad.light.Brightness = if ready then 1.4 else 0
	end
	for arm in pad.cross do
		arm.Transparency = if ready then 0 else 1
	end
end

local function fill(pad: Pad, share: number)
	local filled = math.clamp(math.floor(share * #pad.ring), 0, #pad.ring)
	if filled ~= pad.filled then
		pad.filled = filled
		for i, segment in pad.ring do
			neon(segment, i <= filled, if i <= filled then GREEN else EMPTY)
		end
	end
	-- the next one brightens on its way, so that the bar never seems to stand still
	local coming = pad.ring[filled + 1]
	if coming then
		coming.Color = EMPTY:Lerp(GREEN, share * #pad.ring - filled)
	end
end

local function step()
	local time = workspace:GetServerTimeNow()
	local camera = workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	for _, pad in pads do
		local left = ((pad.model:GetAttribute("ReadyAt") :: number?) or 0) - time
		local ready = left <= 0
		local near = (pad.hit.Position - eye).Magnitude < SEEN
		if ready ~= pad.ready then
			switch(pad, ready, near)
			fill(pad, if ready then 1 else 0)
		end
		if not near then
			continue
		end
		if ready then
			pad.disc.Color = GREEN:Lerp(BRIGHT, 0.5 + 0.5 * math.sin(time * BREATH))
			for arm, home in pad.cross do
				arm.CFrame = home * CFrame.new(0, math.sin(time * BREATH) * BOB, 0) * CFrame.Angles(0, time * TURN % (2 * math.pi), 0)
			end
		else
			fill(pad, 1 - left / ArenaConfig.HealthPad.Recharge)
		end
	end
end

function HealthPadController.start()
	ArenaPlaces.arena(function(arena)
		table.clear(pads)
		local folder = arena:WaitForChild("HealthPads", 10)
		local found: { Pad } = {}
		for _, model in if folder then folder:GetChildren() else {} do
			local pad = known[model] or read(model)
			if pad then
				known[model] = pad
				table.insert(found, pad)
			end
		end
		if arena.Parent == workspace then -- and not changed again meanwhile
			pads = found
		end
	end)
	RunService.PreRender:Connect(step)
end

return HealthPadController
