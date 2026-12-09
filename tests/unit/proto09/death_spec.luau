--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Mock = require("@game/ServerScriptService/Server/bootstrap/LocalReviveMock")
local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Player = require("@game/ServerScriptService/Server/services/PlayerService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Fake = require("./FakeDataStore")

local USER, KEY = 109, "user:109"

local function fixture(enableMock: boolean, survival: boolean?)
	local wall, active, serial = 0, 0, 0
	local function now() return wall end
	local fake = Fake.new(now)
	local client = ClientState.new()
	local lastPacket: Protocol.SyncMessage? = nil
	local function make()
		client = ClientState.new()
		local session = Session.new({
			userId = USER, store = fake.port, unixMs = now, activeMs = function() return active end,
			newId = function() serial += 1; return "p09-" .. serial end,
			computePath = function() return nil end, spawn = { x = 0, y = 3, z = 0 },
			publish = function(packet) lastPacket = packet; client.receive(packet) end,
			resolveProduct = if enableMock then Mock.resolve else function() return nil end,
			mockPurchase = if enableMock then Mock.purchase else nil,
			resolveRevivePosition = function(position)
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
		oldPacket = function() return assert(lastPacket) end,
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

deathAndRevive()
delayedAndReset()
starvationAndDisabledSale()
print("PROTO-09 passed: CT-08/09/11 death, durable receipts, revive/reset races, retention, immunity and mock isolation.")
