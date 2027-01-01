--!strict
--[[
	What a match is about: which mode it is, the teams' points, the hill and the flags. MatchService says when a match begins and
	ends and asks here whether it is decided. The hill and the flags are ordinary parts in workspace.Objectives, made here, so
	every client sees them without doing anything.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage.Shared
local ArenaPlaces = require(Shared.Util.ArenaPlaces)
local Layout = require(Shared.ArenaLayout) :: any
local ModeConfig = require(Shared.ModeConfig)
local Net = require(Shared.Net)
local Types = require(Shared.Types)

local ArenaService = require(script.Parent.ArenaService)
local DamageService = require(script.Parent.DamageService)
local FighterService = require(script.Parent.FighterService)
local GrappleService = require(script.Parent.GrappleService)
local HitboxService = require(script.Parent.HitboxService)
local ScoreService = require(script.Parent.ScoreService)

type Fighter = Types.Fighter
type Flag = {
	team: number,
	home: Vector3,
	at: Vector3, -- its foot, wherever it is
	state: "Home" | "Carried" | "Dropped",
	carrier: Fighter?,
	droppedAt: number,
	droppedBy: number?,
	pole: Part,
	weld: Weld?,
}

local ModeService = {}

local HILL, FLAG, TEAMS = ModeConfig.Hill, ModeConfig.Flag, ModeConfig.Teams
local POLE = 10 -- studs
local NEUTRAL = Color3.fromRGB(255, 255, 255)
local CONTESTED = Color3.fromRGB(255, 204, 41)
local FALL = 60 -- how far under a dropped flag to look for ground

local mode: ModeConfig.Mode = ModeConfig.Modes.FFA
local forced: ModeConfig.ModeId? = nil
local running = false
local scores = { 0, 0 }
local round = 0 -- of a duel
local overtime = false
local walkover = false -- it was won because the other side left
local flags: { Flag } = {}
local folder: Folder? = nil
local random = Random.new()

local places: { Vector3 } = {} -- where the hill can be, the middle first
local hillAt = 1
local hillMoves = 0 -- server time
local hillOwner: number? = nil
local contested = false
local held = 0 -- seconds towards the next point
local ring: Part? = nil
local hillLabel: TextLabel? = nil

local function now(): number
	return workspace:GetServerTimeNow()
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Telling clients -------------------------------------------------------------------------------------------------
function ModeService.info(): Types.ObjectiveInfo
	local info: Types.ObjectiveInfo = {
		mode = mode.id,
		scores = table.clone(scores),
		limit = mode.limit,
		round = if mode.rounds then round else nil,
		overtime = overtime or nil,
	}
	if mode.id == "KOTH" then
		info.hill = { owner = hillOwner, contested = contested, movesAt = hillMoves }
	elseif mode.id == "CTF" then
		info.flags = {}
		for i, flag in flags do
			(info.flags :: any)[i] = { state = flag.state, carrier = if flag.carrier then flag.carrier.name else nil }
		end
	end
	return info
end

local function publish()
	Net.fireAll("Objective", ModeService.info())
end

-- To everybody in the match: one text for a team, another for the other
local function announce(team: number, ours: Types.Notice, theirs: Types.Notice)
	for _, row in ScoreService.rows() do
		local player = if row.isBot then nil else Players:GetPlayerByUserId(row.id)
		if player then
			Net.fire(player, "Notify", if row.team == team then ours else theirs)
		end
	end
end

local function addPoints(team: number, points: number)
	scores[team] += points
	publish()
end

-- Making things ---------------------------------------------------------------------------------------------------
local function part(name: string, size: Vector3, color: Color3): Part
	local made = Instance.new("Part")
	made.Name = name
	made.Size = size
	made.Color = color
	made.Anchored = true
	made.CanCollide = false
	made.CanQuery = false
	made.CanTouch = false
	made.Massless = true
	made.CastShadow = false
	made.Material = Enum.Material.Neon
	return made
end

-- A flat disc on the ground
local function disc(name: string, at: Vector3, radius: number, color: Color3, transparency: number): Part
	local made = part(name, Vector3.new(0.3, radius * 2, radius * 2), color)
	made.Shape = Enum.PartType.Cylinder
	made.Transparency = transparency
	made.CFrame = CFrame.new(at + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	return made
end

-- Seen through everything, so that nobody has to search
local function label(parent: BasePart, text: string, color: Color3, above: number): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Name = "Marker"
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Size = UDim2.fromOffset(120, 24)
	gui.StudsOffsetWorldSpace = Vector3.new(0, above, 0)
	gui.Adornee = parent
	local words = Instance.new("TextLabel")
	words.Name = "Words"
	words.BackgroundTransparency = 1
	words.Size = UDim2.fromScale(1, 1)
	words.Font = Enum.Font.GothamBlack
	words.TextSize = 16
	words.TextColor3 = color
	words.TextStrokeTransparency = 0.2
	words.Text = text
	words.Parent = gui
	gui.Parent = parent
	return words
end

local function makeFlag(team: number, home: Vector3, parent: Instance): Flag
	local look = TEAMS[team]
	disc(`Base{team}`, home, FLAG.Reach, look.color, 0.6).Parent = parent
	local pole = part(`Flag{team}`, Vector3.new(0.5, POLE, 0.5), NEUTRAL)
	pole.CFrame = CFrame.new(home + Vector3.new(0, POLE / 2, 0))
	local cloth = part("Cloth", Vector3.new(4.5, 3, 0.25), look.color)
	local weld = Instance.new("Weld")
	weld.Part0, weld.Part1 = pole, cloth
	weld.C0 = CFrame.new(2.4, POLE / 2 - 1.6, 0)
	cloth.Anchored = false
	weld.Parent = cloth
	cloth.Parent = pole
	label(pole, `{string.upper(look.name)} FLAG`, look.color, POLE / 2 + 2)
	pole.Parent = parent
	return { team = team, home = home, at = home, state = "Home", carrier = nil, droppedAt = 0, droppedBy = nil, pole = pole, weld = nil }
end

-- Flags -------------------------------------------------------------------------------------------------------------
local function release(flag: Flag)
	local carrier = flag.carrier
	if carrier then
		carrier.model:SetAttribute("Carrying", nil)
	end
	if flag.weld then
		flag.weld:Destroy()
	end
	flag.weld, flag.carrier = nil, nil
end

local function stand(flag: Flag, at: Vector3)
	flag.at = at
	flag.pole.Anchored = true
	flag.pole.CFrame = CFrame.new(at + Vector3.new(0, POLE / 2, 0))
end

local function sendHome(flag: Flag)
	release(flag)
	flag.state, flag.droppedBy = "Home", nil
	stand(flag, flag.home)
end

local function wentHome(flag: Flag)
	sendHome(flag)
	announce(flag.team, { text = "Your flag is back", style = "Good" }, { text = "Their flag is back home", style = "Info" })
	publish()
end

-- Where its carrier was, if there is ground; over the drop it goes straight home
local function drop(flag: Flag)
	local carrier = flag.carrier
	release(flag)
	local ground = if ArenaService.isOutside(flag.at) then nil else HitboxService.ground(flag.at + Vector3.new(0, 1, 0), FALL)
	if not ground then
		wentHome(flag)
		return
	end
	flag.state, flag.droppedAt = "Dropped", now()
	flag.droppedBy = if carrier then carrier.id else nil
	stand(flag, ground.Position)
	announce(flag.team, { text = "Your flag was dropped", style = "Good" }, { text = "The flag was dropped", style = "Bad" })
	publish()
end

local function take(flag: Flag, fighter: Fighter)
	flag.state, flag.carrier, flag.droppedBy = "Carried", fighter, nil
	fighter.model:SetAttribute("Carrying", flag.team)
	local weld = Instance.new("Weld")
	weld.Part0, weld.Part1 = fighter.root, flag.pole
	weld.C0 = CFrame.new(0, 2.5, 1.1)
	weld.Parent = flag.pole
	flag.pole.Anchored = false
	flag.weld = weld
	announce(
		flag.team,
		{ text = "Your flag is taken", style = "Bad", detail = fighter.name },
		{ text = `{fighter.name} has the flag`, style = "Good", detail = "Hit off the rope, they drop it" }
	)
	publish()
end

local function near(fighter: Fighter, at: Vector3, reach: number): boolean
	local offset = fighter.root.Position - at
	return flat(offset).Magnitude <= reach and offset.Y > -3 and offset.Y < POLE
end

function ModeService.carrier(fighter: Types.Fighter): boolean
	for _, flag in flags do
		if flag.carrier == fighter then
			return true
		end
	end
	return false
end

local function stepFlag(flag: Flag, time: number)
	local carrier = flag.carrier
	if carrier then
		if not carrier.alive or not carrier.root:IsDescendantOf(workspace) then
			drop(flag)
			return
		end
		flag.at = carrier.root.Position
		local own = flags[carrier.team or 0]
		if own and near(carrier, own.home, FLAG.Capture) then
			local team = own.team
			sendHome(flag)
			ScoreService.award(carrier.id, FLAG.CapturePoints)
			addPoints(team, 1)
			announce(
				team,
				{ text = "Flag captured", style = "Big", detail = carrier.name },
				{ text = `{TEAMS[team].name} captured your flag`, style = "Bad", detail = carrier.name }
			)
		end
		return
	end
	if flag.state == "Dropped" and time - flag.droppedAt >= FLAG.ReturnAfter then
		wentHome(flag)
		return
	end
	for _, fighter in FighterService.all() do
		if fighter.team and near(fighter, flag.at, FLAG.Reach) and fighter.state ~= "Stunned" then
			if fighter.team == flag.team then
				if flag.state == "Dropped" then
					ScoreService.award(fighter.id, FLAG.ReturnPoints)
					wentHome(flag)
					return
				end
			elseif
				time >= fighter.protectedUntil
				and not ModeService.carrier(fighter)
				and not (flag.droppedBy == fighter.id and time - flag.droppedAt < FLAG.Again)
			then
				take(flag, fighter)
				return
			end
		end
	end
end

-- The hill -----------------------------------------------------------------------------------------------------------
local function paintHill()
	local color = if contested then CONTESTED elseif hillOwner then TEAMS[hillOwner].color else NEUTRAL
	if ring then
		ring.Color = color
	end
	if hillLabel then
		hillLabel.TextColor3 = color
		hillLabel.Text = if contested then "HILL: CONTESTED" else "HILL"
	end
end

local function placeHill()
	if ring then
		ring.CFrame = CFrame.new(places[hillAt] + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	end
end

local function onHill(fighter: Fighter): boolean
	local offset = fighter.root.Position - places[hillAt]
	return flat(offset).Magnitude <= HILL.Radius and offset.Y > -HILL.Below and offset.Y < HILL.Above
end

local function stepHill(time: number, dt: number)
	if time >= hillMoves then
		-- anywhere but here
		hillAt = (hillAt - 1 + random:NextInteger(1, #places - 1)) % #places + 1
		hillMoves = time + HILL.MoveEvery
		held, hillOwner, contested = 0, nil, false
		placeHill()
		paintHill()
		announce(1, { text = "The hill has moved", style = "Info" }, { text = "The hill has moved", style = "Info" })
		publish()
	end
	local on = { 0, 0 }
	for _, fighter in FighterService.all() do
		if fighter.team and onHill(fighter) then
			on[fighter.team] += 1
		end
	end
	local both = on[1] > 0 and on[2] > 0
	local owner = if both then nil elseif on[1] > 0 then 1 elseif on[2] > 0 then 2 else nil
	if owner ~= hillOwner or both ~= contested then
		if owner ~= hillOwner then
			held = 0
		end
		hillOwner, contested = owner, both
		paintHill()
		publish()
	end
	if owner then
		held += dt
		if held >= 1 then
			held -= 1
			for _, fighter in FighterService.all() do
				if fighter.team == owner and onHill(fighter) then
					ScoreService.award(fighter.id, HILL.Points)
				end
			end
			addPoints(owner, 1)
		end
	end
end

-- For bots -------------------------------------------------------------------------------------------------------------
-- Where this fighter is needed, and whether that matters more than any fight on the way. Nil: go and fight.
function ModeService.goal(fighter: Types.Fighter): (Vector3?, boolean)
	local team = fighter.team
	if not running or not team then
		return nil, false
	end
	if mode.id == "KOTH" then
		local angle = fighter.id * 2.4 -- spread out over it
		return places[hillAt] + Vector3.new(math.cos(angle), 0, math.sin(angle)) * HILL.Radius * 0.45, false
	elseif mode.id == "CTF" and flags[1] and flags[2] then
		local own, theirs = flags[team], flags[3 - team]
		if theirs.carrier == fighter then
			return own.home, true
		elseif own.state == "Dropped" and flat(own.at - fighter.root.Position).Magnitude < 70 then
			return own.at, true
		elseif own.state == "Carried" then
			return nil, false -- after whoever has it, see `quarry`
		elseif fighter.id % 3 == 0 then
			return if own.state == "Home" then own.home else nil, false -- one in three stays at home
		elseif theirs.state ~= "Carried" then
			return theirs.at, flat(theirs.at - fighter.root.Position).Magnitude < 25
		end
	end
	return nil, false
end

-- The enemy who has this fighter's flag
function ModeService.quarry(fighter: Types.Fighter): Types.Fighter?
	local own = if fighter.team then flags[fighter.team] else nil
	return if own then own.carrier else nil
end

-- For MatchService and SpawnService --------------------------------------------------------------------------------------
-- May a fighter of this team appear here?
function ModeService.spawnable(team: number?, at: Vector3): boolean
	if not team then
		return true
	elseif mode.rounds then
		return (at.X > 0) == (team == 1) -- each side has its island
	elseif mode.id == "CTF" and flags[team] then
		return flat(at):Dot(flat(flags[team].home).Unit) > FLAG.SpawnBeyond
	elseif mode.id == "KOTH" and running then
		return flat(at - places[hillAt]).Magnitude > HILL.Radius + 16
	end
	return true
end

function ModeService.current(): ModeConfig.Mode
	return mode
end

-- Testing: the next matches are this one, nil for chance again
function ModeService.force(id: ModeConfig.ModeId?)
	forced = id
end

function ModeService.isForced(): boolean
	return forced ~= nil
end

function ModeService.clear()
	running = false
	for _, flag in flags do
		release(flag)
	end
	table.clear(flags)
	ring, hillLabel = nil, nil
	if folder then
		folder:Destroy()
		folder = nil
	end
	ArenaService.forbid(nil)
end

-- Picks what the next match will be. id: this and nothing else
function ModeService.choose(id: ModeConfig.ModeId?): ModeConfig.Mode
	ModeService.clear()
	mode = ModeConfig.Modes[id or forced or ModeConfig.next(mode.id, random:NextNumber())]
	scores = { 0, 0 }
	return mode
end

-- Sets everything up, before anybody spawns
function ModeService.begin()
	ModeService.clear()
	scores = { 0, 0 }
	held, hillOwner, contested, hillAt, round = 0, nil, false, 1, 1
	overtime, walkover = false, false
	ArenaService.extend(mode.id == "CTF")
	if mode.id == "KOTH" or mode.id == "CTF" then
		local made = Instance.new("Folder")
		made.Name = "Objectives"
		folder = made
		if mode.id == "KOTH" then
			local disk = disc("Hill", places[1], HILL.Radius, NEUTRAL, 0.55)
			hillLabel = label(disk, "HILL", NEUTRAL, 12)
			disk.Parent = made
			ring = disk
			ArenaService.forbid("CentralCollapse") -- it would take the hill away
		else
			for team, at in (Layout.flags or Layout.flagIslands.flags) do
				flags[team] = makeFlag(team, Vector3.new(at[1], at[2], at[3]), made)
			end
		end
		made.Parent = workspace
	end
	publish()
end

function ModeService.setRunning(on: boolean)
	running = on
	if on then
		hillMoves = now() + HILL.MoveEvery
		publish()
	end
end

-- A round of a duel is over. winner: nil if nobody won it.
function ModeService.endRound(winner: number?)
	if winner then
		addPoints(winner, 1)
	end
	local function result(own: number): string
		return `{scores[own]} - {scores[3 - own]}`
	end
	if not winner then
		announce(
			1,
			{ text = "Round drawn", style = "Big", detail = result(1) },
			{ text = "Round drawn", style = "Big", detail = result(2) }
		)
	elseif not ModeService.decided() then
		announce(
			winner,
			{ text = "Round won", style = "Big", detail = result(winner) },
			{ text = "Round lost", style = "Big", detail = result(3 - winner) }
		)
	end
end

function ModeService.nextRound()
	round += 1
	publish()
end

function ModeService.round(): number
	return round
end

-- The other side has gone home: the duel is won, whatever the score
function ModeService.forfeit(winner: number)
	scores[winner] = mode.limit
	walkover = true
	publish()
	announce(winner, { text = "They left", style = "Big", detail = "The duel is yours" }, { text = "Duel over", style = "Info" })
end

-- The clock has run out and nobody is ahead: now a small lead is enough. False if this mode has no such thing.
function ModeService.extraTime(): boolean
	local rules = mode.overtime
	if not rules or ModeConfig.leader(scores) then
		return false
	end
	overtime = true
	publish()
	local notice: Types.Notice = { text = "OVERTIME", style = "Event", detail = rules.goal }
	announce(1, notice, notice)
	return true
end

-- Has a team reached the limit, or in overtime the lead it needs?
function ModeService.decided(): boolean
	local rules = mode.overtime
	if overtime and rules and math.abs(scores[1] - scores[2]) >= rules.lead then
		return true
	end
	return mode.limit > 0 and (scores[1] >= mode.limit or scores[2] >= mode.limit)
end

-- Why the match is over. Duels have rounds, not a clock.
function ModeService.why(): "Time" | "Limit" | "Overtime" | "Left"
	return if walkover
		then "Left"
		elseif overtime and ModeService.decided() then "Overtime"
		elseif mode.rounds or ModeService.decided() then "Limit"
		else "Time"
end

function ModeService.scores(): { number }
	return table.clone(scores)
end

function ModeService.init()
	ArenaPlaces.watch(function()
		places = { Vector3.new(0, Layout.top, 0) }
		for _, island in Layout.outer do
			table.insert(places, Vector3.new(island.position[1], Layout.top, island.position[3]))
		end
	end)
	DamageService.Eliminated:Connect(function(elimination: DamageService.Elimination)
		local killer, victim = elimination.killer, elimination.victim
		if running and mode.id == "TDM" and killer and killer.team and killer.team ~= victim.team then
			addPoints(killer.team, 1)
		end
	end)
	GrappleService.Cut:Connect(function(fighter: Fighter)
		for _, flag in flags do
			if flag.carrier == fighter and fighter.alive then
				flag.at = fighter.root.Position
				drop(flag)
			end
		end
	end)
end

function ModeService.start()
	RunService.Heartbeat:Connect(function(dt)
		if not running or ModeService.decided() then
			return
		end
		local time = now()
		if mode.id == "KOTH" then
			stepHill(time, dt)
		end
		for _, flag in flags do
			stepFlag(flag, time)
		end
	end)
end

return ModeService
