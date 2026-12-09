--!strict

local Rules = require("@game/ServerScriptService/Server/config/RuntimeData").rules
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local Clock = require("@game/ServerScriptService/Server/simulation/WorldClock")
local Scheduler = require("@game/ServerScriptService/Server/simulation/SimulationScheduler")
local PathQueue = require("@game/ServerScriptService/Server/simulation/PathQueue")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")

local origin = { x = 0, y = 0, z = 0 }
local target = { x = 3, y = 0, z = 4 }
local route: { PathQueue.Waypoint } = { { point = target, jump = false } }

local function fixture(run: string?, lease: number?, restore: Coordinator.WorldSnapshot?)
	local now = 0
	local completions: { PathQueue.Complete } = {}
	local world = WorldService.new({
		binding = { worldId = "world-1", runId = run or "run-1", worldOwnerUserId = 11,
			sessionNonce = "nonce-1", leaseId = "lease-1", leaseEpoch = lease or 1 },
		restore = restore,
		rules = Rules.world,
		expansion = Rules.expansion,
		spawn = origin,
		nowMs = function() return now end,
		computePath = function(_, _, complete)
			table.insert(completions, complete)
			return nil
		end,
	})
	return world, function(toMs: number)
		now = toMs
		assert(world.step())
	end, completions
end

local function activate(world: typeof(fixture()))
	assert(world.transition(world.context(), "ACTIVE"))
end

local function dayAndNight()
	local world, time = fixture()
	time(10000)
	assert(world.time().activeTimeMs == 0 and world.context().phase == "LOADING")
	assert(world.context().worldId == "world-1" and world.context().runId == "run-1")
	local player = world.read("player", "state")
	assert(type(player) == "table" and player.hp == 100 and player.hunger == 100 and table.isfrozen(player))
	activate(world)
	assert(world.time().day == 1 and world.time().period == "DAY")
	time(549999)
	assert(world.time().dayElapsedMs == 539999 and world.time().period == "DAY")
	time(550000)
	assert(world.time().day == 1 and world.time().period == "NIGHT" and world.time().periodProgress == 0)
	time(729999)
	assert(world.time().dayElapsedMs == 719999 and world.time().period == "NIGHT")
	time(730000)
	assert(world.time().day == 2 and world.time().period == "DAY" and world.time().dayElapsedMs == 0)
	time(730000 + 3 * 720000 + 540000)
	assert(world.time().day == 5 and world.time().period == "NIGHT")
end

local function phaseGates()
	local world, time = fixture()
	activate(world)
	time(1200)
	local old = world.context()
	assert(world.transition(old, "PAUSED_STORAGE"))
	time(10000000)
	assert(world.time().activeTimeMs == 1200)
	assert(world.transition(world.context(), "ACTIVE"))
	time(10000200)
	assert(world.time().activeTimeMs == 1400)
	local changed, failure = world.transition(old, "DEAD_PENDING")
	assert(not changed and failure == "STALE_SESSION")
	assert(not world.transition(world.context(), "DEAD_PENDING"))
	local saved = world.snapshot()
	local deathWorld, deathTime = fixture(nil, nil, {
		worldId = saved.worldId, runId = saved.runId, userId = saved.userId, revision = saved.revision,
		slices = saved.slices, status = "DEAD_PENDING", activeTimeMs = saved.activeTimeMs,
	})
	assert(deathWorld.transition(deathWorld.context(), "DEAD_PENDING"))
	deathTime(20000000)
	assert(deathWorld.time().activeTimeMs == 1400)
	assert(not deathWorld.transition(deathWorld.context(), "ACTIVE"))
	assert(deathWorld.transition(deathWorld.context(), "SAVING_TRANSITION"))
	assert(deathWorld.transition(deathWorld.context(), "PAUSED_STORAGE"))
	assert(not deathWorld.transition(deathWorld.context(), "ACTIVE"))
	assert(deathWorld.transition(deathWorld.context(), "SAVING_TRANSITION"))
	assert(deathWorld.transition(deathWorld.context(), "DEAD_PENDING"))
	assert(deathWorld.transition(deathWorld.context(), "SESSION_LOST"))
	deathTime(30000000)
	assert(deathWorld.time().activeTimeMs == 1400)
	assert(not deathWorld.transition(deathWorld.context(), "ACTIVE"))

	local closed, later = fixture()
	activate(closed)
	later(900)
	assert(closed.transition(closed.context(), "CLOSING"))
	later(9000000)
	assert(closed.time().activeTimeMs == 900 and not closed.transition(closed.context(), "ACTIVE"))
end

local function clockAndDeadlines()
	local now = 100
	local clock = Clock.new(540000, 720000, 539999, function() return now end)
	clock.setActive(true)
	now = 100.4
	clock.step()
	assert(clock.read().period == "DAY")
	now = 99
	clock.step()
	now = 101
	clock.step()
	assert(clock.read().activeTimeMs == 540000 and clock.read().period == "NIGHT")
	clock.setActive(false)
	now = 50 * 720000
	clock.setActive(true)
	assert(clock.read().activeTimeMs == 540000)
	now += 1
	clock.step()
	assert(clock.read().activeTimeMs == 540001)

	local scheduler = Scheduler.new()
	scheduler.set("B", 50)
	scheduler.set("A", 50)
	scheduler.set("C", 40)
	assert(#scheduler.due(39) == 0)
	local due = scheduler.due(50)
	assert(#due == 3 and due[1].id == "C" and due[2].id == "A" and due[3].id == "B")
	scheduler.set("A", nil)
	scheduler.set("C", 51)
	due = scheduler.due(50)
	assert(#due == 1 and due[1].id == "B")
end

local function regions()
	local world, time = fixture()
	assert(world.region("S").status == "OPEN")
	assert(world.region("A").hp == 18000 and world.region("B").hp == 36000)
	assert(world.region("C").status == "LOCKED" and world.region("D").hp == nil)
	activate(world)
	assert(not world.hitBarrier(world.context(), "A", 500, 1))
	assert(not world.hitBarrier(world.context(), "C", 500, 2))
	assert(world.revision() == 0)
	assert(world.hitBarrier(world.context(), "A", 1000, 2))
	assert(world.region("A").status == "WORKING" and world.region("A").hp == 17000)
	time(9999)
	assert(world.region("A").status == "WORKING")
	time(10000)
	assert(world.region("A").status == "REGEN_DELAY")
	assert(world.transition(world.context(), "PAUSED_STORAGE"))
	time(20000)
	assert(world.region("A").hp == 17000)
	activate(world)
	time(24999)
	assert(world.region("A").hp == 17000 and world.region("A").status == "REGEN_DELAY")
	time(25000)
	assert(world.region("A").hp == 17180 and world.region("A").status == "REGEN")
	time(35000)
	assert(world.region("A").hp == 17540)
	assert(not world.hitBarrier(world.context(), "A", 100, 1))
	assert(world.region("A").nextAtMs == 30000)
	assert(world.hitBarrier(world.context(), "A", 300, 2))
	assert(world.region("A").hp == 17240 and world.region("A").status == "WORKING")
	time(150000)
	assert(world.region("A").hp == 18000 and world.region("A").status == "LOCKED")
	assert(world.hitBarrier(world.context(), "A", 18000, 2))
	assert(world.region("A").hp == 0 and world.region("A").status == "OPEN")
	assert(not world.hitBarrier(world.context(), "A", 1, 2))
	time(450000)
	assert(world.region("A").hp == 0 and world.region("A").status == "OPEN")
	assert(world.region("B").status == "LOCKED")
end

local function writeBatch(revision: number): ChangeSet.Batch
	return {
		expectedRevision = revision,
		plans = { { owner = "Inventory", writes = { { scope = "inventory", key = "item-1", nextValue = 1 } } } },
	}
end

local function authorityAndPaths()
	local world, _, complete = fixture()
	local oldRun = fixture("old-run")
	local oldLease = fixture(nil, 2)
	activate(world)
	activate(oldRun)
	activate(oldLease)
	local current = world.context()
	local batch = writeBatch(0)
	local changed, failure = world.commit(oldRun.context(), batch)
	assert(changed == nil and failure == "STALE_RUN")
	changed, failure = world.commit(oldLease.context(), batch)
	assert(changed == nil and failure == "STALE_SESSION")
	assert(not world.requestPath(oldRun.context(), "robot-1", origin, target))
	assert(not world.setPosition(oldLease.context(), "robot-1", target))
	assert(world.revision() == 0)

	assert(world.requestPath(current, "robot-1", origin, target))
	assert(world.requestPath(current, "robot-1", origin, target))
	complete[1](route)
	assert(world.takePath(current, "robot-1") == nil)
	complete[2](route)
	assert(world.takePath(oldRun.context(), "robot-1") == nil)
	local consumed = world.takePath(current, "robot-1")
	assert(consumed and consumed.status == "FOUND" and consumed.waypoints[1].point.z == 4)
	assert(world.takePath(current, "robot-1") == nil)
	complete[2](route)
	assert(world.takePath(current, "robot-1") == nil)

	assert(world.requestPath(current, "robot-1", origin, target))
	complete[3](route)
	assert(world.commit(current, batch))
	assert(world.takePath(current, "robot-1") == nil)
	assert(world.requestPath(current, "robot-1", origin, target))
	assert(world.invalidatePath(current, "robot-1"))
	complete[4](route)
	assert(world.takePath(current, "robot-1") == nil)

	assert(world.requestPath(current, "robot-1", origin, target))
	assert(world.transition(current, "PAUSED_STORAGE"))
	complete[5](route)
	activate(world)
	local resumed = world.context()
	assert(world.takePath(resumed, "robot-1") == nil)
	assert(world.requestPath(resumed, "robot-1", origin, target))
	complete[6](nil)
	local missing = world.takePath(resumed, "robot-1")
	assert(missing and missing.status == "NO_PATH")
	changed, failure = world.commit(current, writeBatch(1))
	assert(changed == nil and failure == "STALE_SESSION")
end

local function spatialAndCapacity()
	local world, _, complete = fixture()
	activate(world)
	local current = world.context()
	assert(world.setPosition(current, "x", { x = 0, y = 10, z = 0 }))
	assert(world.setPosition(current, "b", target))
	assert(world.setPosition(current, "a", { x = -4, y = 0, z = 3 }))
	local nearby = world.nearby(origin, 5)
	assert(#nearby == 2 and nearby[1] == "a" and nearby[2] == "b")
	assert(world.setPosition(current, "b", { x = 800, y = 0, z = 30 }))
	assert(world.removePosition(current, "a"))
	assert(#world.nearby(origin, 5) == 0)

	for id = 1, 32 do
		assert(world.requestPath(current, tostring(id), origin, target))
	end
	assert(not world.requestPath(current, "overflow", origin, target))
	complete[1](nil)
	assert(not world.requestPath(current, "overflow", origin, target))
	assert(world.takePath(current, "1"))
	assert(world.requestPath(current, "overflow", origin, target))
end

local tests = { dayAndNight, phaseGates, clockAndDeadlines, regions, authorityAndPaths, spatialAndCapacity }
for _, test in tests do
	test()
end
print(("CORE-03 passed: %d scenario groups (CT-05/07/09 contract scope)."):format(#tests))
