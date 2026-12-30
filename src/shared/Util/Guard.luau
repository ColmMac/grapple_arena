--!strict
-- Checks for values that arrive from a client. Each maker returns a function that says whether a value is acceptable.
export type Check = (value: unknown) -> boolean

local Guard = {}

-- A finite number inside [low, high]. NaN and infinity never pass.
function Guard.number(low: number, high: number): Check
	return function(value)
		return typeof(value) == "number" and value == value and value >= low and value <= high
	end
end

function Guard.integer(low: number, high: number): Check
	return function(value)
		return typeof(value) == "number" and value == value and value >= low and value <= high and value % 1 == 0
	end
end

function Guard.string(maxLength: number): Check
	return function(value)
		return typeof(value) == "string" and #value <= maxLength
	end
end

function Guard.boolean(value: unknown): boolean
	return typeof(value) == "boolean"
end

function Guard.oneOf(choices: { string }): Check
	return function(value)
		return typeof(value) == "string" and table.find(choices, value) ~= nil
	end
end

function Guard.vector3(maxLength: number): Check
	return function(value)
		if typeof(value) ~= "Vector3" then
			return false
		end
		local length = (value :: Vector3).Magnitude
		return length == length and length <= maxLength
	end
end

-- Something solid in the world. Parts the server does not know arrive as nil and never pass.
function Guard.part(value: unknown): boolean
	return typeof(value) == "Instance" and (value :: Instance):IsA("BasePart")
end

function Guard.optional(check: Check): Check
	return function(value)
		return value == nil or check(value)
	end
end

-- A table with exactly these fields, each passing its check; unknown keys are refused.
function Guard.record(fields: { [string]: Check }): Check
	return function(value)
		if typeof(value) ~= "table" then
			return false
		end
		for key in value :: { [any]: any } do
			if typeof(key) ~= "string" or not fields[key] then
				return false
			end
		end
		for key, check in fields do
			if not check((value :: any)[key]) then
				return false
			end
		end
		return true
	end
end

return Guard
