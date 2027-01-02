--!strict
-- The only LocalScript. Starts everything in two steps: init() prepares, start() begins. A part that fails does not stop the others.
task.spawn(require(script:WaitForChild("OwnAvatar")).load) -- first in the queue: it is what the menu shows
local Place = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Place"))
while workspace:GetAttribute("Kind") == "Pending" or workspace:GetAttribute("Map") == "Vote" do
	task.wait() -- the server is not sure yet what it is for, or where
end
Place.apply() -- before anything reads the rules
workspace:GetAttributeChangedSignal("TeamSize"):Connect(Place.apply)
local State = require(script.State)
State.init()

-- Earlier entries may be used by later ones during init
local ORDER = {
	"AudioController",
	"SceneController",
	"CameraController",
	"MovementController",
	"InputController",
	"TouchController",
	"AnimationController",
	"CombatController",
	"GrappleController",
	"EffectsController",
	"ArenaController",
	"HealthPadController",
	"MapController",
	"DetailController",
	"MenuAvatar",
	"AwayController",
}

local parts: { { name: string, module: any } } = {}
local function load(name: string, source: Instance?)
	if not source then
		warn(`[Client] {name} is missing`)
		return
	end
	local ok, module = pcall(require, source)
	if ok then
		table.insert(parts, { name = name, module = module })
	else
		warn(`[Client] {name} did not load: {module}`)
	end
end
for _, name in ORDER do
	load(name, script.Controllers:FindFirstChild(name))
end
load("UI", script.UI:FindFirstChild("UIController"))

for _, step in { "init", "start" } do
	for _, part in parts do
		if part.module[step] then
			local ok, problem = pcall(part.module[step])
			if not ok then
				warn(`[Client] {part.name}.{step} failed: {problem}`)
			end
		end
	end
end
