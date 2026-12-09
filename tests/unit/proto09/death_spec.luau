--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Mock = require("@game/ServerScriptService/Server/bootstrap/LocalReviveMock")
local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Durable = require("@game/ServerScriptService/Server/persistence/DurableOperations")
local Codec = require("@game/ServerScriptService/Server/persistence/Codec")
local Shared = require("@game/ReplicatedStorage/Shared/types/State")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Player = require("@game/ServerScriptService/Server/services/PlayerService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Fake = require("./FakeDataStore")

local USER, KEY = 109, "user:109"

local function fixture(enableMock: boolean, survival: boolean?, prepare: Session.PrepareCharacter?,
	resolve: ((Shared.Position) -> Shared.Position?)?)
	local wall, active, serial = 0, 0, 0
	local function now() return wall end
	local fake = Fake.new(now)
	local client = ClientState.new()
	local lastPacket: Protocol.SyncMessage? = nil
	local function make()
		client = ClientState.new()
		lastPacket = nil
		local session = Session.new({
			userId = USER, store = fake.port, unixMs = now, activeMs = function() return active end,
			newId = function() serial += 1; return "p09-" .. serial end,
			computePath = function() return nil end, spawn = { x = 0, y = 3, z = 0 },
			prepareCharacter = prepare or function(_, complete) complete(true, nil) end,
			publish = function(packet) lastPacket = packet; client.receive(packet) end,
			resolveProduct = if enableMock then Mock.resolve else function() return nil end,
			mockPurchase = if enableMock then Mock.purchase else nil,
			resolveRevivePosition = resolve or function(position)
				if position[1] == 4 then return { 8, position[2], position[3] } end
				return position
			end,
			survival = survival,
		})
		assert(session.acquire() and session.activate())
		return session
	end
	return {
		fake = fake, make = make, read = function() return assert(client.read()) end, receive = function(packet: Protocol.SyncMessage) return client.receive(packet) end,
		oldPacket = function() return assert(lastPacket) end, packet = function() return lastPacket end,
		row = function() return assert((Schema.decode(fake.raw(KEY), USER))) end,
		time = function(w: number, a: number) wall, active = w, a end,
	}
end

local function command(sync: Protocol.FullSync, seq: number, name: string, payload: Value.Dictionary)
	return { runId = sync.runId, sessionNonce = sync.sessionNonce, seq = seq, v = Protocol.VERSION, command = name, payload = payload }
end

local function deathAndRevive()
	local f = fixture(true)
	local server = f.make()
	local world = assert(server.world())
	local start = f.read()
	local persistent: { ChangeSet.Scope } = { "facilities", "resources", "jobs", "robots", "enemies", "spawns", "power" }
	local plans: { ChangeSet.Plan } = {}
	for _, scope in persistent do
		table.insert(plans, { owner = ChangeSet.owners[scope], writes = { { scope = scope, key = "retained", nextValue = 42 } } })
	end
	assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = plans }))
	server.trackPosition({ 4, 3, 0 })
	f.fake.controls.failWrites = 1
	assert(server.damage("LETHAL", 200) == nil)
	assert(world.context().phase == "SAVING_TRANSITION" and f.row().run.status == "ACTIVE")
	assert(f.read().fullSnapshot.death == nil and f.read().sessionNonce == start.sessionNonce)
	assert(server.handle(USER, command(start, 1, "Run.NewGame", { deathId = "fabricated", confirmed = true })).code == "NOT_READY")
	f.time(2000, 120000)
	assert(server.save())
	local dead = f.read()
	local offer = assert(dead.fullSnapshot.death)
	assert(dead.fullSnapshot.hp == 0 and dead.fullSnapshot.activeTimeMs == 0 and offer.tier == 69 and #offer.rights == 0)
	assert(dead.sessionNonce ~= start.sessionNonce and dead.runId == start.runId)
	assert(server.handle(USER, command(start, 2, "Sync.Request", {})).code == "STALE_SESSION")
	assert(server.handle(USER + 1, command(dead, 1, "Payment.RequestRevive", { deathId = offer.id })).code == "NOT_OWNER")
	local receipt = assert(Mock.purchase(USER, offer.id, offer.tier))
	local oldDeath = f.oldPacket()
	f.fake.controls.loseResponses = 1
	f.fake.controls.failReads = 1
	local request = command(dead, 1, "Payment.RequestRevive", { deathId = offer.id })
	assert(server.handle(USER, request).code == "PAYMENT_PENDING")
	assert(#assert(f.read().fullSnapshot.death).rights == 0)
	assert(f.row().payment.receipts[receipt.PurchaseId] ~= nil)
	f.time(4000, 120000)
	assert(server.save())
	local right = assert(f.read().fullSnapshot.death).rights[1]
	assert(right and right.tier == 69 and not string.find(right.id, receipt.PurchaseId, 1, true))
	assert(not f.receive(oldDeath))
	assert(f.read().stateRevision == dead.stateRevision)
	for _ = 1, 2 do assert(server.receive(receipt) == "PurchaseGranted") end
	local rights = f.row().payment.rights
	local count = 0
	for _ in rights do count += 1 end
	assert(count == 1 and f.row().run.status == "DEAD_PENDING")

	local use = command(dead, 2, "Payment.UseRevive", { deathId = offer.id, reviveRightId = right.id })
	local reset = command(dead, 3, "Run.NewGame", { deathId = offer.id, confirmed = true })
	f.fake.controls.pauseAfterUpdate = true
	local pending = coroutine.create(function() assert(server.handle(USER, use).ok) end)
	assert(coroutine.resume(pending))
	assert(coroutine.status(pending) == "suspended")
	assert(f.read().fullSnapshot.runStatus == "DEAD_PENDING")
	assert(not server.handle(USER, reset).ok)
	assert(coroutine.resume(pending) and coroutine.status(pending) == "dead")
	local revived = f.read()
	assert(revived.runId == dead.runId and revived.sessionNonce ~= dead.sessionNonce)
	assert(revived.fullSnapshot.hp == 100 and revived.fullSnapshot.hunger == 100 and revived.fullSnapshot.death == nil)
	assert(f.row().meta.deaths[offer.id].outcome == "REVIVED")
	assert(f.row().payment.rights["right:" .. receipt.PurchaseId].status == "USED")
	assert(server.handle(USER, use).code == "STALE_SESSION" and server.handle(USER, reset).code == "STALE_SESSION")
	local live = assert(server.world())
	local revivedState = assert(Player.read(live))
	assert(revivedState.position[1] == 8 and revivedState.reviveImmunityUntilActiveMs == 5000)
	for _, scope in persistent do assert(live.read(scope, "retained") == 42) end
	assert(server.damage("IMMUNITY", 200) == "BLOCKED")
	f.time(4500, 122000)
	server.watchdog()
	assert(server.close())
	local newSession = f.make()
	local rejoined = assert(newSession.world())
	assert(rejoined.time().activeTimeMs == 2000 and assert(Player.read(rejoined)).reviveImmunityUntilActiveMs == 5000)
	f.time(5000, 124999)
	newSession.watchdog()
	assert(newSession.damage("IMMUNITY", 200) == "BLOCKED")
	f.time(5001, 125000)
	newSession.watchdog()
	assert(newSession.damage("AFTER_IMMUNITY", 200) == nil)
	assert(assert(f.read().fullSnapshot.death).tier == 99)
	assert(#assert(f.read().fullSnapshot.death).rights == 0)
	assert(newSession.close())
end

local function delayedAndReset()
	local f = fixture(true)
	local server = f.make()
	f.time(1, Data.rules.world.dayDurationMs * 6)
	server.watchdog()
	assert(server.damage("LATE_RECEIPT_TEST", 200) == nil)
	local dead = f.read()
	local offer = assert(dead.fullSnapshot.death)
	assert(offer.tier == 89)
	local low = { PlayerId = USER, PurchaseId = "lower", ProductId = 69 }
	assert(server.receive(low) == "PurchaseGranted")
	assert(#assert(f.read().fullSnapshot.death).rights == 0)
	assert(server.handle(USER, command(dead, 1, "Payment.UseRevive", { deathId = offer.id, reviveRightId = "right:lower" })).code == "ENTITLEMENT_REQUIRED")
	assert(server.handle(USER, command(dead, 2, "Run.NewGame", { deathId = offer.id })).code == "BAD_REQUEST")

	local receipt = assert(Mock.purchase(USER, offer.id, 329))
	f.fake.controls.pauseBeforeUpdate = true
	local reset = coroutine.create(function()
		assert(server.handle(USER, command(dead, 3, "Run.NewGame", { deathId = offer.id, confirmed = true })).ok)
	end)
	assert(coroutine.resume(reset))
	assert(coroutine.status(reset) == "suspended" and server.receive(receipt) == "NotProcessedYet")
	assert(coroutine.resume(reset) and coroutine.status(reset) == "dead")
	local fresh = f.read()
	assert(fresh.runId ~= dead.runId and fresh.fullSnapshot.activeTimeMs == 0 and fresh.fullSnapshot.day == 1)
	assert(server.receive(receipt) == "PurchaseGranted" and f.read().runId == fresh.runId)
	local row = f.row()
	assert(row.meta.deaths[offer.id].outcome == "NEW_RUN")
	assert(row.payment.rights["right:lower"].status == "UNUSED")
	assert(row.payment.rights["right:" .. receipt.PurchaseId].tier == 329)
	assert(row.payment.rights["right:" .. receipt.PurchaseId].status == "UNUSED")
	assert(server.handle(USER, command(dead, 4, "Sync.Request", {})).code == "STALE_RUN")
	local _, _, occupied = Inventory.readContainer(assert(server.world()), "bag")
	assert(occupied == 0)
end

local function starvationAndDisabledSale()
	local f = fixture(false, true)
	local server = f.make()
	local hunger = Data.rules.hunger
	local lethal = math.ceil(hunger.max / hunger.decayPerTick) * hunger.tickMs
		+ math.ceil(Data.rules.world.initialHP / hunger.starvationDamage) * hunger.starvationTickMs
	f.time(1, lethal)
	server.watchdog()
	local dead = f.read()
	local offer = assert(dead.fullSnapshot.death)
	local progress = f.row().run.slices.runProgress.death
	assert(type(progress) == "table" and progress.cause == "STARVATION" and dead.fullSnapshot.hunger == 0)
	assert(not offer.mockPurchase)
	assert(server.handle(USER, command(dead, 1, "Payment.RequestRevive", { deathId = offer.id })).code == "PRICE_UNAVAILABLE")
	assert(server.receive({ PlayerId = USER, ProductId = offer.tier, PurchaseId = "unmapped" }) == "NotProcessedYet")
	for _, product in Data.products.developerProducts do assert(product.enabled == false) end
end

type Attempt = { request: Session.CharacterPreparation, complete: Session.CompleteCharacter }

local function readinessBarrier()
	local attempts: { Attempt } = {}
	local f = fixture(true, true, function(request, complete)
		local attempt: Attempt = { request = request, complete = complete }
		table.insert(attempts, attempt)
	end)
	local server = f.make()
	local world = assert(server.world())
	local initial = attempts[1]
	assert(initial.request.isCurrent() and initial.request.hp == 100 and initial.request.position[2] == 3)
	f.time(6200, 6200)
	server.watchdog()
	assert(world.context().phase == "LOADING" and world.time().activeTimeMs == 0 and f.packet() == nil)
	assert(not server.requestSnapshot(USER) and server.damage("PREPARING", 20) == "NOT_READY")
	initial.complete(false)
	initial.complete(true)
	server.watchdog()
	assert(#attempts == 1 and f.packet() == nil)
	f.time(7200, 7200)
	server.watchdog()
	local retry = attempts[2]
	assert(retry.request.isCurrent() and not initial.request.isCurrent())
	retry.complete(true)
	server.watchdog()
	assert(f.read().sessionNonce == retry.request.context.sessionNonce and world.context().phase == "ACTIVE")

	assert(server.damage("LETHAL", 200) == nil)
	local dead = f.read()
	local offer = assert(dead.fullSnapshot.death)
	local receipt = assert(Mock.purchase(USER, offer.id, offer.tier))
	assert(server.receive(receipt) == "PurchaseGranted")
	local right = assert(f.read().fullSnapshot.death).rights[1]
	local use = command(dead, 1, "Payment.UseRevive", { deathId = offer.id, reviveRightId = assert(right).id })
	local reset = command(dead, 2, "Run.NewGame", { deathId = offer.id, confirmed = true })
	assert(server.handle(USER, use).ok)
	local revived = assert(server.world())
	local reviveAttempt = attempts[3]
	assert(revived.context().phase == "LOADING" and reviveAttempt.request.isCurrent())
	assert(reviveAttempt.request.hp == 100 and f.read().sessionNonce == dead.sessionNonce)
	assert(f.row().payment.rights["right:" .. receipt.PurchaseId].status == "USED")
	assert(server.handle(USER, use).code == "NOT_READY" and not server.handle(USER, reset).ok)
	local survival = revived.read("player", "survival")
	f.time(14400, 14400)
	server.watchdog()
	assert(revived.time().activeTimeMs == 0 and assert(Player.read(revived)).reviveImmunityUntilActiveMs == 5000)
	assert(revived.read("player", "survival") == survival and not server.requestSnapshot(USER))
	reviveAttempt.complete(false)
	assert(f.row().run.status == "ACTIVE" and f.read().sessionNonce == dead.sessionNonce)
	f.time(15400, 15400)
	server.watchdog()
	reviveAttempt.complete(true)
	assert(revived.context().phase == "LOADING")
	attempts[4].complete(true)
	server.watchdog()
	assert(revived.context().phase == "ACTIVE" and f.read().fullSnapshot.activeTimeMs == 0)
	assert(server.damage("IMMUNITY_START", 200) == "BLOCKED")
	f.time(20399, 20399)
	server.watchdog()
	assert(server.damage("IMMUNITY_LAST", 200) == "BLOCKED")
	f.time(20400, 20400)
	server.watchdog()
	assert(server.damage("IMMUNITY_EXPIRED", 200) == nil)
	local secondDeath = f.read()
	local newGame = command(secondDeath, 1, "Run.NewGame", { deathId = assert(secondDeath.fullSnapshot.death).id, confirmed = true })
	assert(server.handle(USER, newGame).ok)
	local resetWorld = assert(server.world())
	assert(resetWorld.context().runId ~= secondDeath.runId and resetWorld.context().phase == "LOADING")
	assert(f.read().runId == secondDeath.runId and attempts[5].request.isCurrent())
	assert(server.close())
	attempts[5].complete(true)
	assert(not attempts[5].request.isCurrent() and not server.requestSnapshot(USER))

	local reconnect = f.make()
	local restored = assert(reconnect.world())
	assert(restored.context().phase == "LOADING" and #attempts == 6)
	f.time(27700, 27700)
	reconnect.watchdog()
	assert(restored.time().activeTimeMs == 0 and f.packet() == nil)
	attempts[5].complete(true)
	reconnect.watchdog()
	assert(restored.context().phase == "LOADING")
	attempts[6].complete(true)
	reconnect.watchdog()
	assert(f.read().runId == resetWorld.context().runId and f.read().fullSnapshot.activeTimeMs == 0)
	assert(reconnect.close())
end

local function leaseDuringPreparation()
	local attempts: { Attempt } = {}
	local f = fixture(false, false, function(request, complete)
		local attempt: Attempt = { request = request, complete = complete }
		table.insert(attempts, attempt)
	end)
	local old = f.make()
	local world = assert(old.world())
	f.time(Data.rules.save.leaseMs, Data.rules.save.leaseMs)
	old.watchdog()
	assert(world.context().phase == "SESSION_LOST" and not attempts[1].request.isCurrent())
	local next = f.make()
	attempts[1].complete(true)
	old.watchdog()
	next.watchdog()
	assert(f.packet() == nil and assert(next.world()).context().phase == "LOADING")
	assert(attempts[2].request.context.leaseEpoch > attempts[1].request.context.leaseEpoch)
	attempts[2].complete(true)
	next.watchdog()
	assert(f.read().sessionNonce == attempts[2].request.context.sessionNonce)
	assert(next.close())
end

local function durableRevivePosition()
	local calls, valid, finalX = 0, false, 12
	local f = fixture(true, false, nil, function(_)
		calls += 1
		return if valid then { finalX, 3, 0 } else nil
	end)
	local server = f.make()
	assert(server.damage("LETHAL", 200) == nil)
	local dead = f.read()
	local offer = assert(dead.fullSnapshot.death)
	local receipt = assert(Mock.purchase(USER, offer.id, offer.tier))
	assert(server.receive(receipt) == "PurchaseGranted")
	local right = "right:" .. receipt.PurchaseId
	type Revive = { kind: "REVIVE", id: string, runId: string, deathId: string, rightId: string, position: Shared.Position? }
	local identity: Revive = { kind = "REVIVE", id = "location-op", runId = dead.runId, deathId = offer.id, rightId = right }
	local function at(x: number): Revive
		local request = table.clone(identity)
		request.position = { x, 3, 0 }
		return request
	end
	local _, denied = server.transition(identity)
	assert(denied == "INVALID_OPERATION" and calls == 1)
	local _, invalid = Durable.plan(f.row(), at(math.huge))
	assert(invalid == "INVALID_OPERATION" and f.row().payment.rights[right].status == "UNUSED")
	valid = true
	f.fake.controls.loseResponses = 1
	f.fake.controls.failReads = 1
	local missing = server.transition(at(12))
	assert(not missing and calls == 2)
	local committed = f.row()
	assert(assert(committed.meta.operations[identity.id].position)[1] == 12)
	assert(committed.payment.rights[right].status == "USED")
	finalX = 24
	local _, conflicting = server.transition(at(24))
	assert(conflicting == "CONFLICT" and calls == 2)
	f.time(5000, 5000)
	assert(server.transition(identity) and calls == 2)
	assert(assert(Player.read(assert(server.world()))).position[1] == 12)
	assert(server.close())

	local rejoin = f.make()
	local writes = f.fake.controls.writes
	assert(rejoin.transition(at(12)) and rejoin.transition(identity) and calls == 2)
	local _, replayConflict = rejoin.transition(at(24))
	local _, directConflict = Durable.plan(f.row(), at(24))
	assert(replayConflict == "CONFLICT" and directConflict == "CONFLICT" and f.fake.controls.writes == writes)
	assert(assert(Player.read(assert(rejoin.world()))).position[1] == 12 and rejoin.close())

	-- A saved record from the old format contains no position identity.
	local legacy = table.clone(f.row())
	legacy.meta = table.clone(legacy.meta)
	legacy.meta.operations = table.clone(legacy.meta.operations)
	local stamp = table.clone(legacy.meta.operations[identity.id])
	stamp.position = nil
	legacy.meta.operations[identity.id] = stamp
	f.fake.seed(KEY, assert(Codec.pack(legacy)))
	local older = f.make()
	assert(older.transition(identity) and calls == 2)
	local _, legacyConflict = older.transition(at(12))
	assert(legacyConflict == "CONFLICT" and assert(Player.read(assert(older.world()))).position[1] == 12)
	assert(older.close())
end

deathAndRevive()
delayedAndReset()
starvationAndDisabledSale()
readinessBarrier()
leaseDuringPreparation()
durableRevivePosition()
print("R18/R19 passed: delayed, failed and stale preparation, exact immunity, pinned revive position, replay conflict and legacy history.")
print("PROTO-09 passed: CT-08/09/11 death, durable receipts, revive/reset races, retention, immunity and mock isolation.")
