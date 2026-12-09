--!strict

local Layout = require("./Layout")

local Map = {}
local colors = {
	ground = Color3.fromRGB(90, 98, 88),
	concrete = Color3.fromRGB(151, 156, 150),
	asphalt = Color3.fromRGB(59, 65, 65),
	stone = Color3.fromRGB(104, 112, 110),
	dark = Color3.fromRGB(43, 52, 53),
	white = Color3.fromRGB(227, 231, 215),
	amber = Color3.fromRGB(205, 160, 72),
	teal = Color3.fromRGB(71, 145, 135),
	rust = Color3.fromRGB(146, 74, 57),
}

local function model(parent: Instance, name: string): Model
	local result = Instance.new("Model")
	result.Name = name
	result.Parent = parent
	return result
end

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	at: CFrame,
	color: Color3,
	material: Enum.Material,
	collides: boolean
): Part
	local result = Instance.new("Part")
	result.Name = name
	result.Size = size
	result.CFrame = at
	result.Color = color
	result.Material = material
	result.Anchored = true
	result.CanCollide = collides
	result.CanTouch = false
	result.CanQuery = collides
	result.TopSurface = Enum.SurfaceType.Smooth
	result.BottomSurface = Enum.SurfaceType.Smooth
	result.Parent = parent
	return result
end

local function slab(
	parent: Instance,
	name: string,
	size: Vector3,
	at: Vector3,
	color: Color3,
	material: Enum.Material,
	collides: boolean
): Part
	return part(parent, name, size, CFrame.new(at), color, material, collides)
end

local function plaque(parent: Instance, text: string, width: number, at: CFrame, accent: Color3)
	local face = part(parent, "Plaque", Vector3.new(width, 2.5, 0.2), at, colors.dark, Enum.Material.Metal, false)
	local sign = Instance.new("SurfaceGui")
	sign.Face = Enum.NormalId.Back
	sign.PixelsPerStud = 30
	sign.Parent = face
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Text = text
	label.TextColor3 = accent
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = sign
end

type LootPoint = { number }

local function buildBuilding(parent: Instance, spec: Layout.Building)
	local building = model(parent, spec.id)
	local base = CFrame.new(spec.x, 0, spec.z) * CFrame.Angles(0, math.rad(spec.yaw), 0)
	local w, d = spec.width / 2, spec.depth / 2
	local house = spec.exterior == "House"
	local industrial = spec.exterior == "Industrial"
	local accent = if house then colors.teal elseif industrial then colors.amber else colors.rust
	local height = if industrial then 16 else 12
	local door = if house then 12 else 16
	local frontPanel = w - door / 2

	building:SetAttribute("BuildingType", spec.buildingType)
	building:SetAttribute("Exterior", spec.exterior)
	building:SetAttribute("Approach", base:PointToWorldSpace(Vector3.new(0, 0, d + 8)))
	building:SetAttribute("Interior", base.Position)
	building:SetAttribute("Doorway", base:PointToWorldSpace(Vector3.new(0, 0, d)))

	local function block(
		name: string,
		sx: number,
		sy: number,
		sz: number,
		x: number,
		y: number,
		z: number,
		color: Color3,
		material: Enum.Material,
		collides: boolean,
		roll: number?
	): Part
		return part(
			building,
			name,
			Vector3.new(sx, sy, sz),
			base * CFrame.new(x, y, z) * CFrame.Angles(0, 0, roll or 0),
			color,
			material,
			collides
		)
	end

	block("Floor", w * 2, 0.24, d * 2, 0, 0.12, 0, colors.concrete, Enum.Material.Concrete, true)
	block("EntryApron", door + 4, 0.12, 8, 0, 0.06, d + 4, colors.concrete, Enum.Material.Pavement, false)
	block("RearWall", w * 2, height, 1, 0, height / 2, -d + 0.5, colors.concrete, Enum.Material.Concrete, true)
	for _, side in { -1, 1 } do
		block(
			"SideWall",
			1,
			height,
			d * 2 - 2,
			side * (w - 0.5),
			height / 2,
			0,
			colors.stone,
			Enum.Material.Concrete,
			true
		)
		block(
			"FrontPier",
			frontPanel,
			height,
			1,
			side * (w - frontPanel / 2),
			height / 2,
			d - 0.5,
			colors.concrete,
			Enum.Material.Concrete,
			true
		)
		block("DoorTrim", 0.6, 8, 0.35, side * (door / 2 + 0.3), 4, d + 0.1, accent, Enum.Material.Metal, false)
		block(
			"FrontPanel",
			frontPanel - 1.5,
			3.5,
			0.2,
			side * (w - frontPanel / 2),
			6.5,
			d + 0.1,
			accent,
			Enum.Material.Metal,
			false
		)
	end
	block("Lintel", door, height - 8, 1, 0, (height + 8) / 2, d - 0.5, colors.stone, Enum.Material.Concrete, true)
	plaque(building, spec.label, door - 1, base * CFrame.new(0, height - 1.65, d + 0.25), colors.white)

	if house then
		for _, side in { -1, 1 } do
			block(
				"PitchedRoof",
				(w + 2) / math.cos(math.rad(17)),
				1,
				d * 2 + 4,
				side * (w + 2) / 2,
				height + 1.5,
				0,
				colors.dark,
				Enum.Material.Slate,
				true,
				math.rad(-side * 17)
			)
		end
	elseif industrial then
		block("LowBayRoof", w * 2 + 3, 1.2, d * 2 + 3, 0, height + 0.5, 0, colors.dark, Enum.Material.Metal, true)
		block("RaisedRoof", w + 3, 3, d * 2 + 3, -w / 2, height + 2.5, 0, accent, Enum.Material.Metal, true)
		block("LoadingHeader", door + 4, 0.45, 5, 0, 8, d + 2, accent, Enum.Material.Metal, false)
	else
		block("FlatRoof", w * 2 + 2, 1.2, d * 2 + 2, 0, height + 0.25, 0, colors.dark, Enum.Material.Concrete, true)
		block("Awning", w * 2 + 2, 0.65, 6, 0, 8, d + 2.5, accent, Enum.Material.Metal, false)
	end

	local loot = model(building, "LootSites")
	local function lootSites(kind: string, points: { LootPoint })
		for index, point in points do
			local slot = string.format("%s-%02d", kind, index)
			local container = kind == "CONTAINER"
			local heightStuds = if container then 1.6 else 0.12
			local track = part(
				loot,
				slot,
				Vector3.new(if container then 3 else 2.6, heightStuds, 2.6),
				base * CFrame.new(point[1], 0.25 + heightStuds / 2, point[2]),
				if container then accent else colors.white,
				Enum.Material.Metal,
				container
			)
			track:SetAttribute("LootSiteId", spec.id .. "-" .. slot)
			track:SetAttribute("Kind", kind)
		end
	end

	lootSites("FLOOR", if house then { { -6, 0 } } else { { -10, 4 }, { 10, 4 } })
	lootSites(
		"CONTAINER",
		if house
			then { { -9, -6 }, { 9, -6 } }
			elseif industrial then { { -15, -8 }, { 15, -8 }, { 0, -12 }, { -15, 7 }, { 15, 7 } }
			else { { -13, -8 }, { 0, -10 }, { 13, -8 } }
	)
end

local function buildNode(parent: Instance, node: Layout.Node)
	local resource = model(parent, node.id)
	resource:SetAttribute("NodeId", node.id)
	resource:SetAttribute("NodeType", node.kind)
	local x, z = node.x, node.z
	local function piece(
		name: string,
		size: Vector3,
		y: number,
		color: Color3,
		material: Enum.Material,
		yaw: number
	): Part
		return part(
			resource,
			name,
			size,
			CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), 0),
			color,
			material,
			true
		)
	end
	if node.kind == "WOOD" then
		piece("Trunk", Vector3.new(2, 8, 2), 4, Color3.fromRGB(98, 74, 57), Enum.Material.Wood, 0)
		piece("Canopy", Vector3.new(7, 6, 6), 9, colors.teal, Enum.Material.Grass, 25).Shape = Enum.PartType.Ball
	elseif node.kind == "SCRAP" then
		piece("BottomSheet", Vector3.new(5, 1.2, 4), 0.6, colors.stone, Enum.Material.CorrodedMetal, 15)
		piece("BentSheet", Vector3.new(3, 1.2, 3), 1.8, colors.rust, Enum.Material.CorrodedMetal, 50)
	else
		piece("Rock", Vector3.new(4, 3.5, 4), 1.25, colors.stone, Enum.Material.Rock, 32).Shape = Enum.PartType.Ball
		if node.kind == "ORE" then
			piece("Vein", Vector3.new(1.7, 1.5, 2.1), 2.6, colors.amber, Enum.Material.Metal, 32)
		end
	end
end

local function buildDistrict(map: Model)
	local roads = model(map, "Streets")
	slab(
		map,
		"Ground",
		Vector3.new(Layout.size, 2, Layout.size),
		Vector3.new(0, -1, 0),
		colors.ground,
		Enum.Material.Grass,
		true
	)
	slab(
		roads,
		"CrossStreet",
		Vector3.new(248, 0.1, 16),
		Vector3.new(0, 0.05, 0),
		colors.asphalt,
		Enum.Material.Asphalt,
		false
	)
	slab(
		roads,
		"MainStreet",
		Vector3.new(16, 0.12, 232),
		Vector3.new(0, 0.06, 0),
		colors.asphalt,
		Enum.Material.Asphalt,
		false
	)
	slab(
		roads,
		"ResidentialWalk",
		Vector3.new(200, 0.1, 10),
		Vector3.new(-4, 0.05, 36),
		colors.concrete,
		Enum.Material.Pavement,
		false
	)
	slab(
		roads,
		"ServiceWalk",
		Vector3.new(12, 0.1, 108),
		Vector3.new(-40, 0.05, -62),
		colors.concrete,
		Enum.Material.Pavement,
		false
	)
	for x = -112, 112, 16 do
		if x ~= 0 then
			slab(
				roads,
				"LaneMark",
				Vector3.new(5, 0.04, 0.35),
				Vector3.new(x, 0.13, 0),
				colors.amber,
				Enum.Material.SmoothPlastic,
				false
			)
		end
	end
	for _, side in { -124, 124 } do
		slab(
			map,
			"Boundary",
			Vector3.new(2, 18, 250),
			Vector3.new(side, 9, 0),
			colors.stone,
			Enum.Material.Concrete,
			true
		)
		slab(
			map,
			"Boundary",
			Vector3.new(246, 18, 2),
			Vector3.new(0, 9, side),
			colors.stone,
			Enum.Material.Concrete,
			true
		)
	end

	local start = model(map, "Start")
	slab(
		start,
		"GridPad",
		Vector3.new(24, 0.14, 24),
		Layout.spawn + Vector3.new(0, 0.07, 0),
		colors.stone,
		Enum.Material.Pavement,
		false
	)
	for offset = -12, 12, Layout.grid do
		slab(
			start,
			"GridLine",
			Vector3.new(0.13, 0.02, 24),
			Layout.spawn + Vector3.new(offset, 0.15, 0),
			colors.concrete,
			Enum.Material.SmoothPlastic,
			false
		)
		slab(
			start,
			"GridLine",
			Vector3.new(24, 0.02, 0.13),
			Layout.spawn + Vector3.new(0, 0.15, offset),
			colors.concrete,
			Enum.Material.SmoothPlastic,
			false
		)
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "PlayerSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(6, 0.28, 6)
	spawn.Position = Layout.spawn + Vector3.new(0, 0.14, 0)
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Color = colors.teal
	spawn.Parent = start

	local recovery = slab(
		start,
		"RecoverySupply",
		Vector3.new(4, 0.16, 4),
		Layout.recovery + Vector3.new(0, 0.08, 0),
		colors.teal,
		Enum.Material.Metal,
		false
	)
	recovery:SetAttribute("RecoverySiteId", "DEV-P07-RECOVERY-01")
	plaque(start, "START / RECOVERY", 15, CFrame.new(Layout.recovery + Vector3.new(0, 1.7, 3.5)), colors.white)
end

local function buildArena(map: Model)
	local arena = model(map, "BossArena")
	arena:SetAttribute("BossId", "ENEMY-BOSS-A")
	arena:SetAttribute("RegionId", "A")
	arena:SetAttribute("Center", Layout.bossCenter)

	slab(
		arena,
		"ArenaFloor",
		Vector3.new(60, 0.12, 88),
		Vector3.new(84, 0.06, -70),
		colors.asphalt,
		Enum.Material.Concrete,
		false
	)
	for _, x in { 52, 116 } do
		slab(
			arena,
			"ArenaSide",
			Vector3.new(4, 24, 92),
			Vector3.new(x, 12, -70),
			colors.stone,
			Enum.Material.Concrete,
			true
		)
	end
	slab(
		arena,
		"ArenaRear",
		Vector3.new(64, 24, 4),
		Vector3.new(84, 12, -116),
		colors.stone,
		Enum.Material.Concrete,
		true
	)
	for _, x in { 64, 104 } do
		slab(
			arena,
			"ArenaFront",
			Vector3.new(24, 24, 4),
			Vector3.new(x, 12, -24),
			colors.stone,
			Enum.Material.Concrete,
			true
		)
	end
	for _, diameter in { 36, 24, 12 } do
		local height = 0.13 + (36 - diameter) / 600
		local ring = part(
			arena,
			"ArenaMark",
			Vector3.new(0.04, diameter, diameter),
			CFrame.new(Layout.bossCenter + Vector3.new(0, height, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			if diameter == 24 then colors.asphalt else colors.amber,
			Enum.Material.SmoothPlastic,
			false
		)
		ring.Shape = Enum.PartType.Cylinder
	end
	plaque(arena, "REGION A / TRIAL ARENA", 23, CFrame.new(84, 24, -21.8), colors.amber)

	local barrier = model(arena, "ExpansionBarrier")
	barrier:SetAttribute("BarrierId", "DEV-P07-BARRIER-A")
	barrier:SetAttribute("RegionId", "A")
	slab(
		barrier,
		"Bulkhead",
		Vector3.new(16, 24, 4),
		Layout.gateCenter + Vector3.new(0, 12, 0),
		colors.rust,
		Enum.Material.CorrodedMetal,
		true
	)
	for _, x in { -6, 0, 6 } do
		part(
			barrier,
			"Brace",
			Vector3.new(2, 14, 0.25),
			CFrame.new(Layout.gateCenter + Vector3.new(x, 11, 2.15)) * CFrame.Angles(0, 0, math.rad(-12)),
			colors.amber,
			Enum.Material.Metal,
			false
		)
	end
	plaque(barrier, "CLEARANCE REQUIRED", 15, CFrame.new(84, 7, -21.6), colors.white)
end

function Map.build(): Model
	local root = Instance.new("Model")
	root.Name = Layout.id
	root:SetAttribute("MapId", Layout.id)
	root:SetAttribute("GridStuds", Layout.grid)
	root:SetAttribute("DevelopmentOnly", true)
	root:SetAttribute("GateApproach", Layout.gateApproach)
	root:SetAttribute("RegionAOpen", false)
	buildDistrict(root)

	local buildings = model(root, "Buildings")
	for _, spec in Layout.buildings do
		buildBuilding(buildings, spec)
	end
	local resources = model(root, "ResourceNodes")
	for _, node in Layout.nodes do
		buildNode(resources, node)
	end
	buildArena(root)
	return root
end

return table.freeze(Map)
