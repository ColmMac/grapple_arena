--!strict
--[[
	Watches how every fighter moves and shows it: dust where somebody lands hard, a ribbon behind somebody who was launched.
	Movement is replicated anyway, so nobody has to send a message for it.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared").GameConfig)
local Pieces = require(script.Parent.Pieces)
local Roster = require(script.Parent.Roster)

local HARD = GameConfig.Movement.HardLanding
local FEET = Vector3.new(0, 3, 0)
local SLOW = 26 -- studs per second at which a flight is over

export type Motion = {
	rise: number, -- vertical speed in the last frame
	launchedUntil: number,
	trail: Trail?,
	trailOn: boolean,
	quietUntil: number, -- no jump sound right after something threw the fighter up
}

local Flight = {}

-- Set by EffectsController: (what: "Jump" | "Land" | "HardLand", entry, position of the feet)
Flight.happened = function(_: string, _: Roster.Entry, _: Vector3) end

local function motionOf(entry: Roster.Entry): Motion
	local motion = entry.motion :: Motion?
	if not motion then
		local made: Motion = { rise = 0, launchedUntil = 0, trail = nil, trailOn = false, quietUntil = 0 }
		entry.motion = made
		return made
	end
	return motion
end

-- Something other than a jump throws this fighter up: a hit, a pad, a vent
function Flight.thrown(entry: Roster.Entry, now: number)
	motionOf(entry).quietUntil = now + 0.4
end

function Flight.launched(entry: Roster.Entry, color: Color3, now: number)
	motionOf(entry).quietUntil = now + 0.6
	Flight.ribbon(entry, color, now)
end

-- The ribbon alone, for as long as the speed lasts
function Flight.ribbon(entry: Roster.Entry, color: Color3, now: number)
	local motion = motionOf(entry)
	motion.launchedUntil = now + 1.3
	local trail = motion.trail
	if not trail then
		local high, low = Instance.new("Attachment"), Instance.new("Attachment")
		high.Name, low.Name = "FlightHigh", "FlightLow"
		high.Position, low.Position = Vector3.new(0, 1.1, 0), Vector3.new(0, -1.1, 0)
		high.Parent, low.Parent = entry.root, entry.root
		trail = Instance.new("Trail")
		trail.Name = "FlightTrail"
		trail.Attachment0, trail.Attachment1 = high, low
		trail.FaceCamera = true
		trail.Lifetime = 0.32
		trail.LightEmission = 0.8
		trail.LightInfluence = 0
		trail.Transparency = NumberSequence.new(0.35, 1)
		trail.WidthScale = NumberSequence.new(1, 0.1)
		trail.Enabled = false
		trail.Parent = entry.root
		motion.trail = trail
	end
	(trail :: Trail).Color = ColorSequence.new(Color3.new(1, 1, 1), color)
end

-- One frame of one fighter
function Flight.step(entry: Roster.Entry, now: number)
	local motion = motionOf(entry)
	local velocity = entry.root.AssemblyLinearVelocity
	local rise, before = velocity.Y, motion.rise
	motion.rise = rise
	if entry.humanoid.Health > 0 then
		if before < -14 and rise > before * 0.3 then
			-- it was falling and suddenly is not
			local feet = entry.root.Position - FEET
			Flight.happened(if before < -HARD then "HardLand" else "Land", entry, feet)
			if before < -HARD then
				Pieces.burst("DustHeavy", feet)
			elseif before < -30 then
				Pieces.burst("Dust", feet)
			end
		elseif before < 6 and rise > 24 and now > motion.quietUntil then
			Flight.happened("Jump", entry, entry.root.Position - FEET)
		end
	end
	local flying = now < motion.launchedUntil and velocity.Magnitude > SLOW
	if flying ~= motion.trailOn and motion.trail then
		motion.trailOn = flying
		motion.trail.Enabled = flying
	end
end

return Flight
