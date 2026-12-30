--!strict
--[[
	The rope between a fighter's left hand and the hook of its grapple, and the hook itself. It flies out in a moment, hangs
	straight while somebody swings on it, and is gone when they let go.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared").GameConfig)
local Pieces = require(script.Parent.Pieces)
local Roster = require(script.Parent.Roster)

local FLIGHT = 0.1 -- seconds until the hook is there
local LONGEST = GameConfig.Grapple.MaxTime + 1.5 -- a rope whose end nobody told us about
local ROPE = Color3.fromRGB(226, 190, 128)
local METAL = Color3.fromRGB(92, 98, 116)

type Line = {
	entry: Roster.Entry,
	part: BasePart,
	at: Vector3,
	since: number,
	seconds: number,
	landed: boolean,
	hook: BasePart,
	beam: Beam,
	hand: Attachment,
}

local Ropes = {}

local lines: { [number]: Line } = {}

local function handOf(entry: Roster.Entry): (BasePart, Vector3)
	local hand = entry.model:FindFirstChild("LeftHand")
	if hand and hand:IsA("BasePart") then
		return hand, Vector3.zero
	end
	return entry.root, Vector3.new(-1.2, 1, 0) -- an avatar without hands
end

function Ropes.has(id: number): boolean
	return lines[id] ~= nil
end

function Ropes.hide(id: number)
	local line = lines[id]
	if line then
		lines[id] = nil
		line.hand:Destroy()
		line.hook:Destroy() -- takes the beam and its other end along
	end
end

-- seconds: gone by itself after that
function Ropes.show(entry: Roster.Entry, part: BasePart, at: Vector3, color: Color3, seconds: number?)
	Ropes.hide(entry.id)
	local holder, offset = handOf(entry)
	local hand = Instance.new("Attachment")
	hand.Name = "RopeHand"
	hand.Position = offset
	hand.Parent = holder

	local hook = Instance.new("Part")
	hook.Name = "Hook"
	hook.Shape = Enum.PartType.Block
	hook.Size = Vector3.new(0.7, 0.7, 0.7)
	hook.Material = Enum.Material.Metal
	hook.Color = METAL
	hook.Anchored = true
	hook.CanCollide, hook.CanTouch, hook.CanQuery, hook.CastShadow = false, false, false, false
	hook.CFrame = CFrame.new(hand.WorldPosition)

	local tail = Instance.new("Attachment")
	tail.Name = "RopeEnd"
	tail.Parent = hook
	local beam = Instance.new("Beam")
	beam.Name = "Rope"
	beam.Attachment0, beam.Attachment1 = hand, tail
	beam.Width0, beam.Width1 = 0.22, 0.22
	beam.FaceCamera = true
	beam.Segments = 1
	beam.Color = ColorSequence.new(ROPE, ROPE:Lerp(color, 0.55))
	beam.LightEmission = 0.15
	beam.LightInfluence = 0.6
	beam.Transparency = NumberSequence.new(0)
	beam.Parent = hook
	hook.Parent = Pieces.folder()
	lines[entry.id] = {
		entry = entry,
		part = part,
		at = at,
		since = os.clock(),
		seconds = seconds or LONGEST,
		landed = false,
		hook = hook,
		beam = beam,
		hand = hand,
	}
end

function Ropes.step(now: number)
	for id, line in lines do
		local age = now - line.since
		if age > line.seconds or not line.part:IsDescendantOf(workspace) or not line.hand:IsDescendantOf(workspace) then
			Ropes.hide(id)
			continue
		end
		local target = line.part.CFrame * line.at
		local from = line.hand.WorldPosition
		local k = math.min(age / FLIGHT, 1)
		local place = from:Lerp(target, k)
		if (target - from).Magnitude > 0.1 then
			-- a cube on its corner, point first
			line.hook.CFrame = CFrame.lookAt(place, place + (target - from)) * CFrame.Angles(math.rad(45), math.rad(35), 0)
		end
		if k >= 1 and not line.landed then
			line.landed = true
			Pieces.burst("Hook", target, nil, (from - target).Unit)
		end
	end
end

return Ropes
