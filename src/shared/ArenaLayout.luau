--!strict
-- Where everything is in the arena of this server: Layouts/Main.json or Layouts/Duel.json
local Place = require(script.Parent.Place)

return (if Place.isDuel() then require(script.Parent.Layouts.Duel) else require(script.Parent.Layouts.Main)) :: any
