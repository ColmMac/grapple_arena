--!strict
--[[
	Choosing a weapon before the match (or on joining one that is already running). Four cards side by side; on a phone a
	strip of the four and one large card. Every choice is sent at once, unconfirmed, so that when the clock runs out the
	server already knows it.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)
local WeaponConfig = require(Shared.WeaponConfig)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)
local Theme = require(script.Parent.Theme)
local WeaponPreview = require(script.Parent.WeaponPreview)

local Color = Theme.Color

local WeaponSelect = {}
WeaponSelect.Confirmed = Signal.new() -- (weapon)

local chosen: string? = nil
local confirmed = false
local openFor = -1 -- the match this choice is for

local function send()
	Net.send("SelectWeapon", chosen, confirmed)
end

local function skinOf(weapon: string): string?
	local profile = State.get("Profile")
	return if profile and profile.equipped then profile.equipped["Skin:" .. weapon] else nil
end

local function wideCard(
	parent: Instance,
	weapon: string,
	x: number,
	width: number,
	height: number,
	onActivate: () -> ()
): (TextButton, (on: boolean) -> ())
	local def = Parts.weapon(weapon) :: any
	local card, edge = Kit.card(parent, {
		Name = weapon,
		Position = UDim2.fromOffset(x, 10),
		Size = UDim2.fromOffset(width, height - 10),
	}, { radius = 22, color = def.color, onActivate = onActivate })
	-- a wash of the weapon's colour from below the preview
	local facts = 338 -- height of everything under the preview
	local top = height - 10 - facts
	local wash = Kit.frame(card, { BackgroundColor3 = def.color, Size = UDim2.new(1, 0, 0, top), BackgroundTransparency = 0.72 })
	Kit.blade(wash, 22)
	Kit.fade(wash, 1, 0.35, 90)
	local preview = WeaponPreview.new(
		card,
		{ Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, top - 8) },
		{ drag = true, icon = 120 }
	)
	preview.set(weapon, skinOf(weapon))

	local body = Kit.frame(card, { Name = "Facts", Position = UDim2.fromOffset(20, top), Size = UDim2.new(1, -40, 0, facts - 14) })
	Kit.heading(body, def.name:upper(), 32, { Size = UDim2.new(1, 0, 0, 38), Position = UDim2.fromOffset(0, 6) })
	Kit.chip(body, def.role, 15, def.color, { Position = UDim2.fromOffset(0, 48) })
	Kit.pips(
		body,
		3,
		def.difficulty,
		9,
		def.color,
		{ Name = "Difficulty", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 53) }
	)
	Kit.text(body, def.description, 16, {
		Position = UDim2.fromOffset(0, 78),
		Size = UDim2.new(1, 0, 0, 56),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	Parts.stats(body, def, 15, 21, { Position = UDim2.fromOffset(0, 137) })
	Parts.special(body, def, 14, 3, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1) })

	return card,
		function(on: boolean)
			edge.Color = if on then def.color else Color.Line
			edge.Thickness = if on then 3.5 else 1.5
			edge.Transparency = if on then 0 else 0.35
			card.BackgroundTransparency = if on then 0 else 0.18
			preview.focus(on)
			Kit.tween(card, Theme.Time.Quick, { Position = UDim2.fromOffset(x, if on then 0 else 10) })
		end
end

function WeaponSelect.build(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): GuiObject?
	local compact = canvas.compact
	local match = State.get("Match")
	local matchId = if match then match.matchId else -1
	if openFor ~= matchId then
		openFor = matchId
		confirmed = false
	end
	if not chosen then
		local last = State.get("Weapon")
		chosen = if Parts.weapon(last) then last else WeaponConfig.Order[1]
	end
	send()

	-- header: what to do, and how long there is for it
	local margin = if compact then 12 else 48
	local gap = 18
	local width = math.floor(math.min((canvas.width - 2 * margin - 3 * gap) / 4, 340))
	local across = width * 4 + gap * 3
	-- On a phone the title stands beside Roblox's buttons, elsewhere below them, in line with the first card
	local left = if compact then math.max(margin, canvas.barLeft + 10) else (canvas.width - across) / 2
	local titleTop = if compact then 10 else math.max(canvas.barHeight + 2, 22)
	local title = Kit.heading(frame, "CHOOSE YOUR WEAPON", if compact then 24 else 40, {
		Name = "Title",
		Position = UDim2.fromOffset(left, titleTop),
		Size = UDim2.new(1, -left - 150, 0, if compact then 34 else 50),
	})
	local clock = Kit.heading(frame, "", if compact then 30 else 48, {
		Name = "Clock",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, if compact then -margin else -left, 0, titleTop - (if compact then 2 else 3)),
		Size = UDim2.fromOffset(130, if compact then 38 else 56),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color.Gold,
	})

	local confirm: Kit.Button
	local mark: (string) -> ()
	local showInfo: (string) -> ()
	local first: GuiObject? = nil

	local function refresh()
		title.Text = if confirmed then "WAITING FOR THE OTHERS" else "CHOOSE YOUR WEAPON"
		confirm.setText(if confirmed then "READY" else "CONFIRM")
		confirm.setIcon(if confirmed then "Check" else chosen :: string)
		confirm.setStyle(if confirmed then "Secondary" else "Primary")
	end
	local function choose(weapon: string)
		if weapon == chosen and not confirmed then
			mark(weapon)
			return
		end
		chosen = weapon
		confirmed = false
		mark(weapon)
		showInfo(weapon)
		refresh()
		send()
	end
	local function toggle()
		confirmed = not confirmed
		refresh()
		send()
		if confirmed then
			WeaponSelect.Confirmed:Fire(chosen)
		end
	end

	if compact then
		local top = math.max(canvas.barHeight + 2, 52)
		local height = canvas.height - top - 10
		local stripWidth = math.min(150, canvas.width * 0.2)
		local infoWidth = math.min(330, canvas.width * 0.42)
		local middle = canvas.width - 2 * margin - stripWidth - infoWidth - 20
		local buttonHeight = math.max(canvas.target, 46)
		local buttons
		buttons, mark = Parts.weaponStrip(frame, true, chosen :: string, nil, choose, {
			Position = UDim2.fromOffset(margin, top),
			Size = UDim2.fromOffset(stripWidth, height),
		})
		first = buttons[chosen :: string]
		local preview = WeaponPreview.new(frame, {
			Position = UDim2.fromOffset(margin + stripWidth + 10, top),
			Size = UDim2.fromOffset(middle, height - buttonHeight - 8),
		}, { drag = true, icon = 104 })
		confirm = Kit.button(frame, {
			text = "CONFIRM",
			style = "Primary",
			textSize = 20,
			sound = "UIConfirm",
			onActivate = toggle,
			props = {
				Name = "Confirm",
				Position = UDim2.fromOffset(margin + stripWidth + 10, top + height - buttonHeight),
				Size = UDim2.fromOffset(middle, buttonHeight),
			},
		})
		local panel = Kit.panel(frame, {
			Name = "Card",
			Position = UDim2.fromOffset(canvas.width - margin - infoWidth, top),
			Size = UDim2.fromOffset(infoWidth, height),
		})
		Kit.pad(panel, 9, 7, 4, 5)
		showInfo = function(weapon)
			local old = panel:FindFirstChild("Info")
			if old then
				old:Destroy()
			end
			preview.set(weapon, skinOf(weapon))
			Parts.weaponInfo(panel, weapon, true, false)
		end
		showInfo(chosen :: string)
	else
		local top = math.max(titleTop + 50, 84)
		local height = math.min(canvas.height - top - 106, 640)
		top += (canvas.height - top - 106 - height) / 2
		local row = Kit.frame(frame, {
			Name = "Cards",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, top),
			Size = UDim2.fromOffset(across, height),
		})
		local marks: { [string]: (boolean) -> () } = {}
		for i, id in WeaponConfig.Order do
			local card
			card, marks[id] = wideCard(row, id, (i - 1) * (width + gap), width, height, function()
				choose(id)
			end)
			if id == chosen then
				first = card
			end
		end
		mark = function(weapon)
			for id, show in marks do
				show(id == weapon)
			end
		end
		showInfo = function() end
		confirm = Kit.button(frame, {
			text = "CONFIRM",
			style = "Primary",
			textSize = 32,
			radius = 18,
			sound = "UIConfirm",
			onActivate = toggle,
			props = {
				Name = "Confirm",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -22),
				Size = UDim2.fromOffset(420, 66),
			},
		})
		mark(chosen :: string)
	end
	refresh()

	local lastWhole = -1
	local function tick()
		local info = State.get("Match")
		local endsAt = if info and info.phase == "WeaponSelect" then info.endsAt else nil
		if not endsAt then
			clock.Text = ""
			return
		end
		local remaining = math.max(0, endsAt - workspace:GetServerTimeNow())
		local whole = math.ceil(remaining)
		clock.Text = Format.clock(remaining)
		if whole ~= lastWhole then
			local hurry = whole <= 5
			clock.TextColor3 = if hurry then Color.Bad else Color.Gold
			if hurry and whole > 0 and lastWhole ~= -1 then
				Kit.sound("CountdownTick")
			end
			lastWhole = whole
		end
	end
	tick()
	maid:give(task.spawn(function()
		while true do
			task.wait(0.1)
			tick()
		end
	end))
	return first
end

return WeaponSelect
