--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Profile = require("@game/ServerScriptService/Server/state/ServerState")
local Environment = require("@game/ServerScriptService/Server/bootstrap/Environment")
local ServerSession = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local SaveService = require("@game/ServerScriptService/Server/services/SaveService")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local PathQueue = require("@game/ServerScriptService/Server/simulation/PathQueue")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Fake = require("./FakeDataStore")

local USER = 71
local SPAWN = { x = 0, y = 3, z = 0 }
local GOAL = { x = 5, y = 3, z = 8 }

local function fixture()
	local unix, active, serial = 0, 0, 0
	local function now() return unix end
	local function newId(): string serial += 1; return "core06-" .. serial end
	local fake = Fake.new(now)
	local messages: { Protocol.FullSync } = {}
	local paths: { PathQueue.Complete } = {}
	local function controller()
		return ServerSession.new({
			userId = USER, store = fake.port, unixMs = now, activeMs = function() return active end,
			spawn = SPAWN, newId = newId, prepareCharacter = function(_, complete) complete(true, nil) end, publish = function(message)
				if message.kind == "SESSION" then table.insert(messages, message.snapshot)
				elseif message.kind == "FULL" then table.insert(messages, message) end
			end,
			resolveProduct = function(productId) return if productId == 1001 then { key = "REVIVE_69", tier = 69 } else nil end,
			computePath = function(_, _, complete) table.insert(paths, complete); return nil end,
		})
	end
	local function row(): Profile.Profile
		return assert((Schema.decode(fake.raw("user:71"), USER)))
	end
	return {
		fake = fake, controller = controller, messages = messages, paths = paths, row = row,
		time = function(wall: number, elapsed: number) unix, active = wall, elapsed end,
	}
end

local function resume(thread: thread)
	local ok, failure = coroutine.resume(thread)
	assert(ok, tostring(failure))
end

local function lifecycle()
	local f = fixture()
	local server = f.controller()
	assert(server.handle(USER, {}).code == "NOT_READY")
	assert(not server.activate() and server.world() == nil and f.fake.controls.writes == 0)
	f.fake.controls.failReads = 1
	local ready, errorCode = server.acquire()
	assert(not ready and errorCode == "UNAVAILABLE" and f.fake.controls.writes == 0 and #f.messages == 0)
	f.time(2000, 0)
	assert(server.acquire())
	local world = assert(server.world())
	assert(world.context().phase == "LOADING" and #f.messages == 0 and f.row().meta.lease.epoch == 1)
	local activeBefore = world.time().activeTimeMs
	assert(server.handle(USER, {}).code == "NOT_READY")
	server.watchdog()
	assert(world.time().activeTimeMs == activeBefore and Inventory.readContainer(world, "bag") == nil)
	assert(server.activate())
	local bag, cap, count = Inventory.readContainer(world, "bag")
	assert(bag and cap == Data.rules.inventory.baseSlots and count == 0)
	local first = assert(f.messages[1])
	assert(first.fullSnapshot.hp == Data.rules.world.initialHP and first.fullSnapshot.day == 1)
	local keys: { [string]: boolean } = { runStatus = true, activeTimeMs = true, day = true, hp = true, hunger = true, selectedSlot = true }
	for key in (first.fullSnapshot :: unknown) :: { [string]: unknown } do assert(keys[key]) end
	assert(world.context().phase == "ACTIVE")
	local move = { command = "Inventory.SelectQuickslot", v = first.v, sessionNonce = first.sessionNonce,
		runId = first.runId, seq = 1, payload = { index = 2 } }
	assert(server.handle(USER + 1, move).code == "NOT_OWNER")
	local original = server.handle(USER, move)
	local repeated = server.handle(USER, move)
	assert(original.ok and repeated.ok and original.stateRevision == repeated.stateRevision)
	assert(f.messages[#f.messages].fullSnapshot.selectedSlot == 2)
	assert(server.receive({ PlayerId = USER, PurchaseId = "paid-mock", ProductId = 1001 }) == "PurchaseGranted")

	-- Controlled active time, with a separate wall clock that stays within the current lease.
	f.time(3000, Data.rules.world.daylightMs)
	server.watchdog()
	assert(world.time().period == "NIGHT")
	f.time(4000, Data.rules.world.dayDurationMs)
	server.watchdog()
	assert(world.time().day == 2 and world.time().period == "DAY")

	local oldContext = world.context()
	local oldPlan = assert((world.planBarrierHit(oldContext, "A", 10, Data.rules.expansion.A.requiredGrade)))
	assert(world.requestPath(oldContext, "old-path", SPAWN, GOAL))
	local dead = assert((server.beginDeath("fixture")))
	assert(dead.run.status == "DEAD_PENDING")
	local deadWorld = assert(server.world())
	assert(deadWorld ~= world and deadWorld.context().phase == "DEAD_PENDING")
	assert(server.handle(USER, move).code == "STALE_SESSION")
	assert(not world.commit(oldContext, oldPlan))
	assert(f.messages[#f.messages].fullSnapshot.hp == 0)
	f.paths[#f.paths]({ { point = GOAL, jump = false } })
	assert(world.takePath(oldContext, "old-path") == nil)
	local progress = dead.run.slices.runProgress.death
	assert(type(progress) == "table" and type(progress.deathId) == "string")

	assert(server.close())
	assert(server.handle(USER, move).code == "NOT_READY" and f.row().meta.lease.expiresAtUnixMs == 0)
	f.time(50000, Data.rules.world.dayDurationMs + 50000)
	local reconnect = f.controller()
	assert(reconnect.acquire())
	local restored = assert(reconnect.world())
	assert(restored.context().phase == "LOADING" and restored.snapshot().status == "DEAD_PENDING")
	assert(reconnect.activate() and restored.time().activeTimeMs == dead.run.activeTimeMs)
	assert(restored.context().sessionNonce ~= deadWorld.context().sessionNonce)
	assert(reconnect.transition({ kind = "NEW_RUN", id = "free", runId = restored.context().runId, deathId = progress.deathId }))
	local new = assert(reconnect.world())
	assert(new.context().phase == "ACTIVE" and new.context().runId ~= oldContext.runId)
	assert(new.context().worldId == oldContext.worldId and new.time().day == 1 and new.time().activeTimeMs == 0)
	assert((Inventory.readContainer(new, "bag")))
	assert(reconnect.handle(USER, move).code == "STALE_RUN")
	local bound = f.messages[#f.messages]
	assert(reconnect.handle(USER, { command = "Sync.Request", v = bound.v, sessionNonce = bound.sessionNonce,
		runId = bound.runId, seq = 1, payload = {} }).ok)
	assert(reconnect.close() and f.row().payment.rights["right:paid-mock"].status == "UNUSED")
	print("[CORE06 PROBE] CT-02/07/08/09 load gate, day/night, death, reconnect, new Router, and release passed")
end

local function watchdog()
	local f = fixture()
	local old = f.controller()
	assert(old.acquire() and old.activate())
	local world = assert(old.world())
	f.time(30000, 30000)
	old.watchdog()
	f.fake.controls.pauseBeforeUpdate = true
	local waiting = coroutine.create(function()
		local saved, failure = old.save()
		assert(not saved and failure == "SESSION_LOST")
	end)
	resume(waiting)
	f.time(89999, 89999)
	old.watchdog()
	assert(world.context().phase == "ACTIVE")
	f.time(90000, 90000)
	local monitor = coroutine.create(old.watchdog)
	resume(monitor)
	assert(coroutine.status(monitor) == "dead" and coroutine.status(waiting) == "suspended")
	assert(world.context().phase == "PAUSED_STORAGE" and world.time().activeTimeMs == 90000)
	f.time(120000, 120000)
	local next = f.controller()
	assert(next.acquire() and next.activate())
	old.watchdog()
	assert(world.context().phase == "SESSION_LOST")
	resume(waiting)
	assert(world.context().phase == "SESSION_LOST" and world.time().activeTimeMs == 90000)
	assert(next.close())
	print("[CORE06 PROBE] CT-07/09 yielding save, independent watchdog, frozen clock and epoch takeover passed")
end

local function expiryWithinStep(expireOnRead: number)
	local unix, active, reads = 0, 0, 0
	local race = false
	local function now()
		if race then
			reads += 1
			return if reads >= expireOnRead then Data.rules.save.leaseMs else Data.rules.save.leaseMs - 1
		end
		return unix
	end
	local fake = Fake.new(now)
	local base: WorldService.Options = {
		binding = { worldId = "boundary-world", runId = "boundary-run",
			worldOwnerUserId = USER, sessionNonce = "boundary-nonce", leaseId = "boundary", leaseEpoch = 1 },
		rules = Data.rules.world, expansion = Data.rules.expansion, spawn = SPAWN,
		nowMs = function() return active end, computePath = function() return nil end,
	}
	local writer = SaveService.new({ store = fake.port, userId = USER, leaseId = "boundary", nowMs = now })
	assert(writer.open(function() return WorldService.new(base).snapshot() end))
	local world = WorldService.new({
		binding = base.binding, rules = base.rules, expansion = base.expansion, spawn = base.spawn,
		nowMs = base.nowMs, computePath = base.computePath, authority = writer.runtimeAuthority,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	assert(world.hitBarrier(world.context(), "A", 100, Data.rules.expansion.A.requiredGrade))
	local revision = world.revision()
	active = assert(world.region("A").nextAtMs)
	race = true
	local ok, code = world.step()
	if expireOnRead == 3 then assert(not ok and code == "STALE_SESSION") end
	assert(world.context().phase == "SESSION_LOST")
	assert(world.revision() == revision and world.region("A").status == "WORKING")
end

assert(Environment.localStudio(true, false, 0, 0) and Environment.validateData())
assert(not Environment.localStudio(false, false, 0, 0))
assert(not Environment.localStudio(true, true, 0, 0))
assert(not Environment.localStudio(true, false, 1, 0) and not Environment.localStudio(true, false, 0, 1))
print("[CORE06 PROBE] CT-01/11 source versions and local-only environment gates passed")
lifecycle()
watchdog()
expiryWithinStep(2)
expiryWithinStep(3)
print("[CORE06 PROBE] CT-09 expiry between clock/context and immediately before simulation commit passed")
