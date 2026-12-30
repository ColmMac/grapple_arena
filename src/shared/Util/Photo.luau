--!strict
--[[
	Unpacks a picture written by tools/blender/cards.py: blocks of 8 x 8 cosines as in a JPEG, brightness at full size and the
	two colours at half. Pure: a buffer in, a buffer of red, green, blue, alpha out.
]]
local Photo = {}

local HEAD = 4 + 64 + 64 -- width, height, and what the numbers of a block are to be multiplied with, twice

-- WAVE[k * 8 + x + 1]: the cosine k at the place x
local WAVE = table.create(64)
for k = 0, 7 do
	for x = 0, 7 do
		WAVE[k * 8 + x + 1] = math.cos((2 * x + 1) * k * math.pi / 16) * (if k == 0 then math.sqrt(1 / 8) else 0.5)
	end
end

-- One plane as 32-bit numbers. at: where it begins in data. Also returns where the next one begins.
local function plane(data: buffer, at: number, steps: number, width: number, height: number, rest: () -> ()): (buffer, number)
	local out = buffer.create(width * height * 4)
	local across = width // 8
	local count = across * (height // 8)
	local rows = table.create(64, 0)
	for block = 0, count - 1 do
		local left, top = block % across * 8, block // across * 8
		-- first along the rows of the block, and only those with something in them
		local used = {}
		for v = 0, 7 do
			local any = false
			for x = 1, 8 do
				rows[v * 8 + x] = 0
			end
			for u = 0, 7 do
				local k = v * 8 + u
				local value = if k == 0
					then buffer.readi16(data, at + block * 2)
					else buffer.readi8(data, at + count * 2 + (k - 1) * count + block)
				if value ~= 0 then
					any = true
					value *= buffer.readu8(data, steps + k)
					for x = 1, 8 do
						rows[v * 8 + x] += value * WAVE[u * 8 + x]
					end
				end
			end
			if any then
				table.insert(used, v)
			end
		end
		for y = 0, 7 do
			local line = ((top + y) * width + left) * 4
			for x = 1, 8 do
				local sum = 0
				for _, v in used do
					sum += rows[v * 8 + x] * WAVE[v * 8 + y + 1]
				end
				buffer.writef32(out, line + (x - 1) * 4, sum)
			end
		end
		if block % 64 == 0 then
			rest()
		end
	end
	return out, at + count * 65
end

-- rest: called every now and then, so that it can wait a moment
function Photo.unpack(data: buffer, rest: (() -> ())?): (buffer, number, number)
	local pause = rest or function() end
	local width, height = buffer.readu16(data, 0), buffer.readu16(data, 2)
	local halfWide, halfHigh = width // 2, height // 2
	local bright, blue, red, at
	bright, at = plane(data, HEAD, 4, width, height, pause)
	blue, at = plane(data, at, 68, halfWide, halfHigh, pause)
	red = plane(data, at, 68, halfWide, halfHigh, pause)
	local out = buffer.create(width * height * 4)
	local function put(place: number, value: number)
		buffer.writeu8(out, place, math.clamp(math.round(value), 0, 255))
	end
	for y = 0, height - 1 do
		for x = 0, width - 1 do
			local i = (y * width + x) * 4
			local half = (y // 2 * halfWide + x // 2) * 4
			local l, b, r = buffer.readf32(bright, i) + 128, buffer.readf32(blue, half), buffer.readf32(red, half)
			put(i, l + 1.402 * r)
			put(i + 1, l - 0.344136 * b - 0.714136 * r)
			put(i + 2, l + 1.772 * b)
			buffer.writeu8(out, i + 3, 255)
		end
		pause()
	end
	return out, width, height
end

return Photo
