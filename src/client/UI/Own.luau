--!strict
--[[
	The player's own fighter, as the interface needs it: health, guard, state, weapon. Follows the character through respawns
	so that no screen has to. Values stay at something sensible while there is no character.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Maid = require(Shared.Util.Maid)
local Signal = require(Shared.Util.Signal)
local State = require(script.Parent.Parent.State)

local Own = {}
Own.Changed = Signal.new() -- (what: "Health" | "Guard" | "State" | "Protected" | "Weapon" | "Alive")
Own.id = Players.LocalPlayer.UserId
Own.alive = false
Own.health = 100
Own.maxHealth = 100
Own.guard = 100
Own.state = "Idle"
Own.protected = false
Own.weapon = nil :: string?
Own.character = nil :: Model?

local maid = Maid.new()

local function update(field: string, value: any, what: string)
	if (Own :: any)[field] ~= value then
		(Own :: any)[field] = value
		Own.Changed:Fire(what)
	end
end

local function follow(character: Model?)
	maid:clean()
	Own.character = character
	if not character then
		update("alive", false, "Alive")
		return
	end
	local ATTRIBUTES = { Guard = "guard", State = "state", Protected = "protected", Weapon = "weapon" }
	for attribute, field in ATTRIBUTES do
		local function read()
			local value = character:GetAttribute(attribute)
			if value ~= nil then
				update(field, value, attribute)
			end
		end
		maid:give(character:GetAttributeChangedSignal(attribute):Connect(read))
		read()
	end
	maid:give(character.AncestryChanged:Connect(function()
		if not character:IsDescendantOf(workspace) and Own.character == character then
			update("alive", false, "Alive")
		end
	end))
	-- the humanoid can arrive a moment after the model
	maid:give(task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		if not humanoid or Own.character ~= character then
			return
		end
		local function read()
			local health = humanoid.Health
			Own.maxHealth = math.max(humanoid.MaxHealth, 1)
			update("health", health, "Health")
			update("alive", health > 0, "Alive")
		end
		maid:give(humanoid.HealthChanged:Connect(read))
		read()
	end))
end

function Own.init()
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(follow)
	player.CharacterRemoving:Connect(function()
		follow(nil)
	end)
	follow(player.Character)
	State.on("Weapon", function(weapon)
		update("weapon", weapon, "Weapon")
	end)
end

return Own
