--!strict
-- Who beat whom, newest at the bottom. A handful of rows, used again and again.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local ModeConfig = require(Shared.ModeConfig)
local State = require(script.Parent.Parent.State)
local Format = require(script.Parent.Format)
local Icons = require(script.Parent.Icons)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Own = require(script.Parent.Own)
local Parts = require(script.Parent.Parts)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

local Color = Theme.Color
local STAY = 6 -- seconds

local KillFeed = {}

type Row = { line: Frame, edge: UIStroke, killer: TextLabel, icon: Frame, victim: TextLabel, until_: number }

local stage: Frame
local current: { frame: Frame, maid: Maid.Maid }? = nil
local active = false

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
	local compact = canvas.compact
	local rect = Layout.hud(canvas).feed
	local maid = Maid.new()
	local frame = Kit.frame(
		stage,
		{ Name = "KillFeed", Position = UDim2.fromOffset(rect.x, rect.y), Size = UDim2.fromOffset(rect.w, rect.h), ClipsDescendants = true }
	)
	current = { frame = frame, maid = maid }
	-- on a phone it hangs under the health on the left, otherwise under the table on the right
	Kit.pad(frame, 2)
	Kit.list(frame, "Y", if compact then 3 else 5, {
		HorizontalAlignment = if compact then Enum.HorizontalAlignment.Left else Enum.HorizontalAlignment.Right,
	})
	local count = if compact then 3 else 5
	local size = if compact then 11 else 14
	local height = if compact then 17 else 27
	local letters = if compact then 11 else 14
	local rows: { Row } = {}
	for _ = 1, count do
		local line = Kit.frame(frame, {
			Name = "Row",
			BackgroundColor3 = Color.Surface,
			BackgroundTransparency = 0.15,
			Size = UDim2.fromOffset(0, height),
			AutomaticSize = Enum.AutomaticSize.X,
			Visible = false,
		})
		Kit.round(line, if compact then 4 else 6)
		Kit.pad(line, size * 0.5, 0)
		Kit.list(line, "X", size * 0.45, { VerticalAlignment = Enum.VerticalAlignment.Center })
		local function label(order: number): TextLabel
			return Kit.text(line, "", size, {
				FontFace = Theme.Font.Strong,
				Size = UDim2.fromScale(0, 1),
				AutomaticSize = Enum.AutomaticSize.X,
				LayoutOrder = order,
			})
		end
		table.insert(rows, {
			line = line,
			edge = Kit.stroke(line, Color.Edge, 2),
			killer = label(1),
			icon = Kit.frame(line, { Size = UDim2.fromOffset(size * 1.3, size * 1.3), LayoutOrder = 2 }),
			victim = label(3),
			until_ = 0,
		})
	end
	local order = 0
	maid:give(State.KillFeed:Connect(function(entry)
		-- the oldest row makes room
		local row = rows[1]
		for _, other in rows do
			if other.until_ < row.until_ then
				row = other
			end
		end
		order += 1
		local mine = entry.killerId == Own.id or entry.victimId == Own.id
		row.until_ = os.clock() + STAY
		row.line.LayoutOrder = order
		row.edge.Color = if mine then Color.Gold else Color.Edge
		local killer = if entry.killerId ~= entry.victimId then entry.killer else nil
		row.killer.Visible = killer ~= nil
		row.killer.Text = Format.clip(killer or "", letters)
		-- in a team mode everybody but the player has the colour of their team, as in the table
		local one, other = ModeConfig.Teams[entry.killerTeam or 0], ModeConfig.Teams[entry.victimTeam or 0]
		row.killer.TextColor3 = if entry.killerId == Own.id then Color.Gold elseif one then one.color else Color.Text
		row.victim.Text = Format.clip(entry.victim, letters)
		row.victim.TextColor3 = if entry.victimId == Own.id then Color.Bad elseif other then other.color else Color.Muted
		row.icon:ClearAllChildren()
		local def = Parts.weapon(entry.weapon)
		local icon = if entry.cause == "Health" and def then def.id else entry.cause
		Icons.make(row.icon, icon, size * 1.3, if def then def.color else Color.Text)
		row.line.Visible = true
		if mine then
			Kit.pop(row.line, 1.12)
		end
	end))
	maid:give(task.spawn(function()
		while true do
			task.wait(0.5)
			local now = os.clock()
			for _, row in rows do
				if row.line.Visible and now > row.until_ then
					row.line.Visible = false
				end
			end
		end
	end))
end

function KillFeed.setActive(on: boolean)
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

function KillFeed.init()
	stage = Root.layer("KillFeed", Theme.Order.Hud + 1)
	Root.Changed:Connect(function()
		if active then
			build()
		end
	end)
end

return KillFeed
