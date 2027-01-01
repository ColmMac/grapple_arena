--!strict
--[[
	The maps. Before every match people vote for one of those in Order; the attribute `Map` of Workspace says which it is now. A
	place file that has the name of a map there, instead of "Vote", stays on that one and holds no vote. The tutorial is always on
	the islands. Duels have small maps of their own, listed in Duels: there the vote before every duel and rematch is about those.

	Another map: a layout in shared/Layouts and in ArenaLayout, its model in ServerStorage (default.project.json), and an entry
	here and in Order. It then takes the next free slot of the vote. Its card shows assets/cards/<id>.jpg (tools/cards.sh).
	docs/ADDING_CONTENT.md
]]
local MapConfig = {}

export type Look = {
	Lighting: { [string]: any },
	Atmosphere: { [string]: any },
	Sky: { [string]: any },
	Bloom: { [string]: any },
	Grade: { [string]: any },
	SunRays: { [string]: any },
	Clouds: { [string]: any }?,
}
export type Map = {
	id: string,
	name: string,
	about: string, -- a line for its card
	model: string?, -- in ServerStorage; nil: it is workspace.Arena already
	look: Look?, -- nil: as the project file sets it
	rain: number?, -- drops a second round the camera; 0: a dry night. nil: MapController leaves the map alone
	without: { [string]: boolean }?, -- arena events that make no sense there
}

local rgb = Color3.fromRGB

MapConfig.Order = { "Islands", "City", "Park" } -- the vote, from left to right
MapConfig.Duels = { "Duel", "DuelCity", "DuelPark" } -- the same for duels, of every size
MapConfig.Slots = 3 -- cards in the vote; those without a map say that one is coming
MapConfig.Menu = "City" -- what lies behind the menus, whichever map is being played
-- On that map: where the camera of the home screen stands and what it looks at. Beside the clock tower, with the crane and the
-- roofs behind whoever stands there. MeshStore makes what is seen from here first.
MapConfig.Stage = { eye = Vector3.new(62, 178, -118), look = Vector3.new(-60, 165, -40) }

MapConfig.Maps = {
	Islands = { id = "Islands", name = "Sky Islands", about = "Floating rocks, long bridges and a long way down." },
	City = {
		id = "City",
		name = "Blackwater",
		about = "Rooftops, cranes and wet streets at night.",
		model = "CityArena",
		rain = 260,
		without = { CentralCollapse = true }, -- the square under the clock tower has nowhere to fall to
		look = {
			-- Night, but never so dark that an opponent is hard to see: the ambient light does that, the lanterns only colour it
			Lighting = {
				ClockTime = 0.6,
				GeographicLatitude = 34,
				Brightness = 1.7,
				ExposureCompensation = 0.35,
				Ambient = rgb(92, 102, 118),
				OutdoorAmbient = rgb(104, 118, 138),
				ColorShift_Top = rgb(14, 22, 34),
				ColorShift_Bottom = rgb(0, 0, 0),
				EnvironmentDiffuseScale = 0.45,
				EnvironmentSpecularScale = 0.85,
				ShadowSoftness = 0.35,
			},
			Atmosphere = {
				Density = 0.34,
				Offset = 0.12,
				Color = rgb(96, 112, 130),
				Decay = rgb(44, 54, 68),
				Glare = 0.1,
				Haze = 2.1,
			},
			Sky = { MoonAngularSize = 22, SunAngularSize = 0, StarCount = 300, CelestialBodiesShown = true },
			Bloom = { Intensity = 0.45, Size = 26, Threshold = 1.4 },
			Grade = { Saturation = -0.16, Contrast = 0.14, Brightness = 0.02, TintColor = rgb(232, 241, 255) },
			SunRays = { Intensity = 0.02, Spread = 0.5 },
			Clouds = { Cover = 0.78, Density = 0.62, Color = rgb(96, 106, 122) },
		},
	},
	Park = {
		id = "Park",
		name = "Hollowmere",
		about = "A dead fairground: swing off the big wheel.",
		model = "ParkArena",
		rain = 0,
		without = { CentralCollapse = true }, -- the plaza under the wheel is solid ground
		look = {
			-- Three in the morning: teal and foggy, a big moon, warm bulbs. As in the city the ambient light keeps people visible.
			Lighting = {
				ClockTime = 2.6,
				GeographicLatitude = 34,
				Brightness = 1.9,
				ExposureCompensation = 0.4,
				Ambient = rgb(84, 110, 112),
				OutdoorAmbient = rgb(96, 128, 130),
				ColorShift_Top = rgb(10, 30, 32),
				ColorShift_Bottom = rgb(0, 0, 0),
				EnvironmentDiffuseScale = 0.45,
				EnvironmentSpecularScale = 0.7,
				ShadowSoftness = 0.4,
			},
			-- thicker towards the horizon than at arm's length: a fighter 75 studs away, as far as the hook goes, stays clear
			Atmosphere = {
				Density = 0.36,
				Offset = 0.1,
				Color = rgb(84, 122, 122),
				Decay = rgb(36, 62, 66),
				Glare = 0.15,
				Haze = 2.3,
			},
			Sky = { MoonAngularSize = 26, SunAngularSize = 0, StarCount = 900, CelestialBodiesShown = true },
			Bloom = { Intensity = 0.55, Size = 28, Threshold = 1.3 },
			Grade = { Saturation = -0.08, Contrast = 0.14, Brightness = 0.02, TintColor = rgb(228, 246, 242) },
			SunRays = { Intensity = 0.02, Spread = 0.5 },
			Clouds = { Cover = 0.52, Density = 0.5, Color = rgb(78, 104, 106) },
		},
	},
	Duel = { id = "Duel", name = "Duel Islands", about = "Two islands, two bridges, one middle.", model = "DuelArena" },
} :: { [string]: Map }

-- The small maps of duels are lit like the big ones they are a piece of
MapConfig.Maps.DuelCity = {
	id = "DuelCity",
	name = "Blackwater Square",
	about = "Two quays and a square under the clock.",
	model = "DuelCityArena",
	rain = MapConfig.Maps.City.rain,
	without = MapConfig.Maps.City.without,
	look = MapConfig.Maps.City.look,
}
MapConfig.Maps.DuelPark = {
	id = "DuelPark",
	name = "Hollowmere Wheel",
	about = "Two shores and a small wheel between them.",
	model = "DuelParkArena",
	rain = MapConfig.Maps.Park.rain,
	without = MapConfig.Maps.Park.without,
	look = MapConfig.Maps.Park.look,
}

-- Who wins the vote. counts: map -> votes. The most votes; among equals, and if nobody voted, roll (0 to 1) decides.
-- among: what there was to choose from, Order if left out
function MapConfig.winner(counts: { [string]: number }, roll: number, among: { string }?): string
	local best, most = {}, 0
	for _, id in among or MapConfig.Order do
		local votes = counts[id] or 0
		if votes > most then
			best, most = {}, votes
		end
		if votes == most then
			table.insert(best, id)
		end
	end
	return best[math.clamp(math.floor(roll * #best) + 1, 1, #best)]
end

-- A map for a duel that nobody voted for: any of Duels but the last one. roll: 0 to 1
function MapConfig.draw(last: string?, roll: number): string
	local others = {}
	for _, id in MapConfig.Duels do
		if id ~= last then
			table.insert(others, id)
		end
	end
	return others[math.clamp(math.floor(roll * #others) + 1, 1, #others)]
end

return MapConfig
