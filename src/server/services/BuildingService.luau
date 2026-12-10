--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Runtime = require("../config/RuntimeData")
local Router = require("../network/CommandRouter")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local State = require("../state/ServerState")
local Inventory = require("./InventoryService")
local Resource = require("./ResourceService")

local Building = {}
local rules = Runtime.rules
local MAX_INTEGER = 9007199254740991
local BAG = Inventory.openBag(1).containerId
local INDEX = "ids"
local HOLD = "hold"

type Read = Coordinator.ReadPort
type Context = State.CommandContext
type Code = Protocol.Code
type Batch = ChangeSet.Batch
type Position = { number }
type Materials = { [string]: number }
type MaterialRows = { { string | number } }
type Grid = { gridX: number, gridZ: number, rotation: number }
type DistanceChoice = { id: string, distance: number }
type Definition = {
	damage: number?, intervalMs: number?, rangeStuds: number?, maxTargets: number?,
	form: string, maxHP: number, gridCells: { number }, role: string, workEPerMin: number?,
	repairRateOfMaxHpPerSecond: number?, repairRangeStuds: number?, outputContentIds: { string }?,
}
type DirectRecipe = { outputId: string, materials: MaterialRows }
type FieldRecipe = {
	maxValue: number, fullLossMaterials: MaterialRows,
	fullLossWrenchMs: number, fullLossPoweredMs: number,
}

export type Footprint = {
	gridX: number, gridZ: number, rotation: number, width: number, depth: number, x: number, z: number,
}
export type Facility = Footprint & {
	id: string, definitionId: string, hp: number, y: number,
	installedAtActiveMs: number, cost: Materials, storageContainerId: string?, fuelContainerId: string?,
	lastDamageAtMs: number?, damageRevision: number?,
	defenseMs: number?, defenseThroughMs: number?,
	lightEnabled: boolean?, productionId: string?, productionMs: number?, productionCycle: number?,
}
type Hold = {
	token: string, facilityId: string, kind: "DEMOLISH" | "REPAIR", readyAtMs: number,
	nonce: string, phaseRevision: number, facilityDamage: number?, robotHp: number?, robotPoint: Position?, robotDefinition: string?, playerHit: number?, toolId: string?,
}
export type PowerFacility = {
	read id: string, read definitionId: string, read hp: number, read x: number, read z: number,
	read installedAtActiveMs: number, read fuelContainerId: string?,
	read demandSinceActiveMs: number?, read demandUntilActiveMs: number?,
}
export type RepairTarget = {
	definitionId: string, hp: number, position: Position, damageRevision: number?,
}
export type RobotRepair = {
	-- Return only a live, deployed, stationary robot owned by this world.
	-- The owner advances damageRevision on damage, movement, recall or deployment changes.
	readStopped: (Read, string) -> (RepairTarget & { damageRevision: number })?,
	planRestore: (Read, Context, string, number, number) -> (ChangeSet.Plan?, Code?),
}
export type Ports = {
	read robotRepair: RobotRepair?,
	read newId: () -> string,
	read playerPosition: (Read, Context) -> Position?,
	read access: (Read, Context, Position) -> Code?,
	read placement: (Read, Footprint, string) -> (number?, Code?),
	read dropPosition: (Read, Facility) -> Position?,
	read resource: {
		read planDrop: (Read, Context, Resource.DropKind, Position, { Resource.DropItem }, { Inventory.Operation }?) -> (Batch?, Code?, string?),
		read planRetireProduction: (Read, string) -> (ChangeSet.Plan?, string?),
	},
	read planRetireStation: (Read, string) -> (ChangeSet.Plan?, { string }),
	read planDisconnect: (Read, string) -> ChangeSet.Plan,
}

local facilities: { [string]: Definition } = {}
local repairTools: { [string]: Definition } = {}
for _, def in Runtime.content.definitions do
	local stats = (def.stats :: unknown) :: Definition
	if def.category == "FACILITY" then
		local facility = table.clone(stats)
		facility.form = def.form
		facilities[def.id] = facility
	elseif stats.repairRateOfMaxHpPerSecond then
		repairTools[def.id] = stats
	end
end
local directRecipes: { [string]: DirectRecipe } = {}
for _, row in Runtime.recipes.recipes do
	if row.mode == "DIRECT_PLACEMENT" then
		directRecipes[row.id] = (row :: unknown) :: DirectRecipe
	end
end
local repairs: { [string]: FieldRecipe } = {}
for _, row in Runtime.repair.repairs do
	if row.mode == "FIELD" then repairs[row.contentId] = (row :: unknown) :: FieldRecipe end
end

local function key(id: string): string return "facility:" .. id end

function Building.read(read: Read, id: string): Facility?
	return (read.read("facilities", key(id)) :: unknown) :: Facility?
end

function Building.ids(read: Read): { string }
	return (read.read("facilities", INDEX) :: unknown) :: { string }? or {}
end

function Building.workRate(definitionId: string): number
	local def = facilities[definitionId]
	return if def then def.workEPerMin or 0 else 0
end

function Building.powerFacilities(read: Read, demand: (Read, string) -> (number?, number?)): { PowerFacility }
	local result: { PowerFacility } = {}
	for _, id in Building.ids(read) do
		local f = assert(Building.read(read, id))
		local since, untilMs = demand(read, id)
		local view: PowerFacility = { id = id, definitionId = f.definitionId, hp = f.hp, x = f.x, z = f.z,
			installedAtActiveMs = f.installedAtActiveMs, fuelContainerId = f.fuelContainerId,
			demandSinceActiveMs = since, demandUntilActiveMs = untilMs }
		table.insert(result, view)
	end
	return result
end

-- PowerService.planSupply records the settled end of its last committed slice.
function Building.powerSettled(read: Read, context: Context): boolean
	return read.read("power", "lastActiveMs") == context.activeTimeMs
end

function Building.activeError(context: Context): Code?
	if context.actorUserId ~= context.worldOwnerUserId then return "NOT_OWNER" end
	return if context.phase ~= "ACTIVE" then "NOT_READY" else nil
end

function Building.bagError(read: Read, context: Context): Code?
	local bag = Inventory.readContainer(read, BAG)
	if bag == nil then return "NOT_READY" end
	return if bag.kind ~= "BAG" or bag.ownerRef ~= "player:" .. context.actorUserId then "NOT_OWNER" else nil
end

function Building.materials(rows: MaterialRows, missing: number, maximum: number): Materials
	local result: Materials = {}
	for _, pair in rows do
		local id, count = pair[1] :: string, pair[2] :: number
		result[id] = (result[id] or 0) + math.ceil(count * missing / maximum)
	end
	return result
end

local function position(f: Facility): Position return { f.x, f.y, f.z } end

local function distanceSquared(a: Position, b: Position): number
	return (a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2
end

local function write(read: Read, record: string, value: unknown): ChangeSet.Write
	return { scope = "facilities", key = record, expected = read.read("facilities", record),
		nextValue = if value == nil then nil else assert(Value.snapshot(value)) }
end

local function batch(read: Read, writes: { ChangeSet.Write }, extra: Batch?): Batch
	local plan: ChangeSet.Plan = { owner = "Building", writes = writes }
	local plans: { ChangeSet.Plan } = { plan }
	if extra then
		assert(extra.expectedRevision == read.revision())
		table.move(extra.plans, 1, #extra.plans, #plans + 1, plans)
	end
	return { expectedRevision = read.revision(), plans = plans, events = if extra then extra.events else nil }
end

export type DefenseCandidate = { id: string, position: Position, hp: number }
export type DefenseView = { targetIds: { string }, damage: number, intervalMs: number, demandSinceActiveMs: number? }

-- The combat owner supplies live enemies and the map owner tests line of sight.
function Building.readDefense(read: Read, id: string, enemies: { DefenseCandidate },
	visible: (Position, Position, string) -> boolean): DefenseView?
	local f = Building.read(read, id)
	if not f or f.hp <= 0 then return nil end
	local def = facilities[f.definitionId]
	if def.role ~= "DEFENSE" then return nil end
	local origin, range = position(f), assert(def.rangeStuds)
	local choices: { DistanceChoice } = {}
	local seen: { [string]: boolean } = {}
	for _, enemy in enemies do
		local dist = distanceSquared(origin, enemy.position)
		if enemy.hp > 0 and not seen[enemy.id] and dist <= range * range and visible(origin, enemy.position, enemy.id) then
			seen[enemy.id] = true
			table.insert(choices, { id = enemy.id, distance = dist })
		end
	end
	table.sort(choices, function(a: DistanceChoice, b: DistanceChoice) return if a.distance == b.distance then a.id < b.id else a.distance < b.distance end)
	local ids: { string } = {}
	for i = 1, math.min(#choices, assert(def.maxTargets)) do table.insert(ids, choices[i].id) end
	local last = read.read("power", "lastActiveMs")
	local since = if type(last) == "number" then math.max(last, f.installedAtActiveMs) else f.installedAtActiveMs
	return { targetIds = ids, damage = assert(def.damage), intervalMs = assert(def.intervalMs),
		demandSinceActiveMs = if #ids > 0 then since else nil }
end

-- Compose with the matching Power.planSupply batch before committing. The attack planner
-- owns damage/rewards for all targets together, including targets shared by other attackers.
function Building.planDefenseSlice(read: Read, context: Context, id: string, enemies: { DefenseCandidate },
	visible: (Position, Position, string) -> boolean, fromMs: number, throughMs: number, poweredMs: number,
	planAttack: (Read, Context, { string }, number) -> (Batch?, Code?)): (Batch?, Code?)
	local denied = Building.activeError(context)
	if denied then return nil, denied end
	local view = Building.readDefense(read, id, enemies, visible)
	if not view then return nil, "INVALID_TARGET" end
	local f = assert(Building.read(read, id))
	if read.read("power", "lastActiveMs") ~= fromMs or (f.defenseThroughMs or 0) > fromMs
		or not Value.integer(throughMs, fromMs + 1, context.activeTimeMs)
		or not Value.integer(poweredMs, 0, math.min(throughMs - fromMs, view.intervalMs)) then return nil, "CONFLICT" end
	local elapsed = if #view.targetIds > 0 then (f.defenseMs or 0) + poweredMs else 0
	if elapsed == (f.defenseMs or 0) then return nil, nil end
	local hit: Batch? = nil
	if elapsed >= view.intervalMs then
		local planned, err = planAttack(read, context, view.targetIds, view.damage)
		if not planned or planned.expectedRevision ~= read.revision() then return nil, err or "CONFLICT" end
		hit = planned
		elapsed -= view.intervalMs
	end
	local updated = table.clone(f)
	updated.defenseMs, updated.defenseThroughMs = elapsed, throughMs
	return batch(read, { write(read, key(id), updated) }, hit), nil
end

local function overlap(a: Footprint, b: Footprint): boolean
	return a.gridX < b.gridX + b.width and b.gridX < a.gridX + a.width
		and a.gridZ < b.gridZ + b.depth and b.gridZ < a.gridZ + a.depth
end

local function footprint(grid: Grid, def: Definition): Footprint?
	if not Value.integer(grid.gridX, -MAX_INTEGER, MAX_INTEGER) or not Value.integer(grid.gridZ, -MAX_INTEGER, MAX_INTEGER)
		or not table.find(rules.building.rotations, grid.rotation) then return nil end
	local quarter = grid.rotation == 90 or grid.rotation == 270
	local width, depth = def.gridCells[if quarter then 2 else 1], def.gridCells[if quarter then 1 else 2]
	local step = rules.building.gridStuds
	return { gridX = grid.gridX, gridZ = grid.gridZ, rotation = grid.rotation, width = width, depth = depth,
		x = (grid.gridX + width / 2) * step, z = (grid.gridZ + depth / 2) * step }
end

function Building.new(ports: Ports)
	local function reachable(read: Read, context: Context, point: Position, range: number): Code?
		local here = ports.playerPosition(read, context)
		if here == nil or #here ~= 3 or not Value.finite(here[1]) or not Value.finite(here[2]) or not Value.finite(here[3]) then
			return "NOT_READY"
		end
		if distanceSquared(here, point) > range * range then return "OUT_OF_RANGE" end
		return ports.access(read, context, point)
	end

	local function checkAccess(read: Read, context: Context, id: string, range: number): Code?
		-- Inventory and Power pass each container's ownerRef, including the player's carried bag.
		if id == "player:" .. context.actorUserId then
			return Building.activeError(context) or Building.bagError(read, context)
		end
		local f = Building.read(read, id)
		if f == nil then return "INVALID_TARGET" end
		return reachable(read, context, position(f), range)
	end

	local function nearbyStorage(read: Read, context: Context, station: Facility): { string }
		local choices: { DistanceChoice } = {}
		local origin = position(station)
		local limit = rules.craft.nearbyStorageStuds
		for _, id in Building.ids(read) do
			local f = assert(Building.read(read, id))
			local containerId = f.storageContainerId
			if containerId then
				local point = position(f)
				local distance = distanceSquared(origin, point)
				if distance <= limit * limit and reachable(read, context, point, limit) == nil then
					table.insert(choices, { id = containerId, distance = distance })
				end
			end
		end
		table.sort(choices, function(a: DistanceChoice, b: DistanceChoice)
			return if a.distance == b.distance then a.id < b.id else a.distance < b.distance
		end)
		local sources: { string } = { BAG }
		for _, choice in choices do table.insert(sources, choice.id) end
		return sources
	end

	local function place(read: Read, context: Context, grid: Grid, definitionId: string, cost: Materials,
		operation: Inventory.Operation): (Batch?, Code?, string?)
		local def = facilities[definitionId]
		if def == nil then return nil, "INVALID_TARGET", nil end
		local geometry = footprint(grid, def)
		if geometry == nil then return nil, "BAD_REQUEST", nil end
		local y, blocked = ports.placement(read, geometry, definitionId)
		if y == nil or not Value.finite(y) or blocked then return nil, blocked or "BLOCKED", nil end
		local denied = reachable(read, context, { geometry.x, y, geometry.z }, rules.building.placeRangeStuds)
		if denied then return nil, denied, nil end
		local ids = table.clone(Building.ids(read))
		for _, id in ids do
			if overlap(geometry, assert(Building.read(read, id))) then return nil, "BLOCKED", nil end
		end
		if not Building.powerSettled(read, context) then return nil, "NOT_READY", nil end

		local id = ports.newId()
		if not Value.isId(id) or #id > 100 or Building.read(read, id) ~= nil
			or read.read("facilities", "retired:" .. id) ~= nil then return nil, "CONFLICT", nil end
		local f: Facility = {
			id = id, definitionId = definitionId, hp = def.maxHP, y = y, cost = cost,
			gridX = geometry.gridX, gridZ = geometry.gridZ, rotation = geometry.rotation,
			x = geometry.x, z = geometry.z, width = geometry.width, depth = geometry.depth,
			installedAtActiveMs = context.activeTimeMs,
		}
		local ops: { Inventory.Operation } = { operation }
		if def.role == "STORAGE" or def.role == "OIL_GENERATOR" then
			local storage = def.role == "STORAGE"
			local containerId = (if storage then "storage:" else "fuel:") .. id
			if storage then f.storageContainerId = containerId else f.fuelContainerId = containerId end
			local open: Inventory.Open = { kind = "OPEN", containerKind = if storage then "STORAGE" else "FUEL",
				containerId = containerId, ownerRef = id, definitionId = definitionId }
			table.insert(ops, open)
		end
		local inventory, err = Inventory.plan(read, ops, ports.newId)
		if inventory == nil then return nil, err or "INTERNAL_ERROR", nil end
		table.insert(ids, id)
		return batch(read, { write(read, INDEX, ids), write(read, key(id), f) }, inventory), nil, id
	end

	local function planPlaceDirect(read: Read, context: Context, recipeId: string, grid: Grid): (Batch?, Code?, string?)
		local denied = Building.activeError(context)
		if denied then return nil, denied, nil end
		denied = Building.bagError(read, context)
		if denied then return nil, denied, nil end
		local recipe = directRecipes[recipeId]
		if recipe == nil then return nil, "INVALID_TARGET", nil end
		local cost = Building.materials(recipe.materials, 1, 1)
		local consume: Inventory.Operation = { kind = "CONSUME", sources = { BAG }, materials = cost }
		return place(read, context, grid, recipe.outputId, cost, consume)
	end

	local function planPlaceItem(read: Read, context: Context, itemId: string, grid: Grid): (Batch?, Code?, string?)
		local denied = Building.activeError(context)
		if denied then return nil, denied, nil end
		denied = Building.bagError(read, context)
		if denied then return nil, denied, nil end
		local item = Inventory.readItem(read, itemId)
		if item == nil or item.location.kind ~= "CONTAINER" or item.location.containerId ~= BAG
			or item.constructionCostSnapshot == nil then return nil, "INVALID_TARGET", nil end
		local def = facilities[item.contentId]
		if def == nil or def.form ~= "INSTALL_ITEM_OR_DEPLOYED" then return nil, "INVALID_TARGET", nil end
		local consume: Inventory.Operation = { kind = "CONSUME_ITEM", from = BAG, itemId = itemId, quantity = 1 }
		return place(read, context, grid, item.contentId, item.constructionCostSnapshot, consume)
	end

	local function hold(read: Read): Hold?
		return (read.read("facilities", HOLD) :: unknown) :: Hold?
	end

	local function samePhase(action: Hold, context: Context): boolean
		return action.nonce == context.sessionNonce and action.phaseRevision == context.phaseRevision
	end

	local function playerHit(read: Read): number?
		local hit = read.read("player", "lastHit")
		return if type(hit) == "number" then hit else nil
	end

	local function ownedContents(read: Read, f: Facility): (ChangeSet.Plan?, ChangeSet.Plan?, { Resource.DropItem }, { Inventory.Operation })
		local job, containers = ports.planRetireStation(read, f.id)
		local production, outputId = ports.resource.planRetireProduction(read, f.id)
		local sources = table.clone(containers)
		if outputId then table.insert(sources, outputId) end
		if f.storageContainerId then table.insert(sources, f.storageContainerId) end
		if f.fuelContainerId then table.insert(sources, f.fuelContainerId) end
		local items: { Resource.DropItem } = {}
		local cleanup: { Inventory.Operation } = {}
		local seen: { [string]: boolean } = {}
		for _, id in sources do
			local container = Inventory.readContainer(read, id)
			if container and not seen[id] then
				seen[id] = true
				local remove: Inventory.Operation = { kind = "REMOVE_EMPTY_FACILITY_CONTAINER", containerId = id, facilityId = f.id }
				table.insert(cleanup, remove)
				for _, itemId in container.orderedSlotItemRefs do
					local item = assert(Inventory.readItem(read, itemId))
					local dropItem: Resource.DropItem = { from = id, itemId = itemId, quantity = item.quantity }
					table.insert(items, dropItem)
				end
			end
		end
		return job, production, items, cleanup
	end

	local function demolitionError(read: Read, context: Context, f: Facility): Code?
		local denied = checkAccess(read, context, f.id, rules.building.demolishRangeStuds)
		if denied then return denied end
		if f.hp ~= facilities[f.definitionId].maxHP then return "INVALID_STATE" end
		if f.lastDamageAtMs and context.activeTimeMs < f.lastDamageAtMs + rules.building.demolishAfterDamageMs then
			return "COOLDOWN"
		end
		local job, _, items = ownedContents(read, f)
		if job or #items > 0 then return "BLOCKED" end
		return nil
	end

	local function retire(read: Read, f: Facility, inventoryOrDrop: Batch?, job: ChangeSet.Plan?, production: ChangeSet.Plan?, destroyed: boolean?): Batch
		local ids = table.clone(Building.ids(read))
		table.remove(ids, assert(table.find(ids, f.id)))
		local writes = { write(read, INDEX, ids), write(read, key(f.id), nil), write(read, "retired:" .. f.id, if destroyed then "DESTROYED" else true) }
		local action = hold(read)
		if action and action.facilityId == f.id then table.insert(writes, write(read, HOLD, nil)) end
		local result = batch(read, writes, inventoryOrDrop)
		if job then table.insert(result.plans, job) end
		if production then table.insert(result.plans, production) end
		local power = ports.planDisconnect(read, f.id)
		if #power.writes > 0 then table.insert(result.plans, power) end
		return result
	end

	local function planDamage(read: Read, context: Context, id: string, amount: number): (Batch?, Code?, string?)
		local denied = Building.activeError(context)
		if denied then return nil, denied, nil end
		local f = Building.read(read, id)
		if f == nil then return nil, "INVALID_TARGET", nil end
		if not Value.integer(amount, 1, MAX_INTEGER) then return nil, "BAD_REQUEST", nil end
		if amount < f.hp then
			local nextFacility = table.clone(f)
			nextFacility.hp -= amount
			nextFacility.lastDamageAtMs = context.activeTimeMs
			nextFacility.damageRevision = read.revision() + 1
			local writes = { write(read, key(id), nextFacility) }
			local action = hold(read)
			if action and action.facilityId == id then table.insert(writes, write(read, HOLD, nil)) end
			return batch(read, writes, nil), nil, nil
		end
		if not Building.powerSettled(read, context) then return nil, "NOT_READY", nil end
		local job, production, items, cleanup = ownedContents(read, f)
		local drop: Batch? = nil
		local dropId: string? = nil
		if #items > 0 then
			local point = ports.dropPosition(read, f)
			if point == nil then return nil, "BLOCKED", nil end
			local planned, err, source = ports.resource.planDrop(read, context, "DESTROYED", point, items, cleanup)
			if planned == nil then return nil, err or "INTERNAL_ERROR", nil end
			drop, dropId = planned, source
		elseif #cleanup > 0 then
			local removal, err = Inventory.plan(read, cleanup, ports.newId)
			if not removal then return nil, err, nil end
			drop = removal
		end
		return retire(read, f, drop, job, production, true), nil, dropId
	end

	local function repairTool(read: Read): (Inventory.Item?, Definition?)
		local item = Inventory.activeHand(read)
		if item == nil or item.durability == nil or item.durability <= 0 then return nil, nil end
		return item, repairTools[item.contentId]
	end

	local function repairTarget(read: Read, id: string, facility: Facility?): RepairTarget?
		if facility then
			return { definitionId = facility.definitionId, hp = facility.hp, position = position(facility),
				damageRevision = facility.damageRevision }
		end
		local port = ports.robotRepair
		return if port then port.readStopped(read, id) else nil
	end

	local function begin(read: Read, context: Context, id: string, actionKind: "DEMOLISH" | "REPAIR"): (Batch?, Code?, string?)
		local denied = Building.activeError(context)
		if denied then return nil, denied, nil end
		local previous = hold(read)
		if previous and samePhase(previous, context) and previous.playerHit == playerHit(read) then
			return nil, "INVALID_STATE", nil
		end
		local f = Building.read(read, id)
		local target = repairTarget(read, id, f)
		if not target then return nil, "INVALID_TARGET", nil end
		local duration = rules.building.demolishHoldMs
		local toolId: string? = nil
		if actionKind == "DEMOLISH" then
			if not f then return nil, "INVALID_TARGET", nil end
			denied = demolitionError(read, context, f)
		else
			local item, tool = repairTool(read)
			local repair = repairs[target.definitionId]
			if item == nil or tool == nil or repair == nil then return nil, "INVALID_TARGET", nil end
			if not Value.integer(target.hp, 1, repair.maxValue - 1) then return nil, "INVALID_STATE", nil end
			denied = reachable(read, context, target.position, math.min(rules.repair.fieldRangeStuds, assert(tool.repairRangeStuds)))
			local fullLoss = if item.contentId == "TOOL-07" then repair.fullLossWrenchMs else repair.fullLossPoweredMs
			duration = math.max(rules.repair.fieldMinMs, 1000 * math.ceil(fullLoss * (repair.maxValue - target.hp) / (repair.maxValue * 1000)))
			toolId = item.itemId
		end
		if denied then return nil, denied, nil end
		local token = ports.newId()
		if not Value.isId(token) then return nil, "CONFLICT", nil end
		local pending: Hold = { token = token, facilityId = id, kind = actionKind, readyAtMs = context.activeTimeMs + duration,
			nonce = context.sessionNonce, phaseRevision = context.phaseRevision, facilityDamage = target.damageRevision,
			robotHp = if f then nil else target.hp, robotPoint = if f then nil else target.position,
			robotDefinition = if f then nil else target.definitionId,
			playerHit = playerHit(read), toolId = toolId }
		return batch(read, { write(read, HOLD, pending) }, nil), nil, token
	end

	local function planCancel(read: Read, context: Context, token: string): (Batch?, Code?)
		local denied = Building.activeError(context)
		if denied then return nil, denied end
		local action = hold(read)
		if action == nil or action.token ~= token then return nil, "INVALID_TARGET" end
		return batch(read, { write(read, HOLD, nil) }, nil), nil
	end

	-- The input owner calls this while the action is held and calls it with held=false on release.
	local function planStepAction(read: Read, context: Context, token: string, held: boolean): (Batch?, Code?)
		local denied = Building.activeError(context)
		if denied then return nil, denied end
		local action = hold(read)
		if action == nil or action.token ~= token then return nil, "INVALID_TARGET" end
		local f = Building.read(read, action.facilityId)
		local target = repairTarget(read, action.facilityId, f)
		local tool, stats = repairTool(read)
		if not held or not samePhase(action, context) or action.playerHit ~= playerHit(read)
			or target == nil or target.damageRevision ~= action.facilityDamage
			or (f == nil and action.robotHp == nil)
			or (action.robotHp ~= nil and (f ~= nil or target.hp ~= action.robotHp or target.definitionId ~= action.robotDefinition
				or not action.robotPoint or distanceSquared(target.position, action.robotPoint) ~= 0))
			or (action.kind == "REPAIR" and (tool == nil or stats == nil or tool.itemId ~= action.toolId)) then
			return planCancel(read, context, token)
		end
		local distance = if action.kind == "DEMOLISH" then rules.building.demolishRangeStuds
			else math.min(rules.repair.fieldRangeStuds, assert(assert(stats).repairRangeStuds))
		if reachable(read, context, target.position, distance) then return planCancel(read, context, token) end
		if context.activeTimeMs < action.readyAtMs then return nil, nil end
		denied = Building.bagError(read, context)
		if denied then return nil, denied end
		if action.kind == "DEMOLISH" then
			if not f then return planCancel(read, context, token) end
			denied = demolitionError(read, context, f)
			if denied then return nil, denied end
			if not Building.powerSettled(read, context) then return nil, "NOT_READY" end
			local grants: { Inventory.Operation } = {}
			for material, count in f.cost do
				local quantity = math.floor(count * rules.building.demolishRefundRatio)
				if quantity > 0 then
					local grant: Inventory.Grant = { kind = "GRANT", to = BAG, contentId = material, quantity = quantity }
					table.insert(grants, grant)
				end
			end
			local _, production, _, cleanup = ownedContents(read, f)
			table.move(cleanup, 1, #cleanup, #grants + 1, grants)
			local inventory, err = Inventory.plan(read, grants, ports.newId)
			if err then return nil, err end
			return retire(read, f, inventory, nil, production), nil
		end

		local repair = assert(repairs[target.definitionId])
		local materials = Building.materials(repair.fullLossMaterials, repair.maxValue - target.hp, repair.maxValue)
		local consume: Inventory.Operation = { kind = "CONSUME", sources = { BAG }, materials = materials }
		local wear: Inventory.Operation = { kind = "WEAR", itemId = assert(action.toolId), by = 1 }
		local inventory, err = Inventory.plan(read, { consume, wear }, ports.newId)
		if err == "INSUFFICIENT_ITEMS" then return planCancel(read, context, token) end
		if inventory == nil then return nil, err or "INTERNAL_ERROR" end
		if not f then
			local robotPlan, failure = assert(ports.robotRepair).planRestore(read, context, action.facilityId, target.hp, repair.maxValue)
			if not robotPlan then return nil, failure or "INVALID_STATE" end
			local result = batch(read, { write(read, HOLD, nil) }, inventory)
			table.insert(result.plans, robotPlan)
			return result, nil
		end
		local repaired = table.clone(f)
		repaired.hp = repair.maxValue
		return batch(read, { write(read, HOLD, nil), write(read, key(f.id), repaired) }, inventory), nil
	end

	local function configure(read: Read, context: Context, id: string, setting: "LIGHT" | "PRODUCTION" | "FILTER",
		enabled: boolean?, contentId: string?, allowedContentIds: { string }?): (Batch?, Code?)
		local denied = Building.activeError(context)
		if denied then return nil, denied end
		local f = Building.read(read, id)
		if not f then return nil, "INVALID_TARGET" end
		denied = checkAccess(read, context, f.id, rules.craft.accessStuds)
		if denied then return nil, denied end
		if not Building.powerSettled(read, context) then return nil, "NOT_READY" end
		local definition = facilities[f.definitionId]
		if setting == "FILTER" then
			local container = f.storageContainerId
			if not container then return nil, "INVALID_TARGET" end
			local result, rejected = Inventory.plan(read, {
				{ kind = ("FILTER" :: "FILTER"), containerId = container, allowed = allowedContentIds },
			}, ports.newId)
			return result, rejected
		end
		local updated = table.clone(f)
		if setting == "LIGHT" then
			if definition.role ~= "LIGHT" then return nil, "INVALID_TARGET" end
			updated.lightEnabled = enabled
		else
			local allowed = definition.outputContentIds
			if not contentId or not allowed or not table.find(allowed, contentId) then return nil, "INVALID_TARGET" end
			if (updated.productionId or allowed[1]) ~= contentId then
				updated.productionId, updated.productionMs = contentId, 0
			end
		end
		return batch(read, { write(read, key(f.id), updated) }, nil), nil
	end

	local function planCommand(context: Context, command: Protocol.Command, read: Read): Router.Decision
		local result: Batch?, denied: Code?, token: string?
		if command.command == "Build.PlaceDirect" then
			result, denied = planPlaceDirect(read, context, command.payload.recipeId, command.payload)
		elseif command.command == "Build.PlaceItem" then
			result, denied = planPlaceItem(read, context, command.payload.itemId, command.payload)
		elseif command.command == "Facility.SetLight" then
			result, denied = configure(read, context, command.payload.facilityId, "LIGHT", command.payload.enabled, nil, nil)
		elseif command.command == "Facility.SetProduction" then
			result, denied = configure(read, context, command.payload.facilityId, "PRODUCTION", nil, command.payload.resourceContentId, nil)
		elseif command.command == "Storage.SetFilter" then
			result, denied = configure(read, context, command.payload.facilityId, "FILTER", nil, nil, command.payload.allowedContentIds)
		elseif command.command == "Build.BeginDemolish" then
			result, denied, token = begin(read, context, command.payload.facilityId, "DEMOLISH")
		elseif command.command == "Build.CancelDemolish" then
			local action = hold(read)
			if action == nil or action.kind ~= "DEMOLISH" then return { kind = "REJECT", code = "INVALID_TARGET" } end
			result, denied = planCancel(read, context, command.payload.actionToken)
		else
			return { kind = "REJECT", code = "BAD_REQUEST" }
		end
		if result == nil then return { kind = "REJECT", code = denied or "INTERNAL_ERROR" } end
		return { kind = "WRITE", batch = result, result = if token then { actionToken = token } else nil }
	end

	return table.freeze({
		planCommand = planCommand, planPlaceDirect = planPlaceDirect, planPlaceItem = planPlaceItem, planDamage = planDamage,
		checkAccess = checkAccess, nearbyStorage = nearbyStorage,
		planBeginDemolish = function(read: Read, context: Context, id: string) return begin(read, context, id, "DEMOLISH") end,
		planBeginRepair = function(read: Read, context: Context, id: string) return begin(read, context, id, "REPAIR") end,
		planStepAction = planStepAction, planCancel = planCancel,
		planRepairAction = function(read: Read, context: Context, id: string, stage: "BEGIN" | "TICK"): (Batch?, Code?, number?)
			if stage == "BEGIN" then
				local result, failure = begin(read, context, id, "REPAIR")
				-- A subsequent held tick reads the duration calculated by Building.
				return result, failure, if result then context.activeTimeMs + 1 else nil
			end
			local action = hold(read)
			if not action or action.kind ~= "REPAIR" or action.facilityId ~= id then return nil, "INVALID_TARGET", nil end
			local result, failure = planStepAction(read, context, action.token, true)
			return result, failure, if not result and not failure and action.readyAtMs > context.activeTimeMs then action.readyAtMs else nil
		end,
		planProductionProgress = function(read: Read, f: Facility, elapsed: number, cycle: number): Batch
			local updated = table.clone(f)
			updated.productionMs, updated.productionCycle = elapsed, cycle
			return batch(read, { write(read, key(f.id), updated) }, nil)
		end,
		pendingDemolish = function(read: Read): string?
			local action = hold(read)
			return if action and action.kind == "DEMOLISH" then action.token else nil
		end,
		pendingRepair = function(read: Read): string?
			local action = hold(read)
			return if action and action.kind == "REPAIR" then action.token else nil
		end,
	})
end

return table.freeze(Building)
