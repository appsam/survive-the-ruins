--!strict

local Codec = require("@game/ServerScriptService/Server/persistence/Codec")
local DevDataStore = require("@game/ServerScriptService/Server/persistence/DevDataStore")
local ReceiptPort = require("@game/ServerScriptService/Server/persistence/ReceiptPort")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local WorldSession = require("@game/ServerScriptService/Server/persistence/WorldSession")
local SaveService = require("@game/ServerScriptService/Server/services/SaveService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Fake = require("./FakeDataStore")

local USER, WORLD, RUN, KEY = 11, "world-1", "run-1", "user:11"

local function withSlices(snapshot: Schema.RuntimeSnapshot, slices: Coordinator.Slices): Schema.RuntimeSnapshot
	return { userId = snapshot.userId, worldId = snapshot.worldId, runId = snapshot.runId, status = snapshot.status,
		revision = snapshot.revision, activeTimeMs = snapshot.activeTimeMs, slices = slices }
end
local function fixture()
	local elapsed, nonce, deathSerial, runSerial = 0, 0, 0, 1
	local function now() return elapsed end
	local fake = Fake.new(now)
	local function writer(lease: string)
		return SaveService.new({ store = fake.port, userId = USER, leaseId = lease, nowMs = now })
	end
	local function newNonce()
		nonce += 1
		return "session-" .. nonce
	end
	local rules, expansion = Runtime.rules.world, Runtime.rules.expansion
	local spawn = { x = 0, y = 5, z = 2 }
	local function compute(_, _, complete)
		complete(nil)
		return nil
	end
	local function seedRun(runId: string)
		local world = WorldService.new({
			binding = { worldId = WORLD, runId = runId, worldOwnerUserId = USER,
				sessionNonce = newNonce(), leaseId = "seed", leaseEpoch = 1 },
			rules = rules, expansion = expansion, spawn = spawn, nowMs = now, computePath = compute,
		})
		local snapshot = world.snapshot()
		local slices = table.clone(snapshot.slices)
		slices.accountPlayer = { lifetime = { highestClearedDay = 42 } }
		slices.accountEntitlements = { granted = { skin = "fixture" } }
		slices.payment = { intent = { id = "fixture-intent" } }
		slices.meta = { values = { [1] = "numeric", ["1"] = "string", ["~n1"] = "escaped" } }
		return withSlices(snapshot, slices)
	end
	local function attach(saver: SaveService.Writer)
		return WorldSession.attach({ writer = saver, rules = rules, expansion = expansion, spawn = spawn,
			activeClockMs = now, computePath = compute, newNonce = newNonce,
			newDeathId = function() deathSerial += 1; return "death-" .. deathSerial end,
			newRunId = function() runSerial += 1; return "run-" .. runSerial end })
	end
	return { fake = fake, writer = writer, time = function(ms: number) elapsed = ms end,
		create = function() return seedRun(RUN) end, seedRun = seedRun, attach = attach }
end

local function same(left: unknown, right: unknown): boolean
	return Value.equal(Value.snapshot(left), Value.snapshot(right))
end

local function persisted(fake: typeof(Fake.new(function() return 0 end)))
	return assert((Schema.decode(fake.raw(KEY), USER)))
end

local function withRunData(snapshot: Schema.RuntimeSnapshot, value: Value.Data): Schema.RuntimeSnapshot
	local slices = table.clone(snapshot.slices)
	slices.runHeader = table.clone(snapshot.slices.runHeader)
	slices.runHeader.fixture = value
	return withSlices(snapshot, slices)
end

local function clockAndInventory()
	local f = fixture()
	local writer = f.writer("inventory-lease")
	assert(writer.open(f.create))
	local session = f.attach(writer)
	local world = session.world()
	local serial = 0
	local function apply(ops: { Inventory.Operation })
		local plan, rejected = Inventory.plan(world, ops, function()
			serial += 1
			return "item-" .. serial
		end)
		assert(plan and rejected == nil, tostring(rejected))
		assert(world.commit(world.context(), plan))
	end
	local function slot(container: string, index: number): string
		return assert((Inventory.readContainer(world, container))).orderedSlotItemRefs[index]
	end
	apply({
		Inventory.openBag(USER),
		{ kind = "OPEN", containerKind = "JOB_OUTPUT", containerId = "job", ownerRef = "job-1", slots = 3 } :: Inventory.Open,
		{ kind = "GRANT", to = "bag", contentId = "BAG-01", quantity = 1 } :: Inventory.Grant,
		{ kind = "GRANT", to = "bag", contentId = "RANGED-01", quantity = 1 } :: Inventory.Grant,
		{ kind = "GRANT", to = "bag", contentId = "AMMO-01", quantity = 2 } :: Inventory.Grant,
		{ kind = "GRANT", to = "bag", contentId = "BOT-01", quantity = 1, robotId = "robot-1" } :: Inventory.Grant,
		{ kind = "GRANT", to = "job", contentId = "FAC-02", quantity = 1, cost = { ["MAT-01"] = 3 } } :: Inventory.Grant,
	})
	local backpack, bow, arrows, robot, installation = slot("bag", 1), slot("bag", 2), slot("bag", 3), slot("bag", 4), slot("job", 1)
	apply({
		{ kind = ("EQUIP" :: "EQUIP"), slot = "BAG", itemId = backpack },
		{ kind = "WEAR", itemId = bow, by = 5 },
		{ kind = "RELOAD", itemId = bow, rounds = 1 },
		{ kind = "TRANSFER", from = "bag", to = "bag", itemId = bow, quantity = 1, toSlot = 12 } :: Inventory.Transfer,
		{ kind = ("QUICKSLOT" :: "QUICKSLOT"), index = 2, itemId = bow },
		{ kind = ("DEPLOY" :: "DEPLOY"), itemId = robot },
		{ kind = "OPEN", containerKind = "ROBOT_CARGO", containerId = "cargo:robot-1", ownerRef = "robot-1" } :: Inventory.Open,
		{ kind = "TRANSFER", from = "bag", to = "cargo:robot-1", itemId = arrows, quantity = 1 } :: Inventory.Transfer,
	})
	f.time(15000)
	assert(world.step())
	assert(world.hitBarrier(world.context(), "A", 200, Runtime.rules.expansion.A.requiredGrade))
	local before = world.snapshot()
	assert(writer.stage(withRunData(before, string.char(255))) == "CORRUPT")
	local nextAt = assert(world.region("A").nextAtMs)
	local exit: (() -> ())? = nil
	session.bindToClose(function(callback) exit = callback end, function() return false end)
	assert(exit)()
	assert(writer.status() == "CLOSED" and world.context().phase == "CLOSING")
	assert(persisted(f.fake).meta.lease.expiresAtUnixMs == 0)

	f.time(300000)
	local reopened = f.writer("inventory-lease-next")
	assert(reopened.open(function() error("existing profile cannot seed") end))
	local restored = f.attach(reopened).world()
	assert(same(before, restored.snapshot()))
	assert(restored.context().runId == RUN and restored.time().activeTimeMs == 15000)
	assert(restored.region("A").nextAtMs == nextAt and restored.region("A").status == "WORKING")
	assert(Inventory.readEquipment(restored, "BAG") == backpack and Inventory.readQuickslot(restored, 2) == bow)
	local bag = assert((Inventory.readContainer(restored, "bag")))
	assert(bag.orderedSlotItemRefs[1] == nil and bag.orderedSlotItemRefs[12] == bow)
	local item = assert(Inventory.readItem(restored, bow))
	assert(item.durability == 95 and item.loadedAmmo == 1)
	assert(Inventory.readRobotLocation(restored, "robot-1") == "DEPLOYED")
	assert(assert((Inventory.readContainer(restored, "cargo:robot-1"))).orderedSlotItemRefs[1] == arrows)
	assert(same(assert(Inventory.readItem(restored, installation)).constructionCostSnapshot, { ["MAT-01"] = 3 }))
	f.time(300000 + nextAt - before.activeTimeMs - 1)
	assert(restored.step() and restored.region("A").status == "WORKING")
	f.time(300000 + nextAt - before.activeTimeMs)
	assert(restored.step() and restored.region("A").status == "REGEN_DELAY")
	print("CT-07/09 round-trip: full inventory, sparse slots, references, ownership, build cost, Run and active timer.")
end

local function leaseAndReadFailures()
	local f = fixture()
	local first, second = f.writer("first"), f.writer("second")
	f.fake.controls.failReads = 1
	assert(first.rightsStatus().state == "PENDING")
	local created = 0
	local result, failure = first.open(function() created += 1; return f.create() end)
	assert(first.rightsStatus().state == "UNAVAILABLE" and first.rightsStatus().revision == nil)
	assert(not result and failure == "UNAVAILABLE" and created == 0 and f.fake.controls.writes == 0)
	f.time(2000)
	f.fake.controls.pauseBeforeUpdate = true
	local acquisition = coroutine.create(function()
		local loaded, rejection = first.open(f.create)
		assert(not loaded and rejection == "LOCKED")
	end)
	assert(coroutine.resume(acquisition))
	assert(second.open(f.create) and persisted(f.fake).meta.lease.epoch == 1)
	assert(second.rightsStatus().state == "CONFIRMED" and second.rightsStatus().revision == persisted(f.fake).meta.storageRevision)
	assert(coroutine.resume(acquisition) and coroutine.status(acquisition) == "dead")
	assert(f.fake.controls.writes == 1)

	f.time(32000)
	f.fake.controls.pauseBeforeUpdate = true
	local stillRunning = coroutine.create(function()
		local committed, code = second.tick()
		assert(not committed and code == "SESSION_LOST")
	end)
	assert(coroutine.resume(stillRunning))
	local _, busy = second.tick()
	assert(busy == "BUSY" and f.fake.controls.updates == 3)
	f.time(122000)
	local newest = f.writer("new-epoch")
	assert(newest.open(f.create) and persisted(f.fake).meta.lease.epoch == 2)
	assert(coroutine.resume(stillRunning) and coroutine.status(stillRunning) == "dead")
	assert(f.fake.controls.writes == 2 and persisted(f.fake).meta.lease.leaseId == "new-epoch")
	f.time(151999)
	assert(newest.tick() and f.fake.controls.writes == 2)
	f.time(152000)
	assert(newest.tick() and f.fake.controls.writes == 3)
	assert(persisted(f.fake).meta.lease.expiresAtUnixMs == 272000 and persisted(f.fake).meta.lastSaveAtUnixMs == 0)

	local saved = persisted(f.fake)
	local unknown = table.clone(saved)
	unknown.meta = table.clone(saved.meta)
	unknown.meta.schemaVersion = 999
	f.fake.seed(KEY, Codec.pack(unknown))
	f.time(272000)
	local function never(): Schema.RuntimeSnapshot error("existing profile cannot seed") end
	local _, unsupported = f.writer("migration").open(never)
	assert(unsupported == "UNSUPPORTED_VERSION" and f.fake.controls.writes == 3)
	local corrupt = table.clone(saved)
	corrupt.run = table.clone(saved.run)
	corrupt.run.slices = table.clone(saved.run.slices)
	corrupt.run.slices.inventory = { loadout = { equipment = {}, quickslots = { [2] = "missing" }, inventoryPass = false, storagePass = false } }
	f.fake.seed(KEY, Codec.pack(corrupt))
	local _, invalid = f.writer("edge").open(never)
	assert(invalid == "CORRUPT" and f.fake.controls.writes == 3)
	print("CT-09/11 faults: load error, simultaneous acquisition, one in-flight write, expired epoch, corrupt or unsupported profiles.")
end

local function autosaveAndPause()
	local f = fixture()
	local writer = f.writer("autosave-lease")
	assert(writer.open(f.create))
	local session = f.attach(writer)
	local world = session.world()
	f.time(29999)
	assert(world.step() and session.tick() and f.fake.controls.writes == 1)
	f.time(30000)
	assert(world.step())
	f.fake.controls.pauseBeforeUpdate = true
	f.fake.controls.retryTransform = true
	local saving = coroutine.create(function()
		assert(session.tick())
	end)
	assert(coroutine.resume(saving))
	f.time(31000)
	assert(world.step() and writer.stage(world.snapshot()) == nil)
	assert(coroutine.resume(saving) and coroutine.status(saving) == "dead")
	assert(persisted(f.fake).run.activeTimeMs == 30000 and writer.isDirty())
	assert(persisted(f.fake).meta.lease.expiresAtUnixMs == 151000 and f.fake.controls.writes == 2)
	f.time(61000)
	assert(world.step() and session.tick())
	assert(persisted(f.fake).run.activeTimeMs == 61000 and not writer.isDirty())
	local oldFence = world.context()
	f.fake.controls.failWrites = 4
	f.time(91000)
	assert(world.step())
	local _, failure = session.tick()
	assert(failure == "UNAVAILABLE" and world.context().phase == "ACTIVE")
	f.time(93000)
	session.tick()
	f.time(97000)
	session.tick()
	f.time(150999)
	session.tick()
	assert(world.context().phase == "ACTIVE")
	f.time(151000)
	session.tick()
	assert(world.context().phase == "PAUSED_STORAGE")
	local paused = world.time().activeTimeMs
	f.time(166000)
	assert(session.tick() and world.context().phase == "ACTIVE")
	assert(world.time().activeTimeMs == paused and world.checkAuthority(oldFence) == "STALE_SESSION")
	print("CT-07/09 autosave: 30s capture and renew, dirty generation during in-flight save, 60s pause and safe resume.")
end

local function durableTransitions()
	local f = fixture()
	local writer = f.writer("durable-lease")
	assert(writer.open(f.create))
	local session = f.attach(writer)
	local receipt = { PlayerId = USER, PurchaseId = "receipt-1", ProductId = 1001 } -- Fake Marketplace ID.
	local function map(id: number): ReceiptPort.Product?
		return if id == 1001 then { key = "REVIVE_89", tier = 89 } else nil
	end
	assert(ReceiptPort.process(writer, receipt, function() return nil end) == "NotProcessedYet")
	local foreign = table.clone(receipt)
	foreign.PlayerId = 12
	assert(ReceiptPort.process(writer, foreign, map) == "NotProcessedYet")
	f.fake.controls.loseResponses = 1
	f.fake.controls.failReads = 1
	assert(ReceiptPort.process(writer, receipt, map) == "NotProcessedYet")
	assert(next(assert(writer.read()).payment.receipts) == nil)
	assert(persisted(f.fake).payment.rights["right:receipt-1"].status == "UNUSED")
	f.time(2000)
	assert(ReceiptPort.process(writer, receipt, map) == "PurchaseGranted")
	local sameRevision = persisted(f.fake).meta.storageRevision
	assert(ReceiptPort.process(writer, receipt, map) == "PurchaseGranted")
	assert(persisted(f.fake).meta.storageRevision == sameRevision)

	local oldWorld = session.world()
	local oldFence = oldWorld.context()
	f.time(31000)
	f.fake.controls.pauseBeforeUpdate = true
	local upload = coroutine.create(function()
		local _, unavailable = session.tick()
		assert(unavailable == "UNAVAILABLE")
	end)
	assert(coroutine.resume(upload))
	local _, busy = session.beginDeath(oldWorld.context(), "death-op-1", "fixture", 69)
	assert(busy == "BUSY" and oldWorld.context().phase == "SAVING_TRANSITION")
	assert(oldWorld.checkAuthority(oldFence) == "STALE_SESSION")
	assert(assert(writer.read()).run.status == "ACTIVE")
	f.fake.controls.pauseBeforeUpdate = true
	assert(coroutine.resume(upload) and coroutine.status(upload) == "suspended")
	f.fake.controls.loseResponses = 1
	f.fake.controls.failReads = 1
	assert(coroutine.resume(upload) and coroutine.status(upload) == "dead")
	assert(oldWorld.context().phase == "SAVING_TRANSITION")
	assert(assert(writer.read()).run.status == "ACTIVE" and persisted(f.fake).run.status == "DEAD_PENDING")
	f.time(33000)
	assert(session.tick() and session.world().context().phase == "DEAD_PENDING")
	assert(oldWorld.context().phase == "CLOSING" and session.world().context().sessionNonce ~= oldFence.sessionNonce)
	assert(session.close())

	f.time(330000)
	local second = f.writer("reconnect")
	assert(second.open(function() error("death cannot initialize an empty Run") end))
	local reconnect = f.attach(second)
	assert(reconnect.world().context().phase == "DEAD_PENDING" and reconnect.world().context().runId == RUN)
	assert(reconnect.world().time().activeTimeMs == 31000)
	local rightId = "right:receipt-1"
	local revive: WorldSession.TransitionRequest = { kind = "REVIVE", id = "revive-op", runId = RUN, deathId = "death-1", rightId = rightId }
	assert(reconnect.transition(revive) and reconnect.world().context().phase == "ACTIVE")
	local afterRevive = persisted(f.fake)
	assert(afterRevive.payment.rights[rightId].status == "USED")
	assert(afterRevive.run.slices.runProgress.revivalCount == 1)
	local player = afterRevive.run.slices.player.state
	assert(type(player) == "table" and player.reviveImmunityUntilActiveMs == 36000)
	local reset: WorldSession.TransitionRequest = { kind = "NEW_RUN", id = "reset-op", runId = RUN, deathId = "death-1" }
	local _, rejected = reconnect.transition(reset)
	assert(rejected == "CONFLICT" and reconnect.world().context().runId == RUN)
	local phaseRevision = reconnect.world().context().phaseRevision
	local replayed, replayFailure = reconnect.transition(revive)
	assert(replayed and not replayFailure and persisted(f.fake).meta.storageRevision == afterRevive.meta.storageRevision)
	assert(reconnect.world().context().phaseRevision == phaseRevision)
	local _, mismatch = reconnect.beginDeath(reconnect.world().context(), "death-op-1", "changed-cause", 69)
	assert(mismatch == "CONFLICT")
	assert(reconnect.beginDeath(reconnect.world().context(), "death-op-2", "fixture", 69))
	local changedReset: WorldSession.TransitionRequest = { kind = "NEW_RUN", id = "reset-op", runId = RUN, deathId = "death-2" }
	assert(reconnect.transition(changedReset))
	local resetRow = persisted(f.fake)
	assert(resetRow.account.worldId == WORLD and resetRow.run.runId == "run-2" and resetRow.run.activeTimeMs == 0)
	assert(same(resetRow.account, afterRevive.account) and same(resetRow.payment, afterRevive.payment))
	local _, stale = reconnect.transition({ kind = "REVIVE", id = "late-revive", runId = RUN, deathId = "death-2", rightId = rightId })
	assert(stale == "CONFLICT")
	print("CT-08: receipt/right atomicity, response loss, autosave contention, death restoration, exclusive revive/reset and account retention.")
end

local function receiptsDoNotLoseNewRuntime()
	local f = fixture()
	local writer = f.writer("background-receipt")
	assert(writer.open(f.create))
	local world = f.attach(writer).world()
	f.fake.controls.pauseBeforeUpdate = true
	local receiptThread = coroutine.create(function()
		assert(writer.submit({ kind = "RECEIPT", id = "in-flight", userId = USER,
			purchaseId = "slow", productKey = "REVIVE_69", tier = 69 }))
	end)
	assert(coroutine.resume(receiptThread))
	f.time(10000)
	assert(world.step())
	assert(writer.stage(withRunData(world.snapshot(), "new-gameplay")) == nil)
	assert(coroutine.resume(receiptThread) and coroutine.status(receiptThread) == "dead")
	assert(writer.isDirty())
	f.time(40000)
	assert(writer.tick())
	local saved = persisted(f.fake)
	assert(saved.run.slices.runHeader.fixture == "new-gameplay" and saved.payment.receipts.slow.rightId == "right:slow")
	print("CT-08/09: delayed receipt and subsequent autosave preserve both payment and newer gameplay.")
end

local function devPortAndSizes()
	local opens, updates = 0, 0
	local host: DevDataStore.Host = {
		universeId = 100, placeId = 200,
		getDataStore = function(name, scope)
			opens += 1
			assert(name == "SurviveTheRuins_DEV_v1" and scope == "dev:100")
			return {
				GetAsync = function(_, key, settings)
					assert(key == KEY and not settings.UseCache)
					return nil
				end,
				UpdateAsync = function(_, key, transform)
					assert(key == KEY)
					updates += 1
					return transform(nil)
				end,
			}
		end,
		newGetOptions = function() return { UseCache = true } end,
		unixMs = function() return 2400 end,
		jsonEncode = function(_) return "{}" end,
	}
	assert(not DevDataStore.open({ environment = "PROD", allowDataStore = true, devUniverseId = 100, devPlaceId = 200 }, host))
	assert(not DevDataStore.open({ environment = "DEV", allowDataStore = false, devUniverseId = 100, devPlaceId = 200 }, host))
	assert(not DevDataStore.open({ environment = "DEV", allowDataStore = true, devUniverseId = 100, devPlaceId = 201 }, host))
	assert(not DevDataStore.open({ environment = "DEV", allowDataStore = true, devUniverseId = 99, devPlaceId = 200 }, host))
	assert(opens == 0)
	local store = assert(DevDataStore.open({ environment = "DEV", allowDataStore = true, devUniverseId = 100, devPlaceId = 200 }, host))
	assert(store.getFresh(KEY) == nil)
	assert(store.update(KEY, function(_, at)
		assert(at == 2400)
		return { fixture = true }
	end))
	assert(opens == 1 and updates == 1 and store.measure({}) == 2)

	local f = fixture()
	local empty = table.clone(f.create().slices)
	empty.meta, empty.accountPlayer, empty.accountEntitlements, empty.payment = nil, nil, nil, nil
	local sparse = withSlices(f.create(), empty)
	assert(same(Schema.runtime(assert((Schema.initial(sparse)))), sparse))
	local writer = f.writer("bytes-lease")
	assert(writer.open(f.create))
	local initial, target = writer.size()
	assert(initial and target == "TARGET")
	for _, point in { { size = 262144, flag = "ABOVE_TARGET" }, { size = 524288, flag = "WARNING" } } do
		assert(writer.stage(withRunData(f.create(), string.rep("a", point.size))) == nil)
		f.time(if point.flag == "ABOVE_TARGET" then 30000 else 60000)
		assert(writer.tick())
		local bytes, flag = writer.size()
		assert(bytes and bytes > point.size and flag == point.flag)
	end
	assert(Codec.unpack({ ["~n01"] = 1 }) == nil)
	print("CT-11: DEV provider isolation, uncached read, and below/above 256 KiB and 512 KiB save measurements.")
end

clockAndInventory()
leaseAndReadFailures()
autosaveAndPause()
durableTransitions()
receiptsDoNotLoseNewRuntime()
devPortAndSizes()
print("CORE-05 passed: 6 scenario groups with Fake DataStore and mocked Roblox DEV/Marketplace ports.")
