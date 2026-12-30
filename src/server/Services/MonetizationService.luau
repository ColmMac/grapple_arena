--!strict
--[[
	Game passes and developer products, switched off until MonetizationConfig.Enabled is true. Sells cosmetics only.

	A product is confirmed to Roblox only once the cosmetics and the receipt's id are together in the data store. Anything else
	(no save loaded, the player has left, saving failed) answers NotProcessedYet, and Roblox asks again later, also on another
	server. The stored receipt ids make a repeated question harmless.
]]
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Config = require(Shared.MonetizationConfig)
local Net = require(Shared.Net)
local ProfileSchema = require(Shared.Util.ProfileSchema)
local ProgressionConfig = require(Shared.ProgressionConfig)

local DataService = require(script.Parent.DataService)

local MonetizationService = {}

local PASS_WAITS = { 0, 2, 5, 15 } -- a pass bought a second ago may not show up at the first question
local LOAD_LIMIT = 20

local function sellable(item: Config.Item): boolean
	if item.id == 0 or #item.grants == 0 then
		return false
	end
	for _, id in item.grants do
		if not ProgressionConfig.Cosmetics[id] then
			warn(`[Shop] {item.key} grants {id}, which does not exist; it is not sold`)
			return false
		end
	end
	return true
end

local function give(profile: any, item: Config.Item): boolean
	local new = false
	for _, id in item.grants do
		if not profile.owned[id] then
			profile.owned[id] = true
			new = true
		end
	end
	return new
end

local function thank(player: Player, item: Config.Item)
	if player.Parent then
		Net.fire(player, "Notify", { text = item.name, style = "Good", detail = "It is in your collection. Thank you!" })
	end
end

-- Products -------------------------------------------------------------------------------------------------------
local products: { [number]: Config.Item } = {}

local function processReceipt(receipt: any): Enum.ProductPurchaseDecision
	local later = Enum.ProductPurchaseDecision.NotProcessedYet
	local item = products[receipt.ProductId]
	if not item then
		warn(`[Shop] receipt for product {receipt.ProductId}, which is not in MonetizationConfig`)
		return later
	end
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local profile = if player then DataService.waitFor(player, LOAD_LIMIT) else nil
	if not player or not profile or not profile.saving then
		return later -- never hand anything to a stand-in profile: it would be gone tomorrow
	end
	local id = tostring(receipt.PurchaseId)
	local isNew = not table.find(profile.receipts, id)
	if isNew then
		local ok = DataService.update(player, function(current)
			table.insert(current.receipts, id)
			if #current.receipts > ProfileSchema.MAX_RECEIPTS then
				table.remove(current.receipts, 1)
			end
			give(current, item)
		end)
		if not ok then
			return later
		end
	end
	-- also for a receipt seen before: it may be in memory only, because saving failed the last time
	if not DataService.flush(player) then
		return later
	end
	if isNew then
		thank(player, item)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- Game passes ------------------------------------------------------------------------------------------------------
local function checkPass(player: Player, item: Config.Item, waits: { number })
	for _, seconds in waits do
		task.wait(seconds)
		if not player.Parent then
			return
		end
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, item.id)
		end)
		if ok and owns then
			local new = false
			DataService.update(player, function(profile)
				new = give(profile, item)
			end)
			if new then
				thank(player, item)
			end
			return
		end
	end
end

function MonetizationService.init()
	if not Config.Enabled then
		return
	end
	for _, item in Config.Products do
		if sellable(item) then
			products[item.id] = item
		end
	end
	MarketplaceService.ProcessReceipt = processReceipt

	local passes: { [number]: Config.Item } = {}
	for _, item in Config.GamePasses do
		if sellable(item) then
			passes[item.id] = item
		end
	end
	DataService.Loaded:Connect(function(player: Player)
		for _, item in passes do
			task.spawn(checkPass, player, item, { 0, 5 }) -- a second try, in case the first request failed
		end
	end)
	-- a client can fire this without having paid, so it only makes us ask Roblox again
	local asking: { [Player]: boolean } = {}
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
		local item = passes[passId]
		if item and bought and not asking[player] then
			asking[player] = true
			checkPass(player, item, PASS_WAITS)
			asking[player] = nil
		end
	end)
end

function MonetizationService.start() end

return MonetizationService
