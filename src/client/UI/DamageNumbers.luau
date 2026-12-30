--!strict
--[[
	Numbers that jump off a hit, and short words over other people's parries. Shown for hits you deal and hits you take; what
	strangers do to each other stays quiet. A fixed set of BillboardGuis is used over and over.
]]
local Players = game:GetService("Players")

local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Own = require(script.Parent.Own)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Color = Theme.Color
local COUNT = 24
local LIFE = 0.75

local DamageNumbers = {}

type Slot = { gui: BillboardGui, spot: Attachment, label: TextLabel, stroke: UIStroke, scale: UIScale, busy: number }

local slots: { Slot } = {}
local active = false
local turn = 0

local function makeSlot(folder: Instance): Slot
	local spot = Instance.new("Attachment")
	spot.Name = "DamageNumber"
	spot.Parent = workspace.Terrain
	local gui = Instance.new("BillboardGui")
	gui.Name = "DamageNumber"
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Adornee = spot
	gui.Enabled = false
	local label = Kit.heading(gui, "", 20, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local slot = {
		gui = gui,
		spot = spot,
		label = label,
		stroke = Kit.outline(label, 2, 0),
		scale = Kit.new("UIScale", {}, label),
		busy = 0,
	}
	gui.Parent = folder
	return slot
end

local function show(position: Vector3, text: string, size: number, color: Color3)
	if #slots == 0 then
		local folder = Players.LocalPlayer:WaitForChild("PlayerGui")
		for _ = 1, COUNT do
			table.insert(slots, makeSlot(folder))
		end
	end
	turn = turn % COUNT + 1 -- the oldest one is always next
	local slot = slots[turn]
	local id = slot.busy + 1
	slot.busy = id
	local scale = Root.canvas().scale
	size *= scale
	slot.spot.WorldPosition = position
	slot.gui.Size = UDim2.fromOffset(math.ceil(size * math.max(3, #text * 0.7)), math.ceil(size * 1.6))
	slot.label.Text = text
	slot.label.TextSize = size
	slot.label.TextColor3 = color
	slot.label.TextTransparency = 0
	slot.stroke.Transparency = 0
	slot.stroke.Thickness = math.max(1.5, size * 0.07)
	-- they jump to the left and right of the fighter in turns: above is where the name is
	-- counted in pixels, not studs, because the name does not shrink with distance either
	local width, height = slot.gui.Size.X.Offset, slot.gui.Size.Y.Offset
	local side = (if turn % 2 == 0 then -1 else 1) * (0.2 + (36 + (turn % 3) * 9) * scale / width)
	local rise = 34 * scale / height
	local calm = Theme.calm()
	slot.gui.SizeOffset = Vector2.new(side, 0)
	slot.gui.Enabled = true
	slot.scale.Scale = if calm then 1 else 1.5
	if not calm then
		Kit.tween(slot.scale, 0.18, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	Kit.tween(slot.gui, LIFE, { SizeOffset = Vector2.new(side, if calm then rise * 0.4 else rise) })
	task.delay(LIFE * 0.55, function()
		if slot.busy == id then
			Kit.tween(slot.label, LIFE * 0.45, { TextTransparency = 1 })
			Kit.tween(slot.stroke, LIFE * 0.45, { Transparency = 1 })
		end
	end)
	task.delay(LIFE, function()
		if slot.busy == id then
			slot.gui.Enabled = false
		end
	end)
end

-- Bigger and hotter with more damage
local function look(damage: number): (number, Color3)
	local k = math.clamp((damage - 8) / 32, 0, 1)
	local color = if k < 0.5 then Color.Cream:Lerp(Color.Gold, k * 2) else Color.Gold:Lerp(Color3.fromRGB(255, 104, 58), k * 2 - 1)
	return 20 + 20 * k, color
end

local function near(position: Vector3): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and (camera.CFrame.Position - position).Magnitude < 90
end

local function onFx(fx: any)
	if not active then
		return
	end
	local compact = Root.canvas().compact
	local k = if compact then 0.8 else 1
	if fx.k == "Hit" then
		if State.setting("DamageNumbers") == false then
			return
		end
		if fx.damage <= 0 then
			return -- pulled in by a hook
		end
		local amount = math.max(1, math.floor(fx.damage + 0.5))
		if fx.to == Own.id then
			if not fx.blocked then
				show(fx.pos, `-{amount}`, 21 * k, Color.Bad)
			end
		elseif fx.from == Own.id then
			local size, color = look(fx.damage)
			if fx.blocked then
				show(fx.pos, `BLOCK {amount}`, 17 * k, Color.Guard)
			else
				show(
					fx.pos,
					tostring(amount),
					size * k * (if fx.attack ~= "Light" and fx.attack ~= "Heavy" then 1.2 else 1) * (1 + 0.3 * (fx.rush or 0)),
					color
				)
			end
		end
	elseif fx.k == "Parry" and fx.by ~= Own.id and fx.against ~= Own.id and near(fx.pos) then
		show(fx.pos, "PARRY", 19 * k, Color.Info)
	elseif fx.k == "GuardBreak" and fx.id ~= Own.id and near(fx.pos) then
		show(fx.pos, "GUARD BREAK", 22 * k, Color.Gold)
	end
end

function DamageNumbers.setActive(on: boolean)
	active = on
	if not on then
		for _, slot in slots do
			slot.busy += 1
			slot.gui.Enabled = false
		end
	end
end

function DamageNumbers.init()
	State.CombatFx:Connect(onFx)
end

return DamageNumbers
