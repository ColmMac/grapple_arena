--!strict
-- The icons as the menus show them: the same shapes without the dark outline
local Icons = require(script.Parent.Icons)

local SoftIcons = table.clone(Icons)

function SoftIcons.make(parent: Instance?, name: string, size: number, color: Color3, props: { [string]: any }?, plain: boolean?): Frame
	return Icons.make(parent, name, size, color, props, plain ~= false)
end

return SoftIcons
