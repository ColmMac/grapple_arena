--!strict
-- Numbers and names as people read them. No services: tests/ui.luau runs it alone.
local Format = {}

-- 75 -> "1:15". Rounds up, so the clock shows 0:00 only when time really is out.
function Format.clock(seconds: number): string
	local whole = math.max(0, math.ceil(seconds - 1e-3))
	return string.format("%d:%02d", whole // 60, whole % 60)
end

-- 12345 -> "12,345"
function Format.number(value: number): string
	local whole = math.floor(math.abs(value) + 0.5)
	local text = tostring(whole)
	if whole >= 1e15 then
		return string.format("%s%.3g", if value < 0 then "-" else "", whole)
	end
	local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (if value < 0 and whole > 0 then "-" else "") .. out
end

-- 12345 -> "12.3K", for narrow places
function Format.short(value: number): string
	local size = math.abs(value)
	if size < 10000 then
		return Format.number(value)
	end
	for _, step in { { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } } do
		local unit, letter = step[1] :: number, step[2] :: string
		if size >= unit then
			-- cut, not rounded: 999,999 must not turn into 1000K
			local amount = math.floor(size / unit * 10) / 10
			local text = if amount >= 100 or amount % 1 == 0 then string.format("%d", amount) else string.format("%.1f", amount)
			return (if value < 0 then "-" else "") .. text .. letter
		end
	end
	return Format.number(value)
end

-- Cooldown numbers: whole seconds, with tenths once it is nearly ready
function Format.cooldown(seconds: number): string
	if seconds <= 0 then
		return ""
	elseif seconds < 1 then
		return string.format("%.1f", math.max(seconds, 0.1))
	end
	return tostring(math.ceil(seconds))
end

-- 0 means there is no place yet
function Format.place(place: number): string
	return if place > 0 then tostring(place) else "–"
end

function Format.ordinal(place: number): string
	if place <= 0 then
		return "–"
	end
	local last, two = place % 10, place % 100
	local ending = if two >= 11 and two <= 13
		then "th"
		elseif last == 1 then "st"
		elseif last == 2 then "nd"
		elseif last == 3 then "rd"
		else "th"
	return tostring(place) .. ending
end

function Format.percent(share: number): string
	return string.format("%d%%", math.floor(share * 100 + 0.5))
end

-- "RingOuts" -> "Ring outs", for statistics this version of the interface has no better name for
function Format.words(key: string): string
	local spaced = key:gsub("_", " "):gsub("(%l)(%u)", "%1 %2"):lower()
	return spaced:sub(1, 1):upper() .. spaced:sub(2)
end

-- Long names end in dots, so that one player cannot fill the screen
function Format.clip(text: string, most: number): string
	local length = utf8.len(text)
	if not length or length <= most then
		return text
	end
	return text:sub(1, utf8.offset(text, most) - 1) .. ".."
end

-- 3725 -> "1 h 2 min"
function Format.duration(seconds: number): string
	local minutes = math.floor(seconds / 60)
	if minutes < 1 then
		return `{math.floor(seconds)} s`
	elseif minutes < 60 then
		return `{minutes} min`
	end
	return `{minutes // 60} h {minutes % 60} min`
end

return Format
