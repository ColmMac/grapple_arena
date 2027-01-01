--!strict
--[[
	Everything that is announced: banners from the server, warnings about the arena, the countdown, and what you just did.
	Two places during a match: the banner high on the screen, the callout near the middle. In the menus, a line at the top.
	Banners wait for each other, shorter news goes first out of the queue; callouts replace each other at once.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local ModeConfig = require(Shared.ModeConfig)
local Verdict = require(Shared.Util.Verdict)
local State = require(script.Parent.Parent.State)
local Board = require(script.Parent.Board)
local Flow = require(script.Parent.Flow)
local Format = require(script.Parent.Format)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Own = require(script.Parent.Own)
local Root = require(script.Parent.Root)
local Router = require(script.Parent.Router)
local Theme = require(script.Parent.Theme)
local Tutorial = require(script.Parent.Tutorial)

local Color, Font = Theme.Color, Theme.Font

local Notices = {}

type Item = { text: string, detail: string?, style: string, seconds: number, countTo: number? }

local STYLE = {
	Info = { color = Color.Text, seconds = 2.6 },
	Good = { color = Color.Good, seconds = 2.6 },
	Bad = { color = Color.Bad, seconds = 3 },
	Big = { color = Color.Gold, seconds = 2.4 },
	Event = { color = Color.Gold, seconds = 3.2 },
	Lost = { color = Color.Bad, seconds = 3 }, -- as large as Big
} :: { [string]: { color: Color3, seconds: number } }

local stage: Frame
local queue: { Item } = {}
local showing: { item: Item, frame: Frame, since: number }? = nil
local callout: { frame: Frame, thread: thread }? = nil
local count: { frame: Frame, label: TextLabel }? = nil
local phase: string? = nil

-- Banners -------------------------------------------------------------------------------------------
local function isBig(item: Item): boolean
	return item.style == "Big" or item.style == "Event" or item.style == "Lost"
end

local function draw(item: Item): Frame
	local canvas = Root.canvas()
	local compact = canvas.compact
	local inMenu = Router.isOpen()
	local color = (STYLE[item.style] or STYLE.Info).color
	local big = isBig(item) and not inMenu
	local zone = Layout.hud(canvas, State.setting("TouchScale")).banner
	if big then
		local frame =
			Kit.frame(stage, { Name = "Banner", Position = UDim2.fromOffset(zone.x, zone.y), Size = UDim2.fromOffset(zone.w, zone.h) })
		-- a soft dark band, strongest in the middle, so that the words hold against a bright sky
		local band = Kit.frame(frame, { BackgroundColor3 = Color.Surface, Size = UDim2.fromScale(1, 1) })
		Kit.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.25, 0.3),
				NumberSequenceKeypoint.new(0.75, 0.3),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, band)
		for _, y in { 0, 1 } do
			local line = Kit.frame(frame, {
				BackgroundColor3 = color,
				AnchorPoint = Vector2.new(0.5, y),
				Position = UDim2.fromScale(0.5, y),
				Size = UDim2.new(0.8, 0, 0, if compact then 3 else 4),
			})
			Kit.new("UIGradient", {
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.5, 0),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}, line)
		end
		local size = if compact then (if item.detail then 20 else 24) else (if item.detail then 50 else 60)
		-- long announcements shrink instead of running out of the band
		size = Kit.fit(item.text .. (if item.countTo then " IN 0" else ""), size, zone.w, true)
		local title = Kit.heading(frame, item.text, size, {
			Name = "Text",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, if item.detail then 0.36 else 0.5),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = color,
		})
		Kit.outline(title, if compact then 2.5 else 5)
		Kit.gradient(title, Color.White, Color3.fromRGB(214, 214, 224))
		if item.detail then
			local detail = Kit.text(frame, item.detail, Kit.fit(item.detail, if compact then 12 else 20, zone.w), {
				Name = "Detail",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.8),
				FontFace = Font.Strong,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			Kit.outline(detail)
		end
		Kit.pop(title, 1.4, 0.3)
		return frame
	end
	-- one line on a plate
	local size = Kit.fit(item.text .. (item.detail or ""), if compact then 12 else 17, zone.w - 60)
	local frame = Kit.frame(stage, {
		Name = "Notice",
		AnchorPoint = Vector2.new(0.5, 0),
		-- menus have their buttons lower down; the middle of the top edge is free on all of them
		Position = if inMenu then UDim2.new(0.5, 0, 0, if compact then 14 else 28) else UDim2.fromOffset(zone.x + zone.w / 2, zone.y),
		Size = UDim2.fromOffset(0, math.floor(size * 2.1)),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color.Surface,
	})
	Kit.round(frame, size * 0.45)
	Kit.stroke(frame, color, if compact then 2 else 3)
	Kit.pad(frame, size, 0)
	Kit.list(frame, "X", size * 0.6, { VerticalAlignment = Enum.VerticalAlignment.Center })
	local mark = Kit.frame(frame, { Size = UDim2.fromOffset(size * 0.5, size * 0.5), LayoutOrder = 1 })
	Kit.diamond(mark, size * 0.42, color, { Position = UDim2.fromScale(0.5, 0.5) })
	Kit.text(frame, if item.detail then `{item.text}  {item.detail}` else item.text, size, {
		Name = "Text",
		FontFace = Font.Strong,
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 2,
	})
	Kit.pop(frame, 1.12)
	return frame
end

local function hide()
	if showing then
		showing.frame:Destroy()
		showing = nil
	end
end

local function nextBanner()
	hide()
	local item = table.remove(queue, 1)
	if item then
		showing = { item = item, frame = draw(item), since = os.clock() }
		if not isBig(item) or item.style == "Event" then
			Kit.sound("Notice")
		end
	end
end

-- Runs only while something is shown
local running = false
local function run()
	if running then
		return
	end
	running = true
	task.spawn(function()
		while showing or #queue > 0 do
			if not showing then
				nextBanner()
			end
			local now = showing
			if now then
				if now.item.countTo then
					local left = now.item.countTo - workspace:GetServerTimeNow()
					local title = now.frame:FindFirstChild("Text")
					if title and title:IsA("TextLabel") then
						title.Text = if left > 0 then `{now.item.text} IN {math.ceil(left)}` else now.item.text
					end
				end
				-- when others are waiting, nobody gets the full time
				local time = if #queue > 0 and not isBig(now.item) then math.min(now.item.seconds, 1.2) else now.item.seconds
				if os.clock() - now.since >= time then
					hide()
				end
			end
			task.wait(0.1)
		end
		running = false
	end)
end

function Notices.show(notice: { text: string, style: string?, detail: string?, seconds: number?, countTo: number? })
	if Tutorial.on() and (phase == "Countdown" or phase == "Active") then
		return -- the lesson stands in that place, and is enough to read
	end
	local style = notice.style or "Info"
	local item: Item = {
		text = notice.text,
		detail = if notice.detail ~= "" then notice.detail else nil,
		style = style,
		seconds = notice.seconds or (STYLE[style] or STYLE.Info).seconds,
		countTo = notice.countTo,
	}
	-- the same words twice are one announcement
	if showing and showing.item.text == item.text then
		return
	end
	for _, waiting in queue do
		if waiting.text == item.text then
			return
		end
	end
	if #queue >= 4 then -- news this old is not news any more
		table.remove(queue, 1)
	end
	table.insert(queue, item)
	run()
end

-- Callouts --------------------------------------------------------------------------------------------
function Notices.callout(text: string, detail: string?, color: Color3, seconds: number?)
	if Router.isOpen() then
		return
	end
	if callout then
		task.cancel(callout.thread)
		callout.frame:Destroy()
		callout = nil
	end
	local canvas = Root.canvas()
	local compact = canvas.compact
	local zone = Layout.hud(canvas, State.setting("TouchScale")).callout
	local frame =
		Kit.frame(stage, { Name = "Callout", Position = UDim2.fromOffset(zone.x, zone.y), Size = UDim2.fromOffset(zone.w, zone.h) })
	local size = Kit.fit(text .. (if compact and detail then "  " .. detail else ""), if compact then 17 else 34, zone.w, true)
	-- a phone has room for one line only
	local title = Kit.heading(frame, if compact and detail then `{text}  <font color="#FFFFFF">{detail}</font>` else text, size, {
		Name = "Text",
		RichText = compact and detail ~= nil,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = color,
		Size = UDim2.new(1, 0, 0, math.ceil(size * 1.15)),
	})
	Kit.outline(title, if compact then 2 else 4)
	if detail and not compact then
		local under = Kit.text(frame, detail, 18, {
			Name = "Detail",
			FontFace = Font.Strong,
			Position = UDim2.fromOffset(0, 46),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		Kit.outline(under)
	end
	Kit.pop(title, 1.45, 0.25)
	callout = {
		frame = frame,
		thread = task.delay(seconds or 1.5, function()
			callout = nil
			frame:Destroy()
		end),
	}
end

-- What the feed and the fight mean for me --------------------------------------------------------------
-- Streaks and several eliminations in quick succession are announced by the server (ScoreService), so not here as well.
local nemesis: number? = nil -- who took me out last, until I have paid them back
local ENDED = 3 -- eliminations; a streak this long is worth a word when I end it
local function onKill(entry: any)
	local score = GameConfig.Score
	if entry.victimId == Own.id then
		if entry.killerId and entry.killerId ~= Own.id then
			nemesis = entry.killerId
		end
		return -- the respawn panel tells that story
	end
	local ringOut = entry.cause == "RingOut"
	if entry.killerId == Own.id then
		local points = if ringOut then score.RingOut else score.Elimination
		local text = if ringOut then "RING-OUT" else "ELIMINATED"
		if (entry.ended or 0) >= ENDED then
			text = "STREAK ENDED"
		elseif entry.victimId == nemesis then
			text = "REVENGE"
		end
		if entry.victimId == nemesis then
			nemesis = nil
		end
		Notices.callout(text, `{entry.victim}  +{points}`, Color.Gold)
		return
	end
	local me = Players.LocalPlayer
	for _, name in entry.assists or {} do
		if name == me.DisplayName or name == me.Name then
			Notices.callout("ASSIST", `+{score.Assist}`, Color.Info, 1.2)
			return
		end
	end
end

local function onFx(fx: any)
	if fx.k == "Parry" then
		if fx.by == Own.id then
			Notices.callout("PARRY", "Hit back now", Color.Info, 1.1)
		elseif fx.against == Own.id then
			Notices.callout("PARRIED", nil, Color.Bad, 0.9)
		end
	elseif fx.k == "GuardBreak" and fx.id == Own.id then
		Notices.callout("GUARD BROKEN", "Keep away", Color.Bad, 1.3)
	end
end

-- Countdown ----------------------------------------------------------------------------------------------
local function stopCount()
	if count then
		count.frame:Destroy()
		count = nil
	end
end

local function bigWord(text: string, color: Color3)
	local compact = Root.canvas().compact
	if not count then
		local frame = Kit.frame(stage, {
			Name = "Countdown",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.47),
			Size = UDim2.fromOffset(600, 220),
		})
		local label = Kit.heading(frame, "", 100, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
		Kit.outline(label, if compact then 5 else 10)
		Kit.gradient(label, Color.White, Color3.fromRGB(196, 204, 226))
		frame.Visible = not Router.isOpen()
		count = { frame = frame, label = label }
	end
	local shown = count
	if shown then
		local long = #text > 5
		shown.label.TextSize = if compact then (if long then 40 else 84) else (if long then 80 else 170)
		shown.label.Text = text
		shown.label.TextColor3 = color
		Kit.pop(shown.label, 1.5, 0.3)
	end
end

-- The clock ------------------------------------------------------------------------------------------------
local MINUTE, TICKS = 60, 5 -- seconds left: a word about it, and a tick for each of the last ones
local clock: { endsAt: number, thread: thread }? = nil

local function sayMinute()
	local mine = Board.find(State.get("Scoreboard") or {}, Own.id)
	local objective = State.get("Objective")
	local mode = if objective then ModeConfig.Modes[objective.mode] else nil
	local place = if mine and mine.place > 0 then mine.place else nil
	local team = if mine and mode and mode.teams then (mine.row :: any).team else nil
	Notices.show({
		text = "1 MINUTE LEFT",
		style = "Event",
		detail = Verdict.standing(team, if objective then objective.scores else nil, place, if place then Format.ordinal(place) else nil),
		seconds = 2.4,
	})
end

-- Called with every word about the match: the end of it can move, for overtime
local function watchClock(match: any)
	local endsAt = if match.inMatch and match.phase == "Active" and match.mode ~= "TUTORIAL" then match.endsAt else nil
	if clock and clock.endsAt ~= endsAt then
		task.cancel(clock.thread)
		clock = nil
	end
	if not endsAt or clock then
		return
	end
	clock = {
		endsAt = endsAt,
		thread = task.spawn(function()
			local function left(): number
				return endsAt - workspace:GetServerTimeNow()
			end
			-- the rounds of a duel and overtime are hardly longer than that
			if match.mode ~= "DUEL" and left() > MINUTE + 1 then
				task.wait(left() - MINUTE)
				sayMinute()
			end
			for second = TICKS, 1, -1 do
				if left() > second then
					task.wait(left() - second)
					Kit.sound("CountdownTick")
				end
			end
		end),
	}
end

local countThread: thread? = nil
local function onMatch(match: any)
	local before = phase
	phase = match.phase
	watchClock(match)
	if match.phase == before then
		return
	end
	if countThread then
		task.cancel(countThread)
		countThread = nil
	end
	stopCount()
	if match.phase ~= "Active" then
		nemesis = nil
	end
	if not match.inMatch then
		return
	end
	if match.phase == "Countdown" and match.endsAt then
		countThread = task.spawn(function()
			local last = ""
			while true do
				local text = Flow.countdown(match.endsAt - workspace:GetServerTimeNow())
				if text ~= last then
					last = text
					bigWord(text, Color.Text)
					if #text == 1 then
						Kit.sound("CountdownTick")
					end
				end
				task.wait(0.05)
			end
		end)
	elseif match.phase == "Active" and before == "Countdown" then
		bigWord("FIGHT", Color.Gold)
		Kit.sound("CountdownGo")
		countThread = task.delay(0.9, function()
			countThread = nil
			stopCount()
		end)
	elseif match.phase == "Ending" then
		-- a warning about the arena means nothing any more
		table.clear(queue)
		hide()
		if match.mode == "TUTORIAL" then
			Notices.show({ text = "WELL DONE", style = "Big", detail = "You are ready for the arena", seconds = 3 })
		else
			local outcome = match.outcome or { why = "Time" }
			local place = outcome.place
			local words = Verdict.words(outcome, Own.id, if place and place > 0 then Format.ordinal(place) else nil)
			Notices.show({ text = words.text, style = words.style, detail = words.detail, seconds = 3.5 })
		end
	elseif match.phase == "Results" then
		-- the screen itself says that it is over
		table.clear(queue)
		hide()
	end
end

function Notices.init()
	stage = Root.layer("Notices", Theme.Order.Notices)
	State.Notify:Connect(Notices.show)
	State.KillFeed:Connect(onKill)
	State.CombatFx:Connect(onFx)
	State.on("Match", onMatch)
	local warned = ""
	State.on("ArenaEvent", function(event)
		local match = State.get("Match")
		if event.phase == "Warning" and match and match.inMatch and not Router.isOpen() then
			local key = `{event.id}{event.endsAt}`
			if key ~= warned then
				warned = key
				local left = event.endsAt - workspace:GetServerTimeNow()
				Notices.show({
					text = event.name,
					style = "Event",
					detail = event.detail,
					seconds = math.clamp(left, 1.5, 8),
					countTo = event.endsAt,
				})
			end
		end
	end)
	local function redraw()
		local now = showing
		if now then
			now.frame:Destroy()
			now.frame = draw(now.item)
		end
	end
	Root.Changed:Connect(redraw) -- it was laid out for the old size
	-- a banner shrinks to a line when a menu opens, and nothing else may cover the buttons
	local open = false
	Router.Changed:Connect(function()
		if Router.isOpen() == open then
			return
		end
		open = Router.isOpen()
		redraw()
		if count then
			count.frame.Visible = not open
		end
		if open and callout then
			task.cancel(callout.thread)
			callout.frame:Destroy()
			callout = nil
		end
	end)
end

return Notices
