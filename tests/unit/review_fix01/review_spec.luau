--!strict

local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local PathQueue = require("@game/ServerScriptService/Server/simulation/PathQueue")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")

local origin = { x = 0, y = 0, z = 0 }
local goal = { x = 1, y = 0, z = 0 }
local route: { PathQueue.Waypoint } = { { point = goal, jump = false } }
local defaultBinding: World.Binding = {
	worldId = "world-review", runId = "run-review", worldOwnerUserId = 11,
	sessionNonce = "nonce-review", leaseId = "lease-review", leaseEpoch = 1,
}

local function fixture(binding: World.Binding?, compute: PathQueue.Compute?)
	local now = 0
	local world = World.new({
		binding = binding or defaultBinding, rules = Runtime.rules.world, expansion = Runtime.rules.expansion,
		spawn = origin, nowMs = function() return now end,
		computePath = compute or function(_, _, complete)
			complete(nil)
			return nil
		end,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local serial = 0
	local function newId()
		serial += 1
		return "review-item-" .. serial
	end
	return world, newId, function(nextMs: number)
		now = nextMs
		assert(world.step())
	end
end

local function grant(id: string): Inventory.Grant
	return { kind = "GRANT", to = "bag", contentId = id, quantity = 1 }
end

local function handSelection()
	local world, newId = fixture()
	local init = assert((Inventory.plan(world, { Inventory.openBag(11), grant("BOSS-01"), grant("BOSS-02"),
		grant("BOSS-03"), grant("BOSS-04"), grant("TOOL-01") }, newId)))
	assert(world.commit(world.context(), init))
	local refs = assert((Inventory.readContainer(world, "bag"))).orderedSlotItemRefs
	for index = 1, 5 do
		local slot = assert((Inventory.plan(world, { { kind = "QUICKSLOT", index = 1, itemId = refs[index] } }, newId)))
		assert(world.commit(world.context(), slot))
		local active = Inventory.activeHand(world)
		if index <= 2 then
			assert(active == nil, "a boss core became an active tool")
		else
			assert(active and active.itemId == refs[index], "a usable item was denied")
		end
	end
	print("R01 passed: drill and hammer are active; both cores are excluded.")
end

local function barrierAtomicity()
	local world, newId, time = fixture()
	local init = assert((Inventory.plan(world, { Inventory.openBag(11), grant("BOSS-03") }, newId)))
	assert(world.commit(world.context(), init))
	local drill = assert((Inventory.readContainer(world, "bag"))).orderedSlotItemRefs[1]
	local capture = world.context()
	local barrier = assert((world.planBarrierHit(capture, "A", 1000, 3)))
	local wear = assert((Inventory.plan(world, { { kind = "WEAR", itemId = drill, by = 1 } }, newId)))
	assert(barrier.expectedRevision == wear.expectedRevision)
	table.insert(barrier.plans, wear.plans[1])
	local blocked: ChangeSet.Plan = { owner = "Power", writes = {
		{ scope = "power", key = "robot-energy", expected = 99, nextValue = 98 },
	} }
	table.insert(barrier.plans, blocked)
	local plan = barrier.plans[1]
	assert(table.isfrozen(plan) and table.isfrozen(plan.writes) and table.isfrozen(plan.writes[1]))
	local nextValue = plan.writes[1].nextValue
	assert(type(nextValue) == "table" and table.isfrozen(nextValue))

	local forged: ChangeSet.Batch = { expectedRevision = barrier.expectedRevision, plans = { table.clone(plan) } }
	local rejected, errorCode = world.commit(capture, forged)
	assert(not rejected and errorCode == "NOT_OWNER")
	rejected, errorCode = world.commit(capture, barrier)
	assert(not rejected and errorCode == "CONFLICT")
	assert(world.revision() == barrier.expectedRevision and world.region("A").hp == 18000)
	assert(assert(Inventory.readItem(world, drill)).durability == 400 and world.read("power", "robot-energy") == nil)
	time(25000)
	assert(world.revision() == barrier.expectedRevision and world.region("A").status == "LOCKED")

	local current = world.context()
	local valid = assert((world.planBarrierHit(current, "A", 1000, 3)))
	table.insert(valid.plans, assert((Inventory.plan(world, { { kind = "WEAR", itemId = drill, by = 1 } }, newId))).plans[1])
	assert(world.commit(current, valid))
	assert(world.revision() == valid.expectedRevision + 1 and world.region("A").hp == 17000)
	assert(assert(Inventory.readItem(world, drill)).durability == 399)
	time(34999)
	assert(world.region("A").status == "WORKING")
	time(35000)
	assert(world.region("A").status == "REGEN_DELAY")
	time(40000)
	assert(world.region("A").status == "REGEN" and world.region("A").hp == 17180)

	local seed: ChangeSet.Batch = { expectedRevision = world.revision(), plans = {
		{ owner = "Power", writes = { { scope = "power", key = "robot-energy", nextValue = 10 } } },
	} }
	assert(world.commit(world.context(), seed))
	local opened = assert((world.planBarrierHit(world.context(), "B", 36000, 3)))
	local power: ChangeSet.Plan = { owner = "Power", writes = {
		{ scope = "power", key = "robot-energy", expected = 10, nextValue = 9 },
	} }
	table.insert(opened.plans, power)
	assert(world.commit(world.context(), opened))
	assert(world.region("B").status == "OPEN" and world.read("power", "robot-energy") == 9)
	time(90000)
	assert(world.region("B").hp == 0)
	print("R02 passed: damage and wear, or opening and energy, share a revision; failure leaves HP and scheduling untouched.")
end

local function worldAuthority()
	local world = fixture()
	local captured = world.context()
	local oldBarrier = assert((world.planBarrierHit(captured, "A", 20, 3)))
	local rewind = true
	local router = Router.new(world, {
		planners = { ["Inventory.Drop"] = function(context)
			local revision = world.revision()
			if rewind then
				rewind = false
				assert(world.transition(context, "PAUSED_STORAGE"))
				assert(world.transition(world.context(), "ACTIVE"))
			end
			return { kind = "WRITE", batch = { expectedRevision = revision, plans = {
				{ owner = "Player", writes = { { scope = "player", key = "review", nextValue = "accepted" } } },
			} } }
		end },
	}, 4)
	local function request(seq: number, nonce: string, runId: string, actor: number): string
		local reply = router.handle(actor, { v = 1, runId = runId, sessionNonce = nonce, seq = seq,
			command = "Inventory.Drop", payload = { itemId = "review-item", quantity = 1 } })
		return reply.code
	end
	assert(request(1, "nonce-old", "run-review", 11) == "STALE_SESSION")
	assert(request(1, "nonce-review", "run-old", 11) == "STALE_RUN")
	assert(request(1, "nonce-review", "run-review", 22) == "NOT_OWNER")
	assert(request(1, "nonce-review", "run-review", 11) == "STALE_SESSION")
	assert(world.revision() == 0 and world.read("player", "review") == nil)

	local differentLease = fixture({ worldId = "world-review", runId = "run-review", worldOwnerUserId = 11,
		sessionNonce = "nonce-review", leaseId = "lease-old", leaseEpoch = 1 })
	local earlierEpoch = fixture({ worldId = "world-review", runId = "run-review", worldOwnerUserId = 11,
		sessionNonce = "nonce-review", leaseId = "lease-review", leaseEpoch = 2 })
	local current = world.context()
	assert(world.checkAuthority(differentLease.context()) == "STALE_SESSION")
	assert(world.checkAuthority(earlierEpoch.context()) == "STALE_SESSION")
	local rejected, err = world.commit(captured, oldBarrier)
	assert(not rejected and err == "STALE_SESSION")
	rejected, err = world.commit(current, oldBarrier)
	assert(not rejected and err == "STALE_SESSION")
	assert(world.region("A").hp == 18000)
	assert(request(2, "nonce-review", "run-review", 11) == "OK")
	assert(world.revision() == 1 and world.read("player", "review") == "accepted")
	print("R03 passed: real Router/WorldService rejects stale Run, nonce, lease, epoch, and paused/resumed plans.")
end

local function pathRecovery()
	local now = 0
	local calls: { PathQueue.Complete } = {}
	local cancellations = 0
	local fault = false
	local queue = PathQueue.new(function(_, _, complete)
		if fault then
			error("adapter failure")
		end
		table.insert(calls, complete)
		return function() cancellations += 1 end
	end, 1, function() return now end, 10)
	local function current() return true end

	assert(queue.submit("target", origin, goal, current))
	now = 9
	assert(not queue.submit("other", origin, goal, current))
	now = 10
	queue.expire()
	assert(cancellations == 1 and queue.take("target") == nil)
	assert(queue.submit("target", origin, goal, current))
	calls[1](route)
	assert(queue.take("target") == nil)
	calls[2](route)
	local found = queue.take("target")
	assert(found and found.status == "FOUND" and cancellations == 1)

	fault = true
	assert(queue.submit("failure", origin, goal, current))
	local failed = queue.take("failure")
	assert(failed and failed.status == "NO_PATH")
	assert(queue.submit("unread-failure", origin, goal, current))
	assert(not queue.submit("other", origin, goal, current))
	now = 20
	assert(queue.submit("next-failure", origin, goal, current))
	assert(queue.take("unread-failure") == nil)
	queue.clear()

	local callback: { PathQueue.Complete } = {}
	local stopped = 0
	local world, _, time = fixture(nil, function(_, _, complete)
		table.insert(callback, complete)
		return function() stopped += 1 end
	end)
	for index = 1, 32 do
		assert(world.requestPath(world.context(), "path-" .. index, origin, goal))
	end
	assert(not world.requestPath(world.context(), "blocked", origin, goal))
	assert(world.transition(world.context(), "PAUSED_STORAGE"))
	assert(stopped == 32)
	assert(world.transition(world.context(), "ACTIVE"))
	assert(world.requestPath(world.context(), "path-1", origin, goal))
	callback[1](route)
	assert(world.takePath(world.context(), "path-1") == nil)
	time(5000)
	assert(stopped == 33 and world.takePath(world.context(), "path-1") == nil)
	assert(world.requestPath(world.context(), "path-1", origin, goal))
	assert(world.removePosition(world.context(), "path-1"))
	callback[34](route)
	assert(stopped == 34 and world.takePath(world.context(), "path-1") == nil)
	print("R04 passed: failure, unread failure, expiry, invalidation and pause release path slots; late results are ignored.")
end

handSelection()
barrierAtomicity()
worldAuthority()
pathRecovery()
