--!strict
-- The weapons at leisure: turn them round, read what they do, see how far mastery has come. The one clicked last is theirs.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Collection = {}

function Collection.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local own = State.get("Weapon")
	local chosen: string = if Parts.weapon(own) then own else WeaponConfig.Order[1]
	local body, _, right = Parts.page(frame, canvas, "Weapons", "Drag to turn a weapon round")
	Parts.currency(right, if compact then 15 else 22, maid)
	local stripWidth = math.min(150, canvas.width * 0.22)
	local infoWidth = if compact then math.min(330, canvas.width * 0.42) else 420
	local gap = if compact then 10 else 22
	local stripHeight = 104 -- on a large screen the weapons stand side by side under the picture

	local preview = WeaponPreview.new(body, {
		Position = UDim2.fromOffset(if compact then stripWidth + gap else 0, 0),
		Size = if compact
			then UDim2.new(1, -stripWidth - infoWidth - 2 * gap, 1, 0)
			else UDim2.new(1, -infoWidth - gap, 1, -stripHeight - gap),
	}, { drag = true, icon = if compact then 110 else 240, pedestal = if compact then 22 else 54 })
	local panel = Kit.panel(body, {
		Name = "Card",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, infoWidth, 1, 0),
	}, { well = true })
	Kit.pad(panel, if compact then 9 else 20, if compact then 5 else 14, if compact then 4 else 10, if compact then 5 else 14)

	local function show(weapon: string)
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
	end, function(weapon)
		show(weapon)
		-- theirs from now on: the avatar on the home screen takes it, and so does the next match
		State.set("Weapon", weapon)
		Net.send("SelectWeapon", weapon, false)
	end, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = if compact then UDim2.new(0, stripWidth, 1, 0) else UDim2.new(1, -infoWidth - gap, 0, stripHeight),
	}, not compact)
	show(chosen)
	return buttons[chosen]
end

return Collection
