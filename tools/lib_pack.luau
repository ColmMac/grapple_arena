-- Helpers shared by tools/bake.luau and tests/assets.luau
local serde = require("@lune/serde")

local Pack = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local CHAR, CODE = {}, {}
for i = 1, 64 do
	CHAR[i - 1] = ALPHABET:sub(i, i)
	CODE[ALPHABET:byte(i)] = i - 1
end

function Pack.encode64(raw: string): string
	local out = table.create(#raw // 3 + 1)
	for i = 1, #raw, 3 do
		local a, b, c = raw:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		table.insert(
			out,
			CHAR[n // 262144] .. CHAR[n // 4096 % 64] .. (if b then CHAR[n // 64 % 64] else "=") .. (if c then CHAR[n % 64] else "=")
		)
	end
	return table.concat(out)
end

function Pack.decode64(text: string): string
	local out = table.create(#text // 4)
	for i = 1, #text, 4 do
		local a, b, c, d = text:byte(i, i + 3)
		local n = CODE[a] * 262144 + CODE[b] * 4096 + (CODE[c] or 0) * 64 + (CODE[d] or 0)
		local bytes = string.char(n // 65536, n // 256 % 256, n % 256)
		table.insert(out, if CODE[c] == nil then bytes:sub(1, 1) elseif CODE[d] == nil then bytes:sub(1, 2) else bytes)
	end
	return table.concat(out)
end

-- Roblox only unpacks zstd frames that state their unpacked size; lune leaves it out, so add it to the header
function Pack.zstd(raw: string): string
	local packed = serde.compress("zstd", raw)
	local flags = packed:byte(5)
	assert(bit32.band(flags, 0xE3) == 0, "unexpected zstd header")
	return packed:sub(1, 4) .. string.char(bit32.bor(flags, 0x80)) .. packed:sub(6, 6) .. string.pack("<I4", #raw) .. packed:sub(7)
end

function Pack.unzstd(packed: string): string
	return serde.decompress("zstd", packed)
end

return Pack
