--!strict
--[[
	Makes the pictures for the cards of the map vote when the server starts, so that nothing has to be uploaded: the same way
	and with the same permission ("Allow Mesh / Image APIs") as MeshStore. They travel packed in ServerStorage.Cards
	(tools/cards.sh). Finished ones are ImageLabels in ReplicatedStorage.Cards, named after their map; the cards show copies.
]]
local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Photo = require(ReplicatedStorage.Shared.Util.Photo)
local Place = require(ReplicatedStorage.Shared.Place)

local CardStore = {}

local FRAME_BUDGET = 0.004 -- seconds of unpacking before letting the server do something else
local folder: Folder

local function make(packed: string): Content
	local last = os.clock()
	local data = EncodingService:DecompressBuffer(EncodingService:Base64Decode(buffer.fromstring(packed)), Enum.CompressionAlgorithm.Zstd)
	local pixels, width, height = Photo.unpack(data, function()
		if os.clock() - last > FRAME_BUDGET then
			task.wait()
			last = os.clock()
		end
	end)
	local size = Vector2.new(width, height)
	local image = AssetService:CreateEditableImage({ Size = size })
	assert(image, "no memory for a picture")
	image:WritePixelsBuffer(Vector2.zero, size, pixels)
	local result, content = AssetService:CreateDataModelContentAsync(Content.fromObject(image))
	image:Destroy()
	assert(result == Enum.CreateContentResult.Success, tostring(result))
	return content
end

function CardStore.init()
	folder = Instance.new("Folder")
	folder.Name = "Cards"
	folder.Parent = ReplicatedStorage
end

function CardStore.start()
	local source = ServerStorage:FindFirstChild("Cards")
	if not source or not Place.votes() then
		return
	end
	task.spawn(function()
		for _, value in source:GetChildren() do
			if not table.find(Place.choices(), value.Name) then
				continue -- of the other kind of server
			end
			local ok, content = pcall(make, (value :: StringValue).Value)
			if ok then
				local label = Instance.new("ImageLabel")
				label.Name = value.Name
				label.ImageContent = content
				label.Parent = folder
			else
				warn(`[CardStore] No picture of {value.Name}: {content}`)
			end
		end
	end)
end

return CardStore
