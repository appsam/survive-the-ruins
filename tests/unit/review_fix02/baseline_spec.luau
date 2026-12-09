--!strict

local Rules = require("@game/ServerScriptService/Server/config/RuntimeData").rules
local SaveService = require("@game/ServerScriptService/Server/services/SaveService")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local WorldSession = require("@game/ServerScriptService/Server/persistence/WorldSession")
local Durable = require("@game/ServerScriptService/Server/persistence/DurableOperations")
local Fake = require("./FakeDataStore")

local function fixture()
	local now = 0
	local function clock() return now end
	local fake = Fake.new(clock)
	local spawn = { x = 0, y = 0, z = 0 }
	local function noPath() return nil end
	local function writer(id: string)
		return SaveService.new({ userId = 11, leaseId = id, nowMs = clock, store = fake.port })
	end
	local function seed(runId: string)
		return WorldService.new({
			binding = { worldId = "world", runId = runId, worldOwnerUserId = 11,
				sessionNonce = "seed", leaseId = "seed", leaseEpoch = 1 },
			rules = Rules.world, expansion = Rules.expansion, spawn = spawn, nowMs = clock, computePath = noPath,
		}).snapshot()
	end
	local first = writer("first")
	assert(first.open(function() return seed("run") end))
	local nonce = 0
	local session = WorldSession.attach({ writer = first, rules = Rules.world, expansion = Rules.expansion,
		spawn = spawn, activeClockMs = clock, computePath = noPath, newNonce = function()
			nonce += 1
			return "nonce-" .. nonce
		end })
	return { first = first, session = session, fake = fake, writer = writer, seed = seed,
		setTime = function(ms: number) now = ms end }
end

local death: Durable.RunOperation = { kind = "DEATH", id = "death-op", runId = "run",
	death = { deathId = "death", day = 1, requiredReviveTier = 69, position = { 0, 0, 0 }, cause = "fixture" } }

do
	local f = fixture()
	f.setTime(30000)
	f.fake.controls.pauseBeforeUpdate = true
	local pending = coroutine.create(function() f.session.tick() end)
	assert(coroutine.resume(pending) and coroutine.status(pending) == "suspended")
	f.setTime(90000)
	local oldWorld = f.session.world()
	assert(oldWorld.step() and oldWorld.context().phase == "ACTIVE")
	f.setTime(120000)
	assert(f.writer("second").open(function() return f.seed("empty") end))
	assert(oldWorld.step() and oldWorld.time().activeTimeMs == 120000)
	assert(coroutine.resume(pending))
	print("R05 baseline reproduced: retained World advanced after both the outage deadline and another writer's takeover.")
end

do
	local f = fixture()
	local world = f.session.world()
	assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = {
		{ owner = "Combat", writes = { { scope = "actions", key = "invalid-text", nextValue = string.char(255) } } },
	} }))
	local result, failure = f.session.transition(death)
	assert(not result and failure == "CORRUPT" and world.context().phase == "ACTIVE")
	local other = fixture().session.world()
	assert(other.transition(other.context(), "DEAD_PENDING"))
	print("R06 baseline reproduced: invalid death snapshot resumed ACTIVE and World allowed a direct DEAD_PENDING transition.")
end

do
	local f = fixture()
	assert(f.session.transition(death))
	local initial = f.seed("new")
	local request: Durable.RunOperation = { kind = "NEW_RUN", id = "reset", runId = "run", deathId = "death", nextRun = initial }
	assert(f.session.transition(request))
	local changed = { userId = initial.userId, worldId = initial.worldId, runId = initial.runId,
		activeTimeMs = 0, status = "ACTIVE" :: "ACTIVE", revision = initial.revision + 1, slices = initial.slices }
	local replay, failure = f.first.submit({
		kind = "NEW_RUN", id = "reset", runId = "run", deathId = "death", nextRun = changed,
	})
	assert(replay and failure == nil)
	print("R07 baseline reproduced: changed initial snapshot with the same OperationId and RunId returned success.")
end
