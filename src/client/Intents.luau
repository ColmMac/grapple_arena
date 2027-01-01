--!strict
--[[
	What the player wants to do, whatever device they use. InputController and TouchController fire these;
	CombatController and MovementController act on them. Angles are swing directions: 0 = right, pi/2 = up.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage:WaitForChild("Shared").Util.Signal)

return {
	Light = Signal.new(), -- (angle)
	HeavyDown = Signal.new(), -- (angle)
	HeavyUp = Signal.new(), -- (angle)
	Special = Signal.new(), -- (angle)
	Block = Signal.new(), -- (down: boolean)
	Dash = Signal.new(), -- (direction in the world: Vector3, flat, or zero for "forward")
	Grapple = Signal.new(), -- (down: boolean): throw the hook, let go of the rope
	Slide = Signal.new(), -- (down: boolean)
	Jump = Signal.new(), -- ()
	Inspect = Signal.new(), -- ()
	WatchNext = Signal.new(), -- (): out of a round, and now somebody else please
	Scoreboard = Signal.new(), -- (show: boolean)
	Aiming = Signal.new(), -- (angle, holding: boolean) while a direction is being chosen, for the on-screen indicator
}
