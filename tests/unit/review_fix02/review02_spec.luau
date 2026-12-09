--!strict

local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Codec = require("@game/ServerScriptService/Server/persistence/Codec")
local sha256 = require("@game/ServerScriptService/Server/persistence/Sha256")
local SaveService = require("@game/ServerScriptService/Server/services/SaveService")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local WorldSession = require("@game/ServerScriptService/Server/persistence/WorldSession")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local PathQueue = require("@game/ServerScriptService/Server/simulation/PathQueue")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local ReceiptPort = require("@game/ServerScriptService/Server/persistence/ReceiptPort")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Fake = require("./FakeDataStore")

local USER, KEY, RUN = 11, "user:11", "run"
local START = { x = 0, y = 0, z = 0 }
local GOAL = { x = 12, y = 0, z = 6 }

local function fixture(startActiveMs: number?)
	local now, nonce, deathSerial, runSerial = 0, 0, 0, 0
	local completions: { PathQueue.Complete } = {}
	local function clock() return now end
	local fake = Fake.new(clock)
	local function writer(id: string)
		return SaveService.new({ userId = USER, leaseId = id, nowMs = clock, store = fake.port })
	end
	local function seed(runId: string)
		return WorldService.new({
			binding = { worldId = "world", runId = runId, worldOwnerUserId = USER,
				sessionNonce = "seed", leaseId = "seed", leaseEpoch = 1 },
			rules = Runtime.rules.world, expansion = Runtime.rules.expansion, spawn = START,
			nowMs = clock, computePath = function() return nil end,
		}).snapshot()
	end
	local first = writer("first")
	assert(first.open(function() return seed(RUN) end))
	if startActiveMs then
		assert(first.close())
		local stored = assert((Schema.decode(fake.raw(KEY), USER)))
		local changed = table.clone(stored)
		changed.run = table.clone(stored.run)
		changed.run.activeTimeMs = startActiveMs
		fake.seed(KEY, assert(Codec.pack(changed)))
		first = writer("restored")
		assert(first.open(function() error("saved Run must load") end))
	end
	local function attach(saver: SaveService.Writer)
		return WorldSession.attach({ writer = saver, rules = Runtime.rules.world, expansion = Runtime.rules.expansion,
			spawn = START, activeClockMs = clock, computePath = function(_, _, complete)
				table.insert(completions, complete)
				return nil
			end, newNonce = function() nonce += 1; return "nonce-" .. nonce end,
			newDeathId = function() deathSerial += 1; return "death-" .. deathSerial end,
			newRunId = function() runSerial += 1; return "new-" .. runSerial end,
		})
	end
	return { first = first, session = attach(first), fake = fake, writer = writer, attach = attach,
		seed = seed, completions = completions,
		setTime = function(ms: number) now = ms end,
		read = function() return assert((Schema.decode(fake.raw(KEY), USER))) end,
		generatedRuns = function() return runSerial end }
end

local function resume(thread: thread)
	local ok, failure = coroutine.resume(thread)
	assert(ok, tostring(failure))
end

local function r05()
	local f = fixture()
	local world = f.session.world()
	local original = world.context()
	local router = Router.new(world, { planners = { ["Sync.Request"] = function()
		return { kind = "READ" }
	end } }, 4)
	local function command(seq: number): string
		local reply = router.handle(USER, { v = 1, runId = original.runId, sessionNonce = original.sessionNonce,
			seq = seq, command = "Sync.Request", payload = {} })
		return reply.code
	end
	assert(command(1) == "OK")
	f.setTime(30000)
	assert(world.step())
	f.fake.controls.pauseBeforeUpdate = true
	local pending = coroutine.create(function()
		local result, failure = f.session.tick()
		assert(not result and failure == "SESSION_LOST")
	end)
	resume(pending)
	assert(coroutine.status(pending) == "suspended")
	f.setTime(89999)
	assert(world.step() and world.context().phase == "ACTIVE")
	local current = world.context()
	local batch = assert((world.planBarrierHit(current, "A", 5, Runtime.rules.expansion.A.requiredGrade)))
	assert(world.requestPath(current, "path", START, GOAL))
	local complete = assert(f.completions[1])
	f.setTime(90000)
	local watchdog = coroutine.create(f.session.pollAuthority)
	resume(watchdog)
	assert(coroutine.status(watchdog) == "dead" and coroutine.status(pending) == "suspended")
	assert(world.context().phase == "PAUSED_STORAGE" and world.time().activeTimeMs == 90000)
	assert(command(2) == "STORAGE_UNAVAILABLE")
	assert(not world.transition(world.context(), "ACTIVE"))
	complete({ { point = GOAL, jump = false } })
	assert(world.takePath(world.context(), "path") == nil)
	assert(not world.commit(current, batch))
	f.setTime(120000)
	local second = f.writer("second")
	assert(second.open(function() error("takeover must keep existing Run") end))
	assert(world.step() and world.context().phase == "SESSION_LOST")
	assert(world.checkAuthority(world.context()) == "STALE_SESSION" and command(3) == "STALE_SESSION")
	assert(not world.setPosition(world.context(), "robot", GOAL))
	resume(pending)
	assert(coroutine.status(pending) == "dead" and f.first.status() == "SESSION_LOST")
	assert(world.time().activeTimeMs == 90000 and world.region("A").status == "LOCKED")
	assert(f.read().meta.lease.epoch == 2 and f.read().meta.lease.leaseId == "second")

	local late = fixture()
	local prior = late.session.world()
	late.setTime(30000)
	late.fake.controls.pauseAfterUpdate = true
	local delayed = coroutine.create(function()
		local result, failure = late.session.tick()
		assert(not result and failure == "SESSION_LOST")
	end)
	resume(delayed)
	assert(coroutine.status(delayed) == "suspended" and late.read().meta.lease.expiresAtUnixMs == 150000)
	late.setTime(150000)
	assert(late.writer("next").open(function() error("late response must not reset profile") end))
	resume(delayed)
	assert(late.first.status() == "SESSION_LOST" and prior.context().phase == "SESSION_LOST")
	assert(prior.time().activeTimeMs == 90000 and late.read().meta.lease.leaseId == "next")

	local recovered = fixture()
	local restored = recovered.session.world()
	recovered.setTime(30000)
	recovered.fake.controls.pauseAfterUpdate = true
	local slow = coroutine.create(function() assert(recovered.session.tick()) end)
	resume(slow)
	recovered.setTime(100000)
	resume(slow)
	assert(restored.context().phase == "ACTIVE" and restored.time().activeTimeMs == 90000)
	print("R05 passed: non-yield polling, exact outage cutoff, lease takeover, stale commands/commits/paths and late replies.")
end

local function writePlayerHp(world: WorldService.World, hp: number): ChangeSet.Batch
	local previous = world.read("player", "state")
	assert(type(previous) == "table")
	local player = table.clone(previous)
	player.hp = hp
	return { expectedRevision = world.revision(), plans = {
		{ owner = "Player", writes = { { scope = "player", key = "state", expected = previous, nextValue = player } } },
	} }
end

local function r06()
	local f = fixture(Runtime.rules.world.dayDurationMs - 1)
	local world = f.session.world()
	local direct, rejected = world.transition(world.context(), "DEAD_PENDING")
	assert(not direct and rejected == "INVALID_STATE")
	local damage, invalid = world.commit(world.context(), writePlayerHp(world, 0))
	assert(not damage and invalid == "INVALID_STATE")
	local spoofed, rejectedDeath = f.first.submit({ kind = "DEATH", id = "spoofed", runId = RUN,
		death = { deathId = "spoof", cause = "test", day = 1, position = { 0, 0, 0 }, requiredReviveTier = 69 } }, world.snapshot())
	assert(not spoofed and rejectedDeath == "INVALID_OPERATION")
	local player = world.read("player", "state")
	assert(type(player) == "table" and player.hp == Runtime.rules.world.initialHP)

	f.setTime(1)
	f.fake.controls.failWrites = 1
	local _, failed = f.session.beginDeath(world.context(), "day-change", "fixture", 69)
	assert(failed == "UNAVAILABLE" and world.context().phase == "SAVING_TRANSITION")
	assert(not world.transition(world.context(), "ACTIVE"))
	local _, earlyRevive = f.session.transition({ kind = "REVIVE", id = "revive", runId = RUN, deathId = "death-1", rightId = "r" })
	local _, earlyReset = f.session.transition({ kind = "NEW_RUN", id = "early-reset", runId = RUN, deathId = "death-1" })
	assert(earlyRevive == "BUSY" and earlyReset == "BUSY" and f.read().run.status == "ACTIVE")
	assert(f.generatedRuns() == 0)
	f.setTime(2001)
	f.fake.controls.loseResponses = 1
	f.fake.controls.failReads = 1
	local _, ambiguous = f.session.tick()
	assert(ambiguous == "UNAVAILABLE" and world.context().phase == "SAVING_TRANSITION")
	local written = f.read()
	assert(written.run.activeTimeMs == Runtime.rules.world.dayDurationMs and written.run.status == "DEAD_PENDING")
	local death = written.run.slices.runProgress.death
	assert(type(death) == "table" and death.day == 2 and death.deathId == "death-1")
	local deadPlayer = written.run.slices.player.state
	assert(type(deadPlayer) == "table" and deadPlayer.hp == 0)
	f.setTime(6001)
	assert(f.session.tick() and f.session.world().context().phase == "DEAD_PENDING")
	assert(f.session.close())
	f.setTime(300000)
	local rejoin = f.writer("rejoin")
	assert(rejoin.open(function() error("existing death must restore") end))
	assert(f.attach(rejoin).world().time().day == 2)

	local dayOne = fixture(Runtime.rules.world.dayDurationMs - 1)
	assert(dayOne.session.beginDeath(dayOne.session.world().context(), "early", "fixture", 69))
	assert(assert(dayOne.read().meta.operations.early.death).day == 1)

	local bad = fixture()
	local invalidWorld = bad.session.world()
	assert(invalidWorld.commit(invalidWorld.context(), { expectedRevision = invalidWorld.revision(), plans = {
		{ owner = "Combat", writes = { { scope = "actions", key = "invalid-text", nextValue = string.char(255) } } },
	} }))
	local _, corrupt = bad.session.beginDeath(invalidWorld.context(), "bad-op", "fixture", 69)
	assert(corrupt == "CORRUPT" and invalidWorld.context().phase == "SESSION_LOST")
	assert(not invalidWorld.transition(invalidWorld.context(), "ACTIVE"))
	local _, closeFailure = bad.session.close()
	assert(closeFailure == "CORRUPT" and bad.fake.controls.writes == 1 and bad.read().run.status == "ACTIVE")
	print("R06 passed: DAY boundary, one latched death, loss/rejoin, fail-closed snapshot validation and HP/phase bypass rejection.")
end

local function r07()
	assert(sha256("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
	assert(sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
	assert(sha256("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
		== "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
	assert(Codec.fingerprint({ z = 2, a = { [1] = true } }) == Codec.fingerprint({ a = { [1] = true }, z = 2 }))
	assert(Codec.fingerprint({ [1] = true }) ~= Codec.fingerprint({ ["1"] = true }))

	local f = fixture()
	assert(ReceiptPort.process(f.first, { PlayerId = USER, PurchaseId = "purchase", ProductId = 10 },
		function() return { key = "REVIVE_69", tier = 69 } end) == "PurchaseGranted")
	assert(f.session.beginDeath(f.session.world().context(), "death", "fixture", 69))
	local before = f.read()
	local spoof, invalid = f.first.submit({
		kind = "NEW_RUN", id = "forged", runId = RUN, deathId = "death-1", nextRun = f.seed("new-1"),
	})
	assert(not spoof and invalid == "INVALID_OPERATION")
	local request: WorldSession.TransitionRequest = { kind = "NEW_RUN", id = "reset", runId = RUN, deathId = "death-1" }
	f.fake.controls.loseResponses = 1
	f.fake.controls.failReads = 1
	local _, unavailable = f.session.transition(request)
	assert(unavailable == "UNAVAILABLE" and f.generatedRuns() == 1)
	assert(f.session.world().context().runId == RUN and f.read().run.runId == "new-1")
	f.setTime(2000)
	assert(f.session.transition(request) and f.session.world().context().runId == "new-1")
	local saved = f.read()
	local fingerprint = assert(saved.meta.operations.reset.fingerprint)
	assert(#fingerprint == 64 and saved.meta.operations.reset.reference == "new-1")
	assert(Value.equal(Value.snapshot(saved.account), Value.snapshot(before.account)))
	assert(Value.equal(Value.snapshot(saved.payment), Value.snapshot(before.payment)))
	assert(saved.meta.operations.death and saved.meta.deaths["death-1"].outcome == "NEW_RUN")

	local initial = f.seed("new-1")
	local slices = table.clone(initial.slices)
	slices.runHeader = { startRegionId = "S", extra = true }
	local changed: Coordinator.WorldSnapshot = { userId = initial.userId, worldId = initial.worldId, runId = initial.runId,
		activeTimeMs = initial.activeTimeMs, status = initial.status, revision = initial.revision, slices = slices }
	local altered, conflict = f.first.submit({ kind = "NEW_RUN", id = "reset", runId = RUN, deathId = "death-1", nextRun = changed })
	assert(not altered and conflict == "CONFLICT")
	local raw = { kind = "NEW_RUN", id = "reset", runId = RUN, deathId = "death-1", nextRun = changed }
	local _, publicConflict = f.session.transition((raw :: unknown) :: WorldSession.TransitionRequest)
	assert(publicConflict == "CONFLICT")
	assert(f.session.transition(request) and f.generatedRuns() == 1 and f.read().meta.storageRevision == saved.meta.storageRevision)

	assert(f.session.close())
	local legacy = table.clone(f.read())
	legacy.meta = table.clone(legacy.meta)
	legacy.meta.operations = table.clone(legacy.meta.operations)
	legacy.meta.operations.reset = table.clone(legacy.meta.operations.reset)
	legacy.meta.operations.reset.fingerprint = nil
	f.fake.seed(KEY, assert(Codec.pack(legacy)))
	local renewed = f.writer("legacy")
	assert(renewed.open(function() error("legacy journal must load") end))
	local _, unproven = f.attach(renewed).transition(request)
	assert(unproven == "CONFLICT" and f.read().meta.operations.death and f.read().run.runId == "new-1")
	print("R07 passed: exact and conflicting replays, server-generated Run, compact fingerprint, and legacy/history preservation.")
end

r05()
r06()
r07()
