--!strict
--[[
	Name, title and a small health bar over every other fighter. They shrink out of the way: far fighters fade out, so the
	screen shows who matters now. Distances are looked at a few times a second, health the moment it changes.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local ModeConfig = require(Shared.ModeConfig)
local ProgressionConfig = require(Shared.ProgressionConfig)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Own = require(script.Parent.Own)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Color, Font = Theme.Color, Theme.Font
local FULL, GONE = 45, 105 -- studs: completely visible up to here, gone from here

local Nameplates = {}

type Plate = {
	gui: BillboardGui,
	root: BasePart,
	maid: Maid.Maid,
	shown: number, -- transparency it has now
	fade: (transparency: number) -> (),
}

local plates: { [Model]: Plate } = {}
local active = false
local loop: thread? = nil

local function remove(model: Model)
	local plate = plates[model]
	if plate then
		plates[model] = nil
		plate.maid:clean()
	end
end

local function add(model: Model)
	if plates[model] or model:GetAttribute("FighterId") == Own.id or model == Own.character then
		return
	end
	local root = model:WaitForChild("HumanoidRootPart", 5)
	local humanoid = model:WaitForChild("Humanoid", 5)
	if not active or plates[model] or not root or not humanoid or not root:IsA("BasePart") or not humanoid:IsA("Humanoid") then
		return
	end
	if model:GetAttribute("FighterId") == Own.id then -- the attribute can be written after the model appears
		return
	end
	local canvas = Root.canvas()
	local k = canvas.scale * (if canvas.compact then 0.82 else 1)
	local maid = Maid.new()
	-- Roblox's own name and health bar would sit in the same place
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local gui = Kit.new("BillboardGui", {
		Name = "Nameplate",
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		Size = UDim2.fromOffset(170 * k, 54 * k),
		StudsOffsetWorldSpace = Vector3.new(0, 4.3, 0),
		MaxDistance = GONE,
		Adornee = root,
	}, nil) :: BillboardGui
	maid:give(gui)
	local line = Kit.frame(gui, { Name = "Line", Position = UDim2.fromScale(0, 0.36), Size = UDim2.fromScale(1, 0.36) })
	Kit.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 4 * k),
	}, line)
	local badge: Frame? = nil
	local name = Kit.text(line, "", 14 * k, {
		FontFace = Font.Strong,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 2,
		TextColor3 = Color.Text,
	})
	local title = Kit.heading(gui, "", 12 * k, {
		Size = UDim2.fromScale(1, 0.34),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		TextColor3 = Color.Gold,
	})
	local strokes = { Kit.outline(name, 1.6 * k), Kit.outline(title, 1.5 * k) }
	local bar = Kit.bar(gui, Color.Bad, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.78),
		Size = UDim2.new(0, 88 * k, 0, 9 * k),
	}, { radius = 3 * k })
	local plate: Plate
	plate = {
		gui = gui,
		root = root,
		maid = maid,
		shown = -1,
		fade = function(transparency)
			if math.abs(transparency - plate.shown) < 0.04 then
				return
			end
			plate.shown = transparency
			gui.Enabled = transparency < 0.97
			name.TextTransparency = transparency
			title.TextTransparency = transparency
			if badge then
				badge.Visible = transparency < 0.5 -- too small to be read from there anyway
			end
			for _, stroke in strokes do
				stroke.Transparency = transparency
			end
			bar.fade(transparency)
		end,
	}
	plates[model] = plate

	local function showName()
		name.Text = Format.clip(tostring(model:GetAttribute("DisplayName") or model.Name), 18)
	end
	local function showTitle()
		local id = model:GetAttribute("Title")
		local item = if typeof(id) == "string" and id ~= "" then ProgressionConfig.Cosmetics[id] else nil
		title.Text = if item then item.name else ""
	end
	local function showBadge()
		if badge then
			badge:Destroy()
			badge = nil
		end
		local id = model:GetAttribute("Badge")
		local item = if typeof(id) == "string" then ProgressionConfig.Cosmetics[id] else nil
		if item and item.style then
			badge = Icons.make(line, item.style, 15 * k, if item.colors then item.colors[1] else Color.Gold, {
				Name = "Badge",
				LayoutOrder = 1,
				Visible = plate.shown < 0.5,
			})
		end
	end
	-- in a team mode the name, the bar and an outline have the colour of the team
	local outline: Highlight? = nil
	local function showTeam()
		local team = ModeConfig.Teams[model:GetAttribute("Team") or 0]
		name.TextColor3 = if team then team.color else Color.Text
		bar.setColor(if team then team.color else Color.Bad)
		if team and not outline then
			outline = Kit.new("Highlight", {
				Name = "TeamOutline",
				FillTransparency = 1,
				OutlineTransparency = 0.15,
				DepthMode = Enum.HighlightDepthMode.Occluded,
				Adornee = model,
			}, gui) :: Highlight
		end
		if outline then
			outline.Enabled = team ~= nil
			outline.OutlineColor = if team then team.color else Color.White
		end
	end
	local function showHealth()
		local share = humanoid.Health / math.max(humanoid.MaxHealth, 1)
		bar.set(share)
		gui.Enabled = share > 0 and plate.shown < 0.97
	end
	showName()
	showTitle()
	showBadge()
	showTeam()
	showHealth()
	maid:give(model:GetAttributeChangedSignal("Team"):Connect(showTeam))
	maid:give(model:GetAttributeChangedSignal("DisplayName"):Connect(showName))
	maid:give(model:GetAttributeChangedSignal("Title"):Connect(showTitle))
	maid:give(model:GetAttributeChangedSignal("Badge"):Connect(showBadge))
	maid:give(humanoid.HealthChanged:Connect(showHealth))
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function sweep()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local from = camera.CFrame.Position
	for _, plate in plates do
		local distance = (plate.root.Position - from).Magnitude
		plate.fade(math.clamp((distance - FULL) / (GONE - FULL), 0, 1))
	end
end

local function everybody(folder: Instance)
	for _, model in folder:GetChildren() do
		if model:IsA("Model") then
			task.spawn(add, model)
		end
	end
end

local function clear()
	for model in table.clone(plates) do
		remove(model)
	end
end

function Nameplates.setActive(on: boolean)
	if on == active then
		return
	end
	active = on
	if not on then
		if loop then
			task.cancel(loop)
			loop = nil
		end
		clear()
		return
	end
	local folder = workspace:FindFirstChild("Fighters")
	if folder then
		everybody(folder)
	end
	loop = task.spawn(function()
		while true do
			sweep()
			task.wait(0.15)
		end
	end)
end

function Nameplates.init()
	-- the folder is made by the server and may come later than this script
	task.spawn(function()
		local folder = workspace:WaitForChild("Fighters", 60)
		if not folder then
			return
		end
		folder.ChildAdded:Connect(function(model)
			if active and model:IsA("Model") then
				add(model)
			end
		end)
		folder.ChildRemoved:Connect(function(model)
			remove(model :: any)
		end)
		if active then
			everybody(folder)
		end
	end)
	Root.Changed:Connect(function()
		if active then
			clear()
			local folder = workspace:FindFirstChild("Fighters")
			if folder then
				everybody(folder)
			end
		end
	end)
end

return Nameplates
