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
	local card, choose = Kit.card(parent, {
		Name = weapon,
		Position = UDim2.fromOffset(x, 12),
		Size = UDim2.fromOffset(width, height - 12),
	}, { radius = 12, color = def.color, onActivate = onActivate })
	-- the weapon in its colour on top, everything about it on navy below
	local facts = 338 -- height of everything under the preview
	local top = height - 12 - facts
	local preview = WeaponPreview.new(
		card,
		{ Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, top - 14) },
		{ drag = true, icon = 120 }
	)
	preview.set(weapon, skinOf(weapon))

	local sheet = Kit.panel(card, {
		Name = "Sheet",
		Position = UDim2.fromOffset(7, top),
		Size = UDim2.new(1, -14, 0, facts - 7),
	}, { radius = 8 })
	local body = Kit.frame(sheet, { Name = "Facts", Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, -12) })
	local name = def.name:upper()
	Kit.heading(body, name, Kit.fit(name, 27, width - 38, true), { Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 7) })
	Kit.chip(body, def.role, 13, def.color, { Position = UDim2.fromOffset(1, 46) })
	Kit.pips(
		body,
		3,
		def.difficulty,
		10,
		def.color,
		{ Name = "Difficulty", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 48) }
	)
	Kit.text(body, def.description, 14, {
		Position = UDim2.fromOffset(0, 74),
		Size = UDim2.new(1, 0, 0, 64),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	Parts.stats(body, def, 13, 20, { Position = UDim2.fromOffset(0, 138) })
	Parts.special(body, def, 12, 4, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1) })

	return card,
		function(on: boolean)
			choose(on)
			preview.focus(on)
			Kit.tween(card, Theme.Time.Normal, { Position = UDim2.fromOffset(x, if on then 0 else 12) }, Enum.EasingStyle.Back)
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
	local title = Kit.heading(frame, "CHOOSE YOUR WEAPON", if compact then 20 else 38, {
		Name = "Title",
		Position = UDim2.fromOffset(left, titleTop),
		Size = UDim2.new(1, -left - 150, 0, if compact then 34 else 50),
	})
	local clock = Kit.heading(frame, "", if compact then 28 else 46, {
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
		confirm.setStyle(if confirmed then "Cyan" else "Primary")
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
		Kit.pad(panel, 9, 5, 4, 5)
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
			radius = 12,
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
