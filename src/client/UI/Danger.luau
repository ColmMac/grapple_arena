--!strict
--[[
	The edges of the screen turn red when the own fighter has little health left: the bar is small and nobody looks at it in a
	fight. It beats slowly, faster the less there is; with reduced effects it stands still.
]]
local RunService = game:GetService("RunService")

local Kit = require(script.Parent.Kit)
local Own = require(script.Parent.Own)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Danger = {}

local FROM = 0.35 -- share of the health at which it begins
local STRONG = 0.45 -- how red the very edge gets at most, 0 to 1
local WIDE = 0.12 -- of the screen, on each side

local stage: Frame
local edges: { Frame } = {}
local active = false
local loop: RBXScriptConnection? = nil

local function paint(amount: number)
	for _, edge in edges do
		edge.Visible = amount > 0
		edge.BackgroundTransparency = 1 - amount
	end
end

local function amount(): number
	local share = Own.health / Own.maxHealth
	if not active or not Own.alive or share <= 0 or share >= FROM then
		return 0
	end
	return 0.45 + 0.55 * (1 - share / FROM)
end

local function refresh()
	local level = amount()
	local beats = level > 0 and not Theme.calm()
	if beats and not loop then
		local phase = 0
		loop = RunService.Heartbeat:Connect(function(dt)
			local now = amount()
			phase += dt * (4 + 5 * now)
			paint(now * STRONG * (0.75 + 0.25 * math.sin(phase)))
		end)
	elseif loop and not beats then
		loop:Disconnect()
		loop = nil
	end
	if not beats then
		paint(level * STRONG * 0.75)
	end
end

function Danger.setActive(on: boolean)
	if on ~= active then
		active = on
		refresh()
	end
end

function Danger.init()
	stage = Root.layer("Danger", Theme.Order.Hud - 1, true)
	-- side, and the way its gradient runs from there to the middle
	for name, at in
		{
			Left = { anchor = Vector2.new(0, 0), size = UDim2.fromScale(WIDE, 1), turn = 0 },
			Right = { anchor = Vector2.new(1, 0), size = UDim2.fromScale(WIDE, 1), turn = 180 },
			Above = { anchor = Vector2.new(0, 0), size = UDim2.fromScale(1, WIDE), turn = 90 },
			Below = { anchor = Vector2.new(0, 1), size = UDim2.fromScale(1, WIDE), turn = 270 },
		}
	do
		local edge = Kit.frame(stage, {
			Name = name,
			BackgroundColor3 = Theme.Color.Bad,
			AnchorPoint = at.anchor,
			Position = UDim2.fromScale(at.anchor.X, at.anchor.Y),
			Size = at.size,
			Visible = false,
		})
		Kit.new("UIGradient", {
			Rotation = at.turn,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.4, 0.65),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, edge)
		table.insert(edges, edge)
	end
	Own.Changed:Connect(function(what)
		if what == "Health" or what == "Alive" then
			refresh()
		end
	end)
end

return Danger
