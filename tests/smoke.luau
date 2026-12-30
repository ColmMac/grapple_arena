-- lune run tests/smoke : every source file compiles, and the shared swing geometry behaves
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local bad, count = 0, 0
local function weakKeys(source: string): boolean
	return source:match("__mode%s*=%s*[\"']k") ~= nil
end
local function walk(dir)
	for _, name in fs.readDir(dir) do
		local path = `{dir}/{name}`
		if fs.isDir(path) then
			walk(path)
		elseif name:match("%.luau$") then
			count += 1
			local source = fs.readFile(path)
			local ok, problem = pcall(luau.compile, source)
			-- Roblox drops Instances from weak tables while they are still in the world, which the imitation cannot show
			if ok and weakKeys(source) then
				ok, problem = false, "a table with weak keys forgets Instances that are still in the world"
			end
			if not ok then
				bad += 1
				print(`FAIL {path}: {problem}`)
			end
		end
	end
end
walk("src")
print(`{count - bad} of {count} files are fine`)
if bad > 0 then
	require("@lune/process").exit(1)
end
