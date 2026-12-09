--!strict

local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")
local Fake = require("./FakeDataStore")

local USER = 11

local function fixture(planner: Router.Planner?, onCommit: ((ChangeSet.Receipt) -> ())?)
	local now, serial = 0, 0
	local expireAfter: number? = nil
	local function clock()
		if expireAfter then
			expireAfter -= 1
			if expireAfter == 0 then
				now, expireAfter = 120000, nil
			end
		end
		return now
	end
	local fake = Fake.new(clock)
	local messages: { Protocol.SyncMessage } = {}
	local function controller()
		local planners: { [string]: Router.Planner } = {}
		if planner then planners["Loot.Open"] = planner end
		return Session.new({
			userId = USER, store = fake.port, unixMs = clock, activeMs = clock,
			spawn = { x = 0, y = 3, z = 0 }, newId = function() serial += 1; return "review03-" .. serial end,
			computePath = function() return nil end, resolveProduct = function() return nil end,
			prepareCharacter = function(_, complete) complete(true, nil) end,
			publish = function(message) table.insert(messages, message) end, planners = planners, onCommit = onCommit,
		})
	end
	local function latestHandshake(): Protocol.SessionSync
		local message = messages[#messages]
		assert(message.kind == "SESSION", "expected explicit session sync")
		return message
	end
	return { controller = controller, messages = messages, latestHandshake = latestHandshake,
		time = function(ms: number) now = ms end,
		expireDuringSnapshot = function() expireAfter = 4 end }
end

local function command(sync: Protocol.FullSync, seq: number, site: string)
	return { command = "Loot.Open", v = Protocol.VERSION, seq = seq, sessionNonce = sync.sessionNonce,
		runId = sync.runId, payload = { lootSiteId = site } }
end

local function r08()
	local f = fixture()
	local server, client = f.controller(), ClientState.new()
	assert(not server.requestSnapshot(USER))
	assert(server.acquire() and not server.requestSnapshot(USER) and server.activate())
	local dropped = f.latestHandshake()
	assert(dropped.generation == 1 and client.read() == nil)
	assert(not client.receive(dropped.snapshot), "ordinary FULL cannot start a session")
	assert(not server.requestSnapshot(USER + 1) and #f.messages == 1)
	assert(server.requestSnapshot(USER))
	local recovered = f.latestHandshake()
	assert(recovered.generation == dropped.generation and client.receive(recovered))
	assert(assert(client.read()).sessionNonce == dropped.snapshot.sessionNonce)
	assert(not server.requestSnapshot(USER), "snapshot retry must be bounded")

	f.time(750)
	server.watchdog()
	assert(server.requestSnapshot(USER))
	local clockOnly = f.latestHandshake()
	assert(clockOnly.snapshot.stateRevision == recovered.snapshot.stateRevision)
	assert(clockOnly.snapshot.fullSnapshot.activeTimeMs > recovered.snapshot.fullSnapshot.activeTimeMs)
	assert(not client.receive(clockOnly) and assert(client.read()).fullSnapshot.activeTimeMs == 0)

	local first = recovered.snapshot
	local staleNonce = Protocol.fullSync("stray-nonce", first.runId, 99, {
		status = "ACTIVE", activeTimeMs = 999, day = 1, player = { hp = 100, hunger = 100, selectedSlot = 1 },
	})
	assert(not client.receive(staleNonce))
	assert(not client.receive(Protocol.sessionSync(1, staleNonce)), "same generation cannot install another nonce")

	local dead = assert((server.beginDeath("fixture")))
	local sameRun = f.latestHandshake()
	assert(sameRun.generation == 2 and first.runId == sameRun.snapshot.runId)
	assert(sameRun.snapshot.sessionNonce ~= first.sessionNonce and client.receive(sameRun))
	assert(not client.receive(recovered) and not client.receive(clockOnly.snapshot))
	assert(not client.receive(sameRun.snapshot))
	local olderRevision = Protocol.fullSync(sameRun.snapshot.sessionNonce, sameRun.snapshot.runId, 0, {
		status = "DEAD_PENDING", activeTimeMs = 750, day = 1, player = { hp = 0, hunger = 100, selectedSlot = 1 },
	})
	assert(not client.receive(olderRevision) and not client.receive(Protocol.sessionSync(2, olderRevision)))

	local death = dead.run.slices.runProgress.death
	assert(type(death) == "table" and type(death.deathId) == "string")
	assert(server.transition({ kind = "NEW_RUN", id = "reset", runId = dead.run.runId, deathId = death.deathId }))
	local newRun = f.latestHandshake()
	assert(newRun.generation == 3 and newRun.snapshot.runId ~= first.runId and client.receive(newRun))
	assert(not client.receive(sameRun) and not client.receive(sameRun.snapshot))
	assert(assert(client.read()).runId == newRun.snapshot.runId)
	assert(server.close() and not server.requestSnapshot(USER))

	local rejoin, newClient = f.controller(), ClientState.new()
	assert(rejoin.acquire() and rejoin.activate())
	-- Drop the joining packet again. The new transport has a new client state and may start at generation 1.
	assert(rejoin.requestSnapshot(USER))
	local restored = f.latestHandshake()
	assert(restored.generation == 1 and restored.snapshot.runId == newRun.snapshot.runId)
	assert(restored.snapshot.sessionNonce ~= newRun.snapshot.sessionNonce and newClient.receive(restored))
	assert(not newClient.receive(newRun.snapshot))
	assert(rejoin.close())

	local expired = f.controller()
	assert(expired.acquire() and expired.activate())
	f.time(120750)
	expired.watchdog()
	assert(assert(expired.world()).context().phase == "SESSION_LOST")
	assert(not expired.requestSnapshot(USER))

	local racing = fixture()
	local current = racing.controller()
	assert(current.acquire() and current.activate())
	racing.expireDuringSnapshot()
	assert(not current.requestSnapshot(USER) and #racing.messages == 1)
	assert(assert(current.world()).context().phase == "SESSION_LOST")
	print("[R08 PROBE] owner snapshot recovery, rate limit, rejoin, explicit session replacement and stale messages passed")
end

local function r09()
	local calls, rewards = 0, 0
	local committed: { ChangeSet.Receipt } = {}
	local planned = 0
	local planner: Router.Planner = function(_, input, read)
		assert(input.command == "Loot.Open")
		planned += 1
		local key = input.payload.lootSiteId
		if key == "reject" then return { kind = "REJECT", code = "INVALID_TARGET" } end
		return { kind = "WRITE", batch = {
			expectedRevision = read.revision(),
			operationId = key,
			plans = { { owner = "Resource", writes = { { scope = "resources", key = key,
				expected = if key == "conflict" then "different" else read.read("resources", key), nextValue = "committed",
			} } } },
			events = { { id = "event-" .. key, kind = "ProbeCommitted" } },
		} }
	end
	local f = fixture(planner, function(receipt)
		calls += 1
		table.insert(committed, receipt)
		assert(table.isfrozen(receipt) and table.isfrozen(receipt.events))
		assert(receipt.operationId and receipt.events[1].id == "event-" .. receipt.operationId)
		rewards += 1
		if receipt.operationId == "error" then error("injected consumer failure after its effect") end
		if receipt.operationId == "yield" then coroutine.yield(); error("consumer resumed") end
	end)
	local server = f.controller()
	assert(server.acquire() and server.activate())
	local first = f.latestHandshake().snapshot
	local world = assert(server.world())

	local ok, delivered = server.handle(USER, command(first, 1, "success"))
	assert(ok.ok and delivered == "DELIVERED" and calls == 1 and rewards == 1)
	assert(world.read("resources", "success") == "committed" and ok.stateRevision == committed[1].revision)
	local replay, repeated = server.handle(USER, command(first, 1, "success"))
	assert(replay.ok and replay.stateRevision == ok.stateRevision and repeated == nil and calls == 1)
	local badReplay, changed = server.handle(USER, command(first, 1, "other"))
	assert(badReplay.code == "CONFLICT" and changed == nil)
	local rejected, rejectedReceipt = server.handle(USER, command(first, 2, "reject"))
	assert(rejected.code == "INVALID_TARGET" and rejectedReceipt == nil)
	local conflict, conflictReceipt = server.handle(USER, command(first, 3, "conflict"))
	assert(conflict.code == "CONFLICT" and conflictReceipt == nil and world.read("resources", "conflict") == nil)
	assert(calls == 1 and planned == 3)
	assert(server.handle(USER + 1, command(first, 4, "wrong-actor")).code == "NOT_OWNER")

	for seq, site in { "error", "yield" } do
		local request = command(first, seq + 3, site)
		local success, failed = server.handle(USER, request)
		assert(success.ok and failed == "FAILED" and world.read("resources", site) == "committed")
		local repeatedReply, noReceipt = server.handle(USER, request)
		assert(repeatedReply.ok and repeatedReply.stateRevision == success.stateRevision and noReceipt == nil)
	end
	assert(calls == 3 and rewards == 3 and planned == 5)
	assert(server.beginDeath("fixture"))
	local stale, staleReceipt = server.handle(USER, command(first, 6, "late"))
	assert(stale.code == "STALE_SESSION" and staleReceipt == nil and calls == 3)
	assert(server.close())
	print("[R09 PROBE] new commit receipt once, duplicate/failure/conflict/stale suppression and consumer failure isolation passed")
end

r08()
r09()
