--!strict
-- Makes up names that look like the ones people pick on Roblox. No services.
local Usernames = {}

local LONGEST = 16 -- letters; nameplates cut names off after 18

local FIRST = {
	"Silent",
	"Frosty",
	"Lunar",
	"Cosmic",
	"Shadow",
	"Turbo",
	"Pixel",
	"Crimson",
	"Sneaky",
	"Golden",
	"Mystic",
	"Rapid",
	"Epic",
	"Icy",
	"Neon",
	"Lucky",
	"Stormy",
	"Royal",
	"Sleepy",
	"Hyper",
	"Toxic",
	"Solar",
	"Vivid",
	"Salty",
}
local SECOND = {
	"Fox",
	"Wolf",
	"Panda",
	"Ninja",
	"Dragon",
	"Taco",
	"Waffle",
	"Falcon",
	"Knight",
	"Tiger",
	"Otter",
	"Comet",
	"Raven",
	"Pickle",
	"Gamer",
	"Cookie",
	"Shark",
	"Viper",
	"Noodle",
	"Blaze",
	"Penguin",
	"Rider",
	"Koala",
	"Storm",
}
local PEOPLE = {
	"alex",
	"mia",
	"jayden",
	"leo",
	"ruby",
	"ethan",
	"lily",
	"noah",
	"zoe",
	"max",
	"chloe",
	"ryan",
	"ella",
	"lucas",
	"ivy",
	"tyler",
	"nina",
	"oscar",
	"maya",
	"finn",
	"jake",
	"luna",
	"sam",
	"kai",
}
-- Numbers with a meaning nobody wants to read above a head
local AVOID = { "69", "88", "14", "18", "13", "420", "666", "911", "187" }

local rng = Random.new()
local taken: { [string]: boolean } = {}

local function pick(list: { string }): string
	return list[rng:NextInteger(1, #list)]
end

local function digits(): string
	while true do
		local text = tostring(rng:NextInteger(10, if rng:NextNumber() < 0.5 then 99 else 9999))
		local fine = true
		for _, bad in AVOID do
			fine = fine and not text:find(bad, 1, true)
		end
		if fine then
			return text
		end
	end
end

local STYLES: { () -> string } = {
	function()
		return pick(FIRST) .. pick(SECOND) .. digits()
	end,
	function()
		return pick(FIRST) .. pick(SECOND)
	end,
	function()
		return `{pick(FIRST):lower()}_{pick(SECOND):lower()}{digits()}`
	end,
	function()
		return pick(PEOPLE) .. digits()
	end,
	function()
		return `{pick(PEOPLE)}_{pick(SECOND):lower()}`
	end,
	function()
		return `x{pick(SECOND)}_{pick(PEOPLE)}x`
	end,
	function()
		return `Itz{pick(FIRST)}{pick(SECOND)}`
	end,
}

-- A name this server has not given out before
function Usernames.new(): string
	while true do
		local name = STYLES[rng:NextInteger(1, #STYLES)]()
		if #name <= LONGEST and not taken[name] then
			taken[name] = true
			return name
		end
	end
end

return Usernames
