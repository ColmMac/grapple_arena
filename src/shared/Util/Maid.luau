--!strict
-- Collects things to clean up together. Give it connections, instances, threads, functions or anything with Disconnect or Destroy.
local Maid = {}
Maid.__index = Maid

export type Maid = typeof(setmetatable({} :: { _jobs: { any } }, Maid))

function Maid.new(): Maid
	return setmetatable({ _jobs = {} :: { any } }, Maid)
end

function Maid.give<T>(self: Maid, job: T): T
	table.insert(self._jobs, job)
	return job
end

function Maid.clean(self: Maid)
	local jobs = self._jobs
	self._jobs = {}
	for i = #jobs, 1, -1 do
		local job = jobs[i]
		local kind = typeof(job)
		if kind == "function" then
			job()
		elseif kind == "RBXScriptConnection" then
			job:Disconnect()
		elseif kind == "Instance" then
			job:Destroy()
		elseif kind == "thread" then
			pcall(task.cancel, job)
		elseif kind == "table" then
			if job.Disconnect then
				job:Disconnect()
			elseif job.clean then
				job:clean()
			elseif job.Destroy then
				job:Destroy()
			end
		end
	end
end

return Maid
