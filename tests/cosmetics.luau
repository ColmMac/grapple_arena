--[[
	lune run tests/cosmetics      Needs build/GrappleArena.rbxl.

	The cosmetics screen of a real client in the imitated engine: every card in sight shows the thing itself, and it moves.
]]
local H = require("./harness") :: any
local Engine, check = H.Engine, H.check

H.boot({})
H.group("cards show the real thing", { "Cosmetics", "WeaponPreview", "CosmeticShow" }, function()
	local ann = H.join("Ann", { scripts = true })
	Engine.run(1)
	local gui = ann.player.PlayerGui
	local function press(name: string)
		local button = gui:FindFirstChild(name, true)
		assert(button, `there is no {name}`)
		if not button:IsA("GuiButton") then -- a button of Kit is a frame with the real one inside
			button = button:FindFirstChildWhichIsA("GuiButton", true)
		end
		ann:press(button)
	end
	press("High") -- a new player is asked for their graphics first
	Engine.run(0.4)
	press("Cosmetics")
	Engine.run(0.3)
	local grid = gui:FindFirstChild("Grid", true)
	assert(grid, "the screen did not open")
	-- This engine knows no grids: put one card of each kind in sight, and the rest far below
	local UDim2 = (require("@lune/roblox") :: any).UDim2
	local kinds, seen = {}, {}
	for _, card in grid:GetChildren() do
		local viewport = card:FindFirstChildWhichIsA("ViewportFrame", true)
		if viewport then
			local item = H.Progression.Cosmetics[card.Name]
			local kind = item.kind .. (item.style or "")
			seen[card.Name] = not kinds[kind]
			kinds[kind] = true
			card.Size = UDim2.fromOffset(150, 138)
			card.Position = UDim2.fromOffset(0, if seen[card.Name] then 100 else 4000)
		end
	end
	Engine.run(1)
	local moving, still, built = {}, 0, 0
	local before = {}
	for _, card in grid:GetChildren() do
		local viewport = card:FindFirstChildWhichIsA("ViewportFrame", true)
		if viewport then
			before[card.Name] = viewport.CurrentCamera.CFrame
			built += if viewport:FindFirstChildWhichIsA("BasePart", true) then 1 else 0
		end
	end
	Engine.run(0.5)
	for _, card in grid:GetChildren() do
		local viewport = card:FindFirstChildWhichIsA("ViewportFrame", true)
		if viewport and viewport:FindFirstChildWhichIsA("BasePart", true) then
			if (viewport.CurrentCamera.CFrame.Position - before[card.Name].Position).Magnitude > 0.01 then
				moving[card.Name] = true
			else
				still += 1
			end
		end
	end
	local count, cards, wanted = 0, 0, 0
	for _, on in seen do
		wanted += if on then 1 else 0
	end
	for _ in moving do
		count += 1
	end
	for _ in before do
		cards += 1
	end
	print(`  {cards} cards with a preview, {built} built so far, {count} turning`)
	check("there are previews", cards >= 20, cards)
	check("every kind has one", wanted == 12, wanted) -- a skin, a trail, six effects and four inspects
	check("those in sight are built, the others wait", built == wanted, `{built} of {wanted}`)
	check("and turn", count == wanted and still == 0, `{count} turn, {still} do not`)
	press("ElimLightning") -- the large look
	Engine.run(0.5)
	local stage = gui:FindFirstChild("Details", true).Stage:FindFirstChildWhichIsA("ViewportFrame", true)
	local bits = 0
	for _, d in stage:GetDescendants() do
		bits += if d:IsA("BasePart") then 1 else 0
	end
	check("the finisher is large beside them", bits == 23, bits)
end)
H.done()
