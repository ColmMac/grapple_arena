--!strict
--[[
	Shows one screen at a time. A screen is built when it is shown and destroyed when it is left, so a hidden screen costs
	nothing and always starts from current data. What must survive (a chosen tab, a chosen weapon) is kept by its module.

	The root screen follows the match (Flow.luau); pages such as Settings are pushed on top of it and closed with back().
	Owns the state key MenuOpen: true while any screen is up, so the mouse is free and the fighter ignores the keys.
]]
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Signal = require(Shared.Util.Signal)
local State = require(script.Parent.Parent.State)
local Kit = require(script.Parent.Kit)
local Layout = require(script.Parent.Layout)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.Theme)

export type Screen = {
	-- Fills the frame. Returns what a gamepad selects first.
	build: (frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid) -> GuiObject?,
	shade: "Side" | "Full" | "Light" | "None", -- how much of the arena stays visible behind it
	overGame: boolean?, -- the display of the match stays on underneath
}

local Router = {}
Router.Changed = Signal.new() -- (name of the screen on top, or nil)

local screens: { [string]: Screen } = {}
local root: string? = nil
local pages: { string } = {}
local shown: { name: string, frame: Frame, maid: Maid.Maid }? = nil
local held = false -- see Router.hold
local stage: Frame
local shade: Frame
local shadeGradient: UIGradient

function Router.add(name: string, screen: Screen)
	screens[name] = screen
end

function Router.top(): string?
	return pages[#pages] or root
end

function Router.isOpen(): boolean
	return Router.top() ~= nil and not held
end

-- May the match display be seen?
function Router.showsGame(): boolean
	local top = Router.top()
	return root == nil and (top == nil or held or screens[top].overGame == true)
end

local SHADES = {
	Side = {
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.08),
			NumberSequenceKeypoint.new(0.42, 0.42),
			NumberSequenceKeypoint.new(1, 0.86),
		}),
		0,
	},
	Full = { NumberSequence.new(0.12, 0.3), 90 },
	Light = { NumberSequence.new(0.35, 0.5), 90 },
	None = { NumberSequence.new(1), 0 },
} :: { [string]: { any } }

local function close()
	if shown then
		local old = shown
		shown = nil
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(old.frame) then
			GuiService.SelectedObject = nil
		end
		old.maid:clean()
		old.frame:Destroy()
	end
end

local function focus(target: GuiObject?)
	if State.get("Device") == "Gamepad" and target and target.Parent then
		GuiService.SelectedObject = target
	end
end

local function build(slide: boolean)
	close()
	local name = if held then nil else Router.top()
	State.set("MenuOpen", name ~= nil)
	local screen = if name then screens[name] else nil
	if not name or not screen then
		shade.Visible = false
		Router.Changed:Fire(nil)
		return
	end
	local canvas = Root.canvas()
	local frame = Kit.frame(stage, { Name = name, Size = UDim2.fromScale(1, 1), SelectionGroup = true })
	-- the selection of a gamepad stays inside the screen
	for _, side in { "Up", "Down", "Left", "Right" } do
		(frame :: any)["SelectionBehavior" .. side] = Enum.SelectionBehavior.Stop
	end
	local maid = Maid.new()
	shown = { name = name, frame = frame, maid = maid }
	local look = SHADES[screen.shade]
	shade.Visible = screen.shade ~= "None"
	shadeGradient.Transparency = look[1]
	shadeGradient.Rotation = look[2]
	local first = screen.build(frame, canvas, maid)
	focus(first)
	if slide and not Theme.calm() then
		frame.Position = UDim2.fromOffset(if #pages > 0 then 28 else 0, if #pages > 0 then 0 else 18)
		Kit.tween(frame, Theme.Time.Normal, { Position = UDim2.new() }, Enum.EasingStyle.Quint)
	end
	maid:give(State.on("Device", function(device)
		if device == "Gamepad" and not GuiService.SelectedObject then
			focus(first)
		elseif device ~= "Gamepad" and GuiService.SelectedObject then
			GuiService.SelectedObject = nil
		end
	end))
	Router.Changed:Fire(name)
end

-- The screen the match asks for; nil shows the game. Pages opened from the old one are closed.
function Router.setRoot(name: string?)
	if name == root then
		return
	end
	root = name
	table.clear(pages)
	held = false
	build(true)
end

function Router.push(name: string)
	if Router.top() ~= name then
		table.insert(pages, name)
		build(true)
	end
end

function Router.back()
	if #pages > 0 then
		table.remove(pages)
		build(true)
	end
end

function Router.closePages()
	if #pages > 0 then
		table.clear(pages)
		build(true)
	end
end

function Router.pageCount(): number
	return #pages
end

-- Hides the screens for a moment without forgetting them: used while the touch buttons are being moved about
function Router.hold(on: boolean)
	if held ~= on then
		held = on
		build(false)
	end
end

function Router.isHeld(): boolean
	return held
end

function Router.init()
	local under = Root.layer("Shade", Theme.Order.Screens - 5, true)
	shade = Kit.frame(
		under,
		{ Name = "Shade", BackgroundColor3 = Theme.Color.Ink, Size = UDim2.fromScale(1, 1), Visible = false, Active = true }
	)
	shadeGradient = Kit.new("UIGradient", {}, shade)
	stage = Root.layer("Screens", Theme.Order.Screens)
	Root.Changed:Connect(function()
		if shown then
			build(false)
		end
	end)
end

return Router
