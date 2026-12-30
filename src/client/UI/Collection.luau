--!strict
-- The weapons at leisure: turn them round, read what they do, see how far mastery has come.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Collection = {}

local chosen: string = WeaponConfig.Order[1]

function Collection.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local body, _, right = Parts.page(frame, canvas, "WEAPONS", "Drag to turn a weapon round")
	Parts.currency(right, if compact then 18 else 24, maid)
	local stripWidth = if compact then math.min(150, canvas.width * 0.22) else 290
	local infoWidth = if compact then math.min(330, canvas.width * 0.42) else 420
	local gap = if compact then 10 else 28

	local preview = WeaponPreview.new(body, {
		Position = UDim2.fromOffset(stripWidth + gap, 0),
		Size = UDim2.new(1, -stripWidth - infoWidth - 2 * gap, 1, 0),
	}, { drag = true, icon = if compact then 110 else 240 })
	local panel = Kit.panel(body, {
		Name = "Card",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, infoWidth, 1, 0),
	}, { radius = if compact then 14 else 22 })
	Kit.pad(panel, if compact then 9 else 24, if compact then 7 else 20, if compact then 4 else 12, if compact then 5 else 16)

	local function show(weapon: string)
		chosen = weapon
		local old = panel:FindFirstChild("Info")
		if old then
			old:Destroy()
		end
		local profile = State.get("Profile")
		preview.set(weapon, if profile and profile.equipped then profile.equipped["Skin:" .. weapon] else nil)
		Parts.weaponInfo(panel, weapon, compact, true)
	end
	local buttons = Parts.weaponStrip(body, compact, chosen, function(weapon)
		return `Mastery {(Parts.masteryOf(weapon))}`
	end, show, { Size = UDim2.new(0, stripWidth, 1, 0) })
	show(chosen)
	return buttons[chosen]
end

return Collection
