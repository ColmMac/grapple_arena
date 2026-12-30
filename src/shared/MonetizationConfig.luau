--!strict
-- Things that could be sold for Robux. Cosmetic only: never damage, speed or any other advantage.
-- An id of 0 means "not created yet": the shop hides it. Create products on the Creator Hub and put their ids here.
return {
	Enabled = false,
	GamePasses = {} :: { { key: string, id: number, name: string, description: string, grants: { string } } },
	Products = {} :: { { key: string, id: number, name: string, description: string, grants: { string } } },
}
