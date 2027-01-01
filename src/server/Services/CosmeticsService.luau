--!strict
-- Buying and wearing cosmetics. The client only names an item; price, ownership and mastery are looked up here.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Config = require(Shared.ProgressionConfig)
local Net = require(Shared.Net)
local ProgressionRules = require(Shared.Util.ProgressionRules)
local Types = require(Shared.Types)

local DataService = require(script.Parent.DataService)
local FighterService = require(script.Parent.FighterService)

local CosmeticsService = {}

-- Slot -> attribute on the character. The skin is separate: it depends on the weapon.
local WORN = { Trail = "Trail", ElimEffect = "ElimEffect", Title = "Title", Inspect = "Inspect", Badge = "Badge" }
local BOT_CHANCE = 0.5 -- of a bot wearing something in a slot, so that people see what there is

local random = Random.new()

-- Everything except the skin, which only changes with the weapon model
local function accessories(fighter: Types.Fighter, profile: any)
	for slot, attribute in WORN do
		fighter.model:SetAttribute(attribute, ProgressionRules.worn(profile, slot))
	end
end

local function dressBot(fighter: Types.Fighter)
	local choices: { [string]: { string } } = {}
	for id, cosmetic in Config.Cosmetics do
		if cosmetic.price and (cosmetic.kind ~= "Skin" or cosmetic.weapon == fighter.weapon) then
			choices[cosmetic.kind] = choices[cosmetic.kind] or {}
			table.insert(choices[cosmetic.kind], id)
		end
	end
	for _, kind in { "Skin", "Trail", "ElimEffect" } do
		local list = choices[kind]
		if list and random:NextNumber() < BOT_CHANCE then
			fighter.model:SetAttribute(kind, list[random:NextInteger(1, #list)])
		end
	end
end

-- Writes the Skin, Trail, ElimEffect, Title, Inspect and Badge attributes on the character
function CosmeticsService.dress(fighter: Types.Fighter)
	if not fighter.player then
		dressBot(fighter)
		return
	end
	local profile = DataService.get(fighter.player)
	if profile then
		fighter.model:SetAttribute("Skin", ProgressionRules.worn(profile, `Skin:{fighter.weapon}`))
		accessories(fighter, profile)
	end
end

local function refresh(player: Player)
	local fighter = FighterService.ofPlayer(player)
	local profile = DataService.get(player)
	if fighter and profile then
		accessories(fighter, profile)
	end
end

-- ProgressionRules decides; this only makes sure there is a save to change
local function change(player: Player, rule: (profile: any) -> (boolean, string?)): (boolean, string?)
	local ok, message = false, "Your save has not loaded yet" :: string?
	DataService.update(player, function(profile)
		ok, message = rule(profile)
	end)
	return ok, message
end

function CosmeticsService.buy(player: Player, id: string): (boolean, string?)
	return change(player, function(profile)
		return ProgressionRules.buy(profile, id)
	end)
end

function CosmeticsService.equip(player: Player, id: string, on: boolean): (boolean, string?)
	local ok, message = change(player, function(profile)
		return ProgressionRules.equip(profile, id, on)
	end)
	if ok then
		refresh(player)
		if on and Config.Cosmetics[id].kind == "Skin" and FighterService.ofPlayer(player) then
			message = "You will see it when you next enter the arena"
		end
	end
	return ok, message
end

function CosmeticsService.init()
	Net.handle("BuyCosmetic", CosmeticsService.buy)
	Net.handle("EquipCosmetic", CosmeticsService.equip)
	-- Nothing but looks, so it is passed on as it is. Their own device has already shown it to them.
	Net.on("Inspect", function(player: Player)
		local fighter = FighterService.ofPlayer(player)
		if not fighter or not fighter.alive or fighter.state ~= "Idle" then
			return
		end
		for _, other in Players:GetPlayers() do
			if other ~= player then
				Net.fire(other, "CombatFx", { k = "Inspect", id = fighter.id } :: Types.CombatFx)
			end
		end
	end)
	-- a save that arrives after its owner has spawned
	DataService.Loaded:Connect(refresh)
end

function CosmeticsService.start() end

return CosmeticsService
