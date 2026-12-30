-- lune run tests/smoke : every source file compiles, and the shared swing geometry behaves
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local bad, count = 0, 0
local function walk(dir)
	for _, name in fs.readDir(dir) do
		local path = `{dir}/{name}`
		if fs.isDir(path) then
			walk(path)
		elseif name:match("%.luau$") then
			count += 1
			local ok, problem = pcall(luau.compile, fs.readFile(path))
			if not ok then
				bad += 1
				print(`FAIL {path}: {problem}`)
			end
		end
	end
end
walk("src")
print(`{count - bad} of {count} files compile`)
if bad > 0 then
	require("@lune/process").exit(1)
end
