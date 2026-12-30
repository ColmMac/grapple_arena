--!strict
-- STUB. Owner: Blender and assets. The functions below are the agreed interface (docs/ARCHITECTURE.md); replace the bodies, keep the signatures.

local MeshStore = {}

function MeshStore.init() end

function MeshStore.start() end

-- True when every mesh was made or given up on
function MeshStore.ready(): boolean
	return true
end

function MeshStore.waitReady(timeout: number): boolean
	return true
end

return MeshStore
