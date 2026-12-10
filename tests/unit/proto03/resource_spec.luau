--!strict

local LocalStart = require("@game/ServerScriptService/Server/bootstrap/LocalStart")
local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Resource = require("@game/ServerScriptService/Server/services/ResourceService")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local Codec = require("@game/ServerScriptService/Server/persistence/Codec")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

local USER = 83
local HOUSE_FLOOR = "S01-BL01-FLOOR-01"
local HOUSE_BOX = "S01-BL01-CONTAINER-01"
local REPAIR_BOX = "S01-BL05-CONTAINER-03"
local WOOD = "S01-WOOD-01"
local SECOND_WOOD = "S01-WOOD-02"
local STONE = "S01-STONE-01"
local ROBOT = "worker"
local CARGO = "cargo:" .. ROBOT
local STORE = "store"
local PRODUCER = "wood-producer"
local ZERO = { 0, 0, 0 }

type Batch = ChangeSet.Batch
type Operation = Inventory.Operation
type Code = Protocol.Code

local function fixture(restore: Coordinator.WorldSnapshot?, serialStart: number?, initialLoot: Resource.InitialLoot?)
	local elapsed, serial, draws = 0, serialStart or 0, 0
	local rolls: { number } = {}
	local controls = {
		player = { 0, 0, 0 },
		robot = { 0, 0, 0 },
		wall = false,
		inside = false,
		near = false,
		occupied = false,
		locked = false,
		path = true,
		producerContent = "MAT-01",
	}
	local function newId(): string
		serial += 1
		return "proto03-" .. serial
	end
	local opts: Resource.Options = {
		newId = newId, initialLoot = initialLoot,
		randomForGeneration = function(_, _, _)
			local i = 0
			return function(low, _)
				i += 1
				draws += 1
				return rolls[i] or low
			end
		end,
		interactionRangeStuds = 4,
		sitePosition = function(_, id)
			return if id == WOOD or id == STONE or id == HOUSE_FLOOR or id == HOUSE_BOX or id == REPAIR_BOX or id == SECOND_WOOD then ZERO else nil
		end,
		actorPosition = function(_, actor) return if actor.robotId then controls.robot else controls.player end,
		access = function(): Code?
			if controls.locked then return "REGION_LOCKED" end
			return if controls.wall then "BLOCKED" else nil
		end,
		spawnClear = function(_, target, radius)
			assert(radius == 25)
			if target.kind == "LOOT" then
				assert(target.buildingId == if target.id == REPAIR_BOX then "S01-BL05" else "S01-BL01")
			end
			local playerNear = if target.buildingId then controls.inside else controls.near
			return not playerNear and not controls.occupied
		end,
		dropPosition = function() return ZERO end,
		dropClear = function() return not controls.occupied end,
		producer = function(_, id)
			return if id == PRODUCER then { position = ZERO, definitionId = "FAC-11", contentId = controls.producerContent } else nil
		end,
		storagePosition = function(_, id) return if id == STORE then ZERO else nil end,
		robotAccess = function(_, id, _): Code?
			return if id == ROBOT and controls.path then nil else "BLOCKED"
		end,
	}
	local resource = Resource.new(opts)
	local world = WorldService.new({
		binding = { worldId = "world", runId = "run", worldOwnerUserId = USER, sessionNonce = if restore then "second" else "first",
			leaseId = "lease", leaseEpoch = if restore then 2 else 1 },
		restore = restore,
		rules = Data.rules.world,
		expansion = Data.rules.expansion,
		spawn = { x = 0, y = 0, z = 0 },
		nowMs = function() return elapsed end,
		authority = function() return "READY", nil end,
		computePath = function() return nil end,
	})
	if restore == nil then
		assert(world.initializeBag(world.context(), assert((Inventory.plan(world, { Inventory.openBag(USER) }, newId)))))
	end
	assert(world.transition(world.context(), "ACTIVE"))
	local router = Router.new(world, { planners = {
		["Loot.Open"] = resource.planCommand,
		["Loot.Take"] = resource.planCommand,
		["Loot.TakeAll"] = resource.planCommand,
		["Inventory.Drop"] = resource.planCommand,
	} }, 32)
	local seq = 0
	local function command(name: string, payload: unknown)
		seq += 1
		local context = world.context()
		return router.handle(USER, { v = 1, seq = seq, runId = context.runId, sessionNonce = context.sessionNonce,
			command = name, payload = payload })
	end
	local function commit(batch: Batch?, err: Code?)
		assert(world.commit(world.context(), assert(batch, err)))
	end
	local function inventory(operations: { Operation })
		local batch, err = Inventory.plan(world, operations, newId)
		commit(batch, err)
	end
	local function item(containerId: string, contentId: string): Inventory.Item
		local container = assert((Inventory.readContainer(world, containerId)))
		for _, id in container.orderedSlotItemRefs do
			local stored = assert(Inventory.readItem(world, id))
			if stored.contentId == contentId then return stored end
		end
		error("missing item " .. contentId .. " in " .. containerId)
	end
	return {
		world = world, resource = resource, controls = controls, command = command,
		commit = commit, inventory = inventory, item = item, drawCount = function() return draws end,
		setRolls = function(values: { number }) rolls = values end,
		time = function(milliseconds: number)
			elapsed = milliseconds
			assert(world.step())
		end,
	}
end

local function ownership(world: WorldService.World)
	local slice = assert(world.snapshot().slices.inventory)
	local counted: { [string]: boolean } = {}
	for key, _ in slice do
		local id = string.match(key, "^container:(.+)$")
		if id then
			local container = assert((Inventory.readContainer(world, id)))
			for _, itemId in container.orderedSlotItemRefs do
				assert(not counted[itemId], "item has two container locations")
				counted[itemId] = true
				local item = assert(Inventory.readItem(world, itemId))
				assert(item.location.kind == "CONTAINER" and item.location.containerId == id)
			end
		end
	end
	for key, _ in slice do
		local id = string.match(key, "^item:(.+)$")
		if id then
			local item = assert(Inventory.readItem(world, id))
			assert(item.location.kind ~= "CONTAINER" or counted[id], "item is missing from its container")
		end
	end
end

local function grant(to: string, contentId: string, quantity: number): Inventory.Grant
	return { kind = "GRANT", to = to, contentId = contentId, quantity = quantity }
end

local function site(f: typeof(fixture()), id: string): Resource.Site
	return assert(Resource.readSite(f.world, id))
end

local function buildingLoot()
	local f = fixture()
	f.controls.player = { 0, 5, 0 }
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_FLOOR }).code == "OUT_OF_RANGE")
	f.controls.player = ZERO
	f.controls.wall = true
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_FLOOR }).code == "BLOCKED")
	f.controls.wall = false
	f.controls.locked = true
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_FLOOR }).code == "REGION_LOCKED")
	f.controls.locked = false
	assert(f.command("Loot.Open", { lootSiteId = "unregistered" }).code == "INVALID_TARGET")
	assert(f.drawCount() == 0)
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_FLOOR }).ok)
	local source, container = f.resource.readLootSource(f.world, HOUSE_FLOOR)
	local lootContainer = assert(container)
	local wood = f.item(lootContainer.containerId, "MAT-01")
	assert(wood.quantity == 3 and f.drawCount() == 3)
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_FLOOR }).ok and f.drawCount() == 3)

	f.inventory({ grant("bag", "MAT-01", 48), grant("bag", "TOOL-02", 11) })
	local partial = f.command("Loot.TakeAll", { sourceContainerId = source })
	assert(partial.code == "PARTIAL" and partial.result and partial.result.acceptedQuantity == 2 and partial.result.remainingQuantity == 1)
	assert(f.item(lootContainer.containerId, "MAT-01").itemId == wood.itemId)
	assert(f.item(lootContainer.containerId, "MAT-01").quantity == 1 and site(f, HOUSE_FLOOR).readyAtMs == nil)
	assert(f.command("Loot.TakeAll", { sourceContainerId = source }).code == "INVENTORY_FULL")
	f.time(300000)
	assert(f.resource.planRefill(f.world, f.world.context(), HOUSE_FLOOR) == nil)
	assert(f.command("Inventory.Drop", { itemId = f.item("bag", "TOOL-02").itemId, quantity = 1 }).ok)
	assert(f.command("Loot.Take", { sourceContainerId = source, itemId = wood.itemId, quantity = 1 }).ok)
	assert(f.item("bag", "MAT-01").quantity == 50)
	assert(Inventory.readItem(f.world, wood.itemId) and f.resource.readLootSource(f.world, HOUSE_FLOOR) == nil)
	assert(site(f, HOUSE_FLOOR).readyAtMs == 540000)
	f.time(539999)
	assert(f.resource.planRefill(f.world, f.world.context(), HOUSE_FLOOR) == nil)
	f.time(540000)
	f.controls.inside = true
	f.commit(f.resource.planRefill(f.world, f.world.context(), HOUSE_FLOOR))
	assert(site(f, HOUSE_FLOOR).status == "WAIT_CLEARANCE" and site(f, HOUSE_FLOOR).readyAtMs == 540000)
	f.controls.inside = false
	f.controls.occupied = true
	assert(f.resource.planRefill(f.world, f.world.context(), HOUSE_FLOOR) == nil)
	f.controls.occupied = false
	f.commit(f.resource.planRefill(f.world, f.world.context(), HOUSE_FLOOR))
	assert(site(f, HOUSE_FLOOR).generation == 2 and f.resource.readLootSource(f.world, HOUSE_FLOOR) ~= source)
	assert(f.command("Loot.TakeAll", { sourceContainerId = source }).code == "INVALID_TARGET")
	ownership(f.world)
end

local function saveAndReload(base: Schema.Record, world: WorldService.World): Coordinator.WorldSnapshot
	local captured = table.clone(assert((Schema.capture(base, world.snapshot()))))
	captured.meta = table.clone(captured.meta)
	captured.meta.lease = table.clone(captured.meta.lease)
	captured.meta.storageRevision = 1
	captured.meta.lease.epoch = 1
	captured.meta.lastWriteId = "proto03-save"
	local wire = assert(Codec.pack(assert((Schema.seal(captured, USER)))))
	return Schema.runtime(assert((Schema.decode(wire, USER))))
end

local function localDefenseLoot()
	assert(LocalStart.defenseProfile(nil) == nil)
	assert(not pcall(LocalStart.defenseProfile, "unknown"))
	local loot, defaultDamage = LocalStart.defenseProfile("WRENCH")
	local profile = assert(loot)
	local alternate, reduced = LocalStart.defenseProfile("WRENCH_6")
	assert(defaultDamage == nil and reduced == 6 and assert(alternate)[REPAIR_BOX] == profile[REPAIR_BOX])
	local normal = fixture()
	assert(normal.command("Loot.Open", { lootSiteId = REPAIR_BOX }).ok)
	local _, normalContainer = normal.resource.readLootSource(normal.world, REPAIR_BOX)
	assert(assert(normalContainer).orderedSlotItemRefs[1] == normal.item(assert(normalContainer).containerId, "MAT-01").itemId)

	local f = fixture(nil, nil, profile)
	local base = assert((Schema.initial(f.world.snapshot())))
	assert(assert((Inventory.readContainer(f.world, "bag"))).orderedSlotItemRefs[1] == nil)
	assert(f.command("Loot.Open", { lootSiteId = REPAIR_BOX }).ok)
	local source, container = f.resource.readLootSource(f.world, REPAIR_BOX)
	local handle = assert(source)
	local wrench = f.item(assert(container).containerId, "TOOL-07")
	assert(wrench.quantity == 1 and wrench.durability == 72)
	local revision = f.world.revision()
	assert(f.command("Loot.Open", { lootSiteId = REPAIR_BOX }).ok and f.world.revision() == revision)

	local restored = fixture(saveAndReload(base, f.world), 500, profile)
	assert(restored.resource.readLootSource(restored.world, REPAIR_BOX) == handle)
	assert(restored.command("Loot.TakeAll", { sourceContainerId = handle }).ok)
	assert(restored.command("Loot.TakeAll", { sourceContainerId = handle }).code == "INVALID_TARGET")
	assert(restored.item("bag", "TOOL-07").itemId == wrench.itemId)
	local rejoined = fixture(saveAndReload(base, restored.world), 700, profile)
	assert(rejoined.item("bag", "TOOL-07").durability == 72)
	assert(rejoined.command("Loot.Open", { lootSiteId = REPAIR_BOX }).code == "COOLDOWN")
	rejoined.time(Data.rules.resources.lootRefillMs)
	rejoined.commit(rejoined.resource.planRefill(rejoined.world, rejoined.world.context(), REPAIR_BOX))
	assert(site(rejoined, REPAIR_BOX).generation == 2)
	local newHandle, refilled = rejoined.resource.readLootSource(rejoined.world, REPAIR_BOX)
	assert(newHandle and newHandle ~= handle and refilled)
	assert(rejoined.item(refilled.containerId, "MAT-01").quantity == 3)

	local duplicate = fixture(nil, nil, profile)
	-- Three normal wrench rolls still produce exactly one tool on first generation.
	duplicate.setRolls({ 81, 79, 94, 1, 72, 79, 94, 1, 95, 79, 94, 1, 120 })
	assert(duplicate.command("Loot.Open", { lootSiteId = REPAIR_BOX }).ok)
	local _, stocked = duplicate.resource.readLootSource(duplicate.world, REPAIR_BOX)
	local stock = assert(stocked)
	assert(#stock.orderedSlotItemRefs == 1 and duplicate.item(stock.containerId, "TOOL-07").durability == 120)
	print("[T2-A] LOCAL first stock, unchanged refills, equipment durability, duplicate loot and restore passed")
end

local function equipmentLoot()
	local f = fixture()
	local base = assert((Schema.initial(f.world.snapshot())))
	-- The container has three non-stackable TOOL-01 grants (max durability 80).
	f.setRolls({ 81, 41, 1, 1, 48, 41, 1, 1, 64, 41, 1, 1, 80 })
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_BOX }).ok)
	local source, container = f.resource.readLootSource(f.world, HOUSE_BOX)
	local liveSource = assert(source)
	local slotIds: { [number]: string } = {}
	for _, id in assert(container).orderedSlotItemRefs do
		local item = assert(Inventory.readItem(f.world, id))
		assert(item.contentId == "TOOL-01" and item.quantity == 1 and item.durability ~= nil)
		assert(slotIds[item.durability] == nil)
		slotIds[item.durability] = id
	end
	assert(slotIds[48] and slotIds[64] and slotIds[80] and f.drawCount() == 13)
	local revision = f.world.revision()
	assert(f.command("Loot.Open", { lootSiteId = HOUSE_BOX }).ok)
	assert(f.world.revision() == revision and f.drawCount() == 13)

	local restored = fixture(saveAndReload(base, f.world), 500)
	assert(restored.resource.readLootSource(restored.world, HOUSE_BOX) == liveSource)
	assert(restored.command("Loot.TakeAll", { sourceContainerId = liveSource }).ok)
	assert(restored.command("Loot.TakeAll", { sourceContainerId = liveSource }).code == "INVALID_TARGET")
	local move: Inventory.Transfer = { kind = "TRANSFER", from = "bag", to = "bag",
		itemId = slotIds[48], quantity = 1, toSlot = 12 }
	restored.inventory({ move })
	-- Regular crafting grants omit initialDurability and keep the approved full default.
	restored.inventory({ grant("bag", "TOOL-02", 1) })
	assert(restored.item("bag", "TOOL-02").durability == 150)
	local rejoined = fixture(saveAndReload(base, restored.world), 700)
	for durability, id in slotIds do
		local item = assert(Inventory.readItem(rejoined.world, id))
		assert(item.durability == durability and item.location.kind == "CONTAINER" and item.location.containerId == "bag")
	end
	assert(assert((Inventory.readContainer(rejoined.world, "bag"))).orderedSlotItemRefs[12] == slotIds[48])
	assert(assert((Inventory.readContainer(rejoined.world, assert(container).containerId))).kind == "LOOT")
	assert(rejoined.resource.readLootSource(rejoined.world, HOUSE_BOX) == nil)
	assert(rejoined.command("Loot.TakeAll", { sourceContainerId = liveSource }).code == "INVALID_TARGET")
	ownership(rejoined.world)
end

local function equipAxe(f: typeof(fixture()), wear: number?)
	f.inventory({ grant("bag", "TOOL-02", 1) })
	local tool = f.item("bag", "TOOL-02").itemId
	local quickslot: Operation = { kind = "QUICKSLOT", index = 1, itemId = tool }
	f.inventory({ quickslot })
	if wear then
		local op: Operation = { kind = "WEAR", itemId = tool, by = wear }
		f.inventory({ op })
	end
	return tool
end

local function harvestAndRestore()
	local f = fixture()
	local function hit()
		return f.resource.planHarvest(f.world, f.world.context(), WOOD, 1)
	end
	local function rejection(code: Code)
		local batch, err = hit()
		assert(batch == nil and err == code)
	end
	rejection("EMPTY_QUICKSLOT")
	local tool = equipAxe(f, 146)
	local _, wrongTool = f.resource.planHarvest(f.world, f.world.context(), STONE, 1)
	assert(wrongTool == "WRONG_EQUIPMENT" and site(f, STONE).hp == 100)
	f.inventory({ grant("bag", "MAT-01", 48), grant("bag", "TOOL-01", 10) })
	f.controls.player = { 4.001, 0, 0 }
	rejection("OUT_OF_RANGE")
	f.controls.player = { 4, 0, 0 }
	f.controls.wall = true
	rejection("BLOCKED")
	f.controls.wall = false
	assert(assert(Inventory.readItem(f.world, tool)).durability == 4)
	f.commit(hit())
	rejection("COOLDOWN")
	assert(site(f, WOOD).hp == 55)
	for _, now in { 900, 1800 } do
		f.time(now)
		f.commit(hit())
	end
	f.time(2700)
	local before = f.world.context()
	local final, _, outcome = hit()
	local competing = assert((hit()))
	assert(outcome and outcome.acceptedQuantity == 2 and outcome.remainingQuantity == 6)
	f.commit(final, nil)
	local duplicate, reason = f.world.commit(before, competing)
	assert(duplicate == nil and reason == "CONFLICT")
	assert(site(f, WOOD).status == "DEPLETED_WITH_REMAINDER" and site(f, WOOD).readyAtMs == nil)
	assert(assert(Inventory.readItem(f.world, tool)).durability == 0)
	local source, c = f.resource.readLootSource(f.world, WOOD)
	local remainder = f.item(assert(c).containerId, "MAT-01")
	assert(remainder.quantity == 6)
	local _, broken = f.resource.planHarvest(f.world, f.world.context(), SECOND_WOOD, 1)
	assert(broken == "DURABILITY_ZERO" and site(f, SECOND_WOOD).hp == 80)
	f.time(360000)
	assert(f.resource.planRefill(f.world, f.world.context(), WOOD) == nil)
	assert(f.command("Inventory.Drop", { itemId = tool, quantity = 1 }).ok)
	assert(f.command("Loot.TakeAll", { sourceContainerId = source }).ok)
	local moved = assert(Inventory.readItem(f.world, remainder.itemId))
	assert(moved.quantity == 6 and moved.location.kind == "CONTAINER" and moved.location.containerId == "bag")
	assert(site(f, WOOD).readyAtMs == 720000)
	local emptyNode, _, nodeSlots = Inventory.readContainer(f.world, assert(c).containerId)
	assert(emptyNode and emptyNode.kind == "LOOT" and nodeSlots == 0)

	f.time(480000)
	assert(f.world.transition(f.world.context(), "PAUSED_STORAGE"))
	f.time(28800000)
	assert(f.world.context().activeTimeMs == 480000)
	local _, pause = f.resource.planRefill(f.world, f.world.context(), WOOD)
	assert(pause == "NOT_READY")
	local restored = fixture(f.world.snapshot(), 500)
	assert(restored.world.context().activeTimeMs == 480000 and site(restored, WOOD).readyAtMs == 720000)
	restored.time(239999)
	assert(restored.resource.planRefill(restored.world, restored.world.context(), WOOD) == nil)
	restored.time(240000)
	restored.controls.near = true
	restored.commit(restored.resource.planRefill(restored.world, restored.world.context(), WOOD))
	assert(site(restored, WOOD).status == "WAIT_CLEARANCE")
	restored.controls.near = false
	restored.commit(restored.resource.planRefill(restored.world, restored.world.context(), WOOD))
	assert(site(restored, WOOD).hp == 80 and site(restored, WOOD).generation == 2)
	assert(restored.command("Inventory.Drop", { itemId = restored.item("bag", "TOOL-01").itemId, quantity = 1 }).ok)
	equipAxe(restored, nil)
	local stale, staleError = restored.resource.planHarvest(restored.world, restored.world.context(), WOOD, 1)
	assert(stale == nil and staleError == "CONFLICT")
	assert(restored.command("Loot.TakeAll", { sourceContainerId = source }).code == "INVALID_TARGET")
	ownership(restored.world)
end

local function workerAndBuffer()
	local f = fixture()
	local robotGrant: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "BOT-01", quantity = 1, robotId = ROBOT }
	f.inventory({ robotGrant })
	local deploy: Operation = { kind = "DEPLOY" :: "DEPLOY", itemId = f.item("bag", "BOT-01").itemId }
	local openCargo: Inventory.Open = { kind = "OPEN", containerKind = "ROBOT_CARGO", containerId = CARGO, ownerRef = ROBOT }
	local openStorage: Inventory.Open = { kind = "OPEN", containerKind = "STORAGE", containerId = STORE,
		ownerRef = STORE, definitionId = "FAC-14" }
	f.inventory({ deploy, openCargo, openStorage, grant(CARGO, "MAT-02", 9) })

	local function production(cycle: number)
		return f.resource.planProductionCycle(f.world, f.world.context(), PRODUCER, cycle)
	end
	f.controls.producerContent = "MAT-04"
	local _, invalidOutput = production(1)
	assert(invalidOutput == "INVALID_TARGET")
	f.controls.producerContent = "MAT-01"
	f.commit(production(1))
	local _, replay = production(1)
	assert(replay == "CONFLICT")
	for i = 2, 10 do f.commit(production(i)) end
	local _, full = production(11)
	assert(full == "INVENTORY_FULL")

	local buffer, capacity, used = f.resource.readProduction(f.world, PRODUCER)
	assert(buffer and capacity == 20 and used == 20)
	local wood = f.item(assert(buffer).containerId, "MAT-01")
	local pickup: Resource.Pickup = { itemId = wood.itemId, quantity = 2 }
	f.controls.path = false
	local denied, why = f.resource.planRobotTake(f.world, f.world.context(), ROBOT, PRODUCER, nil, pickup)
	assert(denied == nil and why == "BLOCKED")
	f.controls.path = true
	local partial, _, outcome = f.resource.planRobotTake(f.world, f.world.context(), ROBOT, PRODUCER, nil, pickup)
	assert(outcome and outcome.acceptedQuantity == 1 and outcome.remainingQuantity == 1)
	f.commit(partial, nil)
	assert(f.item(assert(buffer).containerId, "MAT-01").itemId == wood.itemId)
	local cargoWood = f.item(CARGO, "MAT-01")
	assert(cargoWood.itemId ~= wood.itemId)
	local noSpace, fullCargo = f.resource.planRobotHarvest(f.world, f.world.context(), ROBOT, WOOD, 1)
	assert(noSpace == nil and fullCargo == "INVENTORY_FULL" and site(f, WOOD).hp == 80)
	local filter: Operation = { kind = ("FILTER" :: "FILTER"), containerId = STORE, allowed = { "MAT-02" } }
	f.inventory({ filter })
	local delivery: Resource.Pickup = { itemId = cargoWood.itemId, quantity = 1 }
	local blocked, filtered = f.resource.planRobotDeliver(f.world, f.world.context(), ROBOT, STORE, delivery)
	assert(blocked == nil and filtered == "BLOCKED" and f.item(CARGO, "MAT-01").itemId == cargoWood.itemId)
	local allow: Operation = { kind = ("FILTER" :: "FILTER"), containerId = STORE, allowed = nil }
	f.inventory({ allow })
	f.commit(f.resource.planRobotDeliver(f.world, f.world.context(), ROBOT, STORE, delivery))
	assert(f.item(STORE, "MAT-01").itemId == cargoWood.itemId)
	f.commit(f.resource.planRobotTake(f.world, f.world.context(), ROBOT, PRODUCER, nil, pickup))
	f.commit(production(11))

	equipAxe(f, nil)
	local deliveredWood = f.item(CARGO, "MAT-01")
	f.commit(f.resource.planRobotDeliver(f.world, f.world.context(), ROBOT, STORE,
		{ itemId = deliveredWood.itemId, quantity = 1 }))
	for i = 0, 2 do
		f.time(i * 900)
		f.commit(f.resource.planHarvest(f.world, f.world.context(), WOOD, 1))
	end
	f.time(2700)
	local playerFinal = assert((f.resource.planHarvest(f.world, f.world.context(), WOOD, 1)))
	local robotFinal, robotErr, robotOutcome = f.resource.planRobotHarvest(f.world, f.world.context(), ROBOT, WOOD, 1)
	assert(robotOutcome and robotOutcome.acceptedQuantity == 1 and robotOutcome.remainingQuantity == 7)
	f.commit(robotFinal, robotErr)
	assert(not f.world.commit(f.world.context(), playerFinal))
	local h, remaining = f.resource.readLootSource(f.world, WOOD)
	assert(f.item(assert(remaining).containerId, "MAT-01").quantity == 7)
	assert(f.command("Loot.TakeAll", { sourceContainerId = h }).ok)
	ownership(f.world)
end

local function dropExpiry()
	local f = fixture()
	f.inventory({ grant("bag", "MAT-02", 8), grant("bag", "MAT-01", 5), grant("bag", "MAT-03", 6) })
	local stone = f.item("bag", "MAT-02")
	f.controls.occupied = true
	assert(f.command("Inventory.Drop", { itemId = stone.itemId, quantity = 8 }).code == "BLOCKED")
	assert(f.item("bag", "MAT-02").itemId == stone.itemId)
	f.controls.occupied = false
	local result, receipt = f.command("Inventory.Drop", { itemId = stone.itemId, quantity = 8 })
	assert(result.ok and receipt and receipt.events[1].kind == "RESOURCE_DROP_CREATED")
	local id = receipt.events[1].id
	assert(f.item(id, "MAT-02").itemId == stone.itemId and assert(Resource.readDrop(f.world, id)).expiresAtMs == 300000)
	assert(f.command("Loot.Take", { sourceContainerId = id, itemId = stone.itemId, quantity = 3 }).ok)
	local received = f.item("bag", "MAT-02")
	assert(received.itemId ~= stone.itemId and received.quantity == 3 and f.item(id, "MAT-02").quantity == 5)
	assert(assert((Inventory.readContainer(f.world, id))).kind == "DROP" and Resource.readDrop(f.world, id) ~= nil)

	local function drop(kind: Resource.DropKind, contentId: string)
		local item = f.item("bag", contentId)
		local batch, err, dropId = f.resource.planDrop(f.world, f.world.context(), kind, ZERO,
			{ { from = "bag", itemId = item.itemId, quantity = item.quantity } })
		f.commit(batch, err)
		return assert(dropId), item.itemId
	end
	local destroyed, destroyedItem = drop("DESTROYED", "MAT-01")
	local boss, bossItem = drop("BOSS", "MAT-03")
	f.time(299999)
	assert(f.resource.planExpireDrop(f.world, f.world.context(), id) == nil)
	local context = f.world.context()
	local pending: Protocol.Command = { command = ("Loot.TakeAll" :: "Loot.TakeAll"),
		v = 1, sessionNonce = context.sessionNonce, runId = context.runId, seq = 900, payload = { sourceContainerId = id } }
	local pickup = f.resource.planCommand(context, pending, f.world)
	assert(pickup.kind == "WRITE")
	f.time(300000)
	assert(f.command("Loot.TakeAll", { sourceContainerId = id }).code == "INVALID_TARGET")
	f.commit(f.resource.planExpireDrop(f.world, f.world.context(), id))
	local late, conflict = f.world.commit(f.world.context(), pickup.batch)
	assert(late == nil and conflict == "CONFLICT")
	assert(Inventory.readContainer(f.world, id) == nil)
	assert(Inventory.readItem(f.world, stone.itemId) == nil and f.item("bag", "MAT-02").itemId == received.itemId)
	assert(Resource.readDrop(f.world, id) == nil and f.resource.planExpireDrop(f.world, f.world.context(), id) == nil)
	assert(f.resource.planExpireDrop(f.world, f.world.context(), destroyed) == nil)
	f.time(600000)
	f.commit(f.resource.planExpireDrop(f.world, f.world.context(), destroyed))
	assert(Inventory.readItem(f.world, destroyedItem) == nil)
	assert(Inventory.readContainer(f.world, destroyed) == nil and Resource.readDrop(f.world, destroyed) == nil)
	assert(f.resource.planExpireDrop(f.world, f.world.context(), boss) == nil and f.item(boss, "MAT-03").itemId == bossItem)
	assert(f.command("Loot.TakeAll", { sourceContainerId = boss }).ok and f.item("bag", "MAT-03").itemId == bossItem)
	assert(Inventory.readContainer(f.world, boss) == nil and Resource.readDrop(f.world, boss) == nil)
	ownership(f.world)
end

local function dropCollectionAndRestore()
	local f = fixture()
	local base = assert((Schema.initial(f.world.snapshot())))
	f.inventory({ grant("bag", "MAT-02", 8), grant("bag", "MAT-01", 50) })
	local wood = f.item("bag", "MAT-01")
	local drop, err, id = f.resource.planDrop(f.world, f.world.context(), "DISCARDED", ZERO, {
		{ from = "bag", itemId = f.item("bag", "MAT-02").itemId, quantity = 8 },
		{ from = "bag", itemId = wood.itemId, quantity = 50 },
	})
	f.commit(drop, err)
	local dropId = assert(id)
	f.inventory({ grant("bag", "MAT-02", 48), grant("bag", "MAT-03", 550) })
	local partial = f.command("Loot.TakeAll", { sourceContainerId = dropId })
	assert(partial.code == "PARTIAL" and partial.result and partial.result.acceptedQuantity == 2
		and partial.result.remainingQuantity == 56)
	assert(f.item(dropId, "MAT-02").quantity == 6 and f.item(dropId, "MAT-01").itemId == wood.itemId)

	local restored = fixture(saveAndReload(base, f.world), 500)
	assert(Resource.readDrop(restored.world, dropId) and restored.item(dropId, "MAT-02").quantity == 6)
	assert(restored.command("Loot.TakeAll", { sourceContainerId = dropId }).code == "INVENTORY_FULL")
	local clear: Operation = { kind = ("CONSUME" :: "CONSUME"), sources = { "bag" }, materials = { ["MAT-03"] = 150 } }
	restored.inventory({ clear })
	assert(restored.command("Loot.TakeAll", { sourceContainerId = dropId }).ok)
	assert(Inventory.readContainer(restored.world, dropId) == nil and Resource.readDrop(restored.world, dropId) == nil)
	assert(restored.item("bag", "MAT-01").itemId == wood.itemId)
	assert(restored.command("Loot.TakeAll", { sourceContainerId = dropId }).code == "INVALID_TARGET")

	local rejoined = fixture(saveAndReload(base, restored.world), 700)
	assert(rejoined.command("Loot.TakeAll", { sourceContainerId = dropId }).code == "INVALID_TARGET")
	assert(Inventory.readContainer(rejoined.world, dropId) == nil and rejoined.item("bag", "MAT-01").itemId == wood.itemId)
	local portable: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "BOT-01", quantity = 1, robotId = ROBOT }
	rejoined.inventory({ portable })
	local item = rejoined.item("bag", "BOT-01")
	assert(rejoined.command("Inventory.Drop", { itemId = item.itemId, quantity = 1 }).code == "BLOCKED")
	assert(select(2, Inventory.readRobotLocation(rejoined.world, ROBOT)) == item.itemId)

	local time = 0
	for i = 1, 8 do
		local tool = rejoined.item("bag", "MAT-01")
		local made, receipt = rejoined.command("Inventory.Drop", { itemId = tool.itemId, quantity = 1 })
		assert(made.ok and receipt)
		local event = receipt.events[1]
		local thrown = rejoined.item(event.id, "MAT-01")
		if i % 2 == 1 then
			assert(rejoined.command("Loot.Take", { sourceContainerId = event.id, itemId = thrown.itemId, quantity = 1 }).ok)
			assert(rejoined.command("Loot.Take", { sourceContainerId = event.id, itemId = thrown.itemId, quantity = 1 }).code == "INVALID_TARGET")
		else
			time += Data.rules.resources.droppedItemExpiryMs
			rejoined.time(time)
			rejoined.commit(rejoined.resource.planExpireDrop(rejoined.world, rejoined.world.context(), event.id))
			assert(rejoined.resource.planExpireDrop(rejoined.world, rejoined.world.context(), event.id) == nil)
		end
		assert(Inventory.readContainer(rejoined.world, event.id) == nil and Resource.readDrop(rejoined.world, event.id) == nil)
	end
	assert(rejoined.item("bag", "MAT-01").quantity == 46)
	for key, _ in rejoined.world.snapshot().slices.inventory do
		assert(not string.match(key, "^container:drop:"), "empty DROP container accumulated")
	end
	ownership(rejoined.world)
end

buildingLoot()
localDefenseLoot()
equipmentLoot()
harvestAndRestore()
workerAndBuffer()
dropExpiry()
dropCollectionAndRestore()
print("PROTO-03 passed: 7 scenario groups (CT-02/05/06, real loot durability and atomic DROP cleanup).")
