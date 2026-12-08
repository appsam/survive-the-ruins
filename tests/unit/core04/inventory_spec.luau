--!strict

local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local RuntimeData = require("@game/ServerScriptService/Server/config/RuntimeData")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local ServerState = require("@game/ServerScriptService/Server/state/ServerState")

type Operation = Inventory.Operation
type Code = Protocol.Code

local function fixture()
	local world = WorldService.new({
		binding = { worldId = "world-1", runId = "run-1", worldOwnerUserId = 11,
			sessionNonce = "nonce-1", leaseId = "lease-1", leaseEpoch = 1 },
		rules = RuntimeData.rules.world, expansion = RuntimeData.rules.expansion,
		spawn = { x = 0, y = 0, z = 0 }, nowMs = function() return 0 end,
		computePath = function(_, _, complete) complete(nil) end,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local serial = 0
	local function newId(): string
		serial += 1
		return "item-" .. serial
	end
	local function plan(operations: { Operation }): (ChangeSet.Batch?, Code?, Inventory.Outcome?)
		return Inventory.plan(world, operations, newId)
	end
	local function apply(operations: { Operation }): Inventory.Outcome?
		local batch, err, outcome = plan(operations)
		assert(err == nil, tostring(err))
		if batch then
			local receipt, code = world.commit(world.context(), batch)
			assert(receipt, tostring(code))
		end
		return outcome
	end
	local function reject(operations: { Operation }, code: Code)
		local revision = world.revision()
		local batch, actual = plan(operations)
		assert(batch == nil and actual == code, tostring(actual))
		assert(world.revision() == revision)
	end
	apply({ Inventory.openBag(11) })
	return { world = world, plan = plan, apply = apply, reject = reject, newId = newId }
end

local function grant(to: string, contentId: string, quantity: number): Operation
	local item: Inventory.Grant = { kind = "GRANT", to = to, contentId = contentId, quantity = quantity }
	return item
end

local function open(id: string, kind: Inventory.Kind, size: number): Inventory.Open
	return { kind = ("OPEN" :: "OPEN"), containerKind = kind, containerId = id, ownerRef = "owner-11", slots = size }
end

local function definedContainer(id: string, kind: Inventory.Kind, owner: string, definition: string?): Inventory.Open
	return { kind = "OPEN", containerKind = kind, containerId = id, ownerRef = owner, definitionId = definition }
end

local function grantRobot(container: string, robotId: string): Inventory.Grant
	return { kind = "GRANT", to = container, contentId = "BOT-01", quantity = 1, robotId = robotId }
end

local function move(from: string, to: string, id: string, quantity: number, partial: boolean?, slot: number?): Operation
	local operation: Inventory.Transfer = { kind = "TRANSFER", from = from, to = to, itemId = id, quantity = quantity, partial = partial, toSlot = slot }
	return operation
end

local function slots(read: Coordinator.ReadPort, id: string): { [number]: string }
	return assert((Inventory.readContainer(read, id))).orderedSlotItemRefs
end

local function get(read: Coordinator.ReadPort, id: string): Inventory.Item
	return assert(Inventory.readItem(read, id), id)
end

local function ownership(read: Coordinator.ReadPort, containers: { string })
	local seen: { [string]: boolean } = {}
	for _, containerId in containers do
		for _, id in slots(read, containerId) do
			assert(not seen[id], "duplicate location: " .. id)
			seen[id] = true
			local item = get(read, id)
			assert(item.location.kind == "CONTAINER" and item.location.containerId == containerId)
		end
	end
	local equipment: { State.EquipSlot } = { "ARMOR", "SHOE", "BAG" }
	for _, slot in equipment do
		local id = Inventory.readEquipment(read, slot)
		if id then
			assert(not seen[id])
			local item = get(read, id)
			assert(item.location.kind == "EQUIPMENT" and item.location.equipSlot == slot)
			seen[id] = true
		end
	end
	for index = 1, RuntimeData.rules.inventory.quickslots do
		local id = Inventory.readQuickslot(read, index)
		if id then
			local item = get(read, id)
			assert(seen[id] and item.location.kind == "CONTAINER" and item.location.containerId == "bag")
		end
	end
end

-- CT-02: compatible stacks first, split IDs, slot ordering and full-merge reference repair.
local function splitMerge()
	local f = fixture()
	f.apply({ open("ground", "DROP", 6), grant("bag", "MAT-01", 25), grant("ground", "MAT-01", 50) })
	local bagId, groundId = slots(f.world, "bag")[1], slots(f.world, "ground")[1]
	f.apply({ { kind = ("QUICKSLOT" :: "QUICKSLOT"), index = 2, itemId = bagId }, move("ground", "bag", groundId, 35) })
	local splitId = slots(f.world, "bag")[2]
	assert(splitId ~= groundId and splitId ~= bagId)
	assert(get(f.world, bagId).quantity == 50 and get(f.world, splitId).quantity == 10 and get(f.world, groundId).quantity == 15)
	f.apply({ { kind = ("QUICKSLOT" :: "QUICKSLOT"), index = 1, itemId = splitId }, move("bag", "bag", splitId, 10, false, 5) })
	assert(slots(f.world, "bag")[5] == splitId and Inventory.readQuickslot(f.world, 1) == splitId)
	f.apply({ { kind = ("CONSUME_ITEM" :: "CONSUME_ITEM"), from = "bag", itemId = bagId, quantity = 12 }, move("bag", "bag", splitId, 10, false, 1) })
	assert(Inventory.readItem(f.world, splitId) == nil and get(f.world, bagId).quantity == 48)
	assert(Inventory.readQuickslot(f.world, 1) == bagId and Inventory.readQuickslot(f.world, 2) == bagId)
	f.apply({ move("bag", "ground", bagId, 48) })
	assert(get(f.world, groundId).quantity == 50 and get(f.world, bagId).quantity == 13)
	assert(Inventory.readQuickslot(f.world, 1) == nil and Inventory.readQuickslot(f.world, 2) == nil)
	ownership(f.world, { "ground", "bag" })
end

local function partialAndCapacity()
	local f = fixture()
	f.apply({ open("loot", "LOOT", 10), grant("bag", "MAT-01", 48), grant("bag", "TOOL-01", 11),
		grant("loot", "MAT-01", 30), grant("loot", "MAT-02", 1) })
	local from, stack = slots(f.world, "loot")[1], slots(f.world, "bag")[1]
	f.reject({ move("loot", "bag", from, 30) }, "INVENTORY_FULL")
	assert(get(f.world, from).quantity == 30 and get(f.world, stack).quantity == 48)
	local result = f.apply({ { kind = ("TAKE_ALL" :: "TAKE_ALL"), from = "loot", to = "bag" } })
	assert(result and result.acceptedQuantity == 2 and result.remainingQuantity == 29)
	assert(get(f.world, from).quantity == 28 and get(f.world, stack).quantity == 50)
	f.reject({ move("loot", "bag", from, 1, true) }, "INVENTORY_FULL")
	ownership(f.world, { "bag", "loot" })
end

local function equipmentAndRights()
	local f = fixture()
	f.apply({ open("outside", "DROP", 4), grant("bag", "BAG-01", 1), grant("bag", "ARMOR-01", 1), grant("bag", "SHOE-01", 1) })
	local backpack, armor, shoe = slots(f.world, "bag")[1], slots(f.world, "bag")[2], slots(f.world, "bag")[3]
	f.apply({ { kind = ("QUICKSLOT" :: "QUICKSLOT"), index = 1, itemId = armor }, { kind = ("EQUIP" :: "EQUIP"), slot = "ARMOR", itemId = armor },
		{ kind = ("EQUIP" :: "EQUIP"), slot = "BAG", itemId = backpack } })
	assert(Inventory.readQuickslot(f.world, 1) == nil and Inventory.readEquipment(f.world, "ARMOR") == armor)
	f.reject({ { kind = ("EQUIP" :: "EQUIP"), slot = "ARMOR", itemId = shoe } }, "INVALID_TARGET")
	f.reject({ move("bag", "outside", armor, 1) }, "INVALID_TARGET")
	f.apply({ grant("bag", "TOOL-01", 12) })
	f.reject({ { kind = ("UNEQUIP" :: "UNEQUIP"), slot = "BAG" } }, "INVENTORY_FULL")
	assert(Inventory.readEquipment(f.world, "BAG") == backpack)
	f.apply({ { kind = ("ENTITLEMENTS" :: "ENTITLEMENTS"), inventory = "OWNED", storage = "OWNED" },
		definedContainer("box", "STORAGE", "facility-1", "FAC-14") })
	local _, bagCapacity = Inventory.readContainer(f.world, "bag")
	local _, storageCapacity = Inventory.readContainer(f.world, "box")
	assert(bagCapacity == 24 and storageCapacity == 36)
	f.apply({ { kind = ("UNEQUIP" :: "UNEQUIP"), slot = "BAG" }, grant("box", "TOOL-01", 25) })
	local revision = f.world.revision()
	f.apply({ { kind = ("ENTITLEMENTS" :: "ENTITLEMENTS"), inventory = "UNAVAILABLE", storage = "UNAVAILABLE" } })
	local _, existingCapacity = Inventory.readContainer(f.world, "box")
	assert(f.world.revision() == revision and existingCapacity == 36)

	f.apply({ { kind = ("ENTITLEMENTS" :: "ENTITLEMENTS"), inventory = "NOT_OWNED", storage = "NOT_OWNED" } })
	local _, newLimit, retained = Inventory.readContainer(f.world, "box")
	local _, newBagLimit, retainedBag = Inventory.readContainer(f.world, "bag")
	assert(newLimit == 24 and retained == 25 and newBagLimit == 12 and retainedBag == 14)
	f.reject({ grant("box", "MAT-01", 1) }, "INVENTORY_FULL")
	f.reject({ grant("bag", "MAT-01", 1) }, "INVENTORY_FULL")
	local overflow = slots(f.world, "box")[25]
	f.apply({ move("box", "outside", overflow, 1) })
	assert(slots(f.world, "outside")[1] == overflow)
	ownership(f.world, { "bag", "box", "outside" })

	local swap = fixture()
	swap.apply({ open("outside", "DROP", 2), grant("bag", "BAG-03", 1), grant("bag", "BAG-01", 1) })
	local large, small = slots(swap.world, "bag")[1], slots(swap.world, "bag")[2]
	swap.apply({ { kind = ("EQUIP" :: "EQUIP"), slot = "BAG", itemId = large }, grant("bag", "TOOL-01", 18) })
	swap.reject({ { kind = ("EQUIP" :: "EQUIP"), slot = "BAG", itemId = small } }, "INVENTORY_FULL")
	assert(Inventory.readEquipment(swap.world, "BAG") == large)
	local extra = slots(swap.world, "bag")[19]
	swap.apply({ move("bag", "outside", extra, 1), { kind = ("EQUIP" :: "EQUIP"), slot = "BAG", itemId = small } })
	local _, finalCapacity, finalUse = Inventory.readContainer(swap.world, "bag")
	assert(finalCapacity == 18 and finalUse == 18 and Inventory.readEquipment(swap.world, "BAG") == small)
	ownership(swap.world, { "bag", "outside" })
end

-- CT-03: inventory costs compose with another owner's write, and stale/invalid plans cost zero.
local function atomicInputsOutputs()
	local f = fixture()
	f.apply({ open("job", "JOB_OUTPUT", 2), grant("bag", "MAT-01", 10) })
	local wood = slots(f.world, "bag")[1]
	local duplicateId, collision = Inventory.plan(f.world, { grant("bag", "MELEE-01", 1) }, function() return wood end)
	assert(duplicateId == nil and collision == "CONFLICT")
	f.reject({ { kind = ("CONSUME" :: "CONSUME"), sources = { "bag" }, materials = { ["MAT-01"] = 3, ["MAT-02"] = 1 } } },
		"INSUFFICIENT_ITEMS")
	f.reject({ { kind = ("CONSUME_ITEM" :: "CONSUME_ITEM"), from = "bag", itemId = wood, quantity = 3 }, grant("job", "FAC-01", 1) }, "INVALID_TARGET")
	assert(get(f.world, wood).quantity == 10 and next(slots(f.world, "job")) == nil)
	local output: Inventory.Grant = {
		kind = "GRANT", to = "job", contentId = "FAC-02", quantity = 1, cost = { ["MAT-01"] = 3 },
	}
	local operations: { Operation } = {
		{ kind = "CONSUME_ITEM", from = "bag", itemId = wood, quantity = 3 }, output,
	}
	local plan = assert((f.plan(operations)))
	local craft: ChangeSet.Plan = { owner = "Crafting", writes = { { scope = "jobs", key = "completed", nextValue = "ready" } } }
	table.insert(plan.plans, craft)
	local competing = assert((f.plan(operations)))
	assert(f.world.commit(f.world.context(), plan))
	local conflict, errorCode = f.world.commit(f.world.context(), competing)
	assert(not conflict and errorCode == "CONFLICT" and get(f.world, wood).quantity == 7)
	local installed = slots(f.world, "job")[1]
	local original = get(f.world, installed).constructionCostSnapshot
	assert(original and original["MAT-01"] == 3)
	f.apply({ move("job", "bag", installed, 1) })
	assert(f.world.read("jobs", "completed") == "ready")
	local carriedCost = get(f.world, installed).constructionCostSnapshot
	assert(carriedCost and carriedCost["MAT-01"] == 3)
	ownership(f.world, { "bag", "job" })
end

-- CT-04: bounded weapon condition, ammunition spend, and original instance retained through repair.
local function conditionAndAmmo()
	local f = fixture()
	f.apply({ open("repair", "JOB_INPUT", 1), grant("bag", "RANGED-01", 1),
		grant("bag", "AMMO-01", 2), grant("bag", "AMMO-02", 3) })
	local bow, arrows, other = slots(f.world, "bag")[1], slots(f.world, "bag")[2], slots(f.world, "bag")[3]
	f.reject({ { kind = ("WEAR" :: "WEAR"), itemId = bow, by = 1 }, { kind = ("FIRE" :: "FIRE"), itemId = bow, rounds = 1 } }, "AMMO_EMPTY")
	assert(get(f.world, bow).durability == 100 and get(f.world, bow).loadedAmmo == 0)
	f.reject({ { kind = ("RELOAD" :: "RELOAD"), itemId = bow, rounds = 2 } }, "INVALID_STATE")
	f.apply({ { kind = ("RELOAD" :: "RELOAD"), itemId = bow, rounds = 1 }, { kind = ("QUICKSLOT" :: "QUICKSLOT"), index = 1, itemId = bow } })
	assert(get(f.world, bow).loadedAmmo == 1 and get(f.world, arrows).quantity == 1 and get(f.world, other).quantity == 3)
	assert(Inventory.activeHand(f.world) and (Inventory.activeHand(f.world) :: Inventory.Item).itemId == bow)
	f.apply({ { kind = ("FIRE" :: "FIRE"), itemId = bow, rounds = 1 }, { kind = ("WEAR" :: "WEAR"), itemId = bow, by = 1 } })
	assert(get(f.world, bow).durability == 99 and get(f.world, bow).loadedAmmo == 0)
	f.apply({ { kind = ("RELOAD" :: "RELOAD"), itemId = bow, rounds = 1 }, { kind = ("WEAR" :: "WEAR"), itemId = bow, by = 99 } })
	assert(get(f.world, bow).durability == 0 and get(f.world, bow).loadedAmmo == 1)
	f.reject({ { kind = ("FIRE" :: "FIRE"), itemId = bow, rounds = 1 } }, "DURABILITY_ZERO")
	f.apply({ move("bag", "repair", bow, 1), { kind = ("RESTORE" :: "RESTORE"), itemId = bow }, move("repair", "bag", bow, 1) })
	assert(get(f.world, bow).durability == 100 and get(f.world, bow).loadedAmmo == 1)
	ownership(f.world, { "bag", "repair" })
end

-- CT-06: cargo and fuel count units and filtered auto-delivery preserves the remainder.
local function robotAndBuffers()
	local f = fixture()
	f.apply({
		definedContainer("box", "STORAGE", "facility-1", "FAC-14"),
		definedContainer("fuel", "FUEL", "generator", "FAC-17"),
		definedContainer("buffer", "PRODUCTION", "producer", "FAC-11"),
		open("out", "JOB_OUTPUT", 2),
		grantRobot("out", "robot-1"),
		grant("bag", "MAT-01", 20), grant("bag", "FUEL-01", 15),
	})
	local robotItem = slots(f.world, "out")[1]
	local status, itemId = Inventory.readRobotLocation(f.world, "robot-1")
	assert(status == "JOB_OUTPUT" and itemId == robotItem)
	f.reject({ grantRobot("bag", "robot-1") }, "CONFLICT")
	f.apply({ move("out", "bag", robotItem, 1), { kind = ("DEPLOY" :: "DEPLOY"), itemId = robotItem },
		definedContainer("cargo:robot-1", "ROBOT_CARGO", "robot-1", nil) })
	assert(Inventory.readRobotLocation(f.world, "robot-1") == "DEPLOYED")
	f.reject({ { kind = ("DEPLOY" :: "DEPLOY"), itemId = robotItem } }, "INVALID_TARGET")
	local wood, fuel = slots(f.world, "bag")[1], slots(f.world, "bag")[2]
	local picked = f.apply({ move("bag", "cargo:robot-1", wood, 20, true) })
	assert(picked and picked.acceptedQuantity == 10 and get(f.world, wood).quantity == 10)
	local cargo = slots(f.world, "cargo:robot-1")[1]
	f.reject({ { kind = ("RECALL" :: "RECALL"), robotId = "robot-1" } }, "BLOCKED")
	f.reject({ { kind = ("DESTROY_ROBOT" :: "DESTROY_ROBOT"), robotId = "robot-1" } }, "BLOCKED")
	f.apply({ { kind = ("FILTER" :: "FILTER"), containerId = "box", allowed = { "MAT-02" } } })
	local delivery: Inventory.Transfer = { kind = ("TRANSFER" :: "TRANSFER"), from = "cargo:robot-1", to = "box", itemId = cargo,
		quantity = 10, partial = true, automatic = true }
	f.reject({ delivery }, "BLOCKED")
	assert(get(f.world, cargo).quantity == 10 and next(slots(f.world, "box")) == nil)
	f.apply({ { kind = ("FILTER" :: "FILTER"), containerId = "box", allowed = { "MAT-01" } }, delivery })
	assert(slots(f.world, "box")[1] == cargo)
	f.apply({ { kind = ("RECALL" :: "RECALL"), robotId = "robot-1" } })
	status, itemId = Inventory.readRobotLocation(f.world, "robot-1")
	assert(status == "CARRIED" and itemId == robotItem and Inventory.readContainer(f.world, "cargo:robot-1") == nil)
	f.apply({ { kind = ("DEPLOY" :: "DEPLOY"), itemId = robotItem }, { kind = ("DESTROY_ROBOT" :: "DESTROY_ROBOT"), robotId = "robot-1" } })
	assert(Inventory.readRobotLocation(f.world, "robot-1") == "DESTROYED")
	f.reject({ { kind = ("RECALL" :: "RECALL"), robotId = "robot-1" } }, "INVALID_TARGET")
	f.reject({ grantRobot("bag", "robot-1") }, "CONFLICT")
	f.reject({ move("bag", "fuel", wood, 1, true) }, "BLOCKED")
	local fueled = f.apply({ move("bag", "fuel", fuel, 15, true) })
	assert(fueled and fueled.acceptedQuantity == 10 and fueled.remainingQuantity == 5)
	assert(get(f.world, fuel).quantity == 5)
	f.reject({ grant("buffer", "MAT-01", 21) }, "INVENTORY_FULL")
	assert(next(slots(f.world, "buffer")) == nil)
	f.apply({ grant("buffer", "MAT-01", 20) })
	local _, capacity, used = Inventory.readContainer(f.world, "buffer")
	assert(capacity == 20 and used == 20)
	ownership(f.world, { "bag", "box", "fuel", "buffer", "out" })
end

local function commandBoundary()
	local f = fixture()
	f.apply({ open("far", "LOOT", 2), open("craft", "JOB_OUTPUT", 2),
		grant("far", "MAT-01", 5), grant("craft", "MAT-02", 5), grant("bag", "TOOL-01", 1) })
	local world = f.world
	local far, owned, private = slots(world, "far")[1], slots(world, "bag")[1], slots(world, "craft")[1]
	local nearby = false
	local access: Inventory.Access = {
		check = function(_, container, _mode): Code?
			return if container.containerId == "far" and not nearby then "OUT_OF_RANGE" else nil
		end,
		drop = function(_, _item)
			return open("ground-drop", "DROP", 2)
		end,
	}
	local read: Coordinator.ReadPort = { read = world.read, revision = world.revision }
	local function planner(ctx: ServerState.CommandContext, command: Protocol.Command, inventoryRead: Coordinator.ReadPort): Router.Decision
		local batch, err, changed = Inventory.planCommand(inventoryRead, ctx, command, access, f.newId)
		if err then
			return { kind = ("REJECT" :: "REJECT"), code = err }
		end
		if batch == nil then
			return { kind = ("READ" :: "READ") }
		end
		if changed then
			local result: Protocol.PublicResult = {
				acceptedQuantity = changed.acceptedQuantity, remainingQuantity = changed.remainingQuantity,
			}
			return { kind = "WRITE", batch = batch, result = result, partial = changed.remainingQuantity > 0 }
		end
		return { kind = "WRITE", batch = batch }
	end
	local store: Coordinator.Store = {
		read = read.read, revision = read.revision,
		matches = function(fence) return fence.runId == "run-1" and fence.leaseEpoch == 1 end,
		commit = function(_fence, batch) return world.commit(world.context(), batch) end,
	}
	local router = Router.new(store, {
		readContext = function() return world.context() end,
		planners = { ["Loot.Take"] = planner, ["Inventory.Drop"] = planner, ["Inventory.Move"] = planner,
			["Inventory.SetQuickslot"] = planner, ["Inventory.SelectQuickslot"] = planner },
	}, 8)
	local function command(name: string, seq: number, payload: unknown, actor: number?): Protocol.CommandResult
		local result = router.handle(actor or 11, { v = 1, runId = "run-1", sessionNonce = "nonce-1",
			seq = seq, command = name, payload = payload })
		return result
	end
	local before = world.revision()
	assert(command("Loot.Take", 1, { sourceContainerId = "far", itemId = far, quantity = 4 }, 999).code == "NOT_OWNER")
	assert(command("Loot.Take", 1, { sourceContainerId = "far", itemId = far, quantity = 4 }).code == "OUT_OF_RANGE")
	assert(command("Loot.Take", 2, { sourceContainerId = "craft", itemId = private, quantity = 4 }).code == "INVALID_TARGET")
	assert(command("Inventory.Drop", 3, { itemId = owned, quantity = 0 }).code == "BAD_REQUEST")
	assert(world.revision() == before)
	nearby = true
	local valid = { sourceContainerId = "far", itemId = far, quantity = 4 }
	local taken = command("Loot.Take", 3, valid)
	assert(taken.code == "OK" and command("Loot.Take", 3, valid) == taken)
	assert(get(world, far).quantity == 1 and world.revision() == before + 1)
	assert(command("Inventory.SetQuickslot", 4, { index = 2, itemId = owned }).ok)
	assert(command("Inventory.SelectQuickslot", 5, { index = 2 }).ok)
	assert((Inventory.activeHand(world) :: Inventory.Item).itemId == owned)
	assert(command("Inventory.Drop", 6, { itemId = owned, quantity = 2 }).code == "BAD_REQUEST")
	assert(Inventory.readContainer(world, "ground-drop") == nil)
	assert(command("Inventory.Drop", 7, { itemId = owned, quantity = 1 }).ok)
	assert(Inventory.activeHand(world) == nil and slots(world, "ground-drop")[1] == owned)
	assert(command("Inventory.Move", 8, { fromContainerId = "bag", toContainerId = "craft", itemId = far,
		quantity = 1 }).code == "INVALID_TARGET")
	ownership(world, { "bag", "far", "craft", "ground-drop" })
end

local tests = { splitMerge, partialAndCapacity, equipmentAndRights, atomicInputsOutputs, conditionAndAmmo,
	robotAndBuffers, commandBoundary }
for _, test in tests do
	test()
end
print(("CORE-04 passed: %d scenario groups (CT-02/03/04/06 inventory scope)."):format(#tests))
