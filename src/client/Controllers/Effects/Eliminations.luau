--!strict
--[[
	How somebody goes out. The style comes from the cosmetic the winner wears (ProgressionConfig, field `style`); without one
	it is a burst in the colour of the weapon. A new style is one function here.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Pieces = require(script.Parent.Pieces)
local ProgressionConfig = require(ReplicatedStorage:WaitForChild("Shared").ProgressionConfig)

local rgb = Color3.fromRGB
type Style = { colors: { Color3 }, vanish: number, play: (Vector3, { Color3 }) -> () } -- vanish: seconds until the body is gone

local Styles: { [string]: Style } = {
	Default = {
		colors = { rgb(255, 214, 128) },
		vanish = 0.9,
		play = function(position, colors)
			Pieces.burst("Out", position, colors[1])
		end,
	},
	Shatter = {
		colors = { rgb(140, 214, 255), rgb(236, 250, 255), rgb(92, 150, 255) },
		vanish = 0.05,
		play = function(position, colors)
			Pieces.burst("GuardBreak", position, colors[1])
			Pieces.shards(position, 24, colors, 1.5, 30, 1.2)
		end,
	},
	Embers = {
		colors = { rgb(255, 128, 48) },
		vanish = 0.35,
		play = function(position, colors)
			Pieces.burst("Embers", position)
			Pieces.burst("HitHeavy", position, colors[1])
		end,
	},
	Petals = {
		colors = { rgb(255, 160, 196) },
		vanish = 0.3,
		play = function(position, colors)
			Pieces.burst("Petals", position)
			Pieces.burst("Blink", position, colors[1])
		end,
	},
	Lightning = {
		colors = { rgb(150, 190, 255) },
		vanish = 0.25,
		play = function(position, colors)
			Pieces.bolt(position - Vector3.new(0, 3, 0), 70, colors[1])
			Pieces.burst("Out", position, colors[1])
		end,
	},
	Frost = {
		colors = { rgb(186, 232, 255), rgb(240, 252, 255) },
		vanish = 0.2,
		play = function(position, colors)
			Pieces.burst("Frost", position)
			Pieces.shards(position, 14, colors, 1.3, 16, 1.5)
		end,
	},
	Confetti = {
		colors = { rgb(255, 208, 74) },
		vanish = 0.4,
		play = function(position, colors)
			Pieces.burst("Confetti", position)
			Pieces.burst("Blink", position, colors[1])
		end,
	},
}

local Eliminations = {}

-- effect: a cosmetic id, a style name, or nil. Returns the seconds after which the body should be gone.
function Eliminations.play(effect: string?, position: Vector3, weaponColor: Color3): number
	local cosmetic = if effect then ProgressionConfig.Cosmetics[effect] else nil
	local style = Styles[(cosmetic and cosmetic.style) or effect or ""]
	if not style then
		style = Styles.Default
		style.play(position, { weaponColor })
	else
		local colors = cosmetic and cosmetic.colors
		style.play(position, if colors and #colors > 0 then colors else style.colors)
	end
	return style.vanish
end

Eliminations.Styles = Styles
return Eliminations
