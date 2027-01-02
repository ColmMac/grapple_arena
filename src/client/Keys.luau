--!strict
--[[
	Which key does what on a keyboard. The defaults are here; what the player changed is the setting "Keys" (action -> name of an
	Enum.KeyCode). InputController asks which action a key belongs to, the screens ask what to call it.
	The mouse buttons, walking, the scoreboard and the menu stay where they are, and so does everything on a gamepad.
]]
local UserInputService = game:GetService("UserInputService")

local State = require(script.Parent.State)

local Keys = {}

export type Action = { id: string, text: string, key: string }

Keys.Actions = {
	{ id = "Heavy", text = "Heavy attack", key = "R" },
	{ id = "Special", text = "Special", key = "Q" },
	{ id = "Grapple", text = "Grapple", key = "E" },
	{ id = "Dash", text = "Dash", key = "LeftShift" },
	{ id = "Jump", text = "Jump", key = "Space" },
	{ id = "Slide", text = "Slide", key = "C" },
	{ id = "Sprint", text = "Sprint", key = "LeftControl" },
	{ id = "Inspect", text = "Look at your weapon", key = "F" },
} :: { Action }

-- Walking, our menu and scoreboard, and what Roblox itself listens to
local TAKEN = {}
for name in
	string.gmatch("W A S D Up Down Left Right M Tab Escape Return KeypadEnter Slash Backquote LeftMeta RightMeta Print Unknown", "%S+")
do
	TAKEN[name] = true
end
local WORDS = {
	LeftShift = "Shift",
	RightShift = "Right Shift",
	LeftControl = "Ctrl",
	RightControl = "Right Ctrl",
	LeftAlt = "Alt",
	RightAlt = "Right Alt",
}

-- May an action have this key? Saved names come from outside, so they can be anything.
function Keys.allowed(name: any): boolean
	if
		typeof(name) ~= "string"
		or TAKEN[name]
		or name:match("^Button")
		or name:match("^DPad")
		or name:match("^Thumbstick")
		or name:match("^F%d")
	then
		return false
	end
	return (pcall(function()
		return (Enum.KeyCode :: any)[name].Name
	end))
end

-- The name of the key an action has now
function Keys.of(action: Action): string
	local own = (State.setting("Keys") or {})[action.id]
	return if Keys.allowed(own) then own else action.key
end

-- All of them: name of a key -> id of its action
function Keys.map(): { [string]: string }
	local map = {}
	for _, action in Keys.Actions do
		map[Keys.of(action)] = action.id
	end
	return map
end

-- The setting after an action got another key. Whatever had that key before takes the old one, so that nothing is left without.
function Keys.changed(id: string, name: string): { [string]: string }
	local new = {}
	local old: string? = nil
	for _, action in Keys.Actions do
		new[action.id] = Keys.of(action)
		if action.id == id then
			old = new[id]
		end
	end
	for other, key in new do
		if key == name and old then
			new[other] = old
		end
	end
	new[id] = name
	for _, action in Keys.Actions do -- only what differs is kept
		if new[action.id] == action.key then
			new[action.id] = nil
		end
	end
	return new
end

-- What is printed on it. Enum.KeyCode names places on an American keyboard; Roblox knows the letter on this one.
function Keys.label(name: string): string
	if #name == 1 or #name > 1 and not WORDS[name] and name ~= "Space" then
		local ok, printed = pcall(function()
			return UserInputService:GetStringForKeyCode((Enum.KeyCode :: any)[name])
		end)
		if ok and typeof(printed) == "string" and printed:match("%S") then
			return printed:upper()
		end
	end
	return WORDS[name] or (name:gsub("(%l)(%u)", "%1 %2"))
end

-- Texts name the key an action has by default ("Q", "Shift"). This gives the one it has now; anything else comes back as it was.
function Keys.now(text: string): string
	for _, action in Keys.Actions do
		if (WORDS[action.key] or action.key) == text then
			return Keys.label(Keys.of(action))
		end
	end
	return text
end

return Keys
