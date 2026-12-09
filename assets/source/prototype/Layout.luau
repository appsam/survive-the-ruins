--!strict

export type Building = {
	id: string,
	buildingType: string,
	exterior: "House" | "Storefront" | "Industrial",
	label: string,
	x: number,
	z: number,
	width: number,
	depth: number,
	yaw: number,
}

local buildings: { Building } = {
	{
		id = "S01-BL01",
		buildingType = "HOUSE",
		exterior = "House",
		label = "HOUSE 01",
		x = -84,
		z = 64,
		width = 28,
		depth = 24,
		yaw = 180,
	},
	{
		id = "S01-BL02",
		buildingType = "HOUSE",
		exterior = "House",
		label = "HOUSE 02",
		x = -40,
		z = 64,
		width = 28,
		depth = 24,
		yaw = 180,
	},
	{
		id = "S01-BL03",
		buildingType = "HOUSE",
		exterior = "House",
		label = "HOUSE 03",
		x = 48,
		z = 64,
		width = 28,
		depth = 24,
		yaw = 180,
	},
	{
		id = "S01-BL04",
		buildingType = "GROCERY",
		exterior = "Storefront",
		label = "GROCERY",
		x = -72,
		z = -36,
		width = 36,
		depth = 28,
		yaw = 0,
	},
	{
		id = "S01-BL05",
		buildingType = "REPAIR_SHOP",
		exterior = "Industrial",
		label = "REPAIR",
		x = -68,
		z = -88,
		width = 40,
		depth = 32,
		yaw = 90,
	},
	{
		id = "S01-BL06",
		buildingType = "WAREHOUSE",
		exterior = "Industrial",
		label = "WAREHOUSE",
		x = 8,
		z = -76,
		width = 44,
		depth = 32,
		yaw = 0,
	},
}

export type Node = { id: string, kind: "WOOD" | "STONE" | "SCRAP" | "ORE", x: number, z: number }
local nodes: { Node } = {
	{ id = "S01-WOOD-01", kind = "WOOD", x = -28, z = 100 },
	{ id = "S01-STONE-01", kind = "STONE", x = 28, z = 100 },
	{ id = "S01-SCRAP-01", kind = "SCRAP", x = -104, z = -8 },
	{ id = "S01-ORE-01", kind = "ORE", x = 104, z = 44 },
}

for _, building in buildings do
	table.freeze(building)
end
for _, node in nodes do
	table.freeze(node)
end

return table.freeze({
	id = "DEV-PROTO-07",
	size = 250,
	grid = 4,
	spawn = Vector3.new(0, 0, 100),
	recovery = Vector3.new(0, 0, 80),
	bossCenter = Vector3.new(84, 0, -72),
	gateCenter = Vector3.new(84, 0, -24),
	gateApproach = Vector3.new(84, 0, -8),
	buildings = table.freeze(buildings),
	nodes = table.freeze(nodes),
})
