--!strict
-- The icons as the menus show them: the same shapes, flat and without the dark outline
local Icons = require(script.Parent.Icons)

local SoftIcons = table.clone(Icons)

function SoftIcons.make(parent: Instance?, name: string, size: number, color: Color3, props: { [string]: any }?, plain: boolean?): Frame
	local icon = Icons.make(nil, name, size, color, props, plain ~= false)
	for _, part in icon:GetDescendants() do
		if part.Name == "Light" then
			part:Destroy()
		end
	end
	icon.Parent = parent
	return icon
end

return SoftIcons
