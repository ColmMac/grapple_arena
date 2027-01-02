--!strict
-- The weapons at leisure: turn them round, read what they do, see how far mastery has come. The one clicked last is theirs.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Router = require(script.Parent.Router)
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Theme = require(script.Parent.SoftTheme)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Color = Theme.Color

local Collection = {}

local planned: { weapon: string, match: number }? = nil -- chosen in the middle of a match, not in the hands yet

-- The match is over, or left, before it arrived: then it is what they carry to the next
function Collection.settle(match: any)
	local plan = planned
	local running = match and match.inMatch and table.find({ "Countdown", "Active", "Ending" }, match.phase)
	if plan and not (running and match.matchId == plan.match) then
		planned = nil
		State.set("Weapon", plan.weapon)
	end
end

-- change: in the middle of a match. Nothing is taken before the button is pressed, and the server says when it arrives.
local function page(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid, change: boolean): GuiObject?
	local compact = canvas.compact
	local own = State.get("Weapon")
	if planned and planned.weapon == own then
		planned = nil
	end
	local chosen: string = if change and planned then planned.weapon elseif Parts.weapon(own) then own else WeaponConfig.Order[1]
	local body, _, right = Parts.page(frame, canvas, if change then "Change weapon" else "Weapons")
	if not change then
		Parts.currency(right, if compact then 17 else 24, maid)
	end
	-- the button to take it: under the picture on a phone, else under the words
	local takeHeight = if not change then 0 elseif compact then math.max(canvas.target, 46) else 60
	local takeRoom = if change then takeHeight + (if compact then 8 else 16) else 0
	local stripWidth = math.min(150, canvas.width * 0.22)
	local infoWidth = if compact then math.min(330, canvas.width * 0.42) else 360
	local gap = if compact then 12 else 50
	local stripHeight = 104 -- on a large screen the weapons stand side by side under the picture
	local hint = if compact then 0 else 30

	local preview = WeaponPreview.new(body, {
		Position = UDim2.fromOffset(if compact then stripWidth + gap else 0, 0),
		Size = if compact
			then UDim2.new(1, -stripWidth - infoWidth - 2 * gap, 1, -takeRoom)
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
		Size = UDim2.new(0, infoWidth, 1, if compact then 0 else -takeRoom),
	})
	local take: Kit.Button? = nil
	local function showTake()
		if take then
			local there = chosen == own and not planned
			local coming = planned ~= nil and planned.weapon == chosen
			take.setText(if there then "In your hands" elseif coming then "On its way" elseif chosen == own then "Keep it" else "Take it")
			take.setEnabled(not there and not coming)
		end
	end
	if change then
		take = Kit.button(body, {
			text = "Take it",
			style = "Primary",
			title = true,
			textSize = if compact then 19 else 28,
			sound = "UIConfirm",
			onActivate = function()
				local now = State.get("Match")
				planned = if chosen == own or not now then nil else { weapon = chosen, match = now.matchId }
				Net.send("SelectWeapon", chosen, true)
				Router.closePages()
			end,
			props = {
				Name = "Take",
				AnchorPoint = Vector2.new(if compact then 0 else 1, 1),
				Position = if compact then UDim2.new(0, stripWidth + gap, 1, 0) else UDim2.fromScale(1, 1),
				Size = if compact
					then UDim2.new(1, -stripWidth - infoWidth - 2 * gap, 0, takeHeight)
					else UDim2.fromOffset(infoWidth, takeHeight),
			},
		})
		showTake()
	end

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
			chosen = weapon
			if change then
				showTake()
				return
			end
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

function Collection.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	return page(frame, canvas, maid, false)
end

function Collection.buildChange(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	return page(frame, canvas, maid, true)
end

return Collection
