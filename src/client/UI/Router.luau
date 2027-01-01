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
local Kit = require(script.Parent.SoftKit)
local Layout = require(script.Parent.Layout)
local Root = require(script.Parent.Root)
local Theme = require(script.Parent.SoftTheme)

export type Screen = {
	-- Fills the frame. Returns what a gamepad selects first.
	build: (frame: Frame, canvas: Layout.Canvas, maid: Maid.Maid) -> GuiObject?,
	shade: "Home" | "Side" | "Full" | "Light" | "None", -- how much of the arena stays visible behind it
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
local foot: Frame -- darkens the stone at the feet of the avatar, behind the row of pages

function Router.add(name: string, screen: Screen)
	screens[name] = screen
end

function Router.top(): string?
	return pages[#pages] or root
end

-- The screen under the pages
function Router.root(): string?
	return root
end

function Router.isOpen(): boolean
	return Router.top() ~= nil and not held
end

-- May the match display be seen?
function Router.showsGame(): boolean
	local top = Router.top()
	return root == nil and (top == nil or held or screens[top].overGame == true)
end

-- The city stays visible behind everything; it only gets as dark as the words in front of it need
local SHADES = {
	Side = {
		transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.08),
			NumberSequenceKeypoint.new(0.22, 0.3),
			NumberSequenceKeypoint.new(0.42, 1),
			NumberSequenceKeypoint.new(1, 1),
		}),
		rotation = 0,
	},
	Full = { transparency = NumberSequence.new(0.32, 0.14), rotation = 90 },
	Light = { transparency = NumberSequence.new(0.4), rotation = 90 },
	None = { transparency = NumberSequence.new(1), rotation = 0 },
}

SHADES.Home = SHADES.Side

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
		shade.Visible, foot.Visible = false, false
		Router.Changed:Fire(nil)
		return
	end
	local canvas = Root.menus()
	local frame = Kit.frame(stage, { Name = name, Size = UDim2.fromScale(1, 1), SelectionGroup = true })
	-- the selection of a gamepad stays inside the screen
	for _, side in { "Up", "Down", "Left", "Right" } do
		(frame :: any)["SelectionBehavior" .. side] = Enum.SelectionBehavior.Stop
	end
	local maid = Maid.new()
	shown = { name = name, frame = frame, maid = maid }
	local look = SHADES[screen.shade]
	shade.Visible, foot.Visible = screen.shade ~= "None", screen.shade == "Home"
	shadeGradient.Transparency = look.transparency
	shadeGradient.Rotation = look.rotation
	local first = screen.build(frame, canvas, maid)
	focus(first)
	if slide and not Theme.calm() then
		frame.Position = UDim2.fromOffset(if #pages > 0 then 28 else 0, if #pages > 0 then 0 else 18)
		Kit.tween(frame, Theme.Time.Slow, { Position = UDim2.new() })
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
	-- here and not on the home screen itself, so that it reaches the edges of a phone with a notch
	foot = Kit.frame(under, {
		Name = "Foot",
		BackgroundColor3 = Theme.Color.Ink,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0.4),
		Visible = false,
	})
	Kit.new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.6, 0.15),
			NumberSequenceKeypoint.new(1, 0.02),
		}),
		Rotation = 90,
	}, foot)
	stage = Root.layer("Screens", Theme.Order.Screens, false, true)
	Root.Changed:Connect(function()
		if shown then
			build(false)
		end
	end)
end

return Router
