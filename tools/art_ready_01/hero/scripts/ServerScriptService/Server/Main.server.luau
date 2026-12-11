--!strict

local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Environment = require("./bootstrap/Environment")
local LocalStart = require("./bootstrap/LocalStart")
local ServerSession = require("./bootstrap/ServerSession")
local MemoryDataStore = require("./persistence/MemoryDataStore")
local Data = require("./config/RuntimeData")
local Inventory = require("./services/InventoryService")
local LocalReviveMock = require("./bootstrap/LocalReviveMock")
local VerticalWorld = require("./bootstrap/VerticalWorld")
local WorldService = require("./services/WorldService")
local Combat = require("./services/CombatService")
local Enemy = require("./services/EnemyService")
local Robot = require("./services/RobotService")
local Building = require("./services/BuildingService")
local Resource = require("./services/ResourceService")
local PublicView = require("./bootstrap/VerticalView")
local PathQueue = require("./simulation/PathQueue")
local SpatialIndex = require("./simulation/SpatialIndex")

Players.CharacterAutoLoads = false
if not Environment.localStudio(RunService:IsStudio(), RunService:IsRunMode(), game.GameId, game.PlaceId) then
	return
end
assert(Environment.validateData(), "invalid common data versions or rules")

local function unixMs(): number
	return DateTime.now().UnixTimestampMillis
end
local function newId(): string
	return HttpService:GenerateGUID(false)
end
local store = MemoryDataStore(unixMs)
local EngineFixture = require("./EngineFixture")
local MobileFixture = require("./MobileFixture")
local fixtureClock = EngineFixture.clock(os.clock)

local rules = Data.rules
local lightRange = 0
for _, def in Data.content.definitions do
	if def.id == "FAC-21" then lightRange = tonumber(def.stats.radiusStuds) or 0; break end
end
local prototypeMode = script:GetAttribute("MapProfile") == "PROTO10"
local assets = ServerStorage:WaitForChild("ServerAssets")
local source = if prototypeMode then assets.prototype["DEV-PROTO-07"] else assets.content04.RuinsDistrict
local map = source:Clone() :: Model
local fixture = prototypeMode and script:GetAttribute("Proto09StudioFixture") == true
local dayOneRoamers = if prototypeMode then LocalStart.dayOneRoamers(script:GetAttribute("Proto10DayOneRoamers")) else nil
local initialLoot, dayOneWalkerFacilityDamage = LocalStart.defenseProfile(if prototypeMode then script:GetAttribute("Proto10DefenseProfile") else nil)
local spawnLocation: SpawnLocation
if prototypeMode then
	local startArea = map:WaitForChild("Start")
	local recoveryMarker = startArea:WaitForChild("RecoverySupply") :: BasePart
	local recoveryId = recoveryMarker:GetAttribute("RecoverySiteId")
	assert(recoveryId == "DEV-P07-RECOVERY-01")
	recoveryMarker:SetAttribute("LootSiteId", recoveryId)
	for id, at in LocalStart.recoveryPoints do
		local marker = recoveryMarker:Clone()
		marker.Name, marker.Position = id, Vector3.new(at[1], recoveryMarker.Position.Y, at[2])
		marker:SetAttribute("RecoverySiteId", id)
		marker:SetAttribute("LootSiteId", id)
		marker.Parent = startArea
	end
	local wood: Model? = nil
	for _, instance in map:GetDescendants() do
		if instance:IsA("Model") and instance:GetAttribute("NodeId") == "S01-WOOD-01" then
			wood = instance
			break
		end
	end
	local woodTemplate = assert(wood, "prototype wood marker missing")
	local pivot = woodTemplate:GetPivot()
	for id, at in LocalStart.additionalWood do
		local marker = woodTemplate:Clone()
		marker.Name = id
		marker:SetAttribute("NodeId", id)
		marker:PivotTo(pivot + Vector3.new(at[1] - pivot.X, 0, at[2] - pivot.Z))
		marker.Parent = woodTemplate.Parent
	end
	spawnLocation = map.Start.PlayerSpawn :: SpawnLocation
else
	spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "PlayerSpawn"
	spawnLocation.Anchored = true
	spawnLocation.Transparency = 1
	spawnLocation.Duration = 0
	spawnLocation.Position = Vector3.zero
	spawnLocation.Parent = map
end
workspace:SetAttribute("ActiveMapName", map.Name)
local arenaFloor = (if prototypeMode then map.BossArena.ArenaFloor else map.Arenas.A) :: BasePart
local gate = if prototypeMode then map.BossArena.ExpansionBarrier else map.Gates.A
local function point(v: Vector3): SpatialIndex.Point return { x = v.X, y = v.Y, z = v.Z } end
local function vector(p: SpatialIndex.Point): Vector3 return Vector3.new(p.x, p.y, p.z) end
local spawn = point(spawnLocation.Position + Vector3.new(0, 3, 0))
spawnLocation.CanCollide = false
map.Parent = workspace

local view = Instance.new("Folder")
view.Name = "WorldView"
view:SetAttribute("Phase", "AWAITING_AUTHORITY")
view.Parent = workspace

local remotes = Instance.new("Folder")
remotes.Name = "CoreRemotes"
local command = Instance.new("RemoteEvent")
command.Name = "Command"
command.Parent = remotes
local commandResult = Instance.new("RemoteEvent")
commandResult.Name = "CommandResult"
commandResult.Parent = remotes
local stateSync = Instance.new("RemoteEvent")
stateSync.Name = "StateSync"
stateSync.Parent = remotes
local gameplayView = Instance.new("RemoteEvent")
gameplayView.Name = "GameplayView"
gameplayView.Parent = remotes

-- The prototype's physical map is anchored BasePart geometry. Moving actors do not rebuild it.
local navigationRevision = 0
local geometryConnections: { [BasePart]: { RBXScriptConnection } } = {}
local function watchGeometry(instance: Instance)
	if not instance:IsA("BasePart") or geometryConnections[instance] then return end
	local part = instance
	local blocking = part.Anchored and part.CanCollide
	if blocking then navigationRevision += 1 end
	local function changed()
		local nextBlocking = part.Anchored and part.CanCollide
		if blocking or nextBlocking then navigationRevision += 1 end
		blocking = nextBlocking
	end
	local connections: { RBXScriptConnection } = {}
	for _, property in { "CFrame", "Size", "CanCollide", "Anchored", "CollisionGroup" } do
		table.insert(connections, part:GetPropertyChangedSignal(property):Connect(changed))
	end
	geometryConnections[part] = connections
end
for _, instance in workspace:GetDescendants() do watchGeometry(instance) end
workspace.DescendantAdded:Connect(watchGeometry)
workspace.DescendantRemoving:Connect(function(instance)
	if not instance:IsA("BasePart") then return end
	local connections = geometryConnections[instance]
	if not connections then return end
	geometryConnections[instance] = nil
	for _, connection in connections do connection:Disconnect() end
	if instance.Anchored and instance.CanCollide then navigationRevision += 1 end
end)

local function computePath(
	from: SpatialIndex.Point, to: SpatialIndex.Point, done: PathQueue.Complete, profile: PathQueue.Profile?
): PathQueue.Cancel
	local path: Path? = nil
	local function release()
		local allocated = path
		path = nil
		if allocated then
			allocated:Destroy()
		end
	end

	local worker = task.defer(function()
		local ok, waypoints = pcall(function(): { PathQueue.Waypoint }?
			local computed = if profile == "ROBOT_WALK"
				then PathfindingService:CreatePath({ AgentCanJump = false })
				else PathfindingService:CreatePath()
			path = computed
			computed:ComputeAsync(Vector3.new(from.x, from.y, from.z), Vector3.new(to.x, to.y, to.z))
			if computed.Status ~= Enum.PathStatus.Success then
				return nil
			end
			local result: { PathQueue.Waypoint } = {}
			for _, waypoint in computed:GetWaypoints() do
				local position = waypoint.Position
				table.insert(result, {
					point = {
						x = position.X,
						-- The walk mesh supplies ground positions; the sweep follows the robot center.
						y = if profile == "ROBOT_WALK" then position.Y + 3
							elseif waypoint.Action == Enum.PathWaypointAction.Jump then position.Y else math.max(position.Y, 3),
						z = position.Z,
					},
					jump = waypoint.Action == Enum.PathWaypointAction.Jump,
				})
			end
			return result
		end)
		release()
		done(if ok then waypoints else nil)
	end)
	return function()
		pcall(task.cancel, worker)
		release()
	end
end


type Point = SpatialIndex.Point
local actors = Instance.new("Folder")
actors.Name = "Entities"
actors.Parent = view
local parts: { [string]: Part } = {}
local targets: { [string]: Instance } = {}
local sites: { VerticalWorld.Site } = {}
local outdoorFloorIds: {string} = {}

local function markedPosition(instance: Model | BasePart): Vector3
	if instance:IsA("Model") then
		local at = instance:GetBoundingBox().Position
		return Vector3.new(at.X, 3, at.Z)
	end
	return instance.Position + Vector3.new(0, 1, 0)
end
for _, instance in map:GetDescendants() do
	if not instance:IsA("BasePart") and not instance:IsA("Model") then continue end
	local loot, node = instance:GetAttribute("LootSiteId"), instance:GetAttribute("NodeId")
	if not prototypeMode and instance:GetAttribute("CandidateKind")=="Outdoor" then
		loot=instance.Name
		instance:SetAttribute("LootSiteId",loot)
		table.insert(outdoorFloorIds,instance.Name)
	end
	local id = loot or node
	if type(id) == "string" then
		targets[id] = instance
		local center = markedPosition(instance)
		local workPoint: Point? = nil
		if node and instance:IsA("Model") then
			local _, size = instance:GetBoundingBox()
			workPoint = point(center + Vector3.new(0, 0, size.Z / 2 + 1.5))
		end
		table.insert(sites, { id = id, point = point(center), loot = loot ~= nil, workPoint = workPoint })
	end
end
table.sort(sites, function(a, b) return a.id < b.id end)
local gateId = "DEV-P07-BARRIER-A"
targets[gateId] = gate
if not prototypeMode then targets.A, targets.B = map.Gates.A, map.Gates.B end
local bulkhead = (if prototypeMode then gate:WaitForChild("Bulkhead") else gate) :: BasePart
local gateCenter = Vector3.new(bulkhead.Position.X, 3, bulkhead.Position.Z)
local gateParts: { [BasePart]: { collide: boolean, transparency: number } } = {}
for _, instance in gate:GetDescendants() do
	if instance:IsA("BasePart") then
		gateParts[instance] = { collide = instance.CanCollide, transparency = instance.Transparency }
	end
end
local function inside(at: Point): boolean
	local boundary = if prototypeMode then 123 else 999
	return math.abs(at.x) < boundary and math.abs(at.z) < boundary and math.abs(at.y - 3) < 8
end
local function inArena(at: Point): boolean
	local function contains(floor: BasePart): boolean
		local offset = floor.CFrame:PointToObjectSpace(vector(at))
		return math.abs(offset.X) <= floor.Size.X / 2 and math.abs(offset.Z) <= floor.Size.Z / 2
	end
	return contains(arenaFloor) or (not prototypeMode and contains(map.Arenas.B))
end
local function regionAt(at: Point): "S" | "A" | "B" | "C" | "D"
	if prototypeMode then return if inArena(at) then "A" else "S" end
	if math.abs(at.x) <= 400 and math.abs(at.z) <= 400 then return "S" end
	if at.z < 0 then return if at.x < 0 then "A" else "B" end
	return if at.x < 0 then "C" else "D"
end
local function ignored(target: string?): { Instance }
	local list: { Instance } = { spawnLocation }
	for _, player in Players:GetPlayers() do
		if player.Character then table.insert(list, player.Character) end
	end
	local instance = if target then (targets[target] or parts[target]) else nil
	if instance then table.insert(list, instance) end
	return list
end
local function parameters(target: string?): RaycastParams
	local ray = RaycastParams.new()
	ray.RespectCanCollide = true
	ray.FilterDescendantsInstances = ignored(target)
	return ray
end
local function ground(at: Vector3): RaycastResult?
	return workspace:Raycast(at + Vector3.new(0, 2, 0), Vector3.new(0, -11, 0), parameters(nil))
end
local function placementFloor(at: Point, width: number, depth: number): number?
	if not inside(at) then return nil end
	local center = vector(at)
	local hit = ground(center)
	if not hit or hit.Normal.Y < 0.8 or not hit.Instance.Anchored then return nil end
	local y = hit.Position.Y
	if math.abs(at.y - y - 3) > 2 then return nil end
	-- Test the footprint interior so a shared grid edge does not count as overlap or sample the next floor.
	local halfWidth, halfDepth = width / 2 - 0.01, depth / 2 - 0.01
	local overlap = OverlapParams.new()
	overlap.RespectCanCollide = true
	overlap.FilterDescendantsInstances = ignored(nil)
	for _, x in { -halfWidth, halfWidth } do
		for _, z in { -halfDepth, halfDepth } do
			local corner = ground(center + Vector3.new(x, 0, z))
			if not corner or corner.Normal.Y < 0.8 or math.abs(corner.Position.Y - y) > 0.5 then return nil end
		end
	end
	local centerBox = CFrame.new(at.x, y + 2.06, at.z)
	if #workspace:GetPartBoundsInBox(centerBox, Vector3.new(halfWidth * 2, 4, halfDepth * 2), overlap) > 0 then return nil end
	return y + 3
end
local function obstruction(trace: Combat.Trace): number?
	local origin = Vector3.new(table.unpack(trace.origin))
	local direction = Vector3.new(table.unpack(trace.direction)) * trace.rangeStuds
	local hit = workspace:Raycast(origin, direction, parameters(nil))
	return if hit then hit.Distance else nil
end
local function line(from: Point, to: Point, target: string?): RaycastResult?
	local a, b = vector(from), vector(to)
	return if (a - b).Magnitude > 0.001 then workspace:Raycast(a, b - a, parameters(target)) else nil
end

local footprints: {[string]: {center:CFrame,size:Vector3}} = {}
if not prototypeMode then
	for _,house in map.Buildings:GetChildren() do
		if house:IsA("Model") then
			local center,size=house:GetBoundingBox()
			footprints[house.Name]={center=center,size=size}
		end
	end
end
local geometry: VerticalWorld.Geometry = {
	outdoorFloorIds=outdoorFloorIds,
	buildingContains=if prototypeMode then nil else function(id:string,at:Point)
		local house=footprints[id]
		if not house then return false end
		local pos=house.center:PointToObjectSpace(vector(at))
		return math.abs(pos.X)<=house.size.X/2 and math.abs(pos.Z)<=house.size.Z/2
	end,
	regionAt = regionAt,
	bArena = if prototypeMode then nil else point(Vector3.new(map.Arenas.B.Position.X,3,map.Arenas.B.Position.Z)),
	bBarrier = if prototypeMode then nil else { point = {x=map.Gates.B.Position.X,y=3,z=map.Gates.B.Position.Z}, workPoints = {
		point(map.Gates.B.Position * Vector3.new(1,0,1) + Vector3.new(-3,3,3)),
		point(map.Gates.B.Position * Vector3.new(1,0,1) + Vector3.new(3,3,3)),
	} },
	sites = sites, recoverySupply = if prototypeMode then LocalStart.supplies else nil, dayOneRoamers = dayOneRoamers, initialLoot = initialLoot,
	dayOneWalkerFacilityDamage = dayOneWalkerFacilityDamage,
	arenaCenter = point(Vector3.new(arenaFloor.Position.X, 3, arenaFloor.Position.Z)),
	barrier = { point = point(gateCenter), workPoints = {
		point(gateCenter + Vector3.new(-3, 0, 5)), point(gateCenter + Vector3.new(3, 0, 5)),
	} },
	inside = inside, inArena = inArena, floor = placementFloor, trace = obstruction,
	clear = function(from, to, target) return line(from, to, target) == nil end,
	sweep = function(from, to, jump)
		local a, b = vector(from), vector(to)
		if not inside(to) or (not jump and math.abs(a.Y - b.Y) > 3) then return false end
		local travel = b - a
		if travel.Magnitude <= 0.001 then return true end
		local hit = workspace:Blockcast(CFrame.new(a), Vector3.new(1.2, 1.5, 1.2), travel, parameters(nil))
		return hit == nil and ground(b) ~= nil
	end,
	terrainVersion = function() return navigationRevision end,
	barricade = function(from, to)
		local hit = line(from, to, nil)
		local id = if hit then hit.Instance:GetAttribute("BarricadeId") else nil
		return if type(id) == "string" then id else nil
	end,
}

local projected: WorldService.World? = nil
local function projectWorld(world: WorldService.World, live: typeof(VerticalWorld.new(nil :: never, nil :: never, nil :: never))?)
	if projected ~= world then
		actors:ClearAllChildren()
		table.clear(parts)
		projected = world
	end
	local open = world.region("A").status == "OPEN"
	map:SetAttribute("RegionAOpen", open)
	for part, source in gateParts do
		part.CanCollide = source.collide and not open
		part.Transparency = if open then 1 else source.transparency
	end
	if not prototypeMode then
		for _, id in {"A","B"} do
			local opened = world.region(if id == "A" then "A" else "B").status == "OPEN"
			local barrier = map.Gates[id]
			barrier.CanCollide, barrier.CanQuery, barrier.Transparency = not opened, not opened, if opened then 1 else 0
			map:SetAttribute("Region" .. id .. "Open", opened)
		end
	end
	local present: { [string]: boolean } = {}
	local function render(id: string, kind: string, at: Point, size: Vector3, color: Color3, collides: boolean): Part
		local part = parts[id]
		if part == nil then
			part = Instance.new("Part")
			part.Name = kind
			part.Anchored = true
			part.Color = color
			part.CanCollide = collides
			part.CanTouch = false
			part.CanQuery = collides
			part.Size, part.Position = size, vector(at)
			part:SetAttribute("EntityId", id)
			part.Parent = actors
			parts[id] = part
		elseif part.Position ~= vector(at) then
			part.Position = vector(at)
		end
		present[id] = true
		return part
	end
	for _, id in Building.ids(world) do
		local f = assert(Building.read(world, id))
		local kind = f.definitionId
		local part = render(id, kind, { x = f.x, y = f.y - 1.5, z = f.z },
			Vector3.new(f.width * rules.building.gridStuds, 3, f.depth * rules.building.gridStuds), Color3.fromRGB(108, 118, 100), true)
		part:SetAttribute("FacilityId", id)
		if kind == "FAC-06" or kind == "FAC-07" or kind == "FAC-08" then part:SetAttribute("BarricadeId", id) end
		part:SetAttribute("HP", f.hp)
		if kind == "FAC-21" then
			local light = part:FindFirstChildOfClass("PointLight")
			if not light then
				light = Instance.new("PointLight")
				light.Range = lightRange
				light.Brightness = 2
				light.Parent = part
			end
			local power = if live then live.power() else nil
			local flow = if power then power.consumption[id] else nil
			light.Enabled = f.hp > 0 and f.lightEnabled == true and flow ~= nil and flow.status == "POWERED"
		end
	end
	for _, id in Enemy.ids(world) do
		local enemy = assert(Enemy.read(world, id))
		local boss = enemy.population == "BOSS"
		local part = render(id, enemy.definitionId, enemy.position, if boss then Vector3.new(4, 5, 4) else Vector3.new(2.5, 4.5, 2),
			if boss then Color3.fromRGB(193, 80, 49) else Color3.fromRGB(135, 163, 82), false)
		part:SetAttribute("HP", enemy.hp)
		local cast=if boss then Enemy.telegraph(world,id) else nil
		part:SetAttribute("VisualAction", "ATTACK")
		part:SetAttribute("ActionSequence", if cast then cast.id else enemy.nextAttackAt)
		part:SetAttribute("CastPattern",if cast then cast.pattern else nil)
		part:SetAttribute("CastAim",if cast then vector(cast.aim) else nil)
		part:SetAttribute("CastRange",if cast then cast.rangeStuds else nil)
		local warning = part:FindFirstChild("AttackWarning") :: Part?
		if cast then
			if warning and warning:GetAttribute("CastId") == cast.id then continue end
			if warning then warning:Destroy() end
			local marker = Instance.new("Part")
			marker.Name = "AttackWarning"
			marker:SetAttribute("CastId", cast.id)
			marker:SetAttribute("ImpactAtActiveMs", cast.impactAtActiveMs)
			marker.Anchored, marker.CanCollide, marker.CanTouch, marker.CanQuery = true, false, false, false
			marker.Material, marker.Color, marker.Transparency = Enum.Material.Neon, Color3.fromRGB(255,163,42), .55
			local origin = Vector3.new(cast.origin.x,.28,cast.origin.z)
			local aim = Vector3.new(cast.aim.x,.28,cast.aim.z)
			local delta = aim-origin
			local direction = if delta.Magnitude > .001 then delta.Unit else Vector3.zAxis
			local range = cast.rangeStuds
			if cast.pattern == "SLAM" or (cast.pattern == "SWEEP" and delta.Magnitude == 0) then
				marker.Shape = Enum.PartType.Cylinder
				marker.Size = Vector3.new(.08,2*range,2*range)
				marker.CFrame = CFrame.new(aim)*CFrame.Angles(0,0,math.pi/2)
			elseif cast.pattern == "SWEEP" then
				-- The server accepts the entire forward semicircle, including both ends of its diameter.
				local side = Vector3.new(-direction.Z,0,direction.X)
				marker.Size = Vector3.new(range*2,.08,.18)
				marker.CFrame = CFrame.lookAt(origin,origin+direction)
				local previous = origin-side*range
				for index=1,16 do
					local angle = math.pi*index/16
					local tip = origin + range*(direction*math.sin(angle)-side*math.cos(angle))
					local segment = Instance.new("Part")
					segment.Name = "Arc"
					segment.Anchored, segment.CanCollide, segment.CanTouch, segment.CanQuery = true,false,false,false
					segment.Material, segment.Color, segment.Transparency = marker.Material, marker.Color, marker.Transparency
					segment.Size = Vector3.new(.18,.08,(tip-previous).Magnitude)
					segment.CFrame = CFrame.lookAt((previous+tip)/2,tip)
					segment.Parent = marker
					previous = tip
				end
			else
				local length = if cast.pattern=="DASH" then math.max(.1,math.min(delta.Magnitude,range)) else range
				marker.Size = Vector3.new(2*VerticalWorld.enemyHitRadiusStuds,.08,length)
				marker.CFrame = CFrame.lookAt(origin,origin+direction)*CFrame.new(0,0,-length/2)
			end
			marker.Parent=part
		elseif warning then warning:Destroy() end
	end
	for _, id in Robot.ids(world) do
		local robot = assert(Robot.readRobot(world, id))
		if robot.position then
			local part = render(id, robot.definitionId, robot.position, Vector3.new(2, 2, 2), Color3.fromRGB(67, 168, 167), false)
			part:SetAttribute("HP", robot.hp)
			part:SetAttribute("Activity", robot.activity)
		end
	end
	for _, id in Resource.dropIds(world.snapshot().slices.resources) do
		local drop = assert(Resource.readDrop(world, id))
		local p = drop.position
		local part = render(id, "Drop", { x = p[1], y = p[2] - 2, z = p[3] },
			Vector3.new(1.5, 1.5, 1.5), Color3.fromRGB(227, 188, 69), false)
		part:SetAttribute("DropId", id)
	end
	local terminated = world.takeRenderTerminals()
	for id, part in parts do
		if not present[id] then
			parts[id] = nil
			if terminated[id] or (part:GetAttribute("FacilityId") and world.read("facilities", "retired:" .. id) == "DESTROYED") then
				part.CanCollide, part.CanQuery = false, false
				part:SetAttribute("HP", 0)
				game:GetService("Debris"):AddItem(part, .65)
			else
				part:Destroy()
			end
		end
	end
end

type Binding = {
	player: Player, id: number, controller: ServerSession.Controller, closing: boolean, saving: boolean,
	characterNonce: string?, characterRemoving: RBXScriptConnection?, spawnWorker: thread?, live: typeof(VerticalWorld.new(nil :: never, nil :: never, nil :: never))?, model: Model?, viewSeq: number, nextPublic: number,
	deathConnection: RBXScriptConnection?, spawning: boolean, nextPositionSample: number,
}
local binding: Binding? = nil
local shuttingDown = false
local lastSecond: number? = nil
local lastPhase: string? = nil
local lastRevision: number? = nil
local lastViewNonce: string? = nil
local nextSavePoll = 0

local function setCharacterActive(player: Player, active: boolean)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		humanoid.WalkSpeed = if active then rules.world.initialSpeedStudsPerSec else 0
		local root = humanoid.RootPart
		if root then root.Anchored = not active end
	end
end

local function trackCharacter(entry: Binding)
	local character = entry.player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		local p = root.Position
		local facing = root.CFrame.LookVector
		entry.controller.trackPosition({ p.X, p.Y, p.Z }, math.atan2(facing.X, -facing.Z))
	end
end

local function bindCharacter(entry: Binding, request: ServerSession.CharacterPreparation): (boolean, (() -> boolean)?)
	local player = entry.player
	local world = entry.controller.world()
	local context = request.context
	local function valid(): boolean
		return binding == entry and not entry.closing and player.Parent == Players and request.isCurrent()
	end
	if world == nil or not valid() then return false, nil end
	local oldWorker = entry.spawnWorker
	if oldWorker and coroutine.status(oldWorker) ~= "dead" then pcall(task.cancel, oldWorker) end
	entry.spawnWorker = coroutine.running()
	entry.spawning = true
	setCharacterActive(player, false)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local ok = true
	if humanoid == nil or humanoid.Health <= 0 then
		player.RespawnLocation = spawnLocation
		ok = pcall(function() player:LoadCharacterAsync() end)
		character = player.Character
		humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	end
	entry.spawning, entry.spawnWorker = false, nil
	local root = if humanoid then humanoid.RootPart else nil
	if not ok or not valid() or character == nil or humanoid == nil or root == nil
		or not root:IsDescendantOf(character) then return false, nil end

	-- Applying placement/health and acknowledging readiness are non-yielding.
	setCharacterActive(player, false)
	local state = world.read("player", "state")
	local facing = if type(state) == "table" and type(state.facing) == "number" then state.facing else 0
	character:PivotTo(CFrame.new(table.unpack(request.position)) * CFrame.Angles(0, -facing, 0))
	humanoid.MaxHealth = rules.world.initialHP
	humanoid.Health = request.hp
	local function stillReady(): boolean
		return binding == entry and not entry.closing and player.Parent == Players and player.Character == character
			and humanoid.RootPart == root and humanoid.Health == request.hp and root.Anchored
	end
	if not stillReady() then return false, nil end
	entry.characterNonce, entry.model = context.sessionNonce, character
	if entry.deathConnection then entry.deathConnection:Disconnect() end
	entry.deathConnection = humanoid.Died:Once(function()
		if binding == entry and not entry.closing and player.Character == character
			and entry.characterNonce == context.sessionNonce and entry.controller.world() == world
			and world.context().phase == "ACTIVE" then
			trackCharacter(entry)
			setCharacterActive(player, false)
			if entry.controller.damage("HumanoidDied", rules.world.initialHP * 2) == "BLOCKED" then
				entry.characterNonce = nil
			end
		end
	end)
	return true, stillReady
end

local function safeRevivePosition(player: Player, position: { number }): { number }?
	local cast = RaycastParams.new()
	local overlap = OverlapParams.new()
	local ignore: { Instance } = { spawnLocation }
	if player.Character then table.insert(ignore, player.Character) end
	cast.FilterDescendantsInstances, overlap.FilterDescendantsInstances = ignore, ignore
	cast.RespectCanCollide, overlap.RespectCanCollide = true, true
	local origin = Vector3.new(table.unpack(position))
	local originPoint = point(origin)
	local world = if binding then binding.controller.world() else nil
	if not world or not inside(originPoint) then return nil end
	local arenaDeath = inArena(originPoint)
	if world.region(regionAt(originPoint)).status ~= "OPEN" then return nil end
	local function sameArea(candidate: Vector3): boolean
		local target = point(candidate)
		return inside(target) and regionAt(target) == regionAt(originPoint) and inArena(target) == arenaDeath
	end
	local offsets = { Vector3.zero, Vector3.new(4, 0, 0), Vector3.new(-4, 0, 0), Vector3.new(0, 0, 4), Vector3.new(0, 0, -4) }
	for _, offset in offsets do
		local at = origin + offset
		if not sameArea(at) then continue end
		local ground = workspace:Raycast(at + Vector3.new(0, 3, 0), Vector3.new(0, -14, 0), cast)
		if ground and ground.Instance.Anchored and ground.Normal.Y >= 0.65 then
			local center = ground.Position + Vector3.new(0, 3, 0)
			if sameArea(center) and math.abs(center.Y - at.Y) <= 5 and #workspace:GetPartBoundsInBox(CFrame.new(center), Vector3.new(3, 5, 3), overlap) == 0
				and (offset == Vector3.zero or workspace:Raycast(origin, center - origin, cast) == nil) then
				return { center.X, center.Y, center.Z }
			end
		end
	end
	return nil
end

local function publishView(entry: Binding)
	local world = entry.controller.world()
	if world == nil then return end
	local context, time, revision = world.context(), world.time(), world.revision()
	if lastViewNonce ~= context.sessionNonce then
		lastViewNonce = context.sessionNonce
		lastSecond, lastPhase, lastRevision = nil, nil, nil
	end
	local phase = context.phase
	local second = math.floor(time.activeTimeMs / 1000)
	if second ~= lastSecond then
		lastSecond = second
		entry.controller.publishSnapshot()
		view:SetAttribute("ActiveSeconds", second)
		view:SetAttribute("Day", time.day)
		view:SetAttribute("Period", time.period)
		Lighting.ClockTime = if time.period == "DAY" then 6 + 12 * time.periodProgress
			else (18 + 12 * time.periodProgress) % 24
	end
	if phase ~= lastPhase then
		lastPhase = phase
		setCharacterActive(entry.player, phase == "ACTIVE" and entry.characterNonce == context.sessionNonce)
		view:SetAttribute("Phase", phase)
		print("[CORE06][LOCAL_FAKE] phase", phase)
	end
	if revision ~= lastRevision or projected ~= world then
		lastRevision = revision
		projectWorld(world, entry.live)
		for _, id in { "S", "A", "B", "C", "D" } do
			view:SetAttribute("Region" .. id, world.region(id).status)
		end
	end
	local live = entry.live
	local now = os.clock()
	if live and (phase == "ACTIVE" or phase == "DEAD_PENDING") and now >= entry.nextPublic
		and not world.checkAuthority(context) and entry.player.Parent == Players then
		entry.nextPublic = now + 0.25
		entry.viewSeq += 1
		local public = PublicView.read(world, geometry, live, entry.viewSeq)
		public.rightsStatus = entry.controller.rightsStatus()
		gameplayView:FireClient(entry.player, public)
	end
	local model = entry.model
	local humanoid = if model then model:FindFirstChildOfClass("Humanoid") else nil
	local state = if phase == "ACTIVE" then world.read("player", "state") else nil
	if humanoid and type(state) == "table" and type(state.hp) == "number" then
		humanoid.Health = state.hp
		humanoid.WalkSpeed = entry.controller.speed()
	end
end

local function close(entry: Binding)
	entry.closing = true
	if entry.characterRemoving then entry.characterRemoving:Disconnect(); entry.characterRemoving = nil end
	if entry.deathConnection then entry.deathConnection:Disconnect(); entry.deathConnection = nil end
	if entry.spawnWorker then pcall(task.cancel, entry.spawnWorker); entry.spawnWorker = nil end
	local function releaseBinding()
		if binding ~= entry then return end
		actors:ClearAllChildren()
		table.clear(parts)
		projected, entry.live, binding = nil, nil, nil
	end
	local deadline = os.clock() + 8
	repeat
		local saved, failure = entry.controller.close()
		publishView(entry)
		if saved or (failure ~= "BUSY" and failure ~= "RETRY_PENDING" and failure ~= "UNAVAILABLE") then
			if entry.deathConnection then entry.deathConnection:Disconnect() end
			print("[CORE06][LOCAL_FAKE] close", if saved then "LEASE_RELEASED" else failure or "NOT_READY")
			releaseBinding()
			return
		end
		task.wait(0.1)
	until os.clock() >= deadline
	warn("[CORE06][LOCAL_FAKE] close SAVE_UNCONFIRMED")
	releaseBinding()
end

local sessionGeneration = 0
local function start(player: Player)
	while binding and binding.closing and not shuttingDown and player.Parent == Players do
		task.wait(0.1)
	end
	if shuttingDown or binding or player.Parent ~= Players then return end

	-- Local multi-client Studio may use negative synthetic Player.UserId values.
	local userId = if player.UserId > 0 then player.UserId else 9000000000000 - player.UserId
	local pendingEntry: Binding? = nil
	local controller = ServerSession.new({
		userId = userId, store = store, unixMs = unixMs, activeMs = fixtureClock.read,
		nextSessionGeneration = function()
			sessionGeneration += 1
			return sessionGeneration
		end,
		newId = newId, computePath = computePath, spawn = spawn,
		navigationVersion = function() return navigationRevision end,
		publish = function(sync) if player.Parent == Players then stateSync:FireClient(player, sync) end end,
		prepareCharacter = function(request, complete)
			task.defer(function()
				local entry = pendingEntry
				if entry == nil then
					complete(false)
					return
				end
				local ready, stillReady = bindCharacter(entry, request)
				complete(ready, stillReady)
			end)
		end,
		resolveProduct = if fixture then LocalReviveMock.resolve else function() return nil end,
		mockPurchase = if fixture then LocalReviveMock.purchase else nil,
		survival = true,
		gameplay = function(world)
			local live = VerticalWorld.new(world, geometry, newId)
			local entry = assert(pendingEntry)
			entry.live = live
			entry.nextPublic = 0
			projectWorld(world, live)
			return live
		end,
		resolveRevivePosition = function(position) return safeRevivePosition(player, position) end,
	})
	local entry: Binding = { player = player, id = userId, controller = controller, closing = false, saving = false,
		spawning = false, nextPositionSample = 0, viewSeq = 0, nextPublic = 0 }
	pendingEntry, binding = entry, entry
	entry.characterRemoving = player.CharacterRemoving:Connect(function(character)
		if binding == entry and not entry.closing and entry.model == character and not entry.spawning then
			entry.characterNonce, entry.model = nil, nil
			entry.controller.suspendCharacter()
			publishView(entry)
		end
	end)
	lastSecond, lastPhase, lastRevision = nil, nil, nil
	local deadline = os.clock() + 8
	local opened, failure = controller.acquire()
	while not opened and (failure == "BUSY" or failure == "UNAVAILABLE" or failure == "RETRY_PENDING" or failure == "LOCKED")
		and os.clock() < deadline and player.Parent == Players and not entry.closing do
		task.wait(0.1)
		opened, failure = controller.acquire()
	end
	if entry.closing or player.Parent ~= Players then return end
	if not opened then
		view:SetAttribute("Phase", "LOAD_FAILED")
		warn("[CORE06][LOCAL_FAKE] load", failure)
		close(entry)
		return
	end
	local world = assert(controller.world())
	publishView(entry)
	if not controller.activate() then close(entry); return end
	local _, capacity, occupancy = Inventory.readContainer(world, "bag")
	print("[CONTENT06][LOCAL] map", map.Name, "DAY 1 roaming target", dayOneRoamers or rules.difficulty.roamingTargets[1][2])
	print("[CORE06][LOCAL_FAKE] initialized", world.snapshot().status, "day", world.time().day,
		"bag", capacity or 0, "occupied", occupancy or 0)
	publishView(entry)
end

command.OnServerEvent:Connect(function(player, raw)
	local current = binding
	if current and current.player == player then
		trackCharacter(current)
		local reply, delivery = current.controller.handle(current.id, raw)
		publishView(current)
		MobileFixture.record(raw, reply)
		commandResult:FireClient(player, reply)
		if delivery == "FAILED" then
			warn("[CORE06][LOCAL_FAKE] commit receipt consumer failed at revision", reply.stateRevision)
		end
	else
		commandResult:FireClient(player, { v = 1, ok = false, code = "NOT_READY" })
	end
end)
stateSync.OnServerEvent:Connect(function(player, ...)
	local current = binding
	if select("#", ...) == 0 and current and current.player == player then
		current.controller.requestSnapshot(current.id)
	end
end)
remotes.Parent = ReplicatedStorage
if fixture then
	local damage = Instance.new("BindableEvent")
	damage.Name = "Proto09Damage"
	damage.Event:Connect(function(amount: number)
		local current = binding
		if current and not current.closing then
			trackCharacter(current)
			current.controller.damage("StudioCombat", amount)
			publishView(current)
		end
	end)
	damage.Parent = script
end

Players.PlayerAdded:Connect(start)
Players.PlayerRemoving:Connect(function(player)
	local current = binding
	if current and current.player == player and not current.closing then
		close(current)
	end
end)
game:BindToClose(function()
	shuttingDown = true
	local current = binding
	if current then close(current) end
end)

RunService.Heartbeat:Connect(function()
	local current = binding
	if current and not current.closing then
		local now = os.clock()
		local world = current.controller.world()
		if world then
			local context = world.context()
			if context.phase == "ACTIVE" then
				if now >= current.nextPositionSample and not current.spawning then
					current.nextPositionSample = now + 0.25
					local character = current.player.Character
					local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
					if current.characterNonce == context.sessionNonce and character == current.model
						and humanoid and humanoid.RootPart and humanoid.Health > 0 then
						trackCharacter(current)
					else
						current.characterNonce = nil
						current.controller.suspendCharacter()
					end
				end
			end
		end
		publishView(current)
		if not current.saving and now >= nextSavePoll then
			nextSavePoll = now + 1
			current.saving = true
			task.defer(function()
				local ok, failure = pcall(current.controller.save)
				current.saving = false
				if not ok then warn("[CORE06][LOCAL_FAKE] save exception", failure) end
			end)
		end
		current.controller.watchdog()
		publishView(current)
	end
end)
for _, player in Players:GetPlayers() do
	task.spawn(start, player)
end

EngineFixture.attach(script, {
    clock = fixtureClock,
    binding = function() return binding end,
    reconnect = function()
        local entry = assert(binding)
        assert(not entry.closing)
        close(entry)
        start(entry.player)
    end,
    revive = function(position)
        return safeRevivePosition(assert(binding).player, position)
    end,
})

MobileFixture.attach(script, function() return binding end, fixtureClock)


-- Private, unpublished Studio QA only. Set STRUIRobotSetup on the server to opt in.
task.spawn(function()
	repeat task.wait(.2) until workspace:GetAttribute("STRUIRobotSetup") == true
	local ok, why = pcall(function()
		assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0)
		local e = assert(binding, "no player binding")
		local w, live = assert(e.controller.world()), assert(e.live)
		assert(w.context().phase == "ACTIVE", "world not active")
		local power = require("./services/PowerService")
		local schema = require("./security/CommandSchema")
		local seq = 0
		local function commit(batch)
			local applied, reason = w.commit(w.context(),assert(batch))
			assert(applied,tostring(reason))
		end
		-- Use the product planners for setup without advancing the client's CommandRouter sequence.
		local function setupCommand(name,payload)
			seq += 1
			live.beforeCommand()
			local c=w.context()
			local parsed, issue = schema.parse({v=1,sessionNonce=c.sessionNonce,runId=c.runId,seq=seq,command=name,payload=payload})
			assert(parsed,name.." "..tostring(issue))
			local decision=live.planners[name](c,parsed.command,w)
			assert(decision.kind=="WRITE",name.." "..tostring(decision.code))
			commit(decision.batch)
            print("[DACT/plan]",name,w.revision())
		end
		local function at(x,y,z)
			assert(e.player.Character):PivotTo(CFrame.new(x,y,z))
			trackCharacter(e)
		end
		local function grant(kind,count,cost)
			local batch,err=Inventory.plan(w,{{kind="GRANT",contentId=kind,quantity=count,to="bag",cost=cost}},newId)
			assert(batch,kind.." "..tostring(err))
			commit(batch)
			for _,id in assert(Inventory.readContainer(w,"bag")).orderedSlotItemRefs do
				if assert(Inventory.readItem(w,id)).contentId==kind then return id end
			end
			error("granted item absent: "..kind)
		end
		local slots={{"FAC-20",0,0,2},{"FAC-17",-4,0,2},{"FAC-19",-1,-2,1},{"FAC-21",-2,2,1},{"FAC-01",-4,3,2}}
		local gx,gz
		for _,ox in {-64,-63,-62,-61,-60,-59,-58,-57,-56,-55,-54,-53,-52,-51,-50} do
			for _,oz in {-64,-63,-62,-61,-60,-59,-58,-57,-56,-55,-54,-53,-52,-51,-50} do
				local valid=true
				for _,spec in slots do
					local side=spec[4]*4
					local q={x=(ox+spec[2])*4+side/2,y=3,z=(oz+spec[3])*4+side/2}
					if not geometry.floor(q,side,side) or geometry.inArena(q) then valid=false break end
				end
				if valid and geometry.floor({x=ox*4+4,y=3,z=oz*4+14},8,9) and geometry.floor({x=ox*4+8,y=3,z=oz*4+17},3,3) then
					gx,gz=ox,oz break
				end
			end
			if gx then break end
		end
		assert(gx and gz,"no empty installation site")
		local built={}
		for _,spec in slots do
			local kind,x,z=spec[1],gx+spec[2],gz+spec[3]
			at(x*4-1,3,z*4-1)
			if kind=="FAC-01" then
				grant("MAT-01",16,nil)
                grant("MAT-03",6,nil)
				setupCommand("Build.PlaceDirect",{recipeId="RECIPE-FAC-01",gridX=x,gridZ=z,rotation=0})
			else
				setupCommand("Build.PlaceItem",{itemId=grant(kind,1,{["MAT-03"]=1}),gridX=x,gridZ=z,rotation=0})
			end
			for _,id in Building.ids(w) do
				local f=assert(Building.read(w,id))
				if f.gridX==x and f.gridZ==z then built[kind]=f break end
			end
			assert(built[kind],"missing "..kind)
		end
		local gen,battery,station,producer,storage=built["FAC-17"],built["FAC-19"],built["FAC-20"],built["FAC-21"],built["FAC-01"]
		at(gen.x-2,gen.y,gen.z)
		grant("FUEL-01",10,nil)
		setupCommand("Facility.TransferFuel",{facilityId=gen.id,direction="DEPOSIT",quantity=10})
		at(producer.x-2,producer.y,producer.z)
		if not producer.lightEnabled then setupCommand("Facility.SetLight",{facilityId=producer.id,enabled=true}) end
		workspace:SetAttribute("DWLightPoint",Vector3.new(producer.x,producer.y,producer.z))
		local id=newId()
		local created=assert(Robot.planCreate(w,id,"BOT-01"))
		local fresh=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId="BOT-01",robotId=id,quantity=1}},newId))
		table.move(fresh.plans,1,#fresh.plans,#created.plans+1,created.plans)
		commit(created)
		local _,portable=Inventory.readRobotLocation(w,id)
		local dock={x=station.x,y=station.y,z=station.z+station.depth*2+2}
		local waitAt={x=dock.x,y=dock.y,z=dock.z+4}
		local from={x=waitAt.x+4,y=waitAt.y,z=waitAt.z+3}
		local observer={x=waitAt.x+2,y=waitAt.y,z=waitAt.z-1}
		at(observer.x,observer.y,observer.z)
		setupCommand("Robot.Place",{robotItemId=assert(portable),position={from.x,from.y,from.z}})
		local spent=assert(power.planConsumeRobot(w,id,"BOT-01",450000,0))
		commit({expectedRevision=w.revision(),plans={spent}})
		projectWorld(w,live)
		assert(geometry.sweep(from,waitAt,false) and geometry.sweep(waitAt,dock,false),"charge corridor blocked")
		workspace:SetAttribute("STRUIRobotId",id)
		workspace:SetAttribute("STRUIChargerId",station.id)
		workspace:SetAttribute("STRUIBatteryId",battery.id)
		workspace:SetAttribute("STRUIWorkbench",storage.id)
		workspace:SetAttribute("STRUIProducerId",producer.id)
		workspace:SetAttribute("STRUIRobotObserver",Vector3.new(observer.x,observer.y,observer.z))
		workspace:SetAttribute("STRUIRobotReady","AWAITING_POWER")
		local deadline=os.clock()+35
		repeat task.wait(.1) until power.readBattery(w,battery.id)>0 or os.clock()>deadline
		assert(power.readBattery(w,battery.id)>0,"battery not accumulating: unpause fixture clock")
		workspace:SetAttribute("STRUIRobotInitialE",power.readRobotEnergy(w,id,"BOT-01")/power.unitsPerE)
		workspace:SetAttribute("STRUIBatteryInitialE",power.readBattery(w,battery.id)/power.unitsPerE)
		publishView(e)
	end)
	workspace:SetAttribute("STRUIRobotReady",if ok then "READY" else tostring(why))
	print("[D UI studio fixture] Robot setup",workspace:GetAttribute("STRUIRobotReady"))
end)

-- Unpublished QA copy only. Append at Main EOF after the existing mobile fixture.
do
	local craftQA = require("./services/CraftingService")
	local busy = false
	local function note(text)
		workspace:SetAttribute("STRUIEquipmentReady", text)
		print("[STR-UI-QA][equipment]", text)
	end
	local function prepare(phase)
		local entry = assert(binding, "player binding missing")
		local w = assert(entry.controller.world(), "world missing")
		local ctx = w.context()
		assert(ctx.phase == "ACTIVE", "start in an active run")
		local function stack(content)
			local bag = assert((Inventory.readContainer(w, "bag")))
			local total = 0
			for _, ref in bag.orderedSlotItemRefs do
				local it = assert(Inventory.readItem(w, ref))
				if it.contentId == content then total += it.quantity end
			end
			return total
		end
		local function commitGrants(ops)
			if #ops == 0 then return end
			local batch, reason = Inventory.plan(w, ops, newId)
			assert(batch, "inventory prep: " .. tostring(reason))
			assert(w.commit(w.context(), batch), "inventory prep commit failed")
		end
		if phase == "armor" then
			if stack("ARMOR-04") == 0 then
				commitGrants({{kind="GRANT",to="bag",contentId="ARMOR-04",quantity=1}})
			end
			note("ARMOR_READY")
		elseif phase == "partial" then
			local current = stack("AMMO-03")
			assert(current <= 68, "repeat in a fresh Play with at most 68 AMMO-03")
			local grants = {}
			if current < 68 then table.insert(grants,{kind="GRANT",to="bag",contentId="AMMO-03",quantity=68-current}) end
			if stack("MEC-11") == 0 then table.insert(grants,{kind="GRANT",to="bag",contentId="MEC-11",quantity=1}) end
			local bench
			for _, id in Building.ids(w) do
				local f = Building.read(w,id)
				if f and f.definitionId == "FAC-03" then bench=f break end
			end
			if not bench and stack("FAC-03") == 0 then
				table.insert(grants,{kind="GRANT",to="bag",contentId="FAC-03",quantity=1,cost={["MAT-03"]=1}})
			end
			commitGrants(grants)
			if bench then
				entry.player.Character:PivotTo(CFrame.new(bench.x,3,bench.z+6.5))
				trackCharacter(entry)
			end
			note(if bench then "BENCH_READY_START_AMMO03" else "PLACE_FAC03_THEN_START_AMMO03")
			local deadline = os.clock()+300
			while os.clock() < deadline do
				assert(entry.controller.world()==w and w.context().runId==ctx.runId and w.context().phase=="ACTIVE","run closed during prep")
				for _,id in Building.ids(w) do
					local job = craftQA.readJob(w,id)
					if job and job.recipeId=="RECIPE-AMMO-03" then
						local _,capacity,used=Inventory.readContainer(w,"bag")
						assert(capacity and used)
						if capacity>used then commitGrants({{kind="GRANT",to="bag",contentId="TOOL-01",quantity=capacity-used}}) end
						local _,afterCap,afterUsed=Inventory.readContainer(w,"bag")
						assert(afterCap==afterUsed and stack("AMMO-03")==68,"partial precondition failed")
						workspace:SetAttribute("STRUIEquipmentJob",job.jobId)
						fixtureClock.rate(1)
						note("FULL_68_OF_70_WAIT_READY_THEN_CLAIM")
						return
					end
				end
				task.wait(.1)
			end
			error("no client-started RECIPE-AMMO-03 in 300s")
		elseif phase == "rights" then
			assert(fixture, "existing LocalReviveMock disabled; use separate unpublished PROTO10 + Proto09StudioFixture Play")
			local saved,reason=entry.controller.beginDeath("StudioEquipmentQA")
			assert(saved, tostring(reason))
			assert(saved.account.userId==entry.id)
			local death=saved.run.slices.runProgress.death
			assert(type(death)=="table" and type(death.deathId)=="string" and type(death.requiredReviveTier)=="number")
			local receipt=assert(LocalReviveMock.purchase(entry.id,death.deathId,death.requiredReviveTier))
			assert(entry.controller.receive(receipt)=="PurchaseGranted","local owner fixture receipt was not granted")
			note("LOCAL_TEST_RECEIPT_GRANTED_CHECK_CONFIRMED_RIGHT")
		end
		publishView(entry)
	end
	local function trigger()
		local phase=workspace:GetAttribute("STRUIEquipmentSetup")
		if phase~="armor" and phase~="partial" and phase~="rights" then return end
		if busy then warn("[STR-UI-QA][equipment] phase still running") return end
		busy=true
		task.spawn(function()
			local ok,reason=pcall(prepare,phase)
			if not ok then note("ERROR "..tostring(reason)) end
			busy=false
		end)
	end
	workspace:GetAttributeChangedSignal("STRUIEquipmentSetup"):Connect(trigger)
	trigger()
end

-- Local-only preparation. Inputs and all gameplay decisions stay in the live client and server.
workspace:GetAttributeChangedSignal("STRUITime"):Connect(function()
	local entry = assert(binding)
	local world = assert(entry.controller.world())
	local t = world.context().activeTimeMs % 720000
	if workspace:GetAttribute("STRUITime") == "night" then
		fixtureClock.step((568000 - t) % 720000)
	elseif workspace:GetAttribute("STRUITime") == "death" then
		entry.controller.damage("StudioCombat", 100)
	else
		return
	end
	publishView(entry)
end)

task.spawn(function()
    assert(RunService:IsStudio() and game.GameId==0 and game.PlaceId==0)
    repeat task.wait(.2) until binding and binding.controller.world() and binding.controller.world().context().phase=="ACTIVE" and binding.player.Character and binding.player.Character:FindFirstChild("HumanoidRootPart")
    print("[DACT/start] ACTIVE")
    local w0=binding.controller.world()
    repeat task.wait(.2) until #Enemy.ids(w0)>=2
    script:WaitForChild("Proto10MobileFixture"):Invoke("seed")
    local st=table.clone(assert(w0.read("player","state")))
    st.reviveImmunityUntilActiveMs=w0.context().activeTimeMs+3600000
    assert(w0.commit(w0.context(),{expectedRevision=w0.revision(),plans={{owner="Player",writes={{scope="player",key="state",expected=w0.read("player","state"),nextValue=st}}}}}))
    -- Warm the genuine authored district before provisioning the additional server actors.
    -- A serving EditableMesh and an already baked DataModelContent MeshPart share a different transient budget.
    binding.player.Character:PivotTo(CFrame.new(-250,3,-243))
    trackCharacter(binding)
    workspace:SetAttribute("DWWaitEnvironment",true)
    local untilAt=os.clock()+0.2
    repeat task.wait(.1) until workspace:GetAttribute("DWEnvironmentReady") or os.clock()>=untilAt
    print("[DW/environment-warm]",workspace:GetAttribute("DWEnvironmentReady"))
    fixtureClock.rate(1)
    workspace:SetAttribute("STRUIRobotSetup",true)
    local e=binding
    local w=e.controller.world()
    local power=require("./services/PowerService")
    for i=1,600 do
        task.wait(1)
        local id=workspace:GetAttribute("STRUIRobotId")
        local state=workspace:GetAttribute("STRUIRobotReady")
        if id then
            local r=Robot.readRobot(w,id)
            local station=workspace:GetAttribute("STRUIChargerId")
            local light=Building.read(w,workspace:GetAttribute("STRUIProducerId"))
            local p=e.live.power()
            local flow=p and p.consumption[light.id]
            print("[DACT/authority] "..game.HttpService:JSONEncode({time=w.context().activeTimeMs,rev=w.revision(),ready=state,robot=id,activity=r.activity,charge=r.charge,docked=power.readDock(w,station),energy=power.readRobotEnergy(w,id,"BOT-01")/power.unitsPerE,light=light.lightEnabled,flow=flow and flow.status,gen=workspace:GetAttribute("STRUIBatteryId")}))
        elseif state then warn("[DACT/setup]",state) end
    end
end)

-- Isolated test clock/character positioning only; light and robot actions use product ClientCommands.
do
 assert(RunService:IsStudio() and game.GameId==0 and game.PlaceId==0)
 local scene=Instance.new("RemoteEvent")
 scene.Name="DWorldClock"
 scene.Parent=ReplicatedStorage
 scene.OnServerEvent:Connect(function(player,action)
  local e=binding
  if not e or player~=e.player then return end
  if action=="env-ready" and workspace:GetAttribute("DWWaitEnvironment") then
   workspace:SetAttribute("DWEnvironmentReady",true)
   return
  end
  if workspace:GetAttribute("STRUIRobotReady")~="READY" then return end
  local w=e.controller.world()
  local function settlePower()
   -- A test jump must allow the ordinary bounded 200 ms supply slices to catch up.
   -- With a frozen clock the next 50 ms step otherwise does not automatically run.
   task.wait(.10)
   local untilAt=os.clock()+15
   repeat
    for _=1,6 do
     if Building.powerSettled(w,w.context()) then break end
     e.live.beforeCommand()
    end
    if Building.powerSettled(w,w.context()) then break end
    task.wait()
   until os.clock()>=untilAt
   print("[DW/power-clock]",w.read("power","lastActiveMs"),w.context().activeTimeMs)
  end
  local lamp=workspace:GetAttribute("DWLightPoint")
  local observer=workspace:GetAttribute("STRUIRobotObserver")
  local target=({day=240000,sunset=525000,night=568000})[action]
  if target then
   local delta=(target-w.context().activeTimeMs%720000)%720000
   fixtureClock.step(delta)
   fixtureClock.rate(0)
   settlePower()
   workspace:SetAttribute("DWPhase",action)
  elseif action=="settle" then
   fixtureClock.step(250)
   settlePower()
  elseif action=="clock-run" then fixtureClock.rate(1)
  elseif action=="observer" or action=="light-access" then
   local pos=if action=="observer" then observer else lamp+Vector3.new(-3,0,0)
   player.Character:PivotTo(CFrame.new(pos));trackCharacter(e)
  else return end
  publishView(e)
  print("[DW/control]",action,w.context().activeTimeMs)
 end)
end

do
 assert(RunService:IsStudio() and game.PlaceId==0 and game.GameId==0)
 local remote=Instance.new("RemoteFunction")
 remote.Name="HeroReviewStage"
 remote.OnServerInvoke=function(player,n)
  local e=binding
  if not e or player~=e.player or workspace:GetAttribute("STRUIRobotReady")~="READY" then return {ready=false} end
  local w=e.controller.world()
  if not w or w.context().phase~="ACTIVE" then return {ready=false,reason="SESSION_ENDED"} end
  local stage=({["1"]=1,["2"]=2,["3"]=3,["4"]=4})[tostring(n)]
  assert(stage)
  fixtureClock.rate(0)
  local t=if stage==4 then 568000 else 240000
  local drift=(t-w.context().activeTimeMs%720000)%720000
  if drift>1000 then
   local old=w.read("player","state")
   local st=table.clone(old);st.hp=90;st.hunger=95
   st.reviveImmunityUntilActiveMs=w.context().activeTimeMs+drift+100
   assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={{owner="Player",writes={{scope="player",key="state",expected=old,nextValue=st}}}}}))
   fixtureClock.step(drift)
   task.wait(.35)
  end
  local map=workspace.RuinsDistrict
  local shop=map.Buildings["S01-BL04"]
  local pos=Vector3.new(-193,3,-182)
  local target=""
  if stage==2 then
   local list=shop.LootSites:GetChildren();table.sort(list,function(a,b)return a.Name<b.Name end)
   for _,s in list do if s.Name:find("CONTAINER",1,true) then target=s.Name;pos=s.Position+Vector3.new(0,0,1.8);break end end
  elseif stage==3 then pos=workspace:GetAttribute("STRUIRobotObserver")
  elseif stage==4 then
   local prev=w.read("player","state")
   if prev.reviveImmunityUntilActiveMs>w.context().activeTimeMs then
    local state=table.clone(prev);state.reviveImmunityUntilActiveMs=w.context().activeTimeMs
    assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={{owner="Player",writes={{scope="player",key="state",expected=prev,nextValue=state}}}}}))
   end
   pos=shop:GetAttribute("Entrance")+Vector3.new(0,0,7)
   for _,id in Enemy.ids(w) do
    local key="unit:"..id;local old=w.read("enemies",key)
    if old and old.definitionId=="ENEMY-WALKER" then
     local p=table.clone(old);p.position={x=pos.X,y=3,z=pos.Z-3};p.origin=p.position;p.nextAttackAt=0
     assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={{owner="Enemy",writes={{scope="enemies",key=key,expected=old,nextValue=p}}}}}));target=id;break
    end
   end
  end
  local v=Vector3.new(pos.X,3,pos.Z)
  player.Character:PivotTo(CFrame.new(v));e.controller.trackPosition({v.X,v.Y,v.Z},0)
  projectWorld(w,e.live);publishView(e)
  workspace:SetAttribute("HeroReviewTarget",target)
  return {ready=true,stage=stage,position={v.X,v.Y,v.Z},period=w.time().period,target=target,facilities=#Building.ids(w),robot=workspace:GetAttribute("STRUIRobotReady")}
 end
 remote.Parent=ReplicatedStorage
end
