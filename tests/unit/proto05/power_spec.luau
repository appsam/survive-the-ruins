--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

local E = Power.unitsPerE
local stepMs = Data.rules.power.tickCandidateMs
local daylightMs = Data.rules.world.daylightMs
local dayMs = Data.rules.world.dayDurationMs
local FUEL = "FUEL-01"
local BAG = "bag"
local OIL = "oil"
local FUEL_BIN = "fuel-oil"

local function installation(id: string, definitionId: string, x: number?, demandSince: number?): Power.Facility
	return { id = id, definitionId = definitionId, hp = 1, x = x or 0, z = 0,
		installedAtActiveMs = 0, demandSinceActiveMs = demandSince }
end

local function fixture(restore: Coordinator.WorldSnapshot?, wall: number?)
	local time, serial = wall or 0, 0
	local facilities: { Power.Facility } = {}
	local arrivals: { Power.Arrival } = {}
	local accessError: Protocol.Code? = nil
	local world = WorldService.new({
		binding = { worldId = "test-world", runId = "test-run", worldOwnerUserId = 17,
			sessionNonce = if restore then "test-resume" else "test-nonce", leaseId = "test-lease",
			leaseEpoch = if restore then 2 else 1 },
		restore = restore, rules = Data.rules.world, expansion = Data.rules.expansion,
		spawn = { x = 0, y = 0, z = 0 }, nowMs = function() return time end,
		computePath = function() error("unexpected path request") end,
	})
	local buildings: Power.BuildingRead = function() return facilities end
	local robots: Power.RobotRead = function() return arrivals end
	local function newId(): string
		serial += 1
		return "item-" .. serial
	end
	local function advance(ms: number)
		time += ms
		assert(world.step())
	end
	local function inventory(operations: { Inventory.Operation })
		local batch, err = Inventory.plan(world, operations, newId)
		assert(batch, tostring(err))
		assert(world.commit(world.context(), batch))
	end
	local function transfer(direction: "DEPOSIT" | "WITHDRAW", quantity: number)
		return Power.planTransferFuel(world, world.context(), buildings, {
			check = function() return accessError end,
		}, OIL, direction, quantity, newId)
	end
	local function plan()
		return Power.planSupply(world, world.context(), buildings, robots)
	end
	local function tick(): Power.Supply?
		local batch, err, supply = plan()
		assert(err == nil, tostring(err))
		if batch then
			assert(world.commit(world.context(), batch))
		end
		return supply
	end
	local function seedPower(key: string, units: number)
		assert(world.commit(world.context(), {
			expectedRevision = world.revision(), plans = { { owner = "Power", writes = {
				{ scope = "power", key = key, expected = world.read("power", key), nextValue = units },
			} } },
		}))
	end
	return {
		world = world, facilities = facilities, arrivals = arrivals, tick = tick, plan = plan,
		activate = function() assert(world.transition(world.context(), "ACTIVE")) end,
		advance = advance, inventory = inventory, transfer = transfer, seed = seedPower,
		denyAccess = function(code: Protocol.Code?) accessError = code end,
	}
end

type Fixture = typeof(fixture())

local function oilContainers(f: Fixture, amount: number)
	local open: Inventory.Open = {
		kind = "OPEN", containerKind = "FUEL", containerId = FUEL_BIN, ownerRef = OIL, definitionId = "FAC-17",
	}
	local grant: Inventory.Grant = { kind = "GRANT", to = BAG, contentId = FUEL, quantity = amount }
	f.inventory({ Inventory.openBag(17), open, grant })
end

local function oilFacility(): Power.Facility
	return { id = OIL, definitionId = "FAC-17", hp = 1, x = 0, z = 0,
		installedAtActiveMs = 0, fuelContainerId = FUEL_BIN }
end

local function quantity(f: Fixture, id: string): number
	local container, _, used = Inventory.readContainer(f.world, id)
	assert(container)
	if id == FUEL_BIN then
		return assert(used)
	end
	local total = 0
	for _, itemId in container.orderedSlotItemRefs do
		local item = assert(Inventory.readItem(f.world, itemId))
		if item.contentId == FUEL then total += item.quantity end
	end
	return total
end

local function transfer(f: Fixture, direction: "DEPOSIT" | "WITHDRAW", amount: number, accepted: number)
	local batch, err, outcome = f.transfer(direction, amount)
	assert(batch and outcome, tostring(err))
	assert(outcome.acceptedQuantity == accepted and outcome.remainingQuantity == amount - accepted)
	assert(f.world.commit(f.world.context(), batch))
end

local function fuelAndSaturation()
	local f = fixture()
	table.insert(f.facilities, oilFacility())
	table.insert(f.facilities, installation("battery", "FAC-19", 80))
	f.activate()
	assert(f.tick() == nil)
	oilContainers(f, 14)
	f.denyAccess("OUT_OF_RANGE")
	local blocked, denied = f.transfer("DEPOSIT", 2)
	assert(blocked == nil and denied == "OUT_OF_RANGE")
	f.denyAccess(nil)
	transfer(f, "DEPOSIT", 14, 10)
	assert(quantity(f, FUEL_BIN) == 10 and quantity(f, BAG) == 4)
	local saturated, full = f.transfer("DEPOSIT", 1)
	assert(saturated == nil and full == "INVENTORY_FULL")
	transfer(f, "WITHDRAW", 9, 9)
	assert(quantity(f, FUEL_BIN) == 1 and quantity(f, BAG) == 13)

	f.seed("battery:battery", 1000 * E - 17)
	f.advance(stepMs)
	local late, notSettled = f.transfer("DEPOSIT", 1)
	assert(late == nil and notSettled == "NOT_READY" and quantity(f, FUEL_BIN) == 1)
	local batch, err, first = f.plan()
	assert(batch and first and err == nil and first.generation.oil.units == 17)
	assert(Power.readOil(f.world, OIL) == 0 and quantity(f, FUEL_BIN) == 1)
	f.seed("battery:battery", 1000 * E - 17)
	local receipt, stale = f.world.commit(f.world.context(), batch)
	assert(receipt == nil and stale == "CONFLICT" and quantity(f, FUEL_BIN) == 1)
	assert(Power.readBattery(f.world, "battery") == 1000 * E - 17)

	local filled = assert(f.tick())
	assert(filled.generation.oil.units == 17 and Power.readBattery(f.world, "battery") == 1000 * E)
	assert(Power.readOil(f.world, OIL) == 500 * E - 17 and quantity(f, FUEL_BIN) == 0)
	local withdraw, empty = f.transfer("WITHDRAW", 1)
	assert(withdraw == nil and empty == "INSUFFICIENT_ITEMS")
	f.advance(stepMs)
	assert(assert(f.tick()).generation.oil.status == "FULL_STORAGE")
	assert(Power.readOil(f.world, OIL) == 500 * E - 17)

	f.facilities[2] = installation("battery", "FAC-19", 80.01)
	f.advance(stepMs)
	assert(assert(f.tick()).generation.oil.status == "NO_POWER")
	assert(Power.readOil(f.world, OIL) == 500 * E - 17)
	f.facilities[2] = installation("battery", "FAC-19", 80)
	f.seed("battery:battery", 0)
	local generated = 17
	for _ = 1, 300000 / stepMs do
		f.advance(stepMs)
		generated += assert(f.tick()).generation.oil.units
	end
	assert(generated == 500 * E and Power.readOil(f.world, OIL) == 0)
	assert(Power.readBattery(f.world, "battery") == 500 * E - 17)
	f.advance(stepMs)
	assert(assert(f.tick()).generation.oil.status == "FUEL_EMPTY")
	print("[PROTO05] Real Inventory fuel cap, withdrawal, proportional burn, conflict and 500E bound passed")
end

local function sunlightAndLocalBatteries()
	local f = fixture()
	f.activate()
	f.advance(daylightMs - 1)
	f.tick()
	table.insert(f.facilities, installation("solar", "FAC-18"))
	table.insert(f.facilities, installation("battery-b", "FAC-19", -80))
	table.insert(f.facilities, installation("battery-a", "FAC-19", 80))
	f.advance(2)
	local dusk = assert(f.tick())
	assert(dusk.throughActiveMs == daylightMs and dusk.generation.solar.units == 60)
	assert(dusk.generation.solar.batteryId == "battery-a")
	local night = assert(f.tick())
	assert(night.generation.solar.units == 0 and night.generation.solar.status == "IDLE")
	assert(Power.readBattery(f.world, "battery-a") == 60 and Power.readBattery(f.world, "battery-b") == 0)
	-- The unspent sub-E storage survives the night while daylight cannot be counted twice.
	f.advance(dayMs - daylightMs - 1)
	while f.tick() do end
	assert(Power.readBattery(f.world, "battery-a") == 60)
	f.seed("battery:battery-a", 1000 * E)
	f.advance(67)
	local dawn = assert(f.tick())
	assert(dawn.generation.solar.batteryId == "battery-b" and dawn.generation.solar.units == 60 * 67)
	assert(Power.readBattery(f.world, "battery-b") == 60 * 67)
	print("[PROTO05] Day/night edge, fractional persistence, distance and one-battery generation passed")
end

local function priorityAndBlackout()
	local f = fixture()
	f.activate()
	table.insert(f.facilities, installation("light", "FAC-21", 0, 0))
	table.insert(f.facilities, installation("producer", "FAC-11", 0, 0))
	table.insert(f.facilities, installation("charger", "FAC-20"))
	table.insert(f.facilities, installation("turret", "FAC-09", 0, 0))
	table.insert(f.facilities, installation("battery", "FAC-19"))
	table.insert(f.arrivals, { stationId = "charger", robotId = "worker", definitionId = "BOT-01",
		arrivedAtActiveMs = 0, dockedAtActiveMs = 0 })
	f.tick()

	local defense = 15 * stepMs
	local charge = 50 * stepMs
	local work = 10 * stepMs
	local light = 2 * stepMs
	f.seed("battery:battery", defense + charge + work + light - 1)
	f.advance(stepMs)
	local supply = assert(f.tick()).consumption
	assert(supply.turret.units == defense and supply.charger.units == charge and supply.producer.units == work)
	assert(supply.light.units == 0 and supply.light.status == "NO_POWER" and supply.light.poweredMs == 0)
	assert(Power.readBattery(f.world, "battery") == light - 1)
	assert(Power.readRobotEnergy(f.world, "worker", "BOT-01") == charge)
	f.advance(stepMs)
	supply = assert(f.tick()).consumption
	assert(supply.turret.units == 0 and supply.charger.units == light - 1 and supply.producer.units == 0)
	assert(Power.readBattery(f.world, "battery") == 0)
	f.advance(stepMs)
	supply = assert(f.tick()).consumption
	assert(supply.charger.status == "NO_POWER" and Power.readDock(f.world, "charger") == "worker")
	assert(Power.readRobotEnergy(f.world, "worker", "BOT-01") == charge + light - 1)
	f.seed("battery:battery", defense + charge + work + light)
	f.advance(stepMs)
	supply = assert(f.tick()).consumption
	assert(supply.turret.poweredMs == stepMs and supply.producer.poweredMs == stepMs and supply.light.units == light)
	assert(supply.charger.units == charge and Power.readBattery(f.world, "battery") == 0)

	local g = fixture()
	g.activate()
	table.insert(g.facilities, installation("battery-near", "FAC-19"))
	table.insert(g.facilities, installation("battery-far", "FAC-19", 1))
	table.insert(g.facilities, installation("work-a", "FAC-11", 0, 2))
	table.insert(g.facilities, installation("work-b", "FAC-11", 0, 0))
	table.insert(g.facilities, installation("work-c", "FAC-11", 0, 0))
	g.tick()
	g.seed("battery:battery-near", work - 1)
	g.seed("battery:battery-far", work - 1)
	g.advance(stepMs)
	local insufficient = assert(g.tick()).consumption
	assert(insufficient["work-a"].units == work - 20)
	assert(insufficient["work-a"].batteryId == "battery-near")
	assert(insufficient["work-b"].units == 0 and insufficient["work-c"].units == 0)
	g.seed("battery:battery-near", work - 1)
	g.seed("battery:battery-far", work)
	g.advance(stepMs)
	local switched = assert(g.tick()).consumption
	assert(switched["work-b"].batteryId == "battery-far" and switched["work-b"].units == work)
	assert(switched["work-c"].units == 0 and switched["work-a"].units == 0)
	assert(Power.readBattery(g.world, "battery-near") == work - 1)
	print("[PROTO05] Defense > charge > work > light, FIFO/ID, no pooling, partial charge and blackout passed")
end

local function chargingQueue()
	local f = fixture()
	f.activate()
	table.insert(f.facilities, installation("charger", "FAC-20"))
	table.insert(f.facilities, installation("battery", "FAC-19"))
	f.tick()
	f.seed("battery:battery", 100000)
	f.seed("robot:worker-a", 100 * E - 2)
	f.seed("robot:worker-b", 100 * E - 1)
	table.insert(f.arrivals, { stationId = "charger", robotId = "worker-b", definitionId = "BOT-01",
		arrivedAtActiveMs = 0, dockedAtActiveMs = 0 })
	table.insert(f.arrivals, { stationId = "charger", robotId = "worker-a", definitionId = "BOT-01", arrivedAtActiveMs = 0 })
	table.insert(f.arrivals, { stationId = "charger", robotId = "worker-0", definitionId = "BOT-01",
		arrivedAtActiveMs = 1, dockedAtActiveMs = 1 })
	f.advance(stepMs)
	assert(#assert(f.tick()).chargeCompleted == 0 and Power.readDock(f.world, "charger") == "worker-a")
	assert(Power.readBattery(f.world, "battery") == 100000)

	f.arrivals[2] = { stationId = "charger", robotId = "worker-a", definitionId = "BOT-01",
		arrivedAtActiveMs = 0, dockedAtActiveMs = stepMs }
	f.advance(stepMs)
	local batch, err, result = f.plan()
	assert(batch and result and err == nil and #result.chargeCompleted == 1)
	assert(result.chargeCompleted[1].robotId == "worker-a" and result.chargeCompleted[1].stationId == "charger")
	assert(Power.readRobotEnergy(f.world, "worker-a", "BOT-01") == 100 * E - 2)
	assert(Power.readRobotEnergy(f.world, "worker-b", "BOT-01") == 100 * E - 1)
	-- The mock Robot owner records the return intent in the same commit as the last two units.
	local completed = result.chargeCompleted[1]
	local returnPlan: ChangeSet.Plan = { owner = "Robot", writes = {
		{ scope = "robots", key = completed.robotId, nextValue = "RETURN_TO_TASK" },
	} }
	table.insert(batch.plans, returnPlan)
	assert(f.world.commit(f.world.context(), batch))
	assert(f.world.read("robots", "worker-a") == "RETURN_TO_TASK")
	assert(Power.readBattery(f.world, "battery") == 99998 and Power.readDock(f.world, "charger") == nil)
	assert(Power.readRobotEnergy(f.world, "worker-a", "BOT-01") == 100 * E)
	assert(f.tick() == nil and not f.world.commit(f.world.context(), batch))

	f.advance(stepMs)
	local second = assert(f.tick())
	assert(#second.chargeCompleted == 1 and second.chargeCompleted[1].robotId == "worker-b")
	f.advance(stepMs)
	assert(#assert(f.tick()).chargeCompleted == 0 and Power.readDock(f.world, "charger") == "worker-0")
	table.remove(f.arrivals, 3)
	f.advance(stepMs)
	assert(#assert(f.tick()).chargeCompleted == 0 and Power.readDock(f.world, "charger") == nil)
	assert(Power.readRobotEnergy(f.world, "worker-0", "BOT-01") == 50 * stepMs)

	assert(f.world.commit(f.world.context(), {
		expectedRevision = f.world.revision(),
		plans = {
			Power.planDisconnect(f.world, "battery"),
			{ owner = "Building", writes = { { scope = "facilities", key = "battery", nextValue = "destroyed" } } },
		},
	}))
	assert(Power.readBattery(f.world, "battery") == 0)
	print("[PROTO05] One reservation, FIFO/ID, dock gate, full-charge return once, cancellation and disconnect passed")
end

local function noOfflineTime()
	local f = fixture()
	table.insert(f.facilities, installation("battery", "FAC-19"))
	table.insert(f.facilities, installation("solar", "FAC-18"))
	local closed, notReady = f.plan()
	assert(closed == nil and notReady == "NOT_READY")
	f.advance(450000)
	assert(f.world.time().activeTimeMs == 0)
	f.activate()
	assert(f.tick() == nil and Power.readBattery(f.world, "battery") == 0)
	f.advance(7)
	assert(assert(f.tick()).generation.solar.units == 420)
	assert(f.world.transition(f.world.context(), "PAUSED_STORAGE"))
	f.advance(400000)
	closed, notReady = f.plan()
	assert(closed == nil and notReady == "NOT_READY" and f.world.time().activeTimeMs == 7)
	assert(f.world.transition(f.world.context(), "ACTIVE"))
	f.advance(13)
	assert(assert(f.tick()).generation.solar.units == 780 and Power.readBattery(f.world, "battery") == 1200)

	local restored = fixture(f.world.snapshot(), 800000000)
	for _, facility in f.facilities do table.insert(restored.facilities, facility) end
	restored.advance(800000000)
	restored.activate()
	assert(restored.tick() == nil and Power.readBattery(restored.world, "battery") == 1200)
	assert(restored.world.time().activeTimeMs == 20)
	restored.advance(980)
	local total = 0
	while true do
		local result = restored.tick()
		if not result then break end
		total += result.generation.solar.units
	end
	assert(total == 58800 and Power.readBattery(restored.world, "battery") == E)
	print("[PROTO05] CT-07 real active clock, pause, restored slice and zero offline production passed")
end

fuelAndSaturation()
sunlightAndLocalBatteries()
priorityAndBlackout()
chargingQueue()
noOfflineTime()

local function remoteBases()
	local f = fixture()
	for _, x in { 0, 300 } do
		local base = tostring(x)
		table.insert(f.facilities, installation("battery-" .. base, "FAC-19", x))
		table.insert(f.facilities, installation("charger-" .. base, "FAC-20", x + 1))
		table.insert(f.facilities, installation("lamp-" .. base, "FAC-21", x + 80, 0))
		table.insert(f.arrivals, { robotId = "guard-" .. base, definitionId = "BOT-06", stationId = "charger-" .. base,
			arrivedAtActiveMs = 0, dockedAtActiveMs = 0 })
	end
	table.insert(f.facilities, installation("solar", "FAC-18", 300))
	f.activate()
	f.tick()
	f.advance(stepMs)
	local flow = assert(f.tick())
	assert(flow.consumption["charger-0"].units == 0 and flow.consumption["lamp-0"].status == "NO_POWER")
	assert(flow.generation.solar.batteryId == "battery-300")
	assert(flow.consumption["charger-300"].units == 50 * stepMs and flow.consumption["lamp-300"].units == 2 * stepMs)
	assert(Power.readBattery(f.world, "battery-300") == 8 * stepMs)
	table.insert(f.facilities, installation("local-solar", "FAC-18", -80))
	f.advance(stepMs)
	flow = assert(f.tick())
	assert(flow.consumption["lamp-0"].batteryId == "battery-0" and flow.consumption["lamp-0"].status == "POWERED")
	assert(Power.readRobotEnergy(f.world, "guard-0", "BOT-06") == 50 * stepMs)
	assert(Power.readDock(f.world, "charger-0") == "guard-0" and Power.readDock(f.world, "charger-300") == "guard-300")
	print("[CONTENT03] Two isolated bases, independent slots, FAC-21 outage, exact 2 E/min and local solar recovery passed")
end

remoteBases()
