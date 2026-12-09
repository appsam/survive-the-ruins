--!strict

local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Memory = require("@game/ServerScriptService/Server/persistence/MemoryDataStore")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Robot = require("@game/ServerScriptService/Server/services/RobotService")
local Resource = require("@game/ServerScriptService/Server/services/ResourceService")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Defaults = require("@game/ServerScriptService/Server/config/RuntimeData")

local USER = 31
local POSITION = { 0, 0, 0 }
local now, serial = 0, 0
local function clock(): number return now end
local function newId(): string
	serial += 1
	return "integration:" .. serial
end
local store = Memory(clock)
local function connect()
	local server = Session.new({
		userId = USER, store = store, unixMs = clock, activeMs = clock, newId = newId,
		computePath = function() return nil end, spawn = { x = 0, y = 0, z = 0 },
		prepareCharacter = function(_, complete) complete(true, nil) end,
		publish = function() end, resolveProduct = function() return nil end,
	})
	assert(server.acquire() and server.activate())
	return server, assert(server.world())
end
local resource = Resource.new({
	newId = newId, interactionRangeStuds = 10, randomForGeneration = function() error("unexpected generation") end,
	sitePosition = function() return nil end, actorPosition = function() return POSITION end,
	access = function() return nil end, spawnClear = function() return true end,
	dropPosition = function() return POSITION end, dropClear = function() return true end,
	producer = function() return nil end, storagePosition = function() return nil end,
	robotAccess = function() return "BLOCKED" end,
})
local function commit(world: World.World, plan: ChangeSet.Batch)
	local receipt, failure = world.commit(world.context(), plan)
	assert(receipt, tostring(failure))
end
local function robotInDrop(world: World.World, id: string): (string, string, number)
	local create = assert((Robot.planCreate(world, id, "BOT-01")))
	local grant: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "BOT-01", quantity = 1, robotId = id }
	local itemPlan = assert((Inventory.plan(world, { grant }, newId)))
	table.move(itemPlan.plans, 1, #itemPlan.plans, #create.plans + 1, create.plans)
	commit(world, create)
	local _, itemId = Inventory.readRobotLocation(world, id)
	local item = assert(itemId)

	local robot = table.clone(assert(Robot.readRobot(world, id)))
	robot.hp = 73
	local energy = assert((Power.planConsumeRobot(world, id, "BOT-01", 60000, 0)))
	local damage: ChangeSet.Plan = { owner = "Robot", writes = {
		{ scope = "robots", key = "robot:" .. id, expected = world.read("robots", "robot:" .. id),
			nextValue = (robot :: unknown) :: Value.Data },
	} }
	commit(world, { expectedRevision = world.revision(), plans = { damage, energy } })
	local plan, _, dropId = resource.planDrop(world, world.context(), "DESTROYED", POSITION, {
		{ from = "bag", itemId = item, quantity = 1 },
	})
	commit(world, assert(plan))
	return item, assert(dropId), Power.readRobotEnergy(world, id, "BOT-01")
end

local server, world = connect()
local rescuedItem, rescuedDrop, rescuedE = robotInDrop(world, "rescued")
local lostItem, lostDrop = robotInDrop(world, "lost")
local core: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "BOSS-01", quantity = 1 }
commit(world, assert((Inventory.plan(world, { core }, newId))))
local bossItem: string? = nil
for _, id in assert((Inventory.readContainer(world, "bag"))).orderedSlotItemRefs do bossItem = id end
local bossPlan, _, bossDrop = resource.planDrop(world, world.context(), "BOSS", POSITION, {
	{ from = "bag", itemId = assert(bossItem), quantity = 1 },
})
commit(world, assert(bossPlan))
local deadline = assert(assert(Resource.readDrop(world, lostDrop)).expiresAtMs)
assert(deadline == Defaults.rules.resources.destroyedContentExpiryMs)
now = deadline - 1
-- Renew the lease while crossing active time, as the live server does.
for tick = 30000, now, 30000 do
	now = tick
	server.watchdog()
	assert(server.save())
end
now = deadline - 1
server.watchdog()
assert(server.close())
now += 3600000
local fresh, restored = connect()
assert(restored.context().activeTimeMs == deadline - 1)
assert(restored.context().runId == world.context().runId)
assert(Inventory.readItem(restored, rescuedItem) and Inventory.readItem(restored, lostItem))
assert(Power.readRobotEnergy(restored, "rescued", "BOT-01") == rescuedE and assert(Robot.readRobot(restored, "rescued")).hp == 73)

local function take(drop: string)
	local context = restored.context()
	return resource.planCommand(context, {
		v = 1, seq = 1, runId = context.runId, sessionNonce = context.sessionNonce,
		command = "Loot.TakeAll", payload = { sourceContainerId = drop },
	}, restored)
end
local pickup = take(rescuedDrop)
assert(pickup.kind == "WRITE")
commit(restored, pickup.batch)
local staleTake = take(lostDrop)
assert(staleTake.kind == "WRITE")
now += 1
fresh.watchdog()
assert(restored.context().activeTimeMs == deadline)
assert(Resource.readDrop(restored, lostDrop) == nil and Inventory.readContainer(restored, lostDrop) == nil)
assert(Inventory.readItem(restored, lostItem) == nil and Inventory.readRobotLocation(restored, "lost") == nil)
assert(Robot.readRobot(restored, "lost") == nil and restored.read("power", "robot:lost") == nil)
local replay, conflict = restored.commit(restored.context(), staleTake.batch)
assert(not replay and conflict == "CONFLICT")
assert(Resource.readDrop(restored, rescuedDrop) == nil and Inventory.readRobotLocation(restored, "rescued") == "CARRIED")
assert(assert(Inventory.readItem(restored, rescuedItem)).robotId == "rescued")
assert(assert(Robot.readRobot(restored, "rescued")).hp == 73 and Power.readRobotEnergy(restored, "rescued", "BOT-01") == rescuedE)
local bossId = assert(bossDrop)
assert(assert(Resource.readDrop(restored, bossId)).expiresAtMs == nil and Inventory.readItem(restored, assert(bossItem)))
assert(fresh.close())
now += 3600000
local reopened, after = connect()
assert(after.context().activeTimeMs == deadline and Inventory.readItem(after, lostItem) == nil)
assert(Inventory.readItem(after, rescuedItem) and Inventory.readItem(after, assert(bossItem)))
assert(reopened.close())
print("[R17] In-memory session: active deadline, both pickup/expiry outcomes, rejoin, HP/E/ID and permanent boss reward passed")
