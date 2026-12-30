--!strict
--[[
	What a trail, an elimination effect or an inspect looks like inside a WeaponPreview. Roblox draws neither trails nor
	particles in a ViewportFrame, so they are made of parts here, in the colours and with the movement they have in a match.
	Each function returns what moves it: call that with the seconds that have passed.
]]
local CosmeticShow = {}

export type Play = (time: number) -> ()

local SEGMENTS = 26
local PIECES = 18
local LOOP = 1.9 -- seconds from one burst to the next

local function part(parent: Instance, shape: Enum.PartType, size: Vector3, color: Color3): Part
	local made = Instance.new("Part")
	made.Shape = shape
	made.Size = size
	made.Color = color
	made.Material = Enum.Material.Neon
	made.Anchored = true
	made.CanCollide, made.CanTouch, made.CanQuery, made.CastShadow = false, false, false, false
	made.Parent = parent
	return made
end

-- The colour at a point between 0 and 1 along a trail
local function mix(colors: { Color3 }, at: number): Color3
	if #colors == 1 then
		return colors[1]
	end
	local place = math.clamp(at, 0, 1) * (#colors - 1)
	local i = math.min(math.floor(place), #colors - 2)
	return colors[i + 1]:Lerp(colors[i + 2], place - i)
end

-- A ribbon wound round the weapon, bright at its head and gone at its tail
function CosmeticShow.trail(parent: Instance, colors: { Color3 }, middle: Vector3, length: number): Play
	local radius, height = length * 0.24, length * 0.13
	local step = math.rad(400) / SEGMENTS
	for i = 1, SEGMENTS do
		local along = (i - 0.5) / SEGMENTS
		local angle = -along * math.rad(400)
		local piece = part(
			parent,
			Enum.PartType.Block,
			Vector3.new(0.05, height * (1 - along * 0.7), 2 * radius * math.tan(step / 2) * 1.04),
			mix(colors, along)
		)
		piece.Transparency = 0.05 + 0.9 * along * along
		piece.CFrame = CFrame.new(middle + Vector3.new(0, length * (0.36 - 0.6 * along), 0))
			* CFrame.Angles(0, angle, 0)
			* CFrame.new(radius, 0, 0)
	end
	return function() end -- it turns with the weapon
end

type Kind = { shape: Enum.PartType, size: Vector3, fall: number, reach: number, spin: number }
local KINDS: { [string]: Kind } = {
	Shatter = { shape = Enum.PartType.Wedge, size = Vector3.new(0.16, 0.75, 0.42), fall = 1.2, reach = 2.5, spin = 5 },
	Frost = { shape = Enum.PartType.Wedge, size = Vector3.new(0.3, 1.1, 0.3), fall = 0.3, reach = 2.1, spin = 1 },
	Embers = { shape = Enum.PartType.Ball, size = Vector3.new(0.32, 0.32, 0.32), fall = -2, reach = 1.6, spin = 0 },
	Petals = { shape = Enum.PartType.Cylinder, size = Vector3.new(0.05, 0.62, 0.62), fall = 0.9, reach = 2.2, spin = 3 },
	Confetti = { shape = Enum.PartType.Block, size = Vector3.new(0.05, 0.46, 0.3), fall = 1.6, reach = 2.4, spin = 8 },
	Lightning = { shape = Enum.PartType.Block, size = Vector3.new(0.12, 0.5, 0.12), fall = 0.2, reach = 2.2, spin = 6 },
}

-- calm: it stands still in the middle of the burst
function CosmeticShow.burst(parent: Instance, style: string?, colors: { Color3 }, calm: boolean): Play
	local kind = KINDS[style or ""] or KINDS.Shatter
	local pieces, ways, turns = {}, {}, {}
	for i = 1, PIECES do
		-- evenly round a ball, so that it looks full from every side
		local y = 1 - 2 * (i - 0.5) / PIECES
		local round = i * 2.39996
		local flat = math.sqrt(1 - y * y)
		ways[i] = Vector3.new(math.cos(round) * flat, y, math.sin(round) * flat) * (if i % 3 == 0 then 0.65 else 1)
		turns[i] = Vector3.new(math.cos(i * 1.7), math.sin(i * 2.3), math.cos(i * 3.1)).Unit
		pieces[i] = part(parent, kind.shape, kind.size, colors[(i - 1) % #colors + 1])
	end
	local bolt = {}
	if style == "Lightning" then
		local from = Vector3.new(0.5, 3.2, 0)
		for i = 1, 5 do
			local to = Vector3.new((if i % 2 == 0 then 0.55 else -0.55) * (1 - i / 6), 3.2 - i * 1.05, (i % 3 - 1) * 0.3)
			local length = (to - from).Magnitude
			local piece = part(parent, Enum.PartType.Block, Vector3.new(0.2, 0.2, length + 0.12), colors[1])
			piece.CFrame = CFrame.lookAt((from + to) / 2, to)
			table.insert(bolt, piece)
			from = to
		end
	end
	local function draw(time: number)
		local at = time % LOOP / LOOP
		local far = 1 - (1 - at) ^ 3 -- fast at first
		local fade = math.clamp((at - 0.55) / 0.4, 0, 1)
		for i, piece in pieces do
			local place = ways[i] * (0.25 + far * kind.reach) - Vector3.new(0, kind.fall * at * at, 0)
			piece.CFrame = CFrame.new(place) * CFrame.fromAxisAngle(turns[i], i + time * kind.spin)
			piece.Transparency = fade
		end
		for _, piece in bolt do
			piece.Transparency = if at < 0.1 or (at > 0.16 and at < 0.3) then 0 else math.clamp((at - 0.3) * 4 + 0.2, 0, 1)
		end
	end
	draw(LOOP * 0.28)
	return if calm then function() end else draw
end

-- One weapon going through the movement of an inspect, about its middle
function CosmeticShow.inspect(model: Model, style: string?, middle: Vector3, length: number, calm: boolean): Play
	local rest = model:GetPivot()
	local centre = CFrame.new(middle)
	local function ease(x: number): number
		x = math.clamp(x, 0, 1)
		return x * x * (3 - 2 * x)
	end
	return if calm
		then function() end
		else function(time: number)
			local at = time % 2.6 / 2.6
			local move
			if style == "Toss" then
				local air = math.clamp(at / 0.6, 0, 1)
				move = CFrame.new(0, length * 0.7 * air * (1 - air), 0) * CFrame.Angles(ease(air) * math.pi * 2, 0, 0)
			elseif style == "Salute" then
				local up = ease(at / 0.25) * (1 - ease((at - 0.6) / 0.25))
				move = CFrame.new(0, length * 0.12 * up, 0) * CFrame.Angles(0, up * math.pi, math.rad(-18) * up)
			elseif style == "Flourish" then
				local turn = ease(at / 0.8) * math.pi * 2
				move = CFrame.Angles(turn, 0, math.sin(turn) * 0.7)
			else
				move = CFrame.Angles(ease(at / 0.55) * math.pi * 2, 0, 0)
			end
			model:PivotTo(centre * move * centre:Inverse() * rest)
		end
end

return CosmeticShow
