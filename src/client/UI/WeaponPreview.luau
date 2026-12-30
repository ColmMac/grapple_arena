--!strict
--[[
	A weapon turning slowly in a frame, to be dragged round by mouse, finger or stick. The camera moves instead of the weapon:
	a property or two a frame, however many parts the model has. Without a model (none made yet) a drawn icon stands in.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WeaponConfig = require(Shared.WeaponConfig)
local WeaponModels = require(Shared.WeaponModels)
local CosmeticShow = require(script.Parent.CosmeticShow)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Theme = require(script.Parent.Theme)

local FIELD_OF_VIEW = 24 -- narrow, so that long weapons are not distorted
local TURN = math.rad(32) -- a second
local RAYS = 7

local WeaponPreview = {}

-- What to show besides or instead of the plain weapon
export type Show = { kind: string, colors: { Color3 }, style: string? }
export type Preview = {
	root: Frame,
	set: (weapon: string, skin: string?, show: Show?) -> (),
	focus: (on: boolean) -> (), -- does the right stick of a gamepad turn this one?
}
type Live = {
	yaw: number,
	pitch: number,
	speed: number,
	rest: number, -- when it starts turning by itself again
	viewport: ViewportFrame,
	rays: Frame,
	camera: Camera,
	centre: Vector3,
	model: Model?,
	lean: number, -- weapons are shown slanted: it fills the frame better
	length: number, -- of the weapon, and how far it reaches sideways
	across: number,
	focused: boolean,
	within: ScrollingFrame?, -- a small one on a card in this list
	pending: (() -> ())?, -- builds the model, when it is seen for the first time
	waited: number, -- time that is still to be shown
	play: CosmeticShow.Play?,
	time: number,
	upright: boolean,
}

local live: { [Live]: boolean } = {}
local loop: RBXScriptConnection? = nil
local sticks: RBXScriptConnection? = nil
local stick = 0 -- the right stick, left to right

local function aim(entry: Live)
	local size = entry.viewport.AbsoluteSize
	local aspect = if size.Y > 1 then size.X / size.Y else 1
	-- the wider the frame, the flatter the weapon lies in it
	entry.lean = if entry.upright then 0 else -math.clamp(math.atan(aspect) - 0.12, math.rad(24), math.rad(66))
	local s, c = math.sin(-entry.lean), math.cos(entry.lean)
	local height, width = entry.length * c + entry.across * s, entry.length * s + entry.across * c
	local distance = Layout.cameraDistance(height * 1.06, width * 1.06, FIELD_OF_VIEW, aspect) + entry.across / 2
	local turn = CFrame.new(entry.centre) * CFrame.Angles(0, entry.yaw, 0) * CFrame.Angles(entry.pitch, 0, 0)
	entry.camera.CFrame = turn * CFrame.new(0, 0, distance) * CFrame.Angles(0, 0, entry.lean)
	-- the light turns with the camera, from the upper left, or the back of the weapon would be black
	entry.viewport.LightDirection = turn:VectorToWorldSpace(Vector3.new(0.6, -0.7, -0.8))
end

local function inSight(entry: Live): boolean
	local list = entry.within
	if not list then
		return true
	end
	local top, height = entry.viewport.AbsolutePosition.Y, entry.viewport.AbsoluteSize.Y
	return height > 1 and top + height > list.AbsolutePosition.Y and top < list.AbsolutePosition.Y + list.AbsoluteWindowSize.Y
end

local frames = 0
local function step(real: number)
	local now = os.clock()
	local calm = Theme.calm()
	frames += 1
	local place = 0
	for entry in live do
		place += 1
		local dt = real
		if entry.within then -- there are many of these: every second frame will do, and only for those in sight
			entry.waited += real
			if (frames + place) % 2 == 0 or not inSight(entry) then
				continue
			end
			dt = math.min(entry.waited, 0.1)
			entry.waited = 0
			local build = entry.pending
			if build then
				entry.pending = nil
				build()
			end
		end
		if entry.play and entry.viewport.Visible then
			entry.time += dt
			entry.play(entry.time)
		end
		if (entry.model or entry.play) and entry.viewport.Visible then
			if entry.focused and math.abs(stick) > 0.2 then
				entry.rest = now + 1.6
				entry.speed = stick * 3.5
			end
			if now > entry.rest then
				entry.speed += (TURN - entry.speed) * math.min(1, dt * 3)
				entry.pitch *= 1 - math.min(1, dt * 2)
			elseif math.abs(stick) <= 0.2 then
				entry.speed *= 1 - math.min(1, dt * 4)
			end
			entry.yaw += entry.speed * dt
			aim(entry)
		end
		if not calm and not entry.within then
			entry.rays.Rotation = now * 9 % 360
		end
	end
end

local function start(entry: Live)
	live[entry] = true
	if not loop then
		loop = RunService.RenderStepped:Connect(step)
		sticks = UserInputService.InputChanged:Connect(function(input: InputObject)
			if input.KeyCode == Enum.KeyCode.Thumbstick2 then
				stick = input.Position.X
			end
		end)
	end
end
local function stop(entry: Live)
	live[entry] = nil
	if next(live) == nil and loop then
		loop:Disconnect()
		loop = nil
		if sticks then
			sticks:Disconnect()
			sticks = nil
		end
		stick = 0
	end
end

-- The second dagger is built on the same spot as the first: spread them and let them lean apart
local function arrange(model: Model)
	local offhand = model:FindFirstChild("Offhand")
	if offhand and offhand:IsA("Model") and model.PrimaryPart then
		model:PivotTo(CFrame.new(0.75, 0, 0) * CFrame.Angles(0, 0, math.rad(-20)))
		offhand:PivotTo(CFrame.new(-0.75, 0, 0) * CFrame.Angles(0, 0, math.rad(20)))
	end
end

-- pedestal: a stand this high under the weapon. within: this is a small one on a card in that list, without the rays
function WeaponPreview.new(
	parent: Instance?,
	props: { [string]: any }?,
	options: { drag: boolean?, icon: number?, pedestal: number?, within: ScrollingFrame? }?
): Preview
	local want = options or {} :: any
	local root = Kit.frame(parent, { Name = "Preview", Size = UDim2.fromScale(1, 1) })
	Kit.set(root, props)
	-- rays and a soft light behind the weapon, in its colour
	local stand = Kit.frame(root, {
		Name = "Back",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.96, 0.96),
	})
	Kit.new("UIAspectRatioConstraint", { AspectRatio = 1 }, stand)
	local rays = Kit.frame(stand, { Name = "Rays", Size = UDim2.fromScale(1, 1) })
	local lit: { Frame } = {}
	for i = 1, if want.within then 0 else RAYS do
		local ray = Kit.frame(rays, {
			BackgroundTransparency = 0.45,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, if i % 2 == 0 then 0.05 else 0.09),
			Rotation = i * 180 / RAYS,
		})
		Kit.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.35, 0.35),
				NumberSequenceKeypoint.new(0.65, 0.35),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, ray)
		table.insert(lit, ray)
	end
	if not want.within then
		local glow = Kit.glow(stand, 0, Theme.Color.White, 0.16, { Size = UDim2.fromScale(0.72, 0.72) })
		for _, circle in glow:GetChildren() do
			table.insert(lit, circle :: Frame)
		end
	end
	if want.pedestal then
		-- two steps of white stone under it
		for i = 1, 2 do
			local slab = Kit.frame(root, {
				Name = "Pedestal",
				BackgroundColor3 = Theme.Color.White,
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, if i == 1 then -3 else -3 - want.pedestal * 0.45),
				Size = UDim2.new(if i == 1 then 0.78 else 0.6, 0, 0, want.pedestal * 0.62),
			})
			Kit.round(slab)
			Kit.gradient(slab, Color3.fromRGB(236, 242, 255), Color3.fromRGB(118, 134, 172))
			Kit.stroke(slab)
		end
	end

	local viewport = Kit.new("ViewportFrame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, -(want.pedestal or 0) * 0.7),
		Ambient = Color3.fromRGB(168, 172, 190),
		LightColor = Color3.fromRGB(255, 248, 236),
		ZIndex = 2,
	}, root) :: ViewportFrame
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	local entry: Live = {
		yaw = math.rad(-35),
		pitch = 0,
		speed = TURN,
		rest = 0,
		viewport = viewport,
		rays = rays,
		camera = camera,
		centre = Vector3.zero,
		model = nil,
		lean = 0,
		length = 6,
		across = 2,
		focused = want.drag == true,
		within = want.within,
		pending = nil,
		waited = 0,
		play = nil,
		time = 0,
		upright = false,
	}
	local drawn: Frame? = nil
	local pieces: Folder? = nil -- what is shown besides the weapon

	local function make(weapon: string, skin: string?, show: Show?)
		entry.play = nil
		if pieces then
			pieces:Destroy()
			pieces = nil
		end
		if entry.model then
			entry.model:Destroy()
			entry.model = nil
		end
		if drawn then
			drawn:Destroy()
			drawn = nil
		end
		local def = (WeaponConfig.Weapons :: any)[weapon]
		local color = if show
				and show.colors[1]
				and show.kind ~= "Inspect"
			then show.colors[1]
			elseif def then def.color
			else Theme.Color.Gold
		for _, part in lit do
			part.BackgroundColor3 = color:Lerp(Theme.Color.White, 0.25)
		end
		local folder = Instance.new("Folder")
		folder.Parent = viewport
		pieces = folder
		entry.upright = show ~= nil and show.kind == "ElimEffect"
		if show and entry.upright then
			entry.centre, entry.length, entry.across = Vector3.zero, 5.6, 5.2
			entry.play = CosmeticShow.burst(folder, show.style, show.colors, Theme.calm())
			aim(entry)
			return
		end
		local ok, model = pcall(WeaponModels.create, weapon :: any, skin)
		if ok and typeof(model) == "Instance" and model:IsA("Model") then
			arrange(model)
			local middle, size = model:GetBoundingBox()
			entry.model = model
			entry.centre = middle.Position
			entry.length, entry.across = size.Y, math.max(size.X, size.Z)
			model.Parent = viewport
			if show and show.kind == "Trail" then
				entry.play = CosmeticShow.trail(folder, show.colors, middle.Position, size.Y)
				entry.across = math.max(entry.across, size.Y * 0.5)
			elseif show and show.kind == "Inspect" then
				entry.play = CosmeticShow.inspect(model, show.style, middle.Position, size.Y, Theme.calm())
				entry.across = math.max(entry.across, size.Y * 0.6)
			end
			aim(entry)
		else
			local place = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 2 }
			drawn = Icons.make(root, weapon, want.icon or 110, color, place)
		end
	end

	local function set(weapon: string, skin: string?, show: Show?)
		if want.within then
			entry.pending = function()
				make(weapon, skin, show)
			end
		else
			make(weapon, skin, show)
		end
	end

	if want.drag then
		viewport.Active = true
		Kit.drag(viewport, {
			moved = function(_, delta)
				entry.rest = os.clock() + 1.6
				entry.speed = 0
				entry.yaw -= delta.X * 0.012
				entry.pitch = math.clamp(entry.pitch - delta.Y * 0.008, -1.1, 1.1)
			end,
		})
	end
	start(entry)
	root.Destroying:Connect(function()
		stop(entry)
	end)
	return {
		root = root,
		set = set,
		focus = function(on: boolean)
			entry.focused = on
		end,
	}
end

return WeaponPreview
