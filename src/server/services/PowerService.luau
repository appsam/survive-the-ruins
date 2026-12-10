--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local RuntimeData = require("../config/RuntimeData")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local ServerState = require("../state/ServerState")
local Inventory = require("./InventoryService")

local Power = {}
-- One integer unit is 1/60000 E, so rate (E/min) times active milliseconds is exact.
local UNITS_PER_E = 60000
local MAX_INTEGER = 9007199254740991
local CLOCK_KEY = "lastActiveMs"
local rules = RuntimeData.rules

type Code = Protocol.Code
type ReadPort = Coordinator.ReadPort
type Context = ServerState.CommandContext
type Direction = "DEPOSIT" | "WITHDRAW"
type Stats = {
	read role: string?, read capacityE: number?, read connectionRangeStuds: number?,
	read fuelId: string?, read fuelWorkMs: number?, read outputEPerMin: number?,
	read dayOutputEPerMin: number?, read nightOutputEPerMin: number?, read chargeEPerMin: number?,
	read attackEPerMin: number?, read workEPerMin: number?,
	read maxEnergyE: number?, read moveEPerMin: number?, read activeEPerMin: number?,
}

local stats: { [string]: Stats } = {}
local stackLimits: { [string]: number } = {}
for _, raw in RuntimeData.content.definitions do
	stats[raw.id] = (raw.stats :: unknown) :: Stats
	if type(raw.stackLimit) == "number" then
		stackLimits[raw.id] = raw.stackLimit
	end
end

local priority: { [string]: number } = {}
for rank, category in rules.power.priority do
	priority[category] = rank
end

export type Facility = {
	read id: string, read definitionId: string, read hp: number,
	read x: number, read z: number, read installedAtActiveMs: number,
	read fuelContainerId: string?,
	-- Set by the owner only while the facility can actually defend, produce, craft or illuminate.
	read demandSinceActiveMs: number?, read demandUntilActiveMs: number?,
}
-- Read ports are synchronous and use the captured world revision.
export type BuildingRead = (ReadPort) -> { Facility }
export type Arrival = {
	read robotId: string, read definitionId: string, read stationId: string,
	read arrivedAtActiveMs: number, read dockedAtActiveMs: number?,
}
-- Robot provides one eligible arrival per robot. A waiting robot has no docked timestamp.
-- Recall, destruction, or manual stop removes the arrival before the next tick.
export type RobotRead = (ReadPort) -> { Arrival }

type Flow = { batteryId: string?, units: number }
type Generation = Flow & { status: "RUNNING" | "FULL_STORAGE" | "FUEL_EMPTY" | "NO_POWER" | "IDLE" }
type Consumption = Flow & { requestedUnits: number, poweredMs: number, status: "POWERED" | "NO_POWER" }
export type Supply = {
	fromActiveMs: number, throughActiveMs: number,
	generation: { [string]: Generation }, consumption: { [string]: Consumption },
	chargeCompleted: { { robotId: string, stationId: string } },
}

type Battery = { facility: Facility, units: number, capacity: number, rangeSquared: number }
type Demand = {
	facility: Facility, rank: number, since: number, duration: number, units: number, arrival: Arrival?,
}

local function activeError(context: Context): Code?
	if context.actorUserId ~= context.worldOwnerUserId then
		return "NOT_OWNER"
	elseif context.phase ~= "ACTIVE" then
		return "NOT_READY"
	elseif not Value.integer(context.activeTimeMs, 0, MAX_INTEGER) then
		return "INVALID_STATE"
	end
	return nil
end

local function batteryKey(id: string): string return "battery:" .. id end
local function oilKey(id: string): string return "oil:" .. id end
local function dockKey(id: string): string return "dock:" .. id end
local function robotKey(id: string): string return "robot:" .. id end

local function unitsAt(read: ReadPort, key: string, maximum: number): number
	local stored = read.read("power", key)
	if stored == nil then
		return 0
	end
	assert(type(stored) == "number" and Value.integer(stored, 0, maximum), "invalid power record")
	return stored
end

function Power.readBattery(read: ReadPort, id: string): number
	return unitsAt(read, batteryKey(id), assert(stats["FAC-19"].capacityE) * UNITS_PER_E)
end

function Power.readOil(read: ReadPort, id: string): number
	local oil = stats["FAC-17"]
	return unitsAt(read, oilKey(id), assert(oil.outputEPerMin) * assert(oil.fuelWorkMs))
end

function Power.readRobotEnergy(read: ReadPort, id: string, definitionId: string): number
	return unitsAt(read, robotKey(id), assert(stats[definitionId].maxEnergyE) * UNITS_PER_E)
end

function Power.readDock(read: ReadPort, stationId: string): string?
	local stored = read.read("power", dockKey(stationId))
	return if type(stored) == "string" then stored else nil
end

local function write(read: ReadPort, writes: { ChangeSet.Write }, key: string, value: Value.Data?)
	local expected = read.read("power", key)
	if expected ~= value then
		local change: ChangeSet.Write = { scope = "power", key = key, expected = expected, nextValue = value }
		table.insert(writes, change)
	end
end

-- Compose only with the original Inventory grant for this robot ID.
function Power.planInitializeRobot(read: ReadPort, id: string, definitionId: string): (ChangeSet.Plan?, Code?)
	local definition = stats[definitionId]
	if definition == nil or definition.maxEnergyE == nil or not Value.isId(id) or #id > 118 then
		return nil, "INVALID_TARGET"
	end
	local key = robotKey(id)
	if read.read("power", key) ~= nil then
		return nil, "CONFLICT"
	end
	local writes: { ChangeSet.Write } = {}
	write(read, writes, key, definition.maxEnergyE * UNITS_PER_E)
	return { owner = "Power", writes = writes }, nil
end

-- Compose only with retirement of the same verified portable robot.
function Power.planRetireRobots(read: ReadPort, ids: { string }): (ChangeSet.Plan?, Code?)
	local writes: { ChangeSet.Write } = {}
	for _, id in ids do
		local key = robotKey(id)
		if read.read("power", key) == nil then return nil, "CONFLICT" end
		write(read, writes, key, nil)
	end
	return { owner = "Power", writes = writes }, nil
end

-- The two durations share a start; during their overlap only the greater rate applies.
function Power.planConsumeRobot(
	read: ReadPort, id: string, definitionId: string, moveMs: number, activeMs: number
): (ChangeSet.Plan?, Code?)
	local definition = stats[definitionId]
	if definition == nil or definition.maxEnergyE == nil or read.read("power", robotKey(id)) == nil then
		return nil, "INVALID_TARGET"
	end
	local moveRate, activeRate = assert(definition.moveEPerMin), assert(definition.activeEPerMin)
	local bound = math.floor(MAX_INTEGER / (moveRate + activeRate))
	if not Value.integer(moveMs, 0, bound) or not Value.integer(activeMs, 0, bound) then
		return nil, "BAD_REQUEST"
	end
	local used = moveMs * moveRate + activeMs * activeRate - math.min(moveMs, activeMs) * math.min(moveRate, activeRate)
	local stored = Power.readRobotEnergy(read, id, definitionId)
	if used > stored then
		return nil, "POWER_UNAVAILABLE"
	end
	local writes: { ChangeSet.Write } = {}
	if used > 0 then
		write(read, writes, robotKey(id), stored - used)
	end
	return { owner = "Power", writes = writes }, nil
end

local function fuelBuffer(read: ReadPort, facility: Facility): (Inventory.Container?, number, number)
	local id = facility.fuelContainerId
	if id then
		local buffer, capacity, usage = Inventory.readContainer(read, id)
		if buffer and buffer.kind == "FUEL" and buffer.ownerRef == facility.id then
			return buffer, capacity or 0, usage or 0
		end
	end
	return nil, 0, 0
end

local function fuelStacks(read: ReadPort, container: Inventory.Container, fuelId: string): { Inventory.Item }
	local slots = {}
	for slot in container.orderedSlotItemRefs do
		table.insert(slots, slot)
	end
	table.sort(slots)
	local stacks = {}
	for _, slot in slots do
		local item = Inventory.readItem(read, container.orderedSlotItemRefs[slot])
		if item and item.contentId == fuelId then
			table.insert(stacks, item)
		end
	end
	return stacks
end

function Power.planTransferFuel(
	read: ReadPort, context: Context, buildings: BuildingRead, access: Inventory.Access, facilityId: string,
	direction: Direction, quantity: number, newId: () -> string
): (ChangeSet.Batch?, Code?, Inventory.Outcome?)
	local denied = activeError(context)
	if denied then
		return nil, denied, nil
	end
	if not Value.integer(quantity, 1, MAX_INTEGER) or (direction ~= "DEPOSIT" and direction ~= "WITHDRAW") then
		return nil, "BAD_REQUEST", nil
	end
	-- Settle earlier power slices before moving fuel so a deposit cannot power past time.
	local last = read.read("power", CLOCK_KEY)
	if last ~= nil and last ~= context.activeTimeMs then
		return nil, "NOT_READY", nil
	end
	local generator: Facility? = nil
	for _, facility in buildings(read) do
		if facility.id == facilityId and facility.hp > 0 and facility.definitionId == "FAC-17"
			and facility.installedAtActiveMs <= context.activeTimeMs then
			generator = facility
			break
		end
	end
	if generator == nil then
		return nil, "INVALID_TARGET", nil
	end
	local buffer, bufferCapacity, bufferUsed = fuelBuffer(read, generator)
	local bag, bagCapacity, bagUsed = Inventory.readContainer(read, Inventory.openBag(context.actorUserId).containerId)
	if buffer == nil or bag == nil or bag.kind ~= "BAG" or bag.ownerRef ~= "player:" .. context.actorUserId then
		return nil, "INVALID_TARGET", nil
	end
	local deposit = direction == "DEPOSIT"
	local source = if deposit then bag else buffer
	local target = if deposit then buffer else bag
	local accessError = access.check(context, source, "TAKE")
	if accessError == nil then
		accessError = access.check(context, target, "PUT")
	end
	if accessError then
		return nil, accessError, nil
	end
	local fuelId = assert(stats[generator.definitionId].fuelId)
	local stacks = fuelStacks(read, source, fuelId)
	if #stacks == 0 then
		return nil, "INSUFFICIENT_ITEMS", nil
	end
	local room = bufferCapacity - bufferUsed
	if not deposit then
		local freeSlots = (bagCapacity or 0) - (bagUsed or 0)
		room = 0
		if freeSlots >= 0 then
			local limit = stackLimits[fuelId]
			room = freeSlots * limit
			for _, item in fuelStacks(read, bag, fuelId) do
				room += limit - item.quantity
			end
		end
	end
	if room <= 0 then
		return nil, "INVENTORY_FULL", nil
	end
	local wanted = math.min(quantity, room)
	local remaining = wanted
	local operations: { Inventory.Operation } = {}
	for _, item in stacks do
		if remaining == 0 then
			break
		end
		local moved = math.min(remaining, item.quantity)
		local operation: Inventory.Transfer = {
			kind = "TRANSFER", from = source.containerId, to = target.containerId, itemId = item.itemId, quantity = moved,
		}
		table.insert(operations, operation)
		remaining -= moved
	end
	local batch, err = Inventory.plan(read, operations, newId)
	if batch == nil then
		return nil, err, nil
	end
	local accepted = wanted - remaining
	return batch, nil, { acceptedQuantity = accepted, remainingQuantity = quantity - accepted }
end

local function nearest(
	batteries: { Battery }, facility: Facility, units: number, forGeneration: boolean
): Battery?
	local best: Battery? = nil
	local bestDistance = math.huge
	for _, battery in batteries do
		local available = if forGeneration then battery.capacity - battery.units else battery.units
		local dx, dz = facility.x - battery.facility.x, facility.z - battery.facility.z
		local distance = dx * dx + dz * dz
		if available >= units and distance <= battery.rangeSquared
			and (distance < bestDistance or (distance == bestDistance and best and battery.facility.id < best.facility.id)) then
			best, bestDistance = battery, distance
		end
	end
	return best
end

local function generate(
	read: ReadPort, facility: Facility, batteries: { Battery }, daylight: boolean, duration: number,
	writes: { ChangeSet.Write }, fuel: { Inventory.Operation }
): Generation
	local definition = stats[facility.definitionId]
	local oil = definition.role == "OIL_GENERATOR"
	local rate = if oil then assert(definition.outputEPerMin)
		elseif daylight then assert(definition.dayOutputEPerMin) else assert(definition.nightOutputEPerMin)
	if rate == 0 then
		return { units = 0, status = "IDLE" }
	end
	local battery = nearest(batteries, facility, 1, true)
	if battery == nil then
		local connected = nearest(batteries, facility, 0, true) ~= nil
		return { units = 0, status = if connected then "FULL_STORAGE" else "NO_POWER" }
	end
	local supplied = math.min(rate * duration, battery.capacity - battery.units)
	if oil then
		local remaining = Power.readOil(read, facility.id)
		if supplied > remaining then
			local buffer, _, unused = fuelBuffer(read, facility)
			if buffer and unused > 0 then
				local consume: Inventory.Operation = { kind = "CONSUME", sources = { buffer.containerId },
					materials = { [assert(definition.fuelId)] = 1 } }
				table.insert(fuel, consume)
				remaining += rate * assert(definition.fuelWorkMs)
			end
		end
		supplied = math.min(supplied, remaining)
		if supplied == 0 then
			return { units = 0, status = "FUEL_EMPTY" }
		end
		write(read, writes, oilKey(facility.id), remaining - supplied)
	end
	battery.units += supplied
	return { batteryId = battery.facility.id, units = supplied, status = "RUNNING" }
end

local function arrivalBefore(left: Arrival, right: Arrival): boolean
	return left.arrivedAtActiveMs < right.arrivedAtActiveMs
		or (left.arrivedAtActiveMs == right.arrivedAtActiveMs and left.robotId < right.robotId)
end

local function makeDemands(
	read: ReadPort, facilities: { Facility }, arrivalsByStation: { [string]: { Arrival } }, from: number, through: number
): ({ Demand }, { [string]: string })
	local demands: { Demand } = {}
	local docks: { [string]: string } = {}
	for _, facility in facilities do
		local definition = stats[facility.definitionId]
		local rate, rank, since, untilMs = 0, 0, facility.demandSinceActiveMs, facility.demandUntilActiveMs or through
		local reserved: Arrival? = nil
		if definition.role == "CHARGER" then
			local dock = Power.readDock(read, facility.id)
			for _, arrival in arrivalsByStation[facility.id] or {} do
				if arrival.arrivedAtActiveMs < through then
					local maximum = assert(stats[arrival.definitionId].maxEnergyE) * UNITS_PER_E
					local energy = Power.readRobotEnergy(read, arrival.robotId, arrival.definitionId)
					if energy < maximum and (energy > 0 or arrival.dockedAtActiveMs ~= nil) then
						if arrival.robotId == dock then
							reserved = arrival
							break
						elseif reserved == nil or arrivalBefore(arrival, reserved) then
							reserved = arrival
						end
					end
				end
			end
			since = nil
			if reserved then
				docks[facility.id] = reserved.robotId
				local dockedAt = reserved.dockedAtActiveMs
				since = if dockedAt then math.max(dockedAt, reserved.arrivedAtActiveMs) else nil
				untilMs = through
				rate, rank = assert(definition.chargeEPerMin), priority.ROBOT_CHARGE
			end
		elseif definition.role == "DEFENSE" then
			rate, rank = assert(definition.attackEPerMin), priority.DEFENSE
		elseif definition.role == "CRAFT_STATION" or definition.role == "PRODUCER" then
			rate, rank = assert(definition.workEPerMin), priority.CRAFT_AND_PRODUCTION
		elseif definition.role == "LIGHT" then
			rate, rank = assert(definition.activeEPerMin), priority.LIGHT
		end
		if since and rate > 0 then
			local duration = math.min(through, untilMs) - math.max(from, since)
			if duration > 0 then
				local units = rate * duration
				local requestedAt = since
				if reserved then
					local maximum = assert(stats[reserved.definitionId].maxEnergyE) * UNITS_PER_E
					units = math.min(units, maximum - Power.readRobotEnergy(read, reserved.robotId, reserved.definitionId))
					requestedAt = reserved.arrivedAtActiveMs
				end
				table.insert(demands, { facility = facility, rank = rank, since = requestedAt,
					duration = duration, units = units, arrival = reserved })
			end
		end
	end
	table.sort(demands, function(a: Demand, b: Demand)
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.since ~= b.since then return a.since < b.since end
		return a.facility.id < b.facility.id
	end)
	return demands, docks
end

-- Plan one bounded slice of server active time. Settle due slices before changing inputs.
-- Compose effects for the reported grants and charge returns at this revision, and publish
-- outcomes only after the combined batch commits.
function Power.planSupply(
	read: ReadPort, context: Context, buildings: BuildingRead, robots: RobotRead
): (ChangeSet.Batch?, Code?, Supply?)
	local denied = activeError(context)
	if denied then
		return nil, denied, nil
	end
	local revision = read.revision()
	local now = context.activeTimeMs
	local last = read.read("power", CLOCK_KEY)
	if last == nil then
		return { expectedRevision = revision, plans = { { owner = "Power", writes = {
			{ scope = "power", key = CLOCK_KEY, nextValue = now },
		} } } }, nil, nil
	end
	if type(last) ~= "number" or not Value.integer(last, 0, now) then
		return nil, "INVALID_STATE", nil
	elseif last == now then
		return nil, nil, nil
	end

	local dayElapsed = last % rules.world.dayDurationMs
	local daylight = dayElapsed < rules.world.daylightMs
	local toBoundary = (if daylight then rules.world.daylightMs else rules.world.dayDurationMs) - dayElapsed
	local through = last + math.min(now - last, rules.power.tickCandidateMs, toBoundary)
	local result: Supply = { fromActiveMs = last, throughActiveMs = through,
		generation = {}, consumption = {}, chargeCompleted = {} }
	local writes: { ChangeSet.Write } = {}
	local operations: { Inventory.Operation } = {}
	local batteries: { Battery } = {}
	local facilities: { Facility } = {}
	local ids: { [string]: boolean } = {}
	for _, facility in buildings(read) do
		if ids[facility.id] then
			return nil, "INVALID_STATE", nil
		end
		ids[facility.id] = true
		if facility.hp > 0 and facility.installedAtActiveMs <= last and stats[facility.definitionId] then
			table.insert(facilities, facility)
			local definition = stats[facility.definitionId]
			if definition.role == "BATTERY" then
				table.insert(batteries, { facility = facility, units = Power.readBattery(read, facility.id),
					capacity = assert(definition.capacityE) * UNITS_PER_E, rangeSquared = assert(definition.connectionRangeStuds) ^ 2 })
			end
		end
	end
	table.sort(facilities, function(a: Facility, b: Facility) return a.id < b.id end)

	local arrivalsByStation: { [string]: { Arrival } } = {}
	local seen: { [string]: boolean } = {}
	for _, arrival in robots(read) do
		if seen[arrival.robotId] or stats[arrival.definitionId] == nil or stats[arrival.definitionId].maxEnergyE == nil then
			return nil, "INVALID_STATE", nil
		end
		seen[arrival.robotId] = true
		local queue = arrivalsByStation[arrival.stationId]
		if not queue then
			queue = {}
			arrivalsByStation[arrival.stationId] = queue
		end
		table.insert(queue, arrival)
	end
	for _, facility in facilities do
		local role = stats[facility.definitionId].role
		if role == "OIL_GENERATOR" or role == "SOLAR_GENERATOR" then
			result.generation[facility.id] = generate(read, facility, batteries, daylight, through - last, writes, operations)
		end
	end
	local demands, docks = makeDemands(read, facilities, arrivalsByStation, last, through)
	for _, demand in demands do
		local facility, arrival = demand.facility, demand.arrival
		local battery = nearest(batteries, facility, demand.units, false)
		if battery == nil and arrival then
			battery = nearest(batteries, facility, 1, false)
		end
		local supplied = if battery then math.min(battery.units, demand.units) else 0
		if battery then
			battery.units -= supplied
		end
		result.consumption[facility.id] = {
			batteryId = if battery then battery.facility.id else nil, requestedUnits = demand.units, units = supplied,
			status = if supplied > 0 then "POWERED" else "NO_POWER",
			poweredMs = if arrival == nil and supplied > 0 then demand.duration else 0,
		}
		if arrival and supplied > 0 then
			local maximum = assert(stats[arrival.definitionId].maxEnergyE) * UNITS_PER_E
			local updated = Power.readRobotEnergy(read, arrival.robotId, arrival.definitionId) + supplied
			write(read, writes, robotKey(arrival.robotId), updated)
			if updated == maximum then
				docks[facility.id] = nil
				table.insert(result.chargeCompleted, { robotId = arrival.robotId, stationId = facility.id })
			end
		end
	end

	for _, facility in facilities do
		if stats[facility.definitionId].role == "CHARGER" then
			write(read, writes, dockKey(facility.id), docks[facility.id])
		end
	end
	for _, battery in batteries do
		if battery.units ~= Power.readBattery(read, battery.facility.id) then
			write(read, writes, batteryKey(battery.facility.id), battery.units)
		end
	end
	write(read, writes, CLOCK_KEY, through)
	local plans: { ChangeSet.Plan } = { { owner = "Power", writes = writes } }
	if #operations > 0 then
		local fuelPlan, err = Inventory.plan(read, operations, function() error("fuel consumption does not mint items") end)
		if fuelPlan == nil then
			return nil, err or "INTERNAL_ERROR", nil
		end
		for _, plan in fuelPlan.plans do
			table.insert(plans, plan)
		end
	end
	return { expectedRevision = revision, plans = plans }, nil, result
end

-- Compose with the Building removal plan. The owner handles unused fuel contents.
function Power.planDisconnect(read: ReadPort, facilityId: string): ChangeSet.Plan
	local writes: { ChangeSet.Write } = {}
	write(read, writes, batteryKey(facilityId), nil)
	write(read, writes, oilKey(facilityId), nil)
	write(read, writes, dockKey(facilityId), nil)
	return { owner = "Power", writes = writes }
end

Power.unitsPerE = UNITS_PER_E

return table.freeze(Power)
