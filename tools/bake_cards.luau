--[[ lune run tools/bake_cards
	Turns build/assets/cards (written by tools/blender/cards.py) into assets/roblox/Cards.rbxm: ServerStorage.Cards, one
	StringValue per picture. src/server/Services/CardStore.luau makes images of them when the server starts.
]]
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Pack = require("./lib_pack")

local SOURCE = "build/assets/cards"
local LONGEST = 200000 -- characters in a StringValue
local folder = roblox.Instance.new("Folder")
folder.Name = "Cards"
local files = fs.readDir(SOURCE)
table.sort(files)
for _, file in files do
	local name = file:match("^(.+)%.bin$")
	if name then
		local value = roblox.Instance.new("StringValue")
		value.Name = name
		value.Value = Pack.encode64(Pack.zstd(fs.readFile(`{SOURCE}/{file}`)))
		assert(#value.Value <= LONGEST, `{name} is too large: {#value.Value} characters`)
		value.Parent = folder
		print(`{name}: {#value.Value // 1024} KB packed`)
	end
end
fs.writeFile("assets/roblox/Cards.rbxm", roblox.serializeModel({ folder }))
