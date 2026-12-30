--!strict
--[[
	Light on the weapon: the trail behind a cutting edge, the glow of a charge, the forge heat of a special.

	A trail is a ribbon between the attachments Base and Tip of the real blade, switched on only while the swing can hit.
	The arms follow Util/Swing and so does the hit check, so the ribbon shows where the cut really was.
	Everything here is a child of the weapon and disappears with it.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProgressionConfig = require(Shared.ProgressionConfig)
local Roster = require(script.Parent.Roster)
local WeaponConfig = require(Shared.WeaponConfig)

local WHITE = Color3.new(1, 1, 1)
local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"

type Blade = { tip: Attachment, wide: Trail, edge: Trail, glow: ParticleEmitter, light: PointLight }
export type Kit = {
	blades: { Blade },
	cutFrom: number, -- os.clock
	cutUntil: number,
	cutting: boolean,
	heatFrom: number,
	heatFull: number, -- when it glows most
	heatUntil: number,
	heat: number, -- last value shown, 0 to 1
	color: Color3,
	trail: string?,
}

local Blades = {}

local function trailShape(edge: boolean): (NumberSequence, NumberSequence)
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, if edge then 0 else 0.35),
		NumberSequenceKeypoint.new(0.4, if edge then 0.3 else 0.65),
		NumberSequenceKeypoint.new(1, 1),
	}),
		NumberSequence.new(1, if edge then 0.2 else 0.75)
end
local WIDE_FADE, WIDE_WIDTH = trailShape(false)
local EDGE_FADE, EDGE_WIDTH = trailShape(true)

local function makeTrail(from: Attachment, to: Attachment, edge: boolean): Trail
	local trail = Instance.new("Trail")
	trail.Name = if edge then "EdgeTrail" else "WideTrail"
	trail.Attachment0 = from
	trail.Attachment1 = to
	trail.FaceCamera = false
	trail.LightEmission = 1
	trail.LightInfluence = 0
	trail.Brightness = if edge then 3 else 1.6
	trail.Transparency = if edge then EDGE_FADE else WIDE_FADE
	trail.WidthScale = if edge then EDGE_WIDTH else WIDE_WIDTH
	trail.MinLength = 0.05
	trail.Lifetime = 0.2
	trail.Enabled = false
	trail.Parent = to
	return trail
end

local function makeBlade(base: Attachment, tip: Attachment): Blade
	-- the outer fifth of the blade gets a second, brighter ribbon: the line the eye follows
	local shoulder = Instance.new("Attachment")
	shoulder.Name = "TrailShoulder"
	shoulder.Position = base.Position:Lerp(tip.Position, 0.8)
	shoulder.Parent = tip.Parent
	local middle = Instance.new("Attachment")
	middle.Name = "GlowMiddle"
	middle.Position = base.Position:Lerp(tip.Position, 0.6)
	middle.Parent = tip.Parent
	local glow = Instance.new("ParticleEmitter")
	glow.Texture = GLOW
	glow.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.9), NumberSequenceKeypoint.new(1, 0) })
	glow.Transparency = NumberSequence.new(0.2, 1)
	glow.Lifetime = NumberRange.new(0.25, 0.45)
	glow.Speed = NumberRange.new(1, 4)
	glow.SpreadAngle = Vector2.new(180, 180)
	glow.LightEmission = 1
	glow.Brightness = 3
	glow.Rate = 0
	glow.Enabled = false
	glow.Parent = middle
	local light = Instance.new("PointLight")
	light.Range = 11
	light.Brightness = 0
	light.Shadows = false
	light.Enabled = false
	light.Parent = middle
	return { tip = tip, wide = makeTrail(base, tip, false), edge = makeTrail(shoulder, tip, true), glow = glow, light = light }
end

-- Base and Tip belong together when they are on the same part
local function findBlades(model: Model): { Blade }
	local blades = {}
	for _, tip in model:GetDescendants() do
		if tip.Name == "Tip" and tip:IsA("Attachment") and tip.Parent then
			local base = tip.Parent:FindFirstChild("Base")
			if base and base:IsA("Attachment") then
				table.insert(blades, makeBlade(base, tip))
			end
		end
	end
	return blades
end

local function paint(kit: Kit, entry: Roster.Entry)
	local weapon = entry.model:GetAttribute("Weapon") :: any
	local def = WeaponConfig.Weapons[weapon]
	local color = if def then def.color else WHITE
	local id = entry.model:GetAttribute("Trail") :: any
	kit.trail = id
	local cosmetic = if typeof(id) == "string" then ProgressionConfig.Cosmetics[id] else nil
	local colors = cosmetic and cosmetic.colors
	local sequence: ColorSequence
	if colors and #colors > 0 then
		color = colors[1]
		if #colors == 1 then
			sequence = ColorSequence.new(color)
		else
			local points = {}
			for i, each in colors do
				points[i] = ColorSequenceKeypoint.new((i - 1) / (#colors - 1), each)
			end
			sequence = ColorSequence.new(points)
		end
	else
		sequence = ColorSequence.new(color:Lerp(WHITE, 0.25), color)
	end
	kit.color = color
	for _, blade in kit.blades do
		blade.wide.Color = sequence
		blade.edge.Color = ColorSequence.new(color:Lerp(WHITE, 0.8), color)
		blade.glow.Color = ColorSequence.new(color:Lerp(WHITE, 0.6), color)
		blade.light.Color = color
	end
end

-- nil while the fighter holds nothing
function Blades.of(entry: Roster.Entry): Kit?
	local kit = entry.kit :: Kit?
	if kit and kit.blades[1] and kit.blades[1].tip:IsDescendantOf(entry.model) then
		if kit.trail ~= entry.model:GetAttribute("Trail") then
			paint(kit, entry)
		end
		return kit
	end
	local blades = findBlades(entry.model)
	if #blades == 0 then
		return nil
	end
	local made: Kit = {
		blades = blades,
		cutFrom = 0,
		cutUntil = 0,
		cutting = false,
		heatFrom = 0,
		heatFull = 0,
		heatUntil = 0,
		heat = 0,
		color = WHITE,
		trail = nil,
	}
	entry.kit = made
	paint(made, entry)
	return made
end

-- Times are os.clock. strength: 0 for a light attack to 1 for the heaviest
function Blades.cut(entry: Roster.Entry, from: number, till: number, strength: number, reduced: boolean)
	local kit = Blades.of(entry)
	if not kit then
		return
	end
	kit.cutFrom, kit.cutUntil = from, till
	for _, blade in kit.blades do
		blade.wide.Lifetime = 0.15 + 0.13 * strength
		blade.edge.Lifetime = 0.2 + 0.18 * strength
		blade.wide.Brightness = 1.4 + strength
	end
	if reduced then
		for _, blade in kit.blades do
			blade.wide.Lifetime = 0.1
		end
	end
end

-- The blade grows hot from `from` until `full` and stays so until `till`
function Blades.heat(entry: Roster.Entry, from: number, full: number, till: number)
	local kit = Blades.of(entry)
	if kit then
		kit.heatFrom, kit.heatFull, kit.heatUntil = from, full, till
	end
end

function Blades.cool(entry: Roster.Entry)
	local kit = entry.kit :: Kit?
	if kit then
		kit.heatUntil = 0
	end
end

function Blades.stop(entry: Roster.Entry)
	local kit = entry.kit :: Kit?
	if kit then
		kit.heatUntil, kit.cutUntil = 0, 0
	end
end

function Blades.step(entry: Roster.Entry, now: number, reduced: boolean)
	local kit = entry.kit :: Kit?
	if not kit then
		return
	end
	local cutting = now >= kit.cutFrom and now < kit.cutUntil
	if cutting ~= kit.cutting then
		kit.cutting = cutting
		for _, blade in kit.blades do
			blade.wide.Enabled = cutting
			blade.edge.Enabled = cutting and not reduced
		end
	end
	local heat = 0
	if now < kit.heatUntil and now >= kit.heatFrom then
		heat = math.clamp((now - kit.heatFrom) / math.max(kit.heatFull - kit.heatFrom, 0.05), 0, 1)
	end
	-- in steps of a twelfth: a light that changes every frame costs more than it shows
	local step = math.ceil(heat * 12) / 12
	if step ~= kit.heat then
		kit.heat = step
		for _, blade in kit.blades do
			blade.glow.Enabled = step > 0
			blade.glow.Rate = (if reduced then 10 else 34) * step
			blade.light.Enabled = step > 0 and not reduced
			blade.light.Brightness = 3.5 * step
		end
	end
end

return Blades
