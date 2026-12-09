--!strict

local World = require("@game/ServerScriptService/Server/services/WorldService")
local Session = require("@game/ServerScriptService/Server/persistence/WorldSession")
local Save = require("@game/ServerScriptService/Server/services/SaveService")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local CommandSchema = require("@game/ServerScriptService/Server/security/CommandSchema")
local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Fake = require("./FakeDataStore")

local USER, KEY = 11, "user:11"
local START = { x = 0, y = 0, z = 0 }
type Batch = ChangeSet.Batch
type Op = Inventory.Operation
type Code = Protocol.Code

local function fixture()
	local now, serial, connection = 0, 0, 0
	local function clock() return now end
	local mock = Fake.new(clock)
	local function mint()
		serial += 1
		return "id-" .. serial
	end
	local function connect()
		connection += 1
		local writer = Save.new({ userId = USER, leaseId = "lease-" .. connection, store = mock.port, nowMs = clock })
		assert(writer.open(function()
			assert(connection == 1, "reload must restore the existing Run")
			return World.captureNewRun({
				binding = { worldId = "world", runId = "run", worldOwnerUserId = USER,
					sessionNonce = "seed", leaseId = "seed", leaseEpoch = 1 },
				rules = Runtime.rules.world, expansion = Runtime.rules.expansion, spawn = START,
				nowMs = clock, computePath = function() return nil end,
			})
		end))
		return Session.attach({ writer = writer, rules = Runtime.rules.world, expansion = Runtime.rules.expansion, spawn = START,
			activeClockMs = clock, computePath = function() return nil end, newNonce = mint, newDeathId = mint, newRunId = mint }), writer
	end
	local session, writer = connect()
	local world = session.world()
	local function plan(ops: { Op }) return Inventory.plan(world, ops, mint) end
	local function commit(batch: Batch)
		local receipt, failure = world.commit(world.context(), batch)
		return assert(receipt, tostring(failure))
	end
	local function apply(ops: { Op })
		local batch, failure = plan(ops)
		return commit(assert(batch, tostring(failure)))
	end
	apply({ Inventory.openBag(USER) })
	return {
		world = world, session = session, writer = writer, connect = connect, mock = mock, plan = plan, apply = apply,
		delay = function(ms: number) now += ms end,
		read = function() return assert((Schema.decode(mock.raw(KEY), USER))) end,
	}
end

local function grant(to: string, id: string, quantity: number, condition: number?): Op
	local operation: Inventory.Grant = { kind = "GRANT", to = to, contentId = id, quantity = quantity,
		initialDurability = condition }
	return operation
end

local function drop(id: string): Op
	local operation: Inventory.Open = { kind = "OPEN", containerKind = "DROP", containerId = id, ownerRef = "resource-" .. id, slots = 4 }
	return operation
end

local function slot(world: World.World, container: string, index: number): string
	return assert(assert((Inventory.readContainer(world, container))).orderedSlotItemRefs[index])
end

local function move(id: string, source: string, dest: string, quantity: number): Op
	local operation: Inventory.Transfer = { kind = "TRANSFER", itemId = id, from = source, to = dest, quantity = quantity }
	return operation
end

local function remove(id: string): Op
	return { kind = ("REMOVE_EMPTY_DROP" :: "REMOVE_EMPTY_DROP"), containerId = id }
end

local function player(world: World.World): Value.Dictionary
	return world.read("player", "state") :: Value.Dictionary
end

local function playerEffects(world: World.World, hp: number?, hunger: number): ChangeSet.Plan
	local old = player(world)
	local new = table.clone(old)
	new.hunger = hunger
	if hp then new.hp = hp end
	return { owner = "Player", writes = {
		{ scope = "player", key = "state", expected = old, nextValue = new },
		{ scope = "player", key = "survival", expected = world.read("player", "survival"),
			nextValue = { nextHungerAt = 36000, nextStarvationAt = 35000, immunityUntil = 0 } },
	} }
end

local function resume(thread: thread)
	local ok, failure = coroutine.resume(thread)
	assert(ok, tostring(failure))
end

local function deathAtomic()
	local f = fixture()
	f.apply({ grant("bag", "ARMOR-01", 1, nil) })
	local armor = slot(f.world, "bag", 1)
	f.apply({ { kind = ("EQUIP" :: "EQUIP"), slot = "ARMOR", itemId = armor } })
	f.delay(30000)
	assert(f.world.step())
	local active = f.world.context()
	local effects = assert((f.plan({ { kind = "WEAR", itemId = armor, by = 1 } })))
	table.insert(effects.plans, playerEffects(f.world, nil, 0))
	local originalRevision = f.world.revision()

	f.mock.controls.pauseBeforeUpdate = true
	local upload = coroutine.create(function()
		local _, failure = f.session.tick()
		assert(failure == "UNAVAILABLE", tostring(failure))
	end)
	resume(upload)
	assert(coroutine.status(upload) == "suspended")
	local dead, busy = f.session.beginDeath(active, "one-death", "fixture", nil, effects)
	assert(not dead and busy == "BUSY" and f.world.context().phase == "SAVING_TRANSITION")
	assert(f.world.revision() == originalRevision and player(f.world).hp == 100 and player(f.world).hunger == 100)
	assert(assert(Inventory.readItem(f.world, armor)).durability == 80 and not f.world.commit(active, effects))

	local changed = table.clone(effects)
	changed.plans = { playerEffects(f.world, nil, 1) }
	local _, conflict = f.session.beginDeath(f.world.context(), "one-death", "fixture", nil, changed)
	assert(conflict == "CONFLICT")
	local _, otherOperation = f.session.beginDeath(f.world.context(), "another-death", "fixture", nil, effects)
	assert(otherOperation == "BUSY")

	f.mock.controls.pauseBeforeUpdate = true
	resume(upload)
	assert(coroutine.status(upload) == "suspended")
	local autosave = f.read()
	assert(autosave.run.status == "ACTIVE" and autosave.run.worldRevision == originalRevision)
	assert((autosave.run.slices.inventory["item:" .. armor] :: Value.Dictionary).durability == 80)
	assert((autosave.run.slices.player.state :: Value.Dictionary).hunger == 100)
	assert(autosave.run.slices.player.survival == nil)

	f.mock.controls.loseResponses = 1
	f.mock.controls.failReads = 1
	f.mock.controls.retryTransform = true
	resume(upload)
	assert(coroutine.status(upload) == "dead")
	assert(f.world.context().phase == "SAVING_TRANSITION")
	local stored = f.read()
	assert(stored.run.status == "DEAD_PENDING" and stored.run.worldRevision == originalRevision + 1)
	assert((stored.run.slices.inventory["item:" .. armor] :: Value.Dictionary).durability == 79)
	assert((stored.run.slices.player.state :: Value.Dictionary).hp == 0)
	assert((stored.run.slices.player.state :: Value.Dictionary).hunger == 0)
	assert((stored.run.slices.player.survival :: Value.Dictionary).nextStarvationAt == 35000)
	assert(#assert(stored.meta.operations["one-death"].fingerprint) == 64)

	f.delay(2000)
	local recovered = assert((f.session.beginDeath(f.world.context(), "one-death", "fixture", nil, effects)))
	assert(recovered.meta.storageRevision == stored.meta.storageRevision)
	local current = f.session.world()
	assert(current.context().phase == "DEAD_PENDING" and current.context().activeTimeMs == 30000)
	assert(assert(Inventory.readItem(current, armor)).durability == 79 and player(current).hunger == 0)
	assert(f.session.close())
	f.delay(120000)
	local reconnect = f.connect()
	assert(reconnect.world().context().phase == "DEAD_PENDING")
	local restored = assert((reconnect.beginDeath(reconnect.world().context(), "one-death", "fixture", nil, effects)))
	local _, mismatch = reconnect.beginDeath(reconnect.world().context(), "one-death", "fixture", nil, changed)
	local _, missingEffects = reconnect.beginDeath(reconnect.world().context(), "one-death", "fixture")
	assert(mismatch == "CONFLICT" and missingEffects == "CONFLICT")
	assert(f.read().meta.storageRevision == restored.meta.storageRevision)
end

local function deathLeaseTakeover()
	local f = fixture()
	f.apply({ grant("bag", "ARMOR-01", 1, nil) })
	local armor = slot(f.world, "bag", 1)
	f.delay(30000)
	assert(f.world.step() and f.session.tick())
	local context = f.world.context()
	local effects = assert((f.plan({ { kind = "WEAR", itemId = armor, by = 1 } })))
	table.insert(effects.plans, playerEffects(f.world, nil, 0))
	f.mock.controls.pauseBeforeUpdate = true
	local request = coroutine.create(function()
		local result, failure = f.session.beginDeath(context, "expired-death", "fixture", nil, effects)
		assert(not result and failure == "SESSION_LOST", tostring(failure))
	end)
	resume(request)
	assert(coroutine.status(request) == "suspended" and f.world.context().phase == "SAVING_TRANSITION")
	f.delay(Runtime.rules.save.leaseMs)
	local nextSession = f.connect()
	resume(request)
	assert(coroutine.status(request) == "dead" and f.world.context().phase == "SESSION_LOST")
	local current = nextSession.world()
	assert(current.context().phase == "ACTIVE" and player(current).hunger == 100)
	assert(assert(Inventory.readItem(current, armor)).durability == 80)
	assert(f.read().meta.operations["expired-death"] == nil)
end

local function deathRejectsWithoutLatch()
	local f = fixture()
	local world, current, revision = f.world, f.world.context(), f.world.revision()
	local function reject(effects: Batch, code: Code)
		local captured, actual = world.beginDeath(current, effects)
		assert(not captured and actual == code, tostring(actual))
		assert(world.context().phase == "ACTIVE" and world.revision() == revision and player(world).hp == 100)
	end
	local plan = playerEffects(world, nil, 0)
	reject({ expectedRevision = revision - 1, plans = { plan } }, "CONFLICT")
	reject({ expectedRevision = revision, plans = { plan, plan } }, "CONFLICT")
	reject({ expectedRevision = revision, plans = { playerEffects(world, 0, 0) } }, "INVALID_STATE")
	assert(not world.commit(current, { expectedRevision = revision, plans = { playerEffects(world, 0, 0) } }))
	local forged: ChangeSet.Plan = { owner = "Inventory", writes = plan.writes }
	reject({ expectedRevision = revision, plans = { forged } }, "NOT_OWNER")
	local forbidden: ChangeSet.Plan = { owner = "World", writes = { { scope = "runProgress", key = "death", nextValue = true } } }
	reject({ expectedRevision = revision, plans = { forbidden } }, "NOT_OWNER")
	reject({ expectedRevision = revision, plans = { plan }, events = {} }, "INVALID_STATE")
	f.delay(1)
	assert(world.step())
	reject({ expectedRevision = revision, plans = { plan } }, "CONFLICT")
	assert(world.transition(world.context(), "PAUSED_STORAGE") and world.transition(world.context(), "ACTIVE"))
	local _, stale = world.beginDeath(current, { expectedRevision = revision, plans = { plan } })
	assert(stale == "STALE_SESSION" and world.context().phase == "ACTIVE")
	local preview = assert((world.beginDeath(world.context(), { expectedRevision = revision, plans = { plan } })))
	assert(f.writer.stage(preview) == "INVALID_OPERATION")
	assert(f.writer.stage(world.snapshot()) == nil)
	f.delay(30000)
	assert(f.writer.tick() and (f.read().run.slices.player.state :: Value.Dictionary).hunger == 100)
end

local function deathLatchDoesNotSampleClock()
	local armed = false
	local world = World.new({
		binding = { worldId = "world", runId = "run", worldOwnerUserId = USER,
			sessionNonce = "nonce", leaseId = "lease", leaseEpoch = 1 },
		rules = Runtime.rules.world, expansion = Runtime.rules.expansion, spawn = START, computePath = function() return nil end,
		nowMs = function()
			if armed then coroutine.yield() end
			return 0
		end,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local context = world.context()
	local batch: Batch = { expectedRevision = world.revision(), plans = { playerEffects(world, nil, 0) } }
	armed = true
	local thread = coroutine.create(function()
		assert((world.beginDeath(context, batch)))
	end)
	resume(thread)
	assert(coroutine.status(thread) == "dead" and world.context().phase == "SAVING_TRANSITION")
end

local function grantAndRestore()
	local f = fixture()
	for _, invalid in { -1, 41, 24.5, math.huge, 0 / 0 } do
		local batch, denied = f.plan({ grant("bag", "MELEE-01", 1, invalid) })
		assert(not batch and denied == "BAD_REQUEST")
	end
	for _, contentId in { "FOOD-01", "SHOE-01", "BAG-01" } do
		local batch, denied = f.plan({ grant("bag", contentId, 1, 1) })
		assert(not batch and denied == "BAD_REQUEST")
	end
	local raw = { v = 1, sessionNonce = "nonce", runId = "run", seq = 1, command = "Inventory.Grant",
		payload = { contentId = "MELEE-01", initialDurability = 24 } }
	local _, denied = CommandSchema.parse(raw)
	assert(denied == "BAD_REQUEST")
	local _, rejected = CommandSchema.parse({ v = 1, sessionNonce = "nonce", runId = "run", seq = 2,
		command = "Inventory.Equip", payload = { itemId = "item", equipSlot = "ARMOR", initialDurability = 24 } })
	assert(rejected == "BAD_REQUEST")

	f.apply({ drop("loot"), grant("loot", "MELEE-01", 1, 24), grant("loot", "MELEE-02", 1, 100),
		grant("bag", "MELEE-01", 1, nil) })
	local worn, full, default = slot(f.world, "loot", 1), slot(f.world, "loot", 2), slot(f.world, "bag", 1)
	assert(assert(Inventory.readItem(f.world, default)).durability == 40)
	f.apply({ move(worn, "loot", "bag", 1), move(full, "loot", "bag", 1), remove("loot") })
	assert(not Inventory.readContainer(f.world, "loot"))
	assert(f.session.close())
	local restored = f.connect().world()
	local item = assert(Inventory.readItem(restored, worn))
	assert(item.durability == 24 and item.location.kind == "CONTAINER" and item.location.containerId == "bag")
	assert(assert(Inventory.readItem(restored, full)).durability == 100 and slot(restored, "bag", 2) == worn)
	assert(not Inventory.readContainer(restored, "loot"))
end

local function removeOnlyEmpty()
	local f = fixture()
	f.apply({ drop("ground"), grant("ground", "MAT-01", 2, nil), drop("robot-ground"), drop("empty") })
	local stack = slot(f.world, "ground", 1)
	local function reject(ops: { Op }, code: Code)
		local revision = f.world.revision()
		local batch, actual = f.plan(ops)
		assert(not batch and actual == code and f.world.revision() == revision, tostring(actual))
	end
	reject({ remove("bag") }, "INVALID_TARGET")
	reject({ remove("missing") }, "INVALID_TARGET")
	reject({ move(stack, "ground", "bag", 1), remove("ground") }, "INVALID_STATE")
	assert(assert(Inventory.readItem(f.world, stack)).quantity == 2)
	local expire: Op = { kind = "CONSUME_ITEM", from = "ground", itemId = stack, quantity = 2 }
	f.apply({ expire, remove("ground"), remove("empty") })
	assert(not Inventory.readContainer(f.world, "ground") and not Inventory.readItem(f.world, stack))
	assert(not Inventory.readContainer(f.world, "empty"))
	local robot: Inventory.Grant = { kind = "GRANT", to = "robot-ground", contentId = "BOT-01", quantity = 1, robotId = "robot" }
	f.apply({ robot })
	local portable = slot(f.world, "robot-ground", 1)
	reject({ remove("robot-ground") }, "INVALID_STATE")
	reject({ { kind = "CONSUME_ITEM", from = "robot-ground", itemId = portable, quantity = 1 }, remove("robot-ground") }, "INVALID_TARGET")
	assert(select(2, Inventory.readRobotLocation(f.world, "robot")) == portable)
	f.apply({ move(portable, "robot-ground", "bag", 1), remove("robot-ground") })
	local item = assert(Inventory.readItem(f.world, portable))
	assert(item.location.kind == "CONTAINER" and item.location.containerId == "bag" and item.robotId == "robot")
	assert(select(2, Inventory.readRobotLocation(f.world, "robot")) == portable)
end

deathAtomic()
deathLeaseTakeover()
deathRejectsWithoutLatch()
deathLatchDoesNotSampleClock()
grantAndRestore()
removeOnlyEmpty()
print("R11–R13 passed: 6 scenario groups (durable death, initial durability, empty drop ownership).")
