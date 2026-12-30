--!strict
--[[
	Finds fighters by their id. Effects and sounds are told ids; this turns them into bodies. Entries are looked up when they
	are needed and thrown away when the body is gone, so there is nothing to connect or clean up.
]]
export type Entry = {
	id: number,
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	-- filled in by the effects that need them; they live and die with the body
	kit: any,
	motion: any,
}

local Roster = {}

local entries: { [number]: Entry } = {}
local folder: Instance?

local function valid(entry: Entry): boolean
	return entry.model.Parent ~= nil and entry.root.Parent ~= nil and entry.model:IsDescendantOf(workspace)
end

local function read(model: Instance): Entry?
	local id = model:GetAttribute("FighterId")
	local root = model:FindFirstChild("HumanoidRootPart")
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if typeof(id) == "number" and root and root:IsA("BasePart") and humanoid and model:IsA("Model") then
		return { id = id, model = model, root = root, humanoid = humanoid, kit = nil, motion = nil }
	end
	return nil
end

-- Reads the folder again. Call it a few times a second; new fighters are also found by get().
function Roster.refresh()
	folder = folder or workspace:FindFirstChild("Fighters")
	for id, entry in entries do
		if not valid(entry) or entry.model:GetAttribute("FighterId") ~= id then
			entries[id] = nil
		end
	end
	if not folder then
		return
	end
	for _, model in folder:GetChildren() do
		local id = model:GetAttribute("FighterId")
		if typeof(id) == "number" then
			local known = entries[id]
			-- a respawned fighter may stand next to its old body for a moment: the living one counts
			if not known or (known.model ~= model and known.humanoid.Health <= 0) then
				local entry = read(model)
				if entry then
					entries[id] = entry
				end
			end
		end
	end
end

function Roster.get(id: number?): Entry?
	if not id then
		return nil
	end
	local entry = entries[id]
	if entry and valid(entry) then
		return entry
	end
	Roster.refresh()
	return entries[id]
end

function Roster.all(): { [number]: Entry }
	return entries
end

return Roster
