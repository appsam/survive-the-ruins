--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Schema = require("@game/ServerScriptService/Server/security/CommandSchema")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Fake = require("./FakePorts")

local function request(name: string, seq: number, payload: unknown, nonce: string?, run: string?, v: number?)
	return { v = v or 1, sessionNonce = nonce or "nonce-1", runId = run or "run-1",
		seq = seq, command = name, payload = payload }
end

local function craft(seq: number, station: string?, nonce: string?, run: string?, v: number?)
	return request("Craft.Start", seq, { stationId = station or "station-1", recipeId = "RECIPE-BOT-01" }, nonce, run, v)
end

local function expect(result: Protocol.CommandResult, code: Protocol.Code)
	assert(result.code == code, "expected " .. code .. ", got " .. result.code)
	assert(result.ok == (code == "OK" or code == "PARTIAL"), "result success flag does not match code")
end

local function noCost(fixture: typeof(Fake.new()))
	assert(fixture.store.revision() == 0)
	assert(fixture.store.read("inventory", "material") == 5)
	assert(fixture.store.read("jobs", "station-1") == nil)
end

-- CT-09: malformed envelopes and payloads fail before reaching the planner.
local function requests()
	local fixture = Fake.new()
	local forged = { v = 1, sessionNonce = "nonce-1", runId = "run-1", seq = 1, actorUserId = 11,
		command = "Craft.Start", payload = { stationId = "station-1", recipeId = "RECIPE-BOT-01" } }
	local malformed: { unknown } = {
		false, {}, forged,
		craft(0), craft(1.5), craft(0 / 0), craft(math.huge), craft(9007199254740992),
		craft(1, string.rep("a", 129)),
		request("Craft.Start", 1, { stationId = "station-1", recipeId = "RECIPE-BOT-01", material = 0 }),
		request("Craft.Start", 1, { stationId = "station-1", recipeId = "BOT-01" }),
		request("Inventory.Move", 1, { itemId = "item-1", fromContainerId = "bag", toContainerId = "box", quantity = -1 }),
		request("Inventory.SetQuickslot", 1, { index = 1, itemId = "item-1", clear = true }),
		request("Storage.SetFilter", 1, { facilityId = "storage", allowedContentIds = { [1] = "MAT-01", [3] = "MAT-02" } }),
		request("Storage.SetFilter", 1, { facilityId = "storage", allowedContentIds = { "MAT-01", "MAT-01" } }),
		request("Robot.Place", 1, { robotItemId = "item-1", position = { 0, math.huge, 0 } }),
		request("Robot.Place", 1, { robotItemId = "item-1", position = setmetatable({}, { __len = function() error("metatable ran") end }) }),
		request("Action.Begin", 1, { intent = "ATTACK", targetId = "victim" }),
		request("Payment.RequestPass", 1, { internalProductKey = "pass", price = 1 }),
		request("Run.NewGame", 1, { deathId = "death-1", confirmed = false }),
		request("Settings.Update", 1, { key = "foo", value = {} }),
		request("Unknown.Command", 1, {}),
	}
	for _, raw in malformed do
		local result, receipt = fixture.handle(11, raw)
		expect(result, "BAD_REQUEST")
		assert(receipt == nil and result.result == nil)
	end
	expect((fixture.handle(11, craft(1, nil, nil, nil, 2))), "UNSUPPORTED_VERSION")
	expect((fixture.handle(12, craft(1))), "NOT_OWNER")
	expect((fixture.handle(11, craft(1, nil, nil, "old-run"))), "STALE_RUN")
	expect((fixture.handle(11, craft(1, nil, "old-nonce"))), "STALE_SESSION")
	assert(fixture.calls() == 0)
	noCost(fixture)
	local accepted = fixture.handle(11, craft(1))
	expect(accepted, "OK")
	assert(fixture.calls() == 1)
end

-- CT-03/09: cross-owner commit publishes once, replay carries no event, expired seq never executes.
local function replay()
	local fixture = Fake.new()
	local first, receipt = fixture.handle(11, craft(3))
	expect(first, "OK")
	assert(first.result and first.result.jobId == "job-1")
	assert(receipt and receipt.revision == 1 and #receipt.events == 1)
	assert(table.isfrozen(receipt) and table.isfrozen(receipt.events) and table.isfrozen(receipt.events[1]))
	local replayed, repeatedReceipt = fixture.handle(11, request("Craft.Start", 3,
		{ recipeId = "RECIPE-BOT-01", stationId = "station-1" }))
	assert(replayed == first and repeatedReceipt == nil)
	expect((fixture.handle(11, craft(3, "station-2"))), "CONFLICT")
	expect((fixture.handle(11, craft(2))), "STALE_REQUEST")
	local failed = fixture.handle(11, craft(4))
	expect(failed, "INSUFFICIENT_ITEMS")
	assert((fixture.handle(11, craft(4))) == failed)
	expect((fixture.handle(11, request("Sync.Request", 5, { lastKnownStateRevision = 1 }))), "OK")
	expect((fixture.handle(11, craft(3))), "STALE_REQUEST")
	assert(fixture.calls() == 2)
	assert(fixture.store.revision() == 1 and fixture.store.read("inventory", "material") == 2)
	local job = fixture.store.read("jobs", "station-1")
	assert(type(job) == "table" and table.isfrozen(job) and job.status == "RUNNING")

	fixture.setContext(Fake.context("SESSION_LOST"))
	expect((fixture.handle(11, craft(4))), "STALE_SESSION")
	fixture.setContext(Fake.context("ACTIVE", "nonce-2"))
	expect((fixture.handle(11, craft(1))), "STALE_SESSION")
	expect((fixture.handle(11, request("Sync.Request", 1, {}, "nonce-2"))), "OK")
end

-- CT-02: a single immutable record changes owner location with its ID/quantity intact.
local function inventory()
	local fixture = Fake.new()
	local original = fixture.store.read("inventory", "item-1")
	assert(type(original) == "table" and original.location == "bag" and table.isfrozen(original))
	local replacement = { location = "box", quantity = 5 }
	local receipt = fixture.store.commit(Fake.context(), {
		expectedRevision = 0,
		plans = { { owner = "Inventory", writes = {
			{ scope = "inventory", key = "item-1", expected = original, nextValue = replacement },
		} } },
	})
	assert(receipt and receipt.revision == 1)
	replacement.quantity = 99
	local stored = fixture.store.read("inventory", "item-1")
	assert(type(stored) == "table" and stored.location == "box" and stored.quantity == 5 and table.isfrozen(stored))
	assert(original.location == "bag")
	assert(fixture.store.read("inventory", "bag") == nil and fixture.store.read("inventory", "box") == nil)
end

-- CT-03: reject late conflicts and invalid data with zero partial writes.
local function atomicity()
	local fixture = Fake.new()
	local store = fixture.store
	local primary: ChangeSet.Plan = { owner = "Inventory", writes = {
		{ scope = "inventory", key = "material", expected = 5, nextValue = 2 },
	} }
	local cycle: Value.Dictionary = {}
	cycle.self = cycle
	local tests: { { plan: ChangeSet.Plan, code: Protocol.Code } } = {
		{ code = "NOT_OWNER", plan = { owner = "Building", writes = {
			{ scope = "jobs", key = "station-1", nextValue = "running" },
		} } },
		{ code = "CONFLICT", plan = { owner = "Crafting", writes = {
			{ scope = "jobs", key = "station-1", expected = "occupied", nextValue = "running" },
		} } },
		{ code = "CONFLICT", plan = primary },
		{ code = "INTERNAL_ERROR", plan = { owner = "Crafting", writes = {
			{ scope = "jobs", key = "station-1", nextValue = cycle },
		} } },
	}
	for _, test in tests do
		for _, plans in { { primary, test.plan }, { test.plan, primary } } do
			local receipt, failure = store.commit(Fake.context(), { expectedRevision = 0, plans = plans })
			assert(receipt == nil and failure == test.code)
			noCost(fixture)
		end
	end
	local receipt, failure = store.commit(Fake.context(), {
		expectedRevision = 0, plans = { primary },
		events = { { id = "duplicate", kind = "CHANGED" }, { id = "duplicate", kind = "CHANGED" } },
	})
	assert(receipt == nil and failure == "CONFLICT")
	noCost(fixture)
	local reversed = Fake.new()
	local decision = Fake.craft(Fake.context(), assert(Schema.parse(craft(1))).command, reversed.store)
	assert(decision.kind == "WRITE")
	local plans = decision.batch.plans
	plans[1], plans[2] = plans[2], plans[1]
	assert(reversed.store.commit(Fake.context(), decision.batch))
	assert(reversed.store.read("inventory", "material") == 2 and reversed.store.read("jobs", "station-1") ~= nil)
end

-- CT-08 at the in-memory contract boundary: only one candidate wins a revision.
local function durableFence()
	for _, reviveFirst in { true, false } do
		local fixture = Fake.new()
		expect((fixture.handle(11, request("Payment.RequestRevive", 1, { deathId = "death-1" }))), "INVALID_STATE")
		fixture.setContext(Fake.context("DEAD_PENDING"))
		expect((fixture.handle(11, craft(2))), "DEAD_PENDING")
		expect((fixture.handle(11, request("Payment.UseRevive", 3, { deathId = "death-1", reviveRightId = "right" }))),
			"STORAGE_UNAVAILABLE")
		expect((fixture.handle(11, request("Run.NewGame", 4, { deathId = "death-1", confirmed = true }))),
			"STORAGE_UNAVAILABLE")
		noCost(fixture)
		local retireDeath: ChangeSet.Plan = { owner = "World", writes = {
			{ scope = "runProgress", key = "death", expected = "death-1" },
		} }
		local revive: ChangeSet.Batch = { expectedRevision = 0, operationId = "revive-1", plans = {
			retireDeath, { owner = "Monetization", writes = {
				{ scope = "payment", key = "right", expected = "UNUSED", nextValue = "USED" },
			} },
		} }
		local restart: ChangeSet.Batch = { expectedRevision = 0, operationId = "restart-1", plans = {
			retireDeath, { owner = "World", writes = { { scope = "runHeader", key = "nextRun", nextValue = "run-2" } } },
		} }
		local winner = if reviveFirst then revive else restart
		local loser = if reviveFirst then restart else revive
		local receipt = fixture.store.commit(Fake.context(), winner)
		assert(receipt and receipt.operationId == winner.operationId)
		local rejected, failure = fixture.store.commit(Fake.context(), loser)
		assert(rejected == nil and failure == "CONFLICT")
		assert(fixture.store.read("runProgress", "death") == nil)
		assert(fixture.store.read("payment", "right") == (if reviveFirst then "USED" else "UNUSED"))
		assert(fixture.store.read("runHeader", "nextRun") == (if reviveFirst then nil else "run-2"))
	end
end

local function invalidPlanner()
	local failed = Fake.new(function()
		error("private error")
	end)
	local yielded = Fake.new(function()
		coroutine.yield()
		error("must never resume")
	end)
	local leaked = Fake.new(function(ctx, command, read)
		local plan = Fake.craft(ctx, command, read)
		assert(plan.kind == "WRITE")
		local unsafe = { jobId = "job-1", private = "hidden" }
		plan.result = (unsafe :: unknown) :: Protocol.PublicResult
		return plan
	end)
	for _, fixture in { failed, yielded, leaked } do
		local result, receipt = fixture.handle(11, craft(1))
		expect(result, "INTERNAL_ERROR")
		assert(result.result == nil and receipt == nil)
		noCost(fixture)
	end
	local denied = Fake.new(nil, function() return false end)
	expect((denied.handle(11, craft(1))), "RATE_LIMITED")
	assert(denied.calls() == 0)
	noCost(denied)
	local settings = Fake.new()
	expect((settings.handle(11, request("Settings.Update", 1, { key = "unconfigured", value = true }))), "BAD_REQUEST")
	noCost(settings)

	local partial = Fake.new(function(ctx, command, read)
		local plan = Fake.craft(ctx, command, read)
		assert(plan.kind == "WRITE")
		plan.partial = true
		plan.result = { acceptedQuantity = 2, remainingQuantity = 1 }
		return plan
	end)
	local reply, receipt = partial.handle(11, craft(1))
	expect(reply, "PARTIAL")
	assert(receipt and reply.result and reply.result.acceptedQuantity == 2 and reply.result.remainingQuantity == 1)
end

local function fenceAndSync()
	local fixture = Fake.new()
	fixture.setContext(Fake.context("PAUSED_STORAGE"))
	expect((fixture.handle(11, craft(1))), "STORAGE_UNAVAILABLE")
	fixture.setContext(Fake.context("ACTIVE", nil, 2))
	expect((fixture.handle(11, craft(2))), "STALE_SESSION")
	local stale, err = fixture.store.commit(Fake.context("ACTIVE", nil, 2), { expectedRevision = 0, plans = {} })
	assert(stale == nil and err == "STALE_SESSION")
	stale, err = fixture.store.commit(Fake.context("ACTIVE", nil, nil, "run-2"), { expectedRevision = 0, plans = {} })
	assert(stale == nil and err == "STALE_RUN")
	noCost(fixture)

	local rotated = Fake.new(function(ctx, command, read)
		fixture.setContext(Fake.context("ACTIVE", "nonce-2"))
		return Fake.craft(ctx, command, read)
	end)
	fixture = rotated
	expect((fixture.handle(11, craft(1))), "STALE_SESSION")
	noCost(fixture)

	local cursor: Protocol.ClientCursor = { sessionNonce = "nonce-1", runId = "run-1", stateRevision = 2 }
	local delta: Protocol.PublicDelta = { hp = 19 }
	local good: Protocol.DeltaSync = { v = 1, sessionNonce = "nonce-1", runId = "run-1", stateRevision = 3,
		kind = "DELTA", fromRevision = 2, toRevision = 3, delta = delta }
	assert(Protocol.classifySync(cursor, good) == "APPLY")
	local invalid = table.clone(good)
	invalid.fromRevision = 1
	assert(Protocol.classifySync(cursor, invalid) == "REQUEST_SNAPSHOT")
	invalid.runId = "old-run"
	assert(Protocol.classifySync(cursor, invalid) == "IGNORE")
	invalid.runId, invalid.sessionNonce = "run-1", "old-nonce"
	assert(Protocol.classifySync(cursor, invalid) == "IGNORE")
	invalid.sessionNonce, invalid.stateRevision = "nonce-1", 2
	assert(Protocol.classifySync(cursor, invalid) == "IGNORE")
	local newCursor: Protocol.ClientCursor = { sessionNonce = "nonce-1", runId = "run-1" }
	assert(Protocol.classifySync(newCursor, good) == "REQUEST_SNAPSHOT")
	local privateRun = { status = ("ACTIVE" :: "ACTIVE"), activeTimeMs = 0, day = 1,
		player = { hp = 19, hunger = 75, selectedSlot = 1, internal = "player-secret" },
		internal = "run-secret" }
	local full = Protocol.fullSync("nonce-1", "run-1", 3, privateRun)
	assert(Protocol.classifySync(newCursor, full) == "APPLY")
	assert(full.fullSnapshot.hp == 19 and table.isfrozen(full.fullSnapshot))
	local publicFields = (full.fullSnapshot :: unknown) :: { [string]: unknown }
	assert(publicFields.internal == nil and publicFields.player == nil)
end

local tests = { requests, replay, inventory, atomicity, durableFence, invalidPlanner, fenceAndSync }
for _, test in tests do
	test()
end
print(("CORE-02 passed: %d scenario groups (CT-02/03/08/09 contract scope)."):format(#tests))
