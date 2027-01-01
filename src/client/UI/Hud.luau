--!strict
--[[
	The display during a match: clock, place and score on top, a short table, health and guard, special, dash and grapple.
	Built when a match begins, gone when it ends. Everything reacts to changes; the one loop here only moves what is running
	(clock, cooldowns) and rests otherwise.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Maid = require(Shared.Util.Maid)
local ModeConfig = require(Shared.ModeConfig)
local Intents = require(script.Parent.Parent.Intents)
local State = require(script.Parent.Parent.State)
local Board = require(script.Parent.Board)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Own = require(script.Parent.Own)
local Parts = require(script.Parent.Parts)
local Root = require(script.Parent.Root)
local Scoreboard = require(script.Parent.Scoreboard)
local Theme = require(script.Parent.Theme)
local Tutorial = require(script.Parent.Tutorial)

local Color, Font = Theme.Color, Theme.Font

local Hud = {}

local stage: Frame
local current: { frame: Frame, maid: Maid.Maid }? = nil
local active = false
local openMenu: () -> () = function() end

local function at(rect: Layout.Rect): (UDim2, UDim2)
	return UDim2.fromOffset(rect.x, rect.y), UDim2.fromOffset(rect.w, rect.h)
end

-- Navy with a black outline, a little see-through: readable over bright sky and dark rock alike
local function plate(parent: Instance, name: string, rect: Layout.Rect): Frame
	local position, size = at(rect)
	return Kit.panel(parent, { Name = name, Position = position, Size = size, BackgroundTransparency = 0.1 }, { radius = 8 })
end

local MEDALS = { Color.Gold, Color3.fromRGB(214, 226, 240), Color3.fromRGB(240, 156, 92) }

local function healthColor(share: number): Color3
	return if share > 0.55 then Color.Good elseif share > 0.3 then Color.Gold else Color.Bad
end

-- Clock in the middle, place on the left, score on the right
local function buildTop(frame: Frame, zones: Layout.Hud, compact: boolean, maid: Maid.Maid): () -> ()
	local strip = plate(frame, "Top", zones.timer)
	Kit.rim(strip, 8, Theme.Paint.Navy.line, 1.5, 0.45)
	Kit.panel(strip, {
		Name = "Well",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.4, 0, 1, if compact then -8 else -14),
	}, { radius = 6, well = true })
	local clock = Kit.heading(strip, "", if compact then 20 else 34, {
		Name = "Clock",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0.4, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
	})
	local function side(x: number, name: string): (TextLabel, TextLabel)
		local value = Kit.heading(strip, "–", if compact then 14 else 23, {
			Name = name,
			Position = UDim2.fromScale(x, if compact then 0 else 0.06),
			Size = UDim2.fromScale(0.3, if compact then 1 else 0.56),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Gold,
		})
		local note = Kit.text(strip, "", 13, {
			FontFace = Font.Strong,
			Position = UDim2.fromScale(x, 0.6),
			Size = UDim2.fromScale(0.3, 0.32),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Color.Muted,
			Visible = not compact,
		})
		return value, note
	end
	local place, placeNote = side(0, "Place")
	local score, scoreNote = side(0.7, "Score")

	-- under it: the arena event while there is one, otherwise (on a phone) what does not fit in the strip
	local position, size = at(zones.event)
	local under = Kit.frame(frame, { Name = "Event", Position = position, Size = size })
	local chip = Kit.frame(under, {
		Name = "Chip",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		Visible = false,
		BackgroundColor3 = Color.White,
	})
	Kit.fill(chip, Theme.Paint.Orange)
	Kit.round(chip, if compact then 5 else 7)
	Kit.stroke(chip, Color.Edge, if compact then 2 else 2.5)
	local textSize = if compact then 11 else 17
	Kit.pad(chip, textSize * 0.7, 0)
	Kit.list(chip, "X", textSize * 0.5, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local eventName = Kit.heading(
		chip,
		"",
		textSize,
		{ Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 1, TextColor3 = Color.White }
	)
	local eventLeft = Kit.heading(
		chip,
		"",
		textSize,
		{ Size = UDim2.fromScale(0, 1), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2, TextColor3 = Color.Gold }
	)
	local extra = Kit.text(
		under,
		"",
		12,
		{ TextXAlignment = Enum.TextXAlignment.Center, Visible = compact, Size = UDim2.fromScale(1, 1), FontFace = Font.Strong }
	)
	Kit.outline(extra)

	-- In a team mode the points of both teams stand beside the clock, the own ones on the left, and under it what is going on
	local ownTeam: number? = nil
	local eventOn = false
	local lastTeams = { -1, -1 }
	local function teamMode(): any
		local match, objective = State.get("Match"), State.get("Objective")
		local mode = if objective then ModeConfig.Modes[objective.mode] else nil
		return if mode and mode.teams and ownTeam and match and match.inMatch then objective else nil
	end
	local function showExtra()
		extra.Visible = (compact or teamMode() ~= nil) and not eventOn
	end
	local function status(objective: any): string
		local mode = ModeConfig.Modes[objective.mode]
		if objective.overtime and mode.overtime then
			return `Overtime. {mode.overtime.goal}`
		elseif objective.hill then
			local hill = objective.hill
			local left = math.max(0, math.ceil(hill.movesAt - workspace:GetServerTimeNow()))
			local who = if hill.contested
				then "Hill contested"
				elseif not hill.owner then "Take the hill"
				elseif hill.owner == ownTeam then "Your team holds the hill"
				else "They hold the hill"
			return if left > 0 then `{who}, moves in {left}` else who
		elseif objective.flags then
			local own, theirs = objective.flags[ownTeam], objective.flags[3 - ownTeam :: number]
			if not own or not theirs then
				return ""
			elseif theirs.state == "Carried" then
				return if own.state == "Carried" then "Both flags are taken" else "Your team has their flag"
			elseif own.state == "Carried" then
				return `{own.carrier or "Somebody"} has your flag`
			elseif own.state == "Dropped" then
				return "Touch your flag to return it"
			end
			return "Take their flag"
		end
		if objective.round then
			return `Round {objective.round}, first to {objective.limit}`
		end
		return `First to {objective.limit}`
	end
	local function showTeams()
		local objective = teamMode()
		showExtra()
		if not objective then
			return
		end
		local mine = ownTeam :: number
		for i, words in { { score = place, note = placeNote }, { score = score, note = scoreNote } } do
			local team = if i == 1 then mine else 3 - mine
			local points = objective.scores[team] or 0
			words.score.Text = tostring(points)
			words.score.TextColor3 = ModeConfig.Teams[team].color
			words.note.Text = if i == 1 then "your team" else "enemies"
			if lastTeams[i] >= 0 and points > lastTeams[i] then
				Kit.pop(words.score, 1.3)
			end
			lastTeams[i] = points
		end
		extra.Text = status(objective)
	end
	maid:give(State.on("Objective", showTeams))

	local lastScore, lastPlace = -1, -1
	maid:give(State.on("Scoreboard", function(rows)
		local mine = Board.find(rows, Own.id)
		if not mine then
			return
		end
		local row = mine.row
		if row.team ~= ownTeam then
			ownTeam = row.team
			showTeams()
		end
		if teamMode() then
			return
		end
		if row.score ~= lastScore then
			score.Text = Format.short(row.score)
			if lastScore >= 0 and row.score > lastScore then
				Kit.pop(score, 1.35)
			end
			lastScore = row.score
		end
		if mine.place ~= lastPlace then
			place.Text = Format.ordinal(mine.place)
			if lastPlace > 0 then
				Kit.pop(place, 1.3)
			end
			lastPlace = mine.place
		end
		placeNote.Text = `of {#rows}`
		scoreNote.Text = `{row.eliminations} elims`
		extra.Text = `{row.eliminations} {if row.eliminations == 1 then "elimination" else "eliminations"}`
	end))

	local endsAt: number?, eventEnds: number? = nil, nil
	maid:give(State.on("Match", function(match)
		endsAt = if match.phase == "Active" then match.endsAt else nil
		if match.phase == "Countdown" then
			clock.Text = Format.clock(GameConfig.Match.Duration)
		elseif match.phase == "Ending" and (not match.outcome or match.outcome.why == "Time") then
			clock.Text = "0:00" -- otherwise it stands where it was when somebody won
		end
	end))
	maid:give(State.on("ArenaEvent", function(event)
		local on = event.phase == "Active" and event.endsAt > workspace:GetServerTimeNow()
		eventEnds = if on then event.endsAt else nil
		chip.Visible = on
		eventOn = on
		showExtra()
		eventName.Text = event.name
	end))
	local shown = ""
	return function()
		local now = workspace:GetServerTimeNow()
		if endsAt then
			local left = endsAt - now
			local text = Format.clock(left)
			if text ~= shown then
				shown = text
				clock.Text = text
				local objective = teamMode()
				if objective and objective.hill then
					extra.Text = status(objective) -- it counts down
				end
				local hurry = left <= 30
				clock.TextColor3 = if hurry then Color.Bad else Color.Text
				if left <= 10 and left > 0 then
					Kit.pop(clock, 1.15, 0.25)
				end
			end
		end
		if eventEnds then
			if now >= eventEnds then
				eventEnds = nil
				chip.Visible = false
				eventOn = false
				showExtra()
			else
				eventLeft.Text = tostring(math.ceil(eventEnds - now))
			end
		end
	end
end

local function buildBoard(frame: Frame, zones: Layout.Hud, compact: boolean, maid: Maid.Maid)
	local box = plate(frame, "Board", zones.board)
	local rowHeight = if compact then 17 else 27
	local size = if compact then 11 else 15
	Kit.pad(box, if compact then 5 else 8, if compact then 3 else 5)
	local rows: { any } = {}
	for i = 1, 5 do
		local line = Kit.frame(box, {
			Name = "Row",
			Position = UDim2.fromOffset(0, (i - 1) * rowHeight),
			Size = UDim2.new(1, 0, 0, rowHeight - 1),
			BackgroundTransparency = 1,
			Visible = false,
		})
		Kit.fill(line, Theme.Paint.Cyan)
		Kit.round(line, 4)
		local placeWidth = if compact then 18 else 28
		local scoreWidth = if compact then 40 else 58
		rows[i] = {
			line = line,
			place = Kit.heading(line, "", size, { Size = UDim2.new(0, placeWidth, 1, 0), TextXAlignment = Enum.TextXAlignment.Center }),
			name = Kit.text(line, "", size, {
				FontFace = Font.Strong,
				Position = UDim2.fromOffset(placeWidth + 3, 0),
				Size = UDim2.new(1, -placeWidth - scoreWidth - 12, 1, 0),
			}),
			score = Kit.heading(line, "", size, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -3, 0, 0),
				Size = UDim2.new(0, scoreWidth, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
			}),
		}
	end
	if Root.canvas().touch then -- there is no key to hold on a phone
		local open = Kit.new("TextButton", {
			Name = "OpenScoreboard",
			Text = "",
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Position = UDim2.fromOffset(zones.board.x, zones.board.y),
			Size = UDim2.fromOffset(zones.board.w, zones.board.h),
		}, frame) :: TextButton
		open.Activated:Connect(function()
			Kit.sound("UIClick")
			Scoreboard.open()
		end)
	end
	maid:give(State.on("Scoreboard", function(scores)
		local top = Board.top(scores, Own.id, 4)
		box.Visible = #top > 0
		for i, row in rows do
			local placed = top[i]
			row.line.Visible = placed ~= nil
			if placed then
				local mine = placed.mine
				row.line.BackgroundTransparency = if mine then 0 else 1
				row.place.Text = Format.place(placed.place)
				row.name.Text = placed.row.name
				local team = ModeConfig.Teams[placed.row.team or 0]
				row.name.TextColor3 = if team and not mine then team.color else Color.Text
				row.score.Text = Format.short(placed.row.score)
				row.place.TextColor3 = MEDALS[placed.place] or (if mine then Color.Text else Color.Muted)
			end
		end
		box.Size = UDim2.fromOffset(zones.board.w, #top * rowHeight + (if compact then 6 else 10))
	end))
end

local function buildHealth(frame: Frame, zones: Layout.Hud, compact: boolean, maid: Maid.Maid)
	local rect = zones.health
	local box = plate(frame, "Health", rect)
	local edge = Kit.rim(box, 8, Theme.Paint.Navy.line, 1.5, 0.45)
	local flash = Kit.frame(
		box,
		{ Name = "Hurt", BackgroundColor3 = Color.Bad, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 3 }
	)
	Kit.round(flash, 8)

	-- the weapon on a tile of its colour
	local gapAround = if compact then 5 else 9
	local emblem = Kit.panel(box, {
		Name = "Emblem",
		Position = UDim2.fromOffset(gapAround, gapAround),
		Size = UDim2.fromOffset(rect.h - 2 * gapAround, rect.h - 2 * gapAround),
		ZIndex = 2,
	}, { radius = if compact then 5 else 7 })
	local emblemRim = Kit.rim(emblem, if compact then 5 else 7, Color.White, if compact then 1.2 else 1.8, 0.1)
	local iconBox = Kit.frame(emblem, { Size = UDim2.fromScale(1, 1), ZIndex = 2 })

	local left = rect.h + (if compact then 1 else 6)
	local right = if compact then 7 else 14
	local barHeight = if compact then 18 else 26
	local barY = if compact then 6 else 33
	local name = Kit.heading(
		box,
		"",
		16,
		{ Name = "Weapon", Position = UDim2.fromOffset(left, 6), Size = UDim2.new(1, -left - right - 80, 0, 24), Visible = not compact }
	)
	local bar = Kit.bar(box, Color.Good, {
		Name = "HealthBar",
		Position = UDim2.fromOffset(left, barY),
		Size = UDim2.new(1, -left - right, 0, barHeight),
	}, { trail = true, radius = if compact then 4 else 6 })
	local number = Kit.heading(box, "100", if compact then 15 else 26, {
		Name = "Number",
		AnchorPoint = Vector2.new(1, 0),
		Position = if compact then UDim2.new(1, -right - 6, 0, barY) else UDim2.new(1, -right, 0, 0),
		Size = UDim2.fromOffset(90, if compact then barHeight else 33),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 2,
	})
	local guard = Kit.bar(box, Color.Guard, {
		Name = "GuardBar",
		Position = UDim2.fromOffset(left, barY + barHeight + (if compact then 4 else 5)),
		Size = UDim2.new(1, -left - right, 0, if compact then 5 else 7),
	}, { radius = 3 })

	local before = Own.health
	local function showHealth(instant: boolean)
		local share = math.clamp(Own.health / Own.maxHealth, 0, 1)
		bar.set(share, instant)
		bar.setColor(healthColor(share))
		-- never "0" while still standing
		number.Text = tostring(if Own.health > 0 then math.max(1, math.floor(Own.health + 0.5)) else 0)
		number.TextColor3 = if share <= 0.3 then Color.Bad else Color.Text
		if not instant and Own.health < before - 0.5 then
			flash.BackgroundTransparency = 0.45
			Kit.tween(flash, 0.35, { BackgroundTransparency = 1 })
			Kit.pop(number, 1.25, 0.25)
		end
		before = Own.health
	end
	local function showGuard()
		-- a full guard that is not in use is nothing to look at
		guard.root.Visible = Own.guard < GameConfig.Guard.Max - 0.5 or Own.state == "Blocking"
		guard.set(Own.guard / GameConfig.Guard.Max)
		guard.setColor(if Own.guard < 30 then Color.Gold else Color.Guard)
	end
	local function showWeapon()
		local def = Parts.weapon(Own.weapon)
		iconBox:ClearAllChildren()
		if def then
			Icons.make(
				iconBox,
				def.id,
				(rect.h - 2 * gapAround) * 0.72,
				def.color:Lerp(Color.White, 0.35),
				{ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) }
			)
			local paint = Theme.paint(def.color)
			Kit.fill(emblem, paint)
			emblemRim.Color = paint.line
		end
	end
	local function showProtection()
		local def = Parts.weapon(Own.weapon)
		local on = Own.protected
		edge.Color = if on then Color.Gold else Theme.Paint.Navy.line
		edge.Thickness = if on then 3 else 1.5
		edge.Transparency = if on then 0 else 0.45
		name.Text = if on then "SAFE UNTIL YOU ATTACK" elseif def then def.name:upper() else ""
		name.TextColor3 = if on then Color.Gold else Color.Text
	end
	-- the same hint for phones, over the bar where the weapon name has no room
	local safe = Kit.heading(box, "SAFE", 12, {
		Name = "Safe",
		Position = UDim2.fromOffset(left + 8, barY),
		Size = UDim2.fromOffset(60, barHeight),
		Visible = false,
		ZIndex = 2,
	})

	if Root.canvas().touch then -- there is no key for it on a phone: a tap on the plate shows off the weapon
		local target = math.max(rect.h, Root.canvas().target)
		local show = Kit.new("TextButton", {
			Name = "ShowWeapon",
			Text = "",
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Position = UDim2.fromOffset(rect.x, rect.y + (rect.h - target) / 2),
			Size = UDim2.fromOffset(rect.w, target),
			ZIndex = 4,
		}, frame) :: TextButton
		show.Activated:Connect(function()
			Intents.Inspect:Fire()
		end)
	end

	showHealth(true)
	showGuard()
	showWeapon()
	showProtection()
	safe.Visible = compact and Own.protected
	maid:give(Own.Changed:Connect(function(what)
		if what == "Health" then
			showHealth(false)
		elseif what == "Alive" then
			showHealth(Own.alive)
		elseif what == "Guard" or what == "State" then
			showGuard()
		elseif what == "Weapon" then
			showWeapon()
			showProtection()
		elseif what == "Protected" then
			showProtection()
			safe.Visible = compact and Own.protected
		end
	end))
end

local function buildDials(frame: Frame, zone: Layout.Rect, compact: boolean, maid: Maid.Maid): () -> ()
	local position, size = at(zone)
	local box = Kit.frame(frame, { Name = "Dials", Position = position, Size = size })
	local side = if compact then 42 else 70
	local special =
		Kit.dial(box, side, "Special:Greatsword", Color.Gold, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1) })
	local dash = Kit.dial(box, side, "Dash", Color.Info, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1) })
	local hook = Kit.dial(box, side, "Grapple", Color.Good, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1) })
	local function showWeapon()
		local def = Parts.weapon(Own.weapon)
		if def then
			special.setIcon("Special:" .. def.id, def.color)
		end
	end
	showWeapon()
	maid:give(Own.Changed:Connect(function(what)
		if what == "Weapon" then
			showWeapon()
		end
	end))
	local running: { { dial: Kit.Dial, start: number, length: number } } = {}
	local function read(cooldowns: any, name: string, dial: Kit.Dial)
		local entry = cooldowns[name]
		if entry then
			local start, length = entry.start or entry[1], entry.length or entry[2]
			if start and length and os.clock() < start + length then
				dial.setReady(false)
				table.insert(running, { dial = dial, start = start, length = length })
				return
			end
		end
		dial.setReady(true)
	end
	maid:give(State.on("Cooldowns", function(cooldowns)
		table.clear(running)
		read(cooldowns, "Special", special)
		read(cooldowns, "Dash", dash)
		read(cooldowns, "Grapple", hook)
	end))
	return function()
		if #running == 0 then
			return
		end
		local now = os.clock()
		for i = #running, 1, -1 do
			local entry = running[i]
			local left = entry.start + entry.length - now
			if left <= 0 then
				entry.dial.setReady(true)
				table.remove(running, i)
			else
				entry.dial.setShare(1 - left / entry.length)
				entry.dial.setText(Format.cooldown(left))
			end
		end
	end
end

-- After falling: who did it, and when it goes on
local function buildRespawn(frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid): () -> ()
	local compact = canvas.compact
	local box = Kit.panel(frame, {
		Name = "Respawn",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if compact then 0.56 else 0.5),
		Size = UDim2.fromOffset(if compact then 250 else 420, if compact then 108 else 192),
		Visible = false,
		ZIndex = 5,
	}, { radius = if compact then 8 else 12 })
	Kit.rim(box, if compact then 8 else 12, Color.Bad, if compact then 2 else 3)
	local function line(y: number, size: number, color: Color3, display: boolean): TextLabel
		return (if display then Kit.heading else Kit.text)(box, "", size, {
			Position = UDim2.fromOffset(12, y),
			Size = UDim2.new(1, -24, 0, math.ceil(size * 1.15)),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = color,
		})
	end
	local how = line(if compact then 9 else 18, if compact then 12 else 17, Color.Muted, false)
	local who = line(if compact then 25 else 42, if compact then 21 else 37, Color.Text, true)
	local bar = Kit.bar(box, Color.Good, {
		Position = UDim2.new(0, 24, 1, if compact then -15 else -30),
		Size = UDim2.new(1, -48, 0, if compact then 7 else 13),
	})
	local rest = line(if compact then 51 else 90, if compact then 12 else 17, Color.Muted, false) -- how close it was
	local when = line(if compact then 70 else 124, if compact then 13 else 19, Color.Gold, true)
	local back: number? = nil
	local shown = ""

	local function begin()
		local match = State.get("Match")
		if box.Visible or not match or match.phase ~= "Active" then
			return
		end
		back = os.clock() + GameConfig.Match.RespawnDelay
		how.Text, who.Text = "Knocked out", if match.mode == "DUEL" then "WATCH AND WAIT" else "GET BACK UP"
		rest.Text = ""
		box.Visible = true
		Kit.pop(box, 1.1)
	end
	local function done()
		box.Visible = false
		back = nil
	end
	maid:give(State.CombatFx:Connect(function(fx)
		if fx.k == "Elim" and fx.victim == Own.id then
			begin()
		end
	end))
	maid:give(State.KillFeed:Connect(function(entry)
		if entry.victimId ~= Own.id then
			return
		end
		begin()
		if entry.killer and entry.killerId ~= Own.id then
			how.Text = if entry.cause == "RingOut" then "Knocked off the edge by" else "Eliminated by"
			who.Text = entry.killer:upper()
			rest.Text = if not entry.health then "" elseif entry.health > 0 then `{entry.health} health left` else "They are out as well"
			local def = Parts.weapon(entry.weapon)
			who.TextColor3 = if def then def.color else Color.Text
		else
			how.Text = if entry.cause == "Hazard" then "The arena got you" else "You slipped off the edge"
			who.Text = if entry.cause == "Hazard" then "WATCH THE VENTS" else "MIND THE GAP"
			who.TextColor3 = Color.Text
		end
	end))
	maid:give(Own.Changed:Connect(function(what)
		if what == "Alive" and Own.alive then
			done()
		end
	end))
	maid:give(State.on("Match", function(match)
		if match.phase ~= "Active" then
			done()
		end
	end))
	return function()
		if not back then
			return
		end
		local left = back - os.clock()
		local match = State.get("Match")
		local rounds = match ~= nil and match.mode == "DUEL"
		bar.set(if rounds then 0 else 1 - left / GameConfig.Match.RespawnDelay, true)
		local text = if rounds then "Out until the next round" elseif left > 0 then `Back in {math.ceil(left)}` else "Getting ready"
		if text ~= shown then
			shown = text
			when.Text = text
		end
	end
end

-- Out of a round and looking over somebody's shoulder: a strip at the bottom in place of the large panel, which would hide the fight
local function buildWatching(frame: Frame, zones: Layout.Hud, canvas: Layout.Canvas, maid: Maid.Maid, respawn: GuiObject)
	local compact = canvas.compact
	local width, height = if compact then 250 else 460, math.max(if compact then 38 else 58, if canvas.touch then canvas.target else 0)
	local under = if zones.dials then zones.dials.y else canvas.height
	if not compact then
		under = math.min(under, zones.health.y)
	end
	local strip = Kit.new("TextButton", {
		Name = "Watching",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Selectable = false, -- a gamepad has a button for it
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromOffset(canvas.width / 2, under - (if compact then 10 else 18)),
		Size = UDim2.fromOffset(width, height),
		Visible = false,
	}, frame) :: TextButton
	Kit.panel(strip, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0.1 }, { radius = 8 })
	local name = Kit.heading(strip, "", if compact then 15 else 24, {
		Name = "Who",
		Size = UDim2.fromScale(1, 0.56),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
	})
	local hint = Kit.text(strip, "", if compact then 11 else 15, {
		Name = "Hint",
		Position = UDim2.fromScale(0, 0.52),
		Size = UDim2.fromScale(1, 0.4),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color.Muted,
		ZIndex = 2,
	})
	strip.Activated:Connect(function()
		Kit.sound("UIClick")
		Intents.WatchNext:Fire()
	end)
	local function show()
		local model = State.get("Watching")
		strip.Visible = model ~= nil
		if not model then
			return
		end
		respawn.Visible = false
		local team = ModeConfig.Teams[model:GetAttribute("Team") or 0]
		name.Text = `Watching {Format.clip(tostring(model:GetAttribute("DisplayName") or model.Name), 18)}`
		name.TextColor3 = if team then team.color else Color.Text
		local device = State.get("Device")
		local key = if device == "Touch" then "Tap" elseif device == "Gamepad" then "A" else "Space"
		hint.Text = `Back in the next round. {key}: somebody else`
	end
	maid:give(State.on("Watching", show))
	show()
end

local function clear()
	if current then
		current.maid:clean()
		current.frame:Destroy()
		current = nil
	end
end

local function build()
	clear()
	local canvas = Root.canvas()
	local zones = Layout.hud(canvas)
	local maid = Maid.new()
	local frame = Kit.frame(stage, { Name = "Hud", Size = UDim2.fromScale(1, 1) })
	current = { frame = frame, maid = maid }
	local compact = canvas.compact
	local tickTop = function() end
	if not Tutorial.on() then -- no clock and no standings in the first match
		tickTop = buildTop(frame, zones, compact, maid)
		buildBoard(frame, zones, compact, maid)
	end
	buildHealth(frame, zones, compact, maid)
	local tickDials = if zones.dials then buildDials(frame, zones.dials, compact, maid) else nil
	local tickRespawn = buildRespawn(frame, canvas, maid)
	buildWatching(frame, zones, canvas, maid, frame:FindFirstChild("Respawn") :: GuiObject)
	Kit.button(frame, {
		icon = "Menu",
		style = "Secondary",
		textSize = if compact then 20 else 24,
		radius = 8,
		onActivate = function()
			openMenu()
		end,
		props = {
			Name = "MenuButton",
			Position = UDim2.fromOffset(zones.menu.x, zones.menu.y),
			Size = UDim2.fromOffset(zones.menu.w, zones.menu.h),
			Selectable = false, -- a gamepad has its own button for it, and must not land here in a fight
		},
	})
	local slow = 0
	maid:give(RunService.Heartbeat:Connect(function(dt)
		if tickDials then
			tickDials()
		end
		slow += dt
		if slow >= 0.1 then
			slow = 0
			tickTop()
			tickRespawn()
		end
	end))
	tickTop()
end

function Hud.setActive(on: boolean)
	if on == active then
		return
	end
	active = on
	if on then
		build()
	else
		clear()
	end
end

function Hud.isActive(): boolean
	return active
end

function Hud.init(onMenu: () -> ())
	openMenu = onMenu
	stage = Root.layer("Hud", Theme.Order.Hud)
	Root.Changed:Connect(function()
		if active then
			build()
		end
	end)
end

return Hud
