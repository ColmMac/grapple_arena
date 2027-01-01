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
local Theme = require(script.Parent.SoftTheme)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Color = Theme.Color

local Collection = {}

function Collection.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local own = State.get("Weapon")
	local chosen: string = if Parts.weapon(own) then own else WeaponConfig.Order[1]
	local body, _, right = Parts.page(frame, canvas, "Weapons")
	Parts.currency(right, if compact then 17 else 24, maid)
	local stripWidth = math.min(150, canvas.width * 0.22)
	local infoWidth = if compact then math.min(330, canvas.width * 0.42) else 360
	local gap = if compact then 12 else 50
	local stripHeight = 104 -- on a large screen the weapons stand side by side under the picture
	local hint = if compact then 0 else 30

	local preview = WeaponPreview.new(body, {
		Position = UDim2.fromOffset(if compact then stripWidth + gap else 0, 0),
		Size = if compact
			then UDim2.new(1, -stripWidth - infoWidth - 2 * gap, 1, 0)
			else UDim2.new(1, -infoWidth - gap, 1, -stripHeight - hint),
	}, { drag = true, icon = if compact then 110 else 240 })
	if not compact then
		Kit.text(body, "Drag to turn", 18, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -stripHeight - 8),
			Size = UDim2.new(1, -infoWidth - gap, 0, 20),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Muted,
		})
	end
	local panel = Kit.frame(body, {
		Name = "Card",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, infoWidth, 1, 0),
	})

	local function show(weapon: string)
		local old = panel:FindFirstChild("Info")
		if old then
			old:Destroy()
		end
		preview.set(weapon, Parts.skinOf(weapon))
		Parts.weaponInfo(panel, weapon, compact, true)
	end
	local buttons = Parts.weaponStrip(
		body,
		compact,
		chosen,
		if compact
			then function(weapon)
				return `Mastery {(Parts.masteryOf(weapon))}`
			end
			else nil,
		function(weapon)
			show(weapon)
			-- theirs from now on: the avatar on the home screen takes it, and so does the next match
			State.set("Weapon", weapon)
			Net.send("SelectWeapon", weapon, false)
		end,
		{
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = if compact then UDim2.new(0, stripWidth, 1, 0) else UDim2.new(1, -infoWidth - gap, 0, stripHeight),
		},
		not compact
	)
	show(chosen)
	return buttons[chosen]
end

return Collection
