--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local Router = require("../network/CommandRouter")
local Coordinator = require("../state/Coordinator")
local ChangeSet = require("../state/ChangeSet")
local SpatialIndex = require("../simulation/SpatialIndex")
local Data = require("../config/RuntimeData")
local WorldService = require("../services/WorldService")
local Player = require("../services/PlayerService")
local Combat = require("../services/CombatService")
local Enemy = require("../services/EnemyService")
local Resource = require("../services/ResourceService")
local Inventory = require("../services/InventoryService")
local Building = require("../services/BuildingService")
local Crafting = require("../services/CraftingService")
local Power = require("../services/PowerService")
local Robot = require("../services/RobotService")

local VerticalWorld = {}
type Read = Coordinator.ReadPort
type Context = WorldService.WorldContext
type Point = SpatialIndex.Point
type Position = State.Position
type Code = Protocol.Code
type Batch = ChangeSet.Batch
type Stat = {
	harvest: { intervalMs: number }?,
	explore: { grade: number, damage: number, intervalMs: number }?,
	role: string?, connectionRangeStuds: number?, cycleMs: number?, outputQuantity: number?, outputBufferUnits: number?, outputContentIds: { string }?,
}
export type Site = { id: string, point: Point, loot: boolean, workPoint: Point? }
export type Geometry = {
	read sites: { Site }, read arenaCenter: Point, read barrier: Robot.Barrier,
	read recoverySupply: Resource.RecoverySupply?, read dayOneRoamers: number?,
	read initialLoot: Resource.InitialLoot?, read dayOneWalkerFacilityDamage: number?,
	read inside: (Point) -> boolean, read inArena: (Point) -> boolean,
	read clear: (Point, Point, string?) -> boolean,
	read sweep: (Point, Point, boolean) -> boolean,
	read floor: (Point, number, number) -> number?,
	read trace: (Combat.Trace) -> number?,
	read terrainVersion: () -> number,
	read barricade: (Point, Point) -> string?,
}
local definitions: { [string]: Stat } = {}
local gridStuds = Data.rules.building.gridStuds
for _, def in Data.content.definitions do definitions[def.id] = (def.stats :: unknown) :: Stat end
local nodeContent: { [string]: string } = {}
local nodeTypes: { [string]: string } = {}
for _, node in Data.mapNodes.nodes do nodeTypes[node.id] = node.type end
for name, def in (Data.mapNodes.nodeDefinitions :: unknown) :: { [string]: { rewardId: string } } do nodeContent[name] = def.rewardId end

local function point(p: Position): Point return { x = p[1], y = p[2], z = p[3] } end
local function position(p: Point): Position return { p.x, p.y, p.z } end
local function player(read: Read): Point?
	local state = Player.read(read)
	return if state then point(state.position) else nil
end
local function facilityPoint(f: Building.Facility): Point return { x = f.x, y = f.y, z = f.z } end
local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2 + (a.z - b.z)^2)
end
local function hash(key: string): number
	local result = 0
	for index = 1, #key do result = (result * 131 + string.byte(key, index)) % 2147483647 end
	return result
end
local function stream(key: string): (number, number) -> number
	local seed = hash(key)
	return function(lo, hi)
		seed = (seed * 48271 + 1) % 2147483647
		return lo + seed % (hi - lo + 1)
	end
end
local function decision(batch: Batch?, denied: Code?, result: Protocol.PublicResult?): Router.Decision
	if batch then return { kind = "WRITE", batch = batch, result = result } end
	if denied then return { kind = "REJECT", code = denied } end
	return { kind = "READ" }
end

function VerticalWorld.new(world: WorldService.World, map: Geometry, newId: () -> string)
	local sites: { [string]: Site } = {}
	for _, site in map.sites do
		assert(Resource.readSite(world, site.id) or (site.loot and map.recoverySupply and map.recoverySupply[site.id]),
			"prototype marker without a defined site: " .. site.id)
		assert(sites[site.id] == nil, "duplicate prototype marker: " .. site.id)
		sites[site.id] = site
	end
	local function regionAt(p: Point): Ids.RegionId?
		if not map.inside(p) then return nil end
		return if map.inArena(p) then "A" else "S"
	end
	local function open(p: Point): boolean
		local id = regionAt(p)
		return id ~= nil and world.region(id).status == "OPEN"
	end
	local function access(from: Point?, target: Point, targetId: string?): Code?
		if not open(target) then return "REGION_LOCKED" end
		if from == nil or not open(from) or not map.clear(from, target, targetId) then return "BLOCKED" end
		return nil
	end
	local function storage(read: Read, id: string): Robot.Storage?
		local container = Inventory.readContainer(read, id)
		local f = if container and container.kind == "STORAGE" then Building.read(read, container.ownerRef) else nil
		if not f or f.hp <= 0 then return nil end
		local approach = { x = f.x, y = f.y, z = f.z + f.depth * gridStuds / 2 + 1.5 }
		return { containerId = id, point = approach }
	end
	local function robotPosition(read: Read, id: string): Point?
		local bot = Robot.readRobot(read, id)
		return if bot and bot.hp > 0 then bot.position else nil
	end
	local function producer(read: Read, id: string): Resource.Producer?
		local f = Building.read(read, id)
		local outputs = if f then definitions[f.definitionId].outputContentIds else nil
		local content = if f and outputs then f.productionId or outputs[1] else nil
		return if f and content then { position = position(facilityPoint(f)), definitionId = f.definitionId, contentId = content } else nil
	end
	local function clearNear(read: Read, location: Point, range: number): boolean
		local actor = player(read)
		if actor and distance(actor, location) < range then return false end
		for _, id in Robot.ids(read) do
			local at = robotPosition(read, id)
			if at and distance(at, location) < range then return false end
		end
		for _, id in Enemy.ids(read) do
			local unit = assert(Enemy.read(read, id))
			if distance(unit.position, location) < range then return false end
		end
		return true
	end

	local resource = Resource.new({
		newId = newId, interactionRangeStuds = Data.rules.craft.accessStuds, recoverySupply = map.recoverySupply,
		initialLoot = map.initialLoot,
		randomForGeneration = function(run, id, generation) return stream(run .. ":" .. id .. ":" .. generation) end,
		sitePosition = function(_, id) return if sites[id] then position(sites[id].point) else nil end,
		actorPosition = function(read, actor)
			local p = if actor.robotId then robotPosition(read, actor.robotId) else player(read)
			return if p then position(p) else nil
		end,
		access = function(read, actor, target)
			local from = if actor.robotId then robotPosition(read, actor.robotId) else player(read)
			return access(from, point(target.position), target.id)
		end,
		robotAccess = function(read, robotId) return if robotPosition(read, robotId) then nil else "NOT_OWNER" end,
		spawnClear = function(read, target, range) return clearNear(read, point(target.position), range) end,
		dropPosition = function(read) local at = player(read); return if at then position(at) else nil end,
		dropClear = function(_, at) return open(point(at)) end,
		producer = producer,
		storagePosition = function(read, id) local box = storage(read, id); return if box then position(box.point) else nil end,
	})
	local building = Building.new({
		newId = newId,
		playerPosition = function(read) local at = player(read); return if at then position(at) else nil end,
		access = function(read, _, at)
			local id: string? = nil
			for _, candidate in Building.ids(read) do
				local f = assert(Building.read(read, candidate))
				if f.x == at[1] and f.z == at[3] then id = candidate; break end
			end
			return access(player(read), point(at), id)
		end,
		placement = function(_, footprint)
			local at = { x = footprint.x, y = 3, z = footprint.z }
			if not open(at) or map.inArena(at) then return nil, "BLOCKED" end
			local floor = map.floor(at, footprint.width * gridStuds, footprint.depth * gridStuds)
			return floor, if floor == nil then "BLOCKED" else nil
		end,
		dropPosition = function(_, f) return position(facilityPoint(f)) end,
		resource = resource,
		planRetireStation = Crafting.planRetireStation,
		planDisconnect = Power.planDisconnect,
	})
	local craft = Crafting.new({
		newId = newId, building = building, planCreateRobot = Robot.planCreate,
		unlocked = function(read, _, _, blueprint) return blueprint == nil or Enemy.hasBlueprint(read, blueprint) end,
	})
	local function supplyFacilities(read: Read): { Power.Facility }
		return Building.powerFacilities(read, function(state, id)
			local f = assert(Building.read(state, id))
			local stats = definitions[f.definitionId]
			local last = state.read("power", "lastActiveMs")
			if stats.role == "LIGHT" and f.lightEnabled then
				return if type(last) == "number" then last else f.installedAtActiveMs, nil
			elseif stats.cycleMs and stats.outputQuantity and stats.outputBufferUnits then
				local _, _, used = resource.readProduction(state, id)
				if (used or 0) + stats.outputQuantity <= stats.outputBufferUnits then
					local since = if type(last) == "number" then last else f.installedAtActiveMs
					return since, since + stats.cycleMs - (f.productionMs or 0)
				end
			end
			return Crafting.powerDemand(state, id)
		end)
	end

	local function robotTarget(read: Read, id: string): Enemy.Target?
		local bot, at = Robot.readRobot(read, id), robotPosition(read, id)
		return if bot and at then { id = id, hp = bot.hp, position = at, defense = bot.mode == "DEFEND" } else nil
	end
	local function facilityTarget(read: Read, id: string): Enemy.Target?
		local f = Building.read(read, id)
		if not f then return nil end
		local role = definitions[f.definitionId].role
		return { id = id, hp = f.hp, position = facilityPoint(f), defense = role == "DEFENSE",
			barricade = role == "BARRICADE", destructible = true,
			halfWidth = f.width * gridStuds / 2, halfDepth = f.depth * gridStuds / 2 }
	end
	local function nearby(read: Read, origin: Point, range: number, ids: { string }, get: (Read, string) -> Enemy.Target?): { Enemy.Target }
		local results: { Enemy.Target } = {}
		for _, id in ids do
			local target = get(read, id)
			if target and distance(origin, target.position) <= range then table.insert(results, target) end
		end
		return results
	end
	local damageRobot: (Context, string, number) -> (Batch?, Code?) = function() return nil, "NOT_READY" end
	local enemy = Enemy.new({
		world = world,
		-- Prototype-only stress case. The release cap stays unset.
		activeLimit = Data.rules.limits.loadTestCases[2].enemies,
		dayOneRoamers = map.dayOneRoamers,
		dayOneWalkerFacilityDamage = map.dayOneWalkerFacilityDamage,
		robots = {
			get = robotTarget,
			nearby = function(read, at, range) return nearby(read, at, range, Robot.ids(read), robotTarget) end,
			planDamage = function(_, context, id, amount) return damageRobot(context, id, amount) end,
		},
		buildings = {
			get = facilityTarget,
			nearby = function(read, at, range) return nearby(read, at, range, Building.ids(read), facilityTarget) end,
			planDamage = function(read, context, id, amount) local batch, code = building.planDamage(read, context, id, amount); return batch, code end,
		},
		planRewards = function(read, context, rewards)
			local drops: { Resource.Reward } = {}
			for _, reward in rewards do
				table.insert(drops, { id = reward.id, kind = reward.kind, position = position(reward.position),
					items = reward.items, expiresAtMs = reward.expiresAtMs })
			end
			return resource.planRewards(read, context, drops)
		end,
		roll = function(id, draw) return stream(world.context().runId .. ":" .. id .. ":" .. draw)(0, 999999) / 1000000 end,
		map = {
			pathTerrainVersion = function(_: Read) return map.terrainVersion() end,
			regionAt = function(_, at) return regionAt(at) end,
			spawnClear = function(_, at) return map.floor(at, 2, 2) ~= nil end,
			spawn = function(read, spec)
				if spec.population == "BOSS" then return map.arenaCenter end
				local observer = player(read)
				for trial = 0, 30 do
					local seed = hash(spec.population .. ":" .. spec.day .. ":" .. (spec.wave or 0)
						.. ":" .. spec.ordinal .. ":" .. trial)
					local at = { x = (seed % 45 - 22) * 5, y = 3, z = (math.floor(seed / 45) % 45 - 22) * 5 }
					if spec.population == "ROAM" and spec.regionId == "S" then
						at = { x = (seed % 45 - 22) * 5, y = 3, z = (math.floor(seed / 45) % 34 - 22) * 5 }
					elseif spec.regionId == "A" then
						at = { x = 60 + seed % 12 * 4, y = 3, z = -106 + math.floor(seed / 12) % 18 * 4 }
					end
					if (not spec.regionId or spec.regionId == regionAt(at)) and open(at)
						and clearNear(read, at, 3) and (not observer or distance(observer, at) >= Data.rules.difficulty.spawnClearanceStuds)
						and (not observer or distance(observer, at) > 55 or not map.clear(observer, at, nil))
						and map.floor(at, 2, 2) then return at end
				end
				return nil
			end,
			inPlayerView = function(read, at)
				local observer = player(read)
				return observer ~= nil and distance(observer, at) <= 55 and map.clear(observer, at, nil)
			end,
			lineClear = function(_, from, to, target) return map.clear(from, to, target) end,
			stepClear = function(_, from, to, jump) return open(from) and open(to) and map.sweep(from, to, jump) end,
			blockingBarricade = function(_, from, to) return map.barricade(from, to) end,
			inArena = function(_, at) return map.inArena(at) end,
			arenaEmpty = function(read)
				local at = player(read)
				if at and map.inArena(at) then return false end
				for _, id in Robot.ids(read) do
					local robotAt = robotPosition(read, id)
					if robotAt and map.inArena(robotAt) then return false end
				end
				return true
			end,
			hitRadius = function() return 1.7 end,
		},
	})
	local powerSupply: Power.Supply? = nil
	local robot = Robot.new(world, {
		newId = newId, player = player, storage = storage,
		requestWalkPath = function(context, id, from, to, validate)
			return world.requestScopedPath(context, id, from, to, validate, "ROBOT_WALK")
		end,
		resource = {
			planRobotHarvest = resource.planRobotHarvest, planRobotTake = resource.planRobotTake,
			planRobotDeliver = resource.planRobotDeliver,
			planDrop = function(read, context, kind, at, cargo)
				return resource.planDrop(read, context, kind, at, cargo, nil)
			end,
		},
		placeable = function(_, at) return open(at) and not map.inArena(at) and map.floor(at, 2, 2) ~= nil end,
		traversable = function(_, from, to, jump) return open(from) and open(to) and map.sweep(from, to, jump) end,
		pathTerrainVersion = function(_: Read) return map.terrainVersion() end,
		visible = function(_, from, to)
			if distance(to, map.barrier.point) < 0.01 then return map.clear(from, to, "DEV-P07-BARRIER-A") end
			return access(from, to, nil) == nil
		end,
		nodes = function(read, content)
			local out: { Robot.Node } = {}
			for _, site in map.sites do
				if nodeContent[nodeTypes[site.id]] == content and open(site.point) then
					local state = Resource.readSite(read, site.id)
					if state and state.readyAtMs == nil then
						local _, container = resource.readLootSource(read, site.id)
						local itemId: string? = nil
						if container then
							local _, ref = next(container.orderedSlotItemRefs)
							itemId = ref
						end
						local remaining = if itemId then Inventory.readItem(read, itemId) else nil
						table.insert(out, { id = site.id, generation = state.generation, point = site.workPoint or site.point,
							contentId = content, remainder = if remaining then { itemId = remaining.itemId, quantity = remaining.quantity } else nil })
					end
				end
			end
			return out
		end,
		enemies = function(read)
			local out: { Robot.Enemy } = {}
			for _, id in Enemy.ids(read) do
				local unit = assert(Enemy.read(read, id))
				table.insert(out, { id = id, point = unit.position, lastPlayerHitAt = unit.lastPlayerHitAt })
			end
			return out
		end,
		hitEnemy = function(read, context, id, amount, robotId)
			local at = robotPosition(read, robotId)
			if not at then return nil, "INVALID_TARGET" end
			return enemy.planRobotHit(read, context, at, id, amount)
		end,
		stations = function(read)
			local out: { Robot.Station } = {}
			for _, id in Building.ids(read) do
				local f = assert(Building.read(read, id))
				if definitions[f.definitionId].role == "CHARGER" then
					local dock = { x = f.x, y = f.y, z = f.z + f.depth * gridStuds / 2 + 2 }
					local wait = { x = dock.x, y = dock.y, z = dock.z + 4 }
					local powered = Power.readDock(read, id) ~= nil
					for _, other in Building.ids(read) do
						local source = assert(Building.read(read, other))
						if definitions[source.definitionId].role == "BATTERY" and Power.readBattery(read, other) > 0
							and distance(facilityPoint(source), dock) <= (definitions[source.definitionId].connectionRangeStuds or 0) then
							powered = true
							break
						end
					end
					table.insert(out, { id = id, dockPoint = dock, waitPoint = wait, powered = powered })
				end
			end
			return out
		end,
		barrier = function(_, id) return if id == "A" then map.barrier else nil end,
	})
	damageRobot = robot.planDamage

	local combatPorts: Combat.Ports = {
		enemy = enemy.combat, obstruction = map.trace,
		resource = function(context, read, action)
			local id = action.targetId
			local site = if id then Resource.readSite(read, id) else nil
			local hand = Inventory.activeHand(read)
			local stats = if hand then definitions[hand.contentId].harvest else nil
			if not id or not site or not stats then return nil, "INVALID_TARGET", nil end
			local plan, denied = resource.planHarvest(read, context, id, site.generation)
			return plan, denied, if plan then context.activeTimeMs + stats.intervalMs else nil
		end,
		building = function(context, read, action)
			local id = action.targetId
			if not id then return nil, "INVALID_TARGET", nil end
			if action.intent == "REPAIR" then
				return building.planRepairAction(read, context, id, action.stage)
			end
			local item = Inventory.activeHand(read)
			local skill = if item then definitions[item.contentId].explore else nil
			local from = player(read)
			if id ~= "DEV-P07-BARRIER-A" or not item or not skill or not from then return nil, "INVALID_TARGET", nil end
			if distance(from, map.barrier.point) > Data.rules.repair.fieldRangeStuds then return nil, "OUT_OF_RANGE", nil end
			if not map.clear(from, map.barrier.point, id) then return nil, "BLOCKED", nil end
			local hit, denied = world.planBarrierHit(context, "A", skill.damage, skill.grade)
			if not hit then return nil, denied, nil end
			if not item.durability or item.durability < 1 then return nil, "DURABILITY_ZERO", nil end
			local wear, failure = Inventory.plan(read, { { kind = "WEAR", itemId = item.itemId, by = 1 } }, newId)
			if not wear then return nil, failure, nil end
			for _, plan in wear.plans do table.insert(hit.plans, plan) end
			return hit, nil, context.activeTimeMs + skill.intervalMs
		end,
	}
	local accessInventory: Inventory.Access = { check = function(context, container)
		return building.checkAccess(world, context, container.ownerRef, Data.rules.craft.accessStuds)
	end }
	local planners = Combat.planners(combatPorts)
	local function register(names: { string }, plan: Router.Planner)
		for _, name in names do planners[name] = plan end
	end
	register({ "Loot.Open", "Loot.Take", "Loot.TakeAll", "Inventory.Drop" }, resource.planCommand)
	register({ "Build.PlaceDirect", "Build.PlaceItem", "Build.BeginDemolish", "Build.CancelDemolish",
		"Facility.SetLight", "Facility.SetProduction", "Storage.SetFilter" }, building.planCommand)
	register({ "Craft.Instant", "Craft.Start", "Craft.StartRepair", "Craft.Cancel", "Craft.Claim" }, craft.planCommand)
	register({ "Robot.Place", "Robot.Configure", "Robot.Start", "Robot.Stop", "Robot.TakeCargo", "Robot.RequestCharge",
		"Robot.BeginRecall", "Robot.CancelRecall" }, function(context, request)
		return decision(robot.planCommand(context, request))
	end)
	planners["Facility.TransferFuel"] = function(context: Context, request: Protocol.Command, read: Read): Router.Decision
		if request.command ~= "Facility.TransferFuel" then return { kind = "REJECT", code = "BAD_REQUEST" } end
		local payload = request.payload
		local batch, code = Power.planTransferFuel(read, context, supplyFacilities, accessInventory,
			payload.facilityId, payload.direction, payload.quantity, newId)
		return decision(batch, code)
	end

	local function settle()
		local context = world.context()
		if context.phase ~= "ACTIVE" then return end
		-- A long engine frame may leave more than one bounded supply slice.
		for _ = 1, 8 do
			local power, _, supplied = robot.planPower(context, supplyFacilities)
			if not power then break end
			local batch = craft.planPowerSlice(world, context, power, supplied)
			if not batch then break end
			if supplied then
				for _, id in Building.ids(world) do
					local f = assert(Building.read(world, id))
					local duration = definitions[f.definitionId].cycleMs
					local flow = supplied.consumption[id]
					if not duration or not flow or flow.poweredMs == 0 then continue end
					local elapsed, cycle = (f.productionMs or 0) + flow.poweredMs, f.productionCycle or 0
					if elapsed >= duration then
						local output = resource.planProductionCycle(world, context, id, cycle + 1)
						if not output then return end
						for _, plan in output.plans do table.insert(batch.plans, plan) end
						elapsed, cycle = elapsed - duration, cycle + 1
					end
					local progress = building.planProductionProgress(world, f, elapsed, cycle)
					for _, plan in progress.plans do table.insert(batch.plans, plan) end
				end
			end
			if not world.commit(context, batch) then break end
			powerSupply = supplied
			if not supplied or supplied.throughActiveMs >= context.activeTimeMs then break end
		end
	end

	local nextRefill = 0
	local nextTick = 0
	local function step(): (Player.DeathPlan?, string?)
		local context = world.context()
		local now = context.activeTimeMs
		if context.phase ~= "ACTIVE" or now < nextTick then return nil, nil end
		nextTick = now + 50
		settle()
		local combat = Combat.planStep(combatPorts, world, context)
		if combat then world.commit(context, combat) end
		local demolish = building.pendingDemolish(world)
		if demolish then
			local plan = building.planStepAction(world, context, demolish, true)
			if plan then world.commit(context, plan) end
		end
		local pendingRepair = building.pendingRepair(world)
		if pendingRepair and not Combat.isRepairHeld(world, context) then
			local cancel = building.planCancel(world, context, pendingRepair)
			if cancel then world.commit(context, cancel) end
		end
		for _, id in Robot.ids(world) do
			local taskPlan = robot.planStep(context, id)
			if taskPlan then world.commit(context, taskPlan) end
		end
		if now >= nextRefill then
			nextRefill = now + 1000
			for _, site in map.sites do
				local refill = resource.planRefill(world, context, site.id)
				if refill then world.commit(context, refill) end
			end
			for _, id in Building.ids(world) do
				local fabrication = craft.planStep(world, context, id)
				if fabrication then world.commit(context, fabrication) end
			end
		end
		local death, operation = enemy.step(context)
		return death, operation
	end

	return table.freeze({
		planners = planners, inventoryAccess = accessInventory, beforeCommand = settle, step = step,
		speed = function() return Combat.movementSpeed(world, world.context()) end,
		readLootSource = resource.readLootSource,
		power = function() return powerSupply end,
	})
end

return table.freeze(VerticalWorld)
