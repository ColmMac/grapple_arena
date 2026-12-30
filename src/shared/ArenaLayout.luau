--!strict
-- Where everything is in the arena of this server: Layouts/Main.json, Layouts/Duel.json or Layouts/City.json
local Place = require(script.Parent.Place)

return (
	if Place.isDuel()
		then require(script.Parent.Layouts.Duel)
		elseif Place.map().id == "City" then require(script.Parent.Layouts.City)
		else require(script.Parent.Layouts.Main)
) :: any
