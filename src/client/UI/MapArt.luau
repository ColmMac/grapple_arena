--!strict
--[[
	The pictures on the cards of the map vote: real ones, taken of the maps (assets/cards, tools/cards.sh). The server makes them
	when it starts (CardStore) and keeps them in ReplicatedStorage.Cards; one that is not ready yet appears as soon as it is.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maid = require(ReplicatedStorage:WaitForChild("Shared").Util.Maid)
local Kit = require(script.Parent.SoftKit)
local Theme = require(script.Parent.SoftTheme)

local MapArt = {}

-- Fills `parent` with the picture of a map, cut to its shape
function MapArt.show(parent: Instance, id: string, radius: number, maid: Maid.Maid)
	local back = Kit.frame(parent, { Name = "Back", BackgroundColor3 = Theme.Color.White, Size = UDim2.fromScale(1, 1) })
	Kit.gradient(back, Theme.Color.Surface, Theme.Color.Ink)
	Kit.round(back, radius)
	local shown = false
	local function put(photo: Instance)
		if shown or photo.Name ~= id or not photo:IsA("ImageLabel") then
			return
		end
		shown = true
		local copy = photo:Clone()
		Kit.set(copy, {
			Name = "Photo",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ScaleType = Enum.ScaleType.Crop,
		})
		Kit.round(copy, radius)
		copy.Parent = parent
	end
	local photos = ReplicatedStorage:FindFirstChild("Cards")
	if photos then
		maid:give(photos.ChildAdded:Connect(put))
		for _, photo in photos:GetChildren() do
			put(photo)
		end
	end
end

return MapArt
