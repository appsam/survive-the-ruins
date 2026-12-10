--!strict
local Journal = require("../state/AccountJournal")

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Data = require("../config/RuntimeData")
local Router = require("../network/CommandRouter")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local ServerState = require("../state/ServerState")
local Inventory = require("./InventoryService")

local Robot = require("./RobotService")

local Resource = {}
local BAG = "bag"
local MAX_INTEGER = 9007199254740991
local rules = Data.rules.resources
local loot = Data.loot
local ROBOT_HIT_MS = 1000
local MAX_LOOT_SLOTS = loot.containerStackCountWeights[#loot.containerStackCountWeights][1]

type ReadPort = Coordinator.ReadPort
type Context = ServerState.CommandContext
type Code = Protocol.Code
type Batch = ChangeSet.Batch
type Outcome = Inventory.Outcome
type Pick = (number, number) -> number
type Position = State.Position
type Actor = { userId: number, robotId: string? }
type TargetKind = "LOOT" | "NODE" | "DROP" | "PRODUCTION" | "STORAGE"

export type Site = {
	generation: number,
	status: State.ResourceStatus,
	hp: number?,
	readyAtMs: number?,
}
export type Target = { id: string, kind: TargetKind, position: Position, buildingId: string? }
export type Producer = { position: Position, definitionId: string, contentId: string }
export type DropKind = "DISCARDED" | "ENEMY" | "DESTROYED" | "BOSS"
export type Reward = {
	read id: string, read kind: "ENEMY" | "BOSS", read position: Position,
	read items: { { contentId: string, quantity: number } }, read expiresAtMs: number?,
}
export type Pickup = { itemId: string, quantity: number }
export type DropItem = Pickup & { from: string }

export type RecoverySupply = { [string]: { { contentId: string, quantity: number } } }

export type InitialLoot = { [string]: string }

export type Options = {
	recoverySupply: RecoverySupply?,
	initialLoot: InitialLoot?,
	-- Only map-approved outdoor floor slots may use the OUTDOOR weight row.
	outdoorFloorIds: { string }?,
	newId: () -> string,
	-- Start the same random stream for every retry of a Run/site/generation.
	randomForGeneration: (string, string, number) -> Pick,
	interactionRangeStuds: number,
	sitePosition: (ReadPort, string) -> Position?,
	actorPosition: (ReadPort, Actor) -> Position?,
	access: (ReadPort, Actor, Target) -> Code?,
	spawnClear: (ReadPort, Target, number) -> boolean,
	-- The map host checks indoor occupancy and facility collisions using the template footprint.
	indoorRefillClear: ((ReadPort, Target) -> boolean)?,
	dropPosition: (ReadPort, Context) -> Position?,
	dropClear: (ReadPort, Position) -> boolean,
	producer: (ReadPort, string) -> Producer?,
	storagePosition: (ReadPort, string) -> Position?,
	-- RobotService owns path, reservation, work/energy admission and assigned storage.
	robotAccess: (ReadPort, string, Target) -> Code?,
}

type LootEntry = { contentId: string, weight: number, min: number, max: number }
type Harvest = {
	nodeTypes: { string }, nodeTypesStatus: string?, damage: number, intervalMs: number, rangeStuds: number,
}
type Stats = {
	maxDurability: number?, harvest: Harvest?, harvestDPS: number?, outputQuantity: number?,
	outputContentIds: { string }?, outputBufferUnits: number?,
}
type Node = { rewardId: string, rewardQty: number, maxHP: number }
type LootSite = { buildingId: string?, kind: "CONTAINER" | "FLOOR", buildingType: string }
export type Drop = { position: Position, kind: DropKind?, expiresAtMs: number? }
type Buffer = { lastCycle: number, definitionId: string }

local definitions: { [string]: Stats } = {}
for _, definition in Data.content.definitions do
	definitions[definition.id] = (definition.stats :: unknown) :: Stats
end
local nodes: { [string]: string } = {}
for _, node in Data.mapNodes.nodes do
	nodes[node.id] = node.type
end
local nodeDefinitions = (Data.mapNodes.nodeDefinitions :: unknown) :: { [string]: Node }

local buildings: { [string]: string } = {}
for _, building in Data.mapBuildings.buildings do
	buildings[building.id] = building.type
end
local lootSites: { [string]: LootSite } = {}
for _, site in Data.mapLootSiteRefs.sites do
	lootSites[site.id] = {
		kind = site.kind :: "CONTAINER" | "FLOOR", buildingId = site.buildingId, buildingType = buildings[site.buildingId],
	}
end
local weights: { [string]: { number } } = {}
for _, row in loot.buildingWeights do
	weights[row.buildingType] = row.weights
end
local groups: { [string]: { LootEntry } } = {}
for _, group in loot.groups do
	groups[group.group] = (group.entries :: unknown) :: { LootEntry }
end

local function initialSite(read: ReadPort, id: string, known: boolean): Site?
	local stored = (read.read("resources", "site:" .. id) :: unknown) :: Site?
	if stored then
		return stored
	end
	local nodeType = nodes[id]
	if nodeType or known then
		local site: Site = { generation = 1, status = "AVAILABLE", hp = if nodeType then nodeDefinitions[nodeType].maxHP else nil }
		return (table.freeze(site) :: unknown) :: Site?
	end
	return nil
end

function Resource.readSite(read: ReadPort, id: string, recoverySupply: RecoverySupply?): Site?
	return initialSite(read, id, lootSites[id] ~= nil or (recoverySupply ~= nil and recoverySupply[id] ~= nil))
end

function Resource.readDrop(read: ReadPort, id: string): Drop?
	return (read.read("resources", "drop:" .. id) :: unknown) :: Drop?
end

-- Commands carry a generation-qualified handle. Inventory reuses one container per map site.
function Resource.dropIds(records: { [string]: Value.Data }?): { string }
	local ids: { string } = {}
	if records then
		for key in records do
			if string.sub(key, 1, 5) == "drop:" then table.insert(ids, string.sub(key, 6)) end
		end
	end
	table.sort(ids)
	return ids
end

local function sourceId(id: string): string return "resource:" .. id end
local function handle(id: string, generation: number): string return string.format("r:%.0f:%s", generation, id) end
local function bufferId(id: string): string return "production:" .. id end

local function write(read: ReadPort, key: string, value: unknown): ChangeSet.Write
	return { scope = "resources", key = key, expected = read.read("resources", key),
		nextValue = if value == nil then nil else assert(Value.snapshot(value)) }
end

local function combine(read: ReadPort, writes: { ChangeSet.Write }, inventory: Batch?): Batch
	local plans: { ChangeSet.Plan } = {}
	if inventory then
		assert(inventory.expectedRevision == read.revision())
		for _, plan in inventory.plans do
			table.insert(plans, plan)
		end
	end
	if #writes > 0 then
		local plan: ChangeSet.Plan = { owner = "Resource", writes = writes }
		table.insert(plans, plan)
	end
	return { expectedRevision = read.revision(), plans = plans }
end

local function projected(read: ReadPort, inventory: Batch): ReadPort
	return {
		revision = read.revision,
		read = function(scope, key)
			for _, plan in inventory.plans do
				for _, change in plan.writes do
					if change.scope == scope and change.key == key then
						return change.nextValue
					end
				end
			end
			return read.read(scope, key)
		end,
	}
end

local function active(context: Context): Code?
	if context.actorUserId ~= context.worldOwnerUserId then
		return "NOT_OWNER"
	end
	return if context.phase ~= "ACTIVE" then "NOT_READY" else nil
end

local function finitePosition(p: Position?): boolean
	return p ~= nil and #p == 3 and Value.finite(p[1]) and Value.finite(p[2]) and Value.finite(p[3])
end

local function player(context: Context): Actor
	return { userId = context.actorUserId }
end

local function nearby(a: Position, b: Position, range: number): boolean
	local x, y, z = a[1] - b[1], a[2] - b[2], a[3] - b[3]
	return x*x + y*y + z*z <= range*range
end

local function weighted<T>(entries: { T }, weight: (T, number) -> number, pick: Pick): T
	local total = 0
	for i, entry in entries do total += weight(entry, i) end
	local roll = pick(1, total)
	assert(Value.integer(roll, 1, total))
	for i, entry in entries do
		roll -= weight(entry, i)
		if roll <= 0 then return entry end
	end
	error("invalid loot weights")
end

local function lootGrant(contentId: string, quantity: number, container: string, pick: Pick): Inventory.Grant
	local maximum = definitions[contentId].maxDurability
	local durability: number? = nil
	if maximum then
		local minimum = math.ceil(maximum * loot.lootDurabilityMinRatio)
		local upper = math.floor(maximum * loot.lootDurabilityMaxRatio)
		durability = pick(minimum, upper)
		assert(Value.integer(durability, minimum, upper))
	end
	return { kind = "GRANT", to = container, contentId = contentId, quantity = quantity, initialDurability = durability }
end

local function rollLoot(site: LootSite, container: string, pick: Pick): { Inventory.Grant }
	local count = if site.kind == "FLOOR" then loot.floorStackCount
		else weighted(loot.containerStackCountWeights, function(row) return row[2] end, pick)[1]
	local grants: { Inventory.Grant } = {}
	for _ = 1, count do
		local group = weighted(loot.groupOrder, function(_, i) return weights[site.buildingType][i] end, pick)
		local entry = weighted(groups[group], function(row) return row.weight end, pick)
		local quantity = pick(entry.min, entry.max)
		assert(Value.integer(quantity, entry.min, entry.max))
		table.insert(grants, lootGrant(entry.contentId, quantity, container, pick))
	end
	return grants
end

local function emptied(site: Site, now: number, refill: number): Site
	return { generation = site.generation, status = "EMPTY_WAIT_TIMER", hp = site.hp, readyAtMs = now + refill }
end

function Resource.planExpireDrop(read: ReadPort, context: Context, id: string, newId: () -> string): (Batch?, Code?)
	local denied = active(context)
	if denied then return nil, denied end
	local key = "drop:" .. id
	local drop = Resource.readDrop(read, id)
	if drop == nil or drop.kind == "BOSS" or drop.expiresAtMs == nil
		or context.activeTimeMs < drop.expiresAtMs then return nil, nil end
	local container = Inventory.readContainer(read, id)
	if container == nil or container.kind ~= "DROP" then return nil, "CONFLICT" end
	local operations: { Inventory.Operation } = {}
	local robots: { string } = {}
	for _, itemId in container.orderedSlotItemRefs do
		local item = Inventory.readItem(read, itemId)
		if not item then return nil, "CONFLICT" end
		if item.robotId then
			if drop.kind ~= "DESTROYED" then return nil, "CONFLICT" end
			table.insert(robots, item.robotId)
			local expire: Inventory.Operation = { kind = "EXPIRE_DROPPED_ROBOT", containerId = id, robotId = item.robotId }
			table.insert(operations, expire)
		else
			local consume: Inventory.Operation = { kind = "CONSUME_ITEM", from = id, itemId = itemId, quantity = item.quantity }
			table.insert(operations, consume)
		end
	end
	local remove: Inventory.Operation = { kind = ("REMOVE_EMPTY_DROP" :: "REMOVE_EMPTY_DROP"), containerId = id }
	table.insert(operations, remove)
	local batch, err = Inventory.plan(read, operations, newId)
	if batch == nil then return nil, err or "INTERNAL_ERROR" end
	local composite = combine(read, { write(read, key, nil) }, batch)
	if #robots > 0 then
		local retirement, failure = Robot.planExpirePortable(read, id, robots)
		if not retirement then return nil, failure end
		table.move(retirement.plans, 1, #retirement.plans, #composite.plans + 1, composite.plans)
	end
	return composite, nil
end

function Resource.new(options: Options)
	local newId = options.newId
	local recovery: RecoverySupply = options.recoverySupply or {}
	assert(Value.finite(options.interactionRangeStuds) and options.interactionRangeStuds > 0)

	local sites = table.clone(lootSites)
	for _, id in options.outdoorFloorIds or {} do
		assert(Value.isId(id) and #id <= 100 and not (nodes[id] or sites[id] or recovery[id]), "invalid outdoor slot")
		sites[id] = { kind = "FLOOR", buildingType = "OUTDOOR" }
	end
	local function readSite(read: ReadPort, id: string): Site?
		return initialSite(read, id, sites[id] ~= nil or recovery[id] ~= nil)
	end

	local function siteTarget(read: ReadPort, id: string): Target?
		local site = sites[id]
		local isLoot = site ~= nil or recovery[id] ~= nil
		if not isLoot and not nodes[id] then return nil end
		local position = options.sitePosition(read, id)
		if not finitePosition(position) then return nil end
		return { id = id, position = assert(position), kind = if isLoot then "LOOT" else "NODE",
			buildingId = if site then site.buildingId else nil }
	end

	local function checkAccess(read: ReadPort, actor: Actor, target: Target, range: number): Code?
		local position = options.actorPosition(read, actor)
		if not finitePosition(position) or not finitePosition(target.position) then return "INVALID_TARGET" end
		if not nearby(assert(position), target.position, range) then return "OUT_OF_RANGE" end
		local denied = options.access(read, actor, target)
		if denied then return denied end
		if actor.robotId then return options.robotAccess(read, actor.robotId, target) end
		return nil
	end

	local function bagAccess(read: ReadPort, context: Context): Code?
		local bag = Inventory.readContainer(read, BAG)
		if bag == nil then return "NOT_READY" end
		return if bag.kind ~= "BAG" or bag.ownerRef ~= "player:" .. context.actorUserId then "NOT_OWNER" else nil
	end

	local function readLootSource(read: ReadPort, id: string): (string?, Inventory.Container?)
		local site = readSite(read, id)
		if site == nil or site.readyAtMs ~= nil then return nil, nil end
		local container, _, used = Inventory.readContainer(read, sourceId(id))
		if container == nil or used == 0 then return nil, nil end
		return handle(id, site.generation), container
	end

	local function materializeLoot(read: ReadPort, context: Context, id: string, generation: number): (Batch?, Code?)
		local destination = sourceId(id)
		local old, _, used = Inventory.readContainer(read, destination)
		if old and used ~= 0 then return nil, "CONFLICT" end
		local operations: { Inventory.Operation } = {}
		if old == nil then
			local open: Inventory.Open = { kind = "OPEN", containerKind = "LOOT", containerId = destination,
				ownerRef = id, slots = MAX_LOOT_SLOTS }
			table.insert(operations, open)
		end
		local pick = options.randomForGeneration(context.runId, id, generation)
		local supply = recovery[id]
		if supply then
			for _, entry in supply do
				table.insert(operations, lootGrant(entry.contentId, entry.quantity, destination, pick))
			end
		else
			local grants = rollLoot(sites[id], destination, pick)
			local initial = if generation == 1 and options.initialLoot then options.initialLoot[id] else nil
			if initial then
				-- Preserve an ordinary roll of this item. Otherwise replace one roll without adding a slot.
				local retained = false
				for index = #grants, 1, -1 do
					local grant = grants[index]
					if grant.contentId == initial then
						if retained then
							table.remove(grants, index)
						else
							grants[index] = { kind = "GRANT", to = destination, contentId = initial, quantity = 1,
								initialDurability = grant.initialDurability }
							retained = true
						end
					end
				end
				if not retained then
					grants[#grants] = lootGrant(initial, 1, destination, pick)
				end
			end
			for _, grant in grants do
				table.insert(operations, grant)
			end
		end
		local batch, err = Inventory.plan(read, operations, newId)
		return batch, if batch then nil else err or "INTERNAL_ERROR"
	end

	local function planOpen(read: ReadPort, context: Context, id: string): (Batch?, Code?)
		local denied = active(context)
		if denied then return nil, denied end
		if sites[id] == nil and recovery[id] == nil then return nil, "INVALID_TARGET" end
		local target = siteTarget(read, id)
		if target == nil then return nil, "INVALID_TARGET" end
		denied = checkAccess(read, player(context), target, options.interactionRangeStuds)
		if denied then return nil, denied end
		local site = assert(readSite(read, id))
		if site.readyAtMs then return nil, "COOLDOWN" end
		if readLootSource(read, id) then return nil, nil end
		return materializeLoot(read, context, id, site.generation)
	end

	local function planRefill(read: ReadPort, context: Context, id: string): (Batch?, Code?)
		local denied = active(context)
		if denied then return nil, denied end
		local site = readSite(read, id)
		if site == nil then return nil, "INVALID_TARGET" end
		local now = context.activeTimeMs
		if site.readyAtMs == nil or now < site.readyAtMs then return nil, nil end
		local target = siteTarget(read, id)
		if target == nil then return nil, "INVALID_TARGET" end
		local _, _, usage = Inventory.readContainer(read, sourceId(id))
		if usage and usage > 0 then return nil, "CONFLICT" end
		local key = "site:" .. id
		local indoor = options.indoorRefillClear
		local clear = if target.buildingId and indoor then indoor(read, target)
			else options.spawnClear(read, target, rules.refillOutdoorClearanceStuds)
		if not clear then
			if site.status == "WAIT_CLEARANCE" then return nil, nil end
			local waiting = table.clone(site)
			waiting.status = "WAIT_CLEARANCE"
			return combine(read, { write(read, key, waiting) }, nil), nil
		end
		if site.generation >= MAX_INTEGER then return nil, "LIMIT_REACHED" end
		local nodeType = nodes[id]
		local nextSite: Site = { generation = site.generation + 1, status = "AVAILABLE",
			hp = if nodeType then nodeDefinitions[nodeType].maxHP else nil }
		local inventory: Batch? = nil
		if nodeType == nil then
			local batch, err = materializeLoot(read, context, id, nextSite.generation)
			if batch == nil then return nil, err end
			inventory = batch
		end
		return combine(read, { write(read, key, nextSite) }, inventory), nil
	end

	local function take(read: ReadPort, context: Context, source: string, to: string, pickup: Pickup?, siteId: string?, dropId: string?): (Batch?, Code?, Outcome?)
		local operation: Inventory.Operation
		if pickup then
			local transfer: Inventory.Transfer = { kind = "TRANSFER", from = source, to = to, itemId = pickup.itemId, quantity = pickup.quantity, partial = true }
			operation = transfer
		else
			operation = { kind = "TAKE_ALL", from = source, to = to }
		end
		local batch, err, outcome = Inventory.plan(read, { operation }, newId)
		if batch == nil then return nil, err, nil end
		if siteId == nil and dropId == nil then return batch, nil, outcome end
		local _, _, usage = Inventory.readContainer(projected(read, batch), source)
		if usage ~= 0 then return batch, nil, outcome end

		if dropId then
			-- Let Inventory validate the transfer and deletion together against the same draft.
			local remove: Inventory.Operation = { kind = ("REMOVE_EMPTY_DROP" :: "REMOVE_EMPTY_DROP"), containerId = dropId }
			local finished, cleanupErr, collected = Inventory.plan(read, { operation, remove }, newId)
			if finished == nil then return nil, cleanupErr or "INTERNAL_ERROR", nil end
			return combine(read, { write(read, "drop:" .. dropId, nil) }, finished), nil, collected
		end
		if siteId then
			local site = readSite(read, siteId)
			if site then
				local refill = if nodes[siteId] then rules.nodeRefillMs else rules.lootRefillMs
				batch = combine(read, { write(read, "site:" .. siteId, emptied(site, context.activeTimeMs, refill)) }, batch)
			end
		end
		return batch, nil, outcome
	end

	local function planTake(read: ReadPort, context: Context, sourceHandle: string, pickup: Pickup?): (Batch?, Code?, Outcome?)
		local denied = active(context)
		if denied then return nil, denied, nil end
		denied = bagAccess(read, context)
		if denied then return nil, denied, nil end
		local id = string.match(sourceHandle, "^r:%d+:(.+)$")
		if id then
			if readLootSource(read, id) ~= sourceHandle then return nil, "INVALID_TARGET", nil end
			local target = siteTarget(read, id)
			if target == nil then return nil, "INVALID_TARGET", nil end
			denied = checkAccess(read, player(context), target, options.interactionRangeStuds)
			if denied then return nil, denied, nil end
			return take(read, context, sourceId(id), BAG, pickup, id, nil)
		end
		local drop = Resource.readDrop(read, sourceHandle)
		if drop == nil or (drop.expiresAtMs and context.activeTimeMs >= drop.expiresAtMs) then
			return nil, "INVALID_TARGET", nil
		end
		denied = checkAccess(read, player(context), { id = sourceHandle, kind = "DROP", position = drop.position }, options.interactionRangeStuds)
		if denied then return nil, denied, nil end
		return take(read, context, sourceHandle, BAG, pickup, nil, sourceHandle)
	end

	local function hitNode(read: ReadPort, context: Context, id: string, generation: number, damage: number,
		interval: number, cooldownKey: string, destination: string, tool: string?): (Batch?, Code?, Outcome?)
		local site = assert(readSite(read, id))
		if site.generation ~= generation then return nil, "CONFLICT", nil end
		if site.status ~= "AVAILABLE" then return nil, "INVALID_STATE", nil end
		local now = context.activeTimeMs
		local nextHit = read.read("resources", cooldownKey)
		if type(nextHit) == "number" and now < nextHit then return nil, "COOLDOWN", nil end
		local hp = math.max(assert(site.hp) - damage, 0)
		local nextSite: Site = { generation = generation, status = "AVAILABLE", hp = hp }
		local operations: { Inventory.Operation } = {}
		if tool then
			local wear: Inventory.Operation = { kind = "WEAR", itemId = tool, by = Data.rules.combat.harvestDurabilityPerValidHit }
			table.insert(operations, wear)
		end
		local inventory, err, outcome: Outcome?
		if hp > 0 then
			inventory, err = Inventory.plan(read, operations, newId)
		else
			local source = sourceId(id)
			local node = nodeDefinitions[nodes[id]]
			local original, _, used = Inventory.readContainer(read, source)
			if used and used > 0 then return nil, "CONFLICT", nil end
			if original == nil then
				local open: Inventory.Open = { kind = "OPEN", containerKind = "LOOT", containerId = source, ownerRef = id, slots = 1 }
				table.insert(operations, open)
			end
			local grant: Inventory.Grant = { kind = "GRANT", to = source, contentId = node.rewardId, quantity = node.rewardQty }
			table.insert(operations, grant)
			-- A full destination leaves the entire stack at the node and still commits the valid final hit.
			local takeAll: Inventory.Operation = { kind = "TAKE_ALL", from = source, to = destination }
			table.insert(operations, takeAll)
			inventory, err, outcome = Inventory.plan(read, operations, newId)
			if err == "INVENTORY_FULL" then
				table.remove(operations)
				inventory, err = Inventory.plan(read, operations, newId)
				outcome = { acceptedQuantity = 0, remainingQuantity = node.rewardQty }
			end
			nextSite.status = "DEPLETED_WITH_REMAINDER"
			if outcome and outcome.remainingQuantity == 0 then nextSite = emptied(nextSite, now, rules.nodeRefillMs) end
		end
		if err then return nil, err, nil end
		local result = combine(read, { write(read, "site:" .. id, nextSite), write(read, cooldownKey, now + interval) }, inventory)
		if outcome then Journal.add(read,result,"lifetimeHarvestUnits",outcome.acceptedQuantity) end
		return result,nil,outcome
	end

	local function planHarvest(read: ReadPort, context: Context, id: string, generation: number): (Batch?, Code?, Outcome?)
		local denied = active(context)
		if denied then return nil, denied, nil end
		denied = bagAccess(read, context)
		if denied then return nil, denied, nil end
		if nodes[id] == nil then return nil, "INVALID_TARGET", nil end
		local item = Inventory.selectedItem(read)
		if not item then return nil, "EMPTY_QUICKSLOT", nil end
		local harvest = definitions[item.contentId].harvest
		if harvest == nil or harvest.nodeTypesStatus ~= nil or not table.find(harvest.nodeTypes, nodes[id]) then
			return nil, "WRONG_EQUIPMENT", nil
		end
		if item.durability == nil or item.durability <= 0 then return nil, "DURABILITY_ZERO", nil end
		local target = siteTarget(read, id)
		if target == nil then return nil, "INVALID_TARGET", nil end
		denied = checkAccess(read, player(context), target, harvest.rangeStuds)
		if denied then return nil, denied, nil end
		return hitNode(read, context, id, generation, harvest.damage, harvest.intervalMs, "hit:player", BAG, item.itemId)
	end

	local function worker(read: ReadPort, id: string): (string?, Stats?)
		local location, itemId = Inventory.readRobotLocation(read, id)
		local item = if itemId then Inventory.readItem(read, itemId) else nil
		if location ~= "DEPLOYED" or item == nil then return nil, nil end
		local stats = definitions[item.contentId]
		if stats.harvestDPS == nil then return nil, nil end
		local cargo = "cargo:" .. id
		local container = Inventory.readContainer(read, cargo)
		if container == nil or container.kind ~= "ROBOT_CARGO" or container.ownerRef ~= id then return nil, nil end
		return cargo, stats
	end

	local function planRobotHarvest(read: ReadPort, context: Context, robotId: string, id: string, generation: number): (Batch?, Code?, Outcome?)
		local denied = active(context)
		if denied then return nil, denied, nil end
		local cargo, stats = worker(read, robotId)
		if cargo == nil or stats == nil or nodes[id] == nil then return nil, "INVALID_TARGET", nil end
		local _, capacity, used = Inventory.readContainer(read, cargo)
		if used == capacity then return nil, "INVENTORY_FULL", nil end
		local target = siteTarget(read, id)
		if target == nil then return nil, "INVALID_TARGET", nil end
		denied = checkAccess(read, { userId = context.actorUserId, robotId = robotId }, target, options.interactionRangeStuds)
		if denied then return nil, denied, nil end
		return hitNode(read, context, id, generation, assert(stats.harvestDPS), ROBOT_HIT_MS, "hit:robot:" .. robotId, cargo, nil)
	end

	local function readProduction(read: ReadPort, id: string): (Inventory.Container?, number?, number?)
		local producer = options.producer(read, id)
		if producer == nil then return nil, nil, nil end
		local record = (read.read("resources", "production:" .. id) :: unknown) :: Buffer?
		if record == nil or record.definitionId ~= producer.definitionId then return nil, nil, nil end
		return Inventory.readContainer(read, bufferId(id))
	end

	-- The production owner supplies the completed, powered cycle and commits its own plan with this batch.
	local function planProductionCycle(read: ReadPort, context: Context, id: string, cycle: number): (Batch?, Code?)
		local denied = active(context)
		if denied then return nil, denied end
		if not Value.isId(id) or #id > 100 or not Value.integer(cycle, 1, MAX_INTEGER) then return nil, "BAD_REQUEST" end
		local producer = options.producer(read, id)
		local stats = if producer then definitions[producer.definitionId] else nil
		if producer == nil or stats == nil or stats.outputBufferUnits == nil or stats.outputQuantity == nil
			or stats.outputContentIds == nil or not table.find(stats.outputContentIds, producer.contentId) then return nil, "INVALID_TARGET" end
		local key = "production:" .. id
		local old = (read.read("resources", key) :: unknown) :: Buffer?
		if old and old.definitionId ~= producer.definitionId then return nil, "CONFLICT" end
		if cycle ~= (if old then old.lastCycle + 1 else 1) then return nil, "CONFLICT" end
		local destination = bufferId(id)
		local operations: { Inventory.Operation } = {}
		if old == nil then
			local open: Inventory.Open = { kind = "OPEN", containerKind = "PRODUCTION", containerId = destination, ownerRef = id,
				definitionId = producer.definitionId }
			table.insert(operations, open)
		end
		local grant: Inventory.Grant = { kind = "GRANT", to = destination, contentId = producer.contentId, quantity = stats.outputQuantity }
		table.insert(operations, grant)
		local batch, err = Inventory.plan(read, operations, newId)
		if batch == nil then return nil, err end
		return combine(read, { write(read, key, { lastCycle = cycle, definitionId = producer.definitionId }) }, batch), nil
	end

	local function planRobotTake(read: ReadPort, context: Context, robotId: string, targetId: string,
		generation: number?, pickup: Pickup): (Batch?, Code?, Outcome?)
		local denied = active(context)
		if denied then return nil, denied, nil end
		local cargo = worker(read, robotId)
		if cargo == nil then return nil, "INVALID_TARGET", nil end
		local target: Target?
		local source: string
		local nodeId: string? = nil
		if generation ~= nil then
			local site = Resource.readSite(read, targetId)
			if nodes[targetId] == nil or site == nil or site.generation ~= generation
				or site.status ~= "DEPLETED_WITH_REMAINDER" then return nil, "INVALID_TARGET", nil end
			target, source, nodeId = siteTarget(read, targetId), sourceId(targetId), targetId
		else
			local producer = options.producer(read, targetId)
			if producer == nil or readProduction(read, targetId) == nil then return nil, "INVALID_TARGET", nil end
			local productionTarget: Target = { id = targetId, kind = "PRODUCTION", position = producer.position }
			target = productionTarget
			source = bufferId(targetId)
		end
		if target == nil then return nil, "INVALID_TARGET", nil end
		denied = checkAccess(read, { userId = context.actorUserId, robotId = robotId }, target, options.interactionRangeStuds)
		if denied then return nil, denied, nil end
		return take(read, context, source, cargo, pickup, nodeId, nil)
	end

	local function planRobotDeliver(read: ReadPort, context: Context, robotId: string, storage: string, pickup: Pickup): (Batch?, Code?, Outcome?)
		local denied = active(context)
		if denied then return nil, denied, nil end
		local cargo = worker(read, robotId)
		local target = Inventory.readContainer(read, storage)
		local position = options.storagePosition(read, storage)
		if cargo == nil or target == nil or target.kind ~= "STORAGE" or position == nil then return nil, "INVALID_TARGET", nil end
		denied = checkAccess(read, { userId = context.actorUserId, robotId = robotId },
			{ id = storage, kind = "STORAGE", position = position }, options.interactionRangeStuds)
		if denied then return nil, denied, nil end
		local transfer: Inventory.Transfer = { kind = "TRANSFER", from = cargo, to = storage,
			itemId = pickup.itemId, quantity = pickup.quantity, partial = true, automatic = true }
		return Inventory.plan(read, { transfer }, newId)
	end

	local function planRetireProduction(read: ReadPort, id: string): (ChangeSet.Plan?, string?)
		local key = "production:" .. id
		if read.read("resources", key) == nil then return nil, nil end
		return { owner = "Resource", writes = { write(read, key, nil) } }, bufferId(id)
	end

	local function planDrop(read: ReadPort, context: Context, kind: DropKind, position: Position, items: { DropItem },
		cleanup: { Inventory.Operation }?): (Batch?, Code?, string?)
		local denied = active(context)
		if denied then return nil, denied, nil end
		if #items == 0 or not finitePosition(position) or not options.dropClear(read, position) then return nil, "BLOCKED", nil end
		local duration = if kind == "DISCARDED" then rules.droppedItemExpiryMs elseif kind == "ENEMY" then rules.enemyLootExpiryMs
			elseif kind == "DESTROYED" then rules.destroyedContentExpiryMs else nil
		for _, item in items do
			local original = Inventory.readItem(read, item.itemId)
			local source = Inventory.readContainer(read, item.from)
			if original == nil or source == nil or source.kind == "LOOT" or source.kind == "DROP"
				or source.kind == "BOSS_REWARD" then return nil, "INVALID_TARGET", nil end
			if original.robotId and kind ~= "DESTROYED" then return nil, "BLOCKED", nil end
		end

		local token = newId()
		if not Value.isId(token) or #token > 100 then return nil, "CONFLICT", nil end
		local id = "drop:" .. token
		local key = "drop:" .. id
		if read.read("resources", key) ~= nil then return nil, "CONFLICT", nil end
		local open: Inventory.Open = { kind = "OPEN", containerKind = "DROP", containerId = id, ownerRef = id, slots = #items }
		local operations: { Inventory.Operation } = { open }
		for _, item in items do
			local transfer: Inventory.Transfer = {
				kind = "TRANSFER", from = item.from, to = id, itemId = item.itemId, quantity = item.quantity,
			}
			table.insert(operations, transfer)
		end
		if cleanup then table.move(cleanup, 1, #cleanup, #operations + 1, operations) end
		local batch, err = Inventory.plan(read, operations, newId)
		if batch == nil then return nil, err or "INTERNAL_ERROR", nil end
		local drop: Drop = { position = position, kind = kind, expiresAtMs = if duration then context.activeTimeMs + duration else nil }
		local composite = combine(read, { write(read, key, drop) }, batch)
		composite.events = { { id = id, kind = "RESOURCE_DROP_CREATED" } }
		return composite, nil, id
	end

	local function planRewards(read: ReadPort, context: Context, rewards: { Reward }): (Batch?, Code?)
		local denied = active(context)
		if denied then return nil, denied end
		local operations: { Inventory.Operation } = {}
		local writes: { ChangeSet.Write } = {}
		local seen: { [string]: boolean } = {}
		for _, reward in rewards do
			local id = reward.id
			local stamp = "reward:" .. id
			if seen[id] or read.read("resources", stamp) ~= nil then return nil, "CONFLICT" end
			if not Value.isId(id) or #reward.items == 0 or not finitePosition(reward.position) then
				return nil, "INVALID_TARGET"
			end
			seen[id] = true
			-- Boss drops use the same pickup/cleanup path; their absence of expiry preserves the reward.
			local open: Inventory.Open = { kind = "OPEN", containerKind = "DROP", containerId = id,
				ownerRef = id, slots = #reward.items }
			table.insert(operations, open)
			for _, item in reward.items do
				local grant: Inventory.Grant = { kind = "GRANT", to = id, contentId = item.contentId, quantity = item.quantity }
				table.insert(operations, grant)
			end
			local drop: Drop = { position = reward.position, kind = reward.kind, expiresAtMs = reward.expiresAtMs }
			table.insert(writes, write(read, "drop:" .. id, drop))
			table.insert(writes, write(read, stamp, true))
		end
		local inventory, err = Inventory.plan(read, operations, newId)
		if inventory == nil then return nil, err or "INTERNAL_ERROR" end
		return combine(read, writes, inventory), nil
	end

	local function planCommand(context: Context, command: Protocol.Command, read: ReadPort): Router.Decision
		local batch: Batch? = nil
		local err: Code? = nil
		local outcome: Outcome? = nil
		if command.command == "Loot.Open" then
			batch, err = planOpen(read, context, command.payload.lootSiteId)
		elseif command.command == "Loot.Take" then
			local payload = command.payload
			batch, err, outcome = planTake(read, context, payload.sourceContainerId,
				{ itemId = payload.itemId, quantity = payload.quantity })
		elseif command.command == "Loot.TakeAll" then
			batch, err, outcome = planTake(read, context, command.payload.sourceContainerId, nil)
		elseif command.command == "Inventory.Drop" then
			err = active(context)
			if err then return { kind = "REJECT", code = err } end
			err = bagAccess(read, context)
			if err then return { kind = "REJECT", code = err } end
			local position = options.dropPosition(read, context)
			if position == nil then return { kind = "REJECT", code = "BLOCKED" } end
			err = checkAccess(read, player(context), { id = BAG, kind = "DROP", position = position }, options.interactionRangeStuds)
			if err then return { kind = "REJECT", code = err } end
			batch, err = planDrop(read, context, "DISCARDED", position,
				{ { from = BAG, itemId = command.payload.itemId, quantity = command.payload.quantity } })
		else
			return { kind = "REJECT", code = "BAD_REQUEST" }
		end
		if err then return { kind = "REJECT", code = err } end
		if batch == nil then return { kind = "READ" } end
		local result: Protocol.PublicResult? = if outcome then {
			acceptedQuantity = outcome.acceptedQuantity, remainingQuantity = outcome.remainingQuantity,
		} else nil
		return { kind = "WRITE", batch = batch, result = result,
			partial = outcome ~= nil and outcome.remainingQuantity > 0 }
	end

	return table.freeze({
		planCommand = planCommand, planRewards = planRewards,
		readLootSource = readLootSource, readSite = readSite,
		planRefill = planRefill,
		planHarvest = planHarvest,
		planRobotHarvest = planRobotHarvest,
		readProduction = readProduction,
		planProductionCycle = planProductionCycle,
		planRobotTake = planRobotTake,
		planRobotDeliver = planRobotDeliver,
		planDrop = planDrop,
		planExpireDrop = function(read: ReadPort, context: Context, id: string)
			return Resource.planExpireDrop(read, context, id, newId)
		end,
		planRetireProduction = planRetireProduction,
	})
end

return table.freeze(Resource)
