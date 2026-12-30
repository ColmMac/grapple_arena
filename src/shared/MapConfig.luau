--!strict
--[[
	The maps of the main game. A server has one of them for as long as it runs; the attribute `Map` of Workspace says which, or
	"Random" to let the server pick when it starts. Duels and the tutorial have places of their own and always look like Islands.

	Another map: a layout in shared/Layouts, its model in ServerStorage (default.project.json), and an entry here and in Order.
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
	model: string?, -- in ServerStorage; nil: it is workspace.Arena already
	look: Look?, -- nil: as the project file sets it
	rain: number?, -- drops a second round the camera
	without: { [string]: boolean }?, -- arena events that make no sense there
}

local rgb = Color3.fromRGB

MapConfig.Order = { "Islands", "City" } -- "Random" picks one of these

MapConfig.Maps = {
	Islands = { id = "Islands", name = "Sky Islands" },
	City = {
		id = "City",
		name = "Blackwater",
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
} :: { [string]: Map }

-- roll: 0 to 1
function MapConfig.pick(roll: number): string
	return MapConfig.Order[math.clamp(math.floor(roll * #MapConfig.Order) + 1, 1, #MapConfig.Order)]
end

return MapConfig
