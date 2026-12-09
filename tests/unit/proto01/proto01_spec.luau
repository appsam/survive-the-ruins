--!strict

local Player = require("@game/ServerScriptService/Server/services/PlayerService")
local Combat = require("@game/ServerScriptService/Server/services/CombatService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local SaveService = require("@game/ServerScriptService/Server/services/SaveService")
local WorldSession = require("@game/ServerScriptService/Server/persistence/WorldSession")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local State = require("@game/ServerScriptService/Server/state/ServerState")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Fake = require("./FakeDataStore")

local USER = 11
local function fixture()
	local now, serial, lease, nonce, seq = 0, 0, 0, 0, 0
	local targets: { Combat.Target } = {}
	local wall: number? = nil
	local damageMode = "NORMAL"
	local function clock() return now end
	local function newId()
		serial += 1
		return "id:" .. serial
	end
	local store = Fake.new(clock)
	local function connect()
		lease += 1
		local writer = SaveService.new({ userId = USER, leaseId = "lease:" .. lease, nowMs = clock, store = store.port })
		assert(writer.open(function()
			assert(lease == 1, "reconnecting must restore the save")
			return World.captureNewRun({
				binding = { worldId = "world", runId = "run", worldOwnerUserId = USER,
					sessionNonce = "seed", leaseId = "seed", leaseEpoch = 1 },
				rules = Runtime.rules.world, expansion = Runtime.rules.expansion,
				spawn = { x = 0, y = 0, z = 0 }, nowMs = clock, computePath = function() return nil end,
			})
		end))
		return WorldSession.attach({
			writer = writer, rules = Runtime.rules.world, expansion = Runtime.rules.expansion,
			spawn = { x = 0, y = 0, z = 0 }, activeClockMs = clock, computePath = function() return nil end,
			newDeathId = newId, newRunId = newId, newNonce = function() nonce += 1; return "nonce:" .. nonce end,
		})
	end
	local session = connect()
	local world = session.world()
	local ports: Combat.Ports = {
		enemy = {
			candidates = function() return targets end,
			planDamage = function(read, hits)
				if damageMode == "REJECT" then return nil, "INVALID_TARGET" end
				local writes: { ChangeSet.Write } = {}
				for _, hit in hits do
					local hp = read.read("enemies", hit.targetId)
					if type(hp) ~= "number" or hp <= 0 then return nil, "INVALID_TARGET" end
					local write: ChangeSet.Write = {
						scope = "enemies", key = hit.targetId, expected = if damageMode == "CONFLICT" then hp + 1 else hp,
						nextValue = math.max(0, hp - hit.damage),
					}
					table.insert(writes, write)
				end
				return { expectedRevision = read.revision(), plans = { { owner = "Enemy", writes = writes } } }, nil
			end,
		},
		obstruction = function() return wall end,
		resource = function(_context, read, interaction)
			if interaction.targetId ~= "mock-node" then return nil, "INVALID_TARGET", nil end
			local owner: ChangeSet.Plan = { owner = "Resource", writes = {
				{ scope = "resources", key = "mock-node", expected = read.read("resources", "mock-node"), nextValue = 1 },
			} }
			return { expectedRevision = read.revision(), plans = { owner } }, nil, nil
		end,
		building = function(context, read, interaction)
			if interaction.intent ~= "EXPLORE" or interaction.targetId ~= "A" or not interaction.itemId then
				return nil, "INVALID_TARGET", nil
			end
			local drill = assert(Inventory.readItem(read, interaction.itemId))
			if drill.contentId ~= "BOSS-03" then return nil, "INVALID_TARGET", nil end
			local barrier, failure = world.planBarrierHit(context, "A", 20, 3)
			if not barrier then return nil, failure, nil end
			local cost, err = Inventory.plan(read, { { kind = "WEAR", itemId = drill.itemId, by = 1 } }, newId)
			if not cost then return nil, err, nil end
			table.move(cost.plans, 1, #cost.plans, #barrier.plans + 1, barrier.plans)
			return barrier, nil, nil
		end,
	}
	local router = Router.new(world, { planners = Combat.planners(ports) }, 16)
	local function send(name: string, payload: Value.Dictionary, replay: number?)
		if not replay then seq += 1 end
		local context = world.context()
		return router.handle(USER, { v = 1, sessionNonce = context.sessionNonce, runId = context.runId, seq = replay or seq,
			command = name, payload = payload })
	end
	local function commit(batch: ChangeSet.Batch?): ChangeSet.Receipt?
		if not batch then return nil end
		local receipt, failure = world.commit(world.context(), batch)
		assert(receipt, tostring(failure))
		return receipt
	end
	local function inventory(operations: { Inventory.Operation })
		local batch, failure = Inventory.plan(world, operations, newId)
		assert(not failure, tostring(failure))
		return commit(batch)
	end
	if not Inventory.readContainer(world, Player.bagId) then inventory({ Inventory.openBag(USER) }) end
	local function item(id: string): Inventory.Item return assert(Inventory.readItem(world, id), id) end
	local function grant(contentId: string, quantity: number?): string
		local operation: Inventory.Grant = { kind = "GRANT", to = Player.bagId, contentId = contentId, quantity = quantity or 1 }
		inventory({ operation })
		local bag = assert((Inventory.readContainer(world, Player.bagId)))
		for _, id in bag.orderedSlotItemRefs do
			if item(id).contentId == contentId then return id end
		end
		error("fixture grant missing")
	end
	local function hold(id: string?, slot: number?)
		inventory({ { kind = "QUICKSLOT", index = slot or 1, itemId = id } })
	end
	local function enemy(id: string, x: number, y: number, z: number)
		local plan: ChangeSet.Plan = { owner = "Enemy", writes = {
			{ scope = "enemies", key = id, expected = world.read("enemies", id), nextValue = 100 },
		} }
		commit({ expectedRevision = world.revision(), plans = { plan } })
		table.insert(targets, { id = id, center = { x, y, z }, radiusStuds = 0.25 })
	end
	local function setPlayer(change: (State.PlayerState) -> ())
		local player = table.clone(assert(Player.read(world)))
		change(player)
		local plan: ChangeSet.Plan = { owner = "Player", writes = { { scope = "player", key = "state",
			expected = world.read("player", "state"), nextValue = (player :: unknown) :: Value.Data } } }
		commit({ expectedRevision = world.revision(), plans = { plan } })
	end
	local function advance(ms: number)
		now += ms
		assert(world.step())
	end
	local function tick(): ChangeSet.Receipt?
		local current = world.context()
		local batch, failure = Combat.planStep(ports, world, current)
		assert(not failure, tostring(failure))
		if not batch then return nil end
		local receipt, err = world.commit(current, batch)
		return assert(receipt, tostring(err))
	end
	local function attack(id: string?): Value.Dictionary return { intent = "ATTACK", targetId = id } end
	local function hit(amount: number): Player.Damage
		return { id = newId(), amount = amount, cause = "ENEMY_HIT", revision = world.revision() }
	end
	local function damage(amount: number)
		local result, failure = Player.planDamage(world, world.context(), hit(amount))
		assert(result and result.kind == "CHANGE", tostring(failure))
		assert(commit(result.batch))
	end
	return {
		world = world, session = session, store = store, ports = ports, connect = connect,
		inventory = inventory, item = item, grant = grant, hold = hold, enemy = enemy, targets = targets,
		wall = function(distance: number?) wall = distance end, damageMode = function(mode: string) damageMode = mode end,
		advance = advance, delay = function(ms: number) now += ms end, setPlayer = setPlayer, tick = tick,
		send = send, attack = attack, hit = hit, damage = damage, commit = commit, newId = newId,
		player = function() return assert(Player.read(world)) end,
		speed = function() return Combat.movementSpeed(world, world.context()) end,
	}
end

local function token(reply: Protocol.CommandResult): string
	assert(reply.code == "OK", reply.code)
	return assert(assert(reply.result).actionToken)
end

local function meleeAndReplay()
	local f = fixture()
	assert(next(assert((Inventory.readContainer(f.world, Player.bagId))).orderedSlotItemRefs) == nil)
	assert(f.player().hp == 100 and f.player().hunger == 100 and f.speed() == 16)
	f.enemy("front", 0, 0, -3)
	f.enemy("behind", 0, 0, 2)
	f.enemy("side", 2, 0, 0)
	f.enemy("far", 0, 0, -4)
	assert(f.send("Action.Begin", f.attack()).code == "INVALID_TARGET") -- No free starting weapon.
	local stick = f.grant("MELEE-01")
	f.hold(stick)
	f.wall(1)
	assert(f.send("Action.Begin", f.attack()).code == "INVALID_TARGET")
	f.wall(nil)
	local front = assert(table.remove(f.targets, 1))
	assert(f.send("Action.Begin", f.attack()).code == "INVALID_TARGET")
	assert(f.send("Action.Begin", f.attack("behind")).code == "BAD_REQUEST")
	assert(f.send("Action.Begin", { intent = "ATTACK", itemId = "wrong-item" }).code == "INVALID_TARGET")
	table.insert(f.targets, front)
	assert(f.item(stick).durability == 40)
	local reply, receipt = f.send("Action.Begin", f.attack())
	local action = token(reply)
	assert(receipt and #receipt.events == 1)
	assert(f.world.read("enemies", "front") == 92 and f.item(stick).durability == 39)
	local replay, second = f.send("Action.Begin", f.attack(), 6)
	assert(replay.code == "OK" and not second and f.world.read("enemies", "front") == 92)
	assert(f.send("Action.Begin", { intent = "ATTACK", itemId = stick }, 6).code == "CONFLICT")
	assert(f.send("Action.Begin", { intent = "HARVEST", targetId = "mock-node" }).code == "INVALID_STATE")
	assert(f.send("Action.End", { actionToken = action }).code == "OK")
	local pipe = f.grant("MELEE-02")
	f.hold(pipe)
	assert(f.send("Action.Begin", f.attack()).code == "COOLDOWN") -- A swap cannot reset the attack clock.
	f.advance(799)
	assert(f.send("Action.Begin", f.attack()).code == "COOLDOWN")
	f.advance(1)
	f.setPlayer(function(player) player.facing = math.pi / 2 end)
	local aimed = token(f.send("Action.Begin", f.attack()))
	assert(f.world.read("enemies", "side") == 86 and f.item(pipe).durability == 99)
	f.advance(899)
	assert(f.tick() == nil)
	assert(f.send("Action.KeepAlive", { actionToken = aimed }).code == "OK")
	f.advance(1)
	assert(f.tick() and f.world.read("enemies", "side") == 72)
	f.advance(1499)
	f.tick() -- Exactly at the keepalive deadline, no additional hit is valid.
	assert(f.world.read("enemies", "side") == 72)
	assert(f.send("Action.KeepAlive", { actionToken = aimed }).code == "INVALID_TARGET")
end

local function areaAndAtomicConflict()
	local f = fixture()
	local hammer = f.grant("MELEE-09")
	f.hold(hammer)
	f.enemy("a", 0, 0, -1)
	f.enemy("b", 0, 0, -2)
	f.enemy("c", 0, 0, -3)
	f.enemy("d", 0, 0, -4)
	table.insert(f.targets, f.targets[1])
	f.damageMode("CONFLICT")
	local revision = f.world.revision()
	assert(f.send("Action.Begin", f.attack()).code == "CONFLICT")
	assert(f.world.revision() == revision and f.world.read("enemies", "a") == 100 and f.item(hammer).durability == 200)
	f.damageMode("NORMAL")
	token(f.send("Action.Begin", f.attack()))
	for _, id in { "a", "b", "c" } do assert(f.world.read("enemies", id) == 55) end
	assert(f.world.read("enemies", "d") == 100 and f.item(hammer).durability == 199)
end

local function rangedCostsAndInterrupts()
	local f = fixture()
	local gun, bullets = f.grant("RANGED-03"), f.grant("AMMO-03", 3)
	f.hold(gun)
	f.enemy("front", 0, 0, -10)
	assert(f.item(gun).loadedAmmo == 0)
	assert(f.send("Combat.Reload", { weaponItemId = gun }).code == "OK" and f.speed() == 0)
	f.advance(1599)
	f.tick()
	assert(f.item(bullets).quantity == 3 and f.item(gun).loadedAmmo == 0)
	f.damage(10)
	assert(f.speed() == 16)
	f.advance(1)
	f.tick()
	assert(f.item(bullets).quantity == 3 and f.item(gun).loadedAmmo == 0)
	local reload = token(f.send("Action.Begin", f.attack())) -- Empty magazine starts automatic reload.
	assert(f.send("Action.End", { actionToken = reload }).code == "OK")
	f.advance(1600)
	f.tick()
	assert(f.item(gun).loadedAmmo == 3 and Inventory.readItem(f.world, bullets) == nil)
	assert(f.send("Action.Begin", f.attack("front")).code == "BAD_REQUEST")
	f.damageMode("REJECT")
	assert(f.send("Action.Begin", f.attack()).code == "INVALID_TARGET")
	f.damageMode("CONFLICT")
	assert(f.send("Action.Begin", f.attack()).code == "CONFLICT")
	assert(f.item(gun).loadedAmmo == 3 and f.item(gun).durability == 140 and f.world.read("enemies", "front") == 100)
	f.damageMode("NORMAL")
	local valid = token(f.send("Action.Begin", f.attack()))
	assert(f.item(gun).loadedAmmo == 2 and f.item(gun).durability == 139 and f.world.read("enemies", "front") == 78)
	assert(f.send("Action.End", { actionToken = valid }).code == "OK")
	f.advance(600)
	f.wall(5)
	local miss = token(f.send("Action.Begin", f.attack())) -- A fired round may hit the wall.
	assert(f.send("Action.End", { actionToken = miss }).code == "OK")
	assert(f.item(gun).loadedAmmo == 1 and f.item(gun).durability == 138 and f.world.read("enemies", "front") == 78)
	local extras = f.grant("AMMO-03", 4)
	f.advance(600)
	token(f.send("Action.Begin", f.attack()))
	assert(f.item(gun).loadedAmmo == 0 and f.speed() == 0) -- Last shot triggers an independent reload.
	assert(f.item(extras).quantity == 4)
	f.hold(f.grant("MELEE-01"))
	f.advance(1600)
	f.tick()
	assert(f.item(extras).quantity == 4 and f.item(gun).loadedAmmo == 0)
end

local function consumptionAndArmor()
	local f = fixture()
	local armor, shoes, medical = f.grant("ARMOR-07"), f.grant("SHOE-02"), f.grant("MED-02", 2)
	f.inventory({ { kind = ("EQUIP" :: "EQUIP"), slot = "ARMOR", itemId = armor }, { kind = ("EQUIP" :: "EQUIP"), slot = "SHOE", itemId = shoes } })
	assert(math.abs(f.speed() - 16.8) < 0.001)
	assert(f.send("Action.Begin", { intent = "USE", itemId = medical }).code == "INVALID_STATE")
	local hit = f.hit(25)
	local plan = assert((Player.planDamage(f.world, f.world.context(), hit)))
	assert(plan.kind == "CHANGE")
	local context = f.world.context()
	assert(f.world.commit(context, plan.batch))
	assert(not f.world.commit(context, plan.batch))
	local duplicate, conflict = Player.planDamage(f.world, context, hit)
	assert(not duplicate and conflict == "CONFLICT")
	assert(f.player().hp == 85 and f.item(armor).durability == 299)
	local action = token(f.send("Action.Begin", { intent = "USE", itemId = medical }))
	f.advance(1000)
	assert(f.send("Action.KeepAlive", { actionToken = action }).code == "OK")
	f.damage(5)
	f.advance(1000)
	f.tick()
	assert(f.player().hp == 82 and f.item(medical).quantity == 2)
	action = token(f.send("Action.Begin", { intent = "USE", itemId = medical }))
	assert(f.send("Action.End", { actionToken = action }).code == "OK")
	f.advance(2000)
	f.tick()
	assert(f.player().hp == 82 and f.item(medical).quantity == 2)
	action = token(f.send("Action.Begin", { intent = "USE", itemId = medical }))
	f.advance(1000)
	assert(f.send("Action.KeepAlive", { actionToken = action }).code == "OK")
	f.advance(1000)
	assert(f.tick())
	assert(f.player().hp == 100 and f.item(medical).quantity == 1 and f.tick() == nil)
end

local function hungerTimeAndRestore()
	local f = fixture()
	local function survival()
		local result, err = Player.planSurvival(f.world, f.world.context())
		assert(not err)
		if result then assert(result.kind == "CHANGE"); f.commit(result.batch) end
	end
	f.advance(5999)
	survival()
	assert(f.player().hunger == 100)
	f.advance(1)
	survival()
	assert(f.player().hunger == 99)
	-- Advance the active clock while regularly renewing the real session's fake-store lease.
	for _ = 1, 19 do
		f.advance(30000)
		assert(f.session.tick())
	end
	f.advance(24000)
	survival()
	assert(f.player().hunger == 0 and f.player().hp == 100 and f.speed() == 12.8)
	f.advance(4999)
	survival()
	assert(f.player().hp == 100)
	f.advance(1)
	survival()
	assert(f.player().hp == 99)
	local savedAt = f.world.context().activeTimeMs
	assert(f.session.close())
	f.delay(300000)
	local restored = f.connect().world()
	assert(restored.context().activeTimeMs == savedAt and assert(Player.read(restored)).hp == 99)
	assert(Player.planSurvival(restored, restored.context()) == nil)
	f.delay(5000)
	assert(restored.step())
	local next = assert((Player.planSurvival(restored, restored.context())))
	assert(next.kind == "CHANGE" and restored.commit(restored.context(), next.batch))
	assert(assert(Player.read(restored)).hp == 98)
	local food = "food-test"
	local grantFood: Inventory.Grant = { kind = "GRANT", to = Player.bagId, contentId = "FOOD-01", quantity = 1 }
	assert(restored.commit(restored.context(), assert((Inventory.plan(restored, { grantFood }, function() return food end)))))
	local router = Router.new(restored, { planners = Combat.planners(f.ports) }, 4)
	local current = restored.context()
	token((router.handle(USER, { v = 1, sessionNonce = current.sessionNonce, runId = current.runId, seq = 1,
		command = "Action.Begin", payload = { intent = "USE", itemId = food } })))
	f.delay(1000)
	assert(restored.step())
	assert(restored.commit(restored.context(), assert((Combat.planStep(f.ports, restored, restored.context())))))
	assert(assert(Player.read(restored)).hunger == 10 and assert(Player.read(restored)).hp == 98)
	assert(Combat.movementSpeed(restored, restored.context()) == 16 and Inventory.readItem(restored, food) == nil)
	f.delay(5000)
	assert(restored.step())
	assert(Player.planSurvival(restored, restored.context()) == nil)
end

local function reloadReconnect()
	local f = fixture()
	local bow, arrows = f.grant("RANGED-01"), f.grant("AMMO-01", 2)
	f.hold(bow)
	assert(f.send("Combat.Reload", { weaponItemId = bow }).code == "OK")
	f.advance(400)
	assert(f.commit((Combat.planSuspendReload(f.world, f.world.context()))))
	assert(f.session.close())
	f.delay(240000)
	local nextWorld = f.connect().world()
	local context = nextWorld.context()
	assert(context.activeTimeMs == 400)
	assert(nextWorld.commit(context, assert((Combat.planResumeReload(nextWorld, context)))))
	assert(Combat.movementSpeed(nextWorld, nextWorld.context()) == 0)
	f.delay(599)
	assert(nextWorld.step())
	assert(Combat.planStep(f.ports, nextWorld, nextWorld.context()) == nil)
	f.delay(1)
	assert(nextWorld.step())
	assert(nextWorld.commit(nextWorld.context(), assert((Combat.planStep(f.ports, nextWorld, nextWorld.context())))))
	assert(assert(Inventory.readItem(nextWorld, arrows)).quantity == 1)
	assert(assert(Inventory.readItem(nextWorld, bow)).loadedAmmo == 1)
end

local function storageDeathAndAuthority()
	local f = fixture()
	local blade, medical = f.grant("MELEE-01"), f.grant("MED-01")
	f.hold(blade)
	f.setPlayer(function(player) player.hp = 5 end)
	token(f.send("Action.Begin", { intent = "USE", itemId = medical }))
	f.advance(1000)
	local context = f.world.context()
	local queued = assert((Combat.planStep(f.ports, f.world, context)))
	local death = assert((Player.planDamage(f.world, context, f.hit(10))))
	assert(death.kind == "DEATH" and f.player().hp == 5)
	f.store.controls.pauseBeforeUpdate = true
	local deferred = coroutine.create(function()
		local persisted, failure, denial = Player.dispatchDeath(f.world, death.death, "death-operation", f.session.beginDeath)
		assert(persisted and not failure and not denial)
	end)
	assert(coroutine.resume(deferred))
	assert(coroutine.status(deferred) == "suspended")
	assert(f.world.context().phase == "SAVING_TRANSITION")
	assert(not f.world.commit(context, queued) and f.item(medical).quantity == 1)
	assert(f.send("Action.Begin", f.attack()).code ~= "OK")
	f.advance(2000)
	assert(f.world.context().activeTimeMs == 1000)
	f.store.controls.pauseBeforeUpdate = false
	local ok, err = coroutine.resume(deferred)
	assert(ok, tostring(err))
	local dead = f.session.world()
	assert(dead.context().phase == "DEAD_PENDING" and assert(Player.read(dead)).hp == 0)
	assert(not (Player.dispatchDeath(f.world, death.death, "death-operation", f.session.beginDeath)))
	assert(f.item(medical).quantity == 1)

	local starvation = fixture()
	starvation.setPlayer(function(player) player.hp, player.hunger = 1, 0 end)
	local initial = assert((Player.planSurvival(starvation.world, starvation.world.context())))
	assert(initial.kind == "CHANGE" and starvation.commit(initial.batch))
	starvation.advance(5000)
	local fatal = assert((Player.planSurvival(starvation.world, starvation.world.context())))
	assert(fatal.kind == "DEATH" and fatal.death.cause == "STARVATION" and starvation.player().hp == 1)
	assert((Player.dispatchDeath(starvation.world, fatal.death, "starvation", starvation.session.beginDeath)))
	assert(starvation.session.world().context().phase == "DEAD_PENDING")

	local other = fixture()
	local oldContext = other.world.context()
	local lethal = assert((Player.planDamage(other.world, oldContext, other.hit(101))))
	assert(lethal.kind == "DEATH")
	other.advance(1)
	local _, _, changed = Player.dispatchDeath(other.world, lethal.death, "old", other.session.beginDeath)
	assert(changed == "CONFLICT" and other.player().hp == 100)
	other.delay(Runtime.rules.save.leaseMs)
	assert(other.world.step())
	local _, lost = Combat.planStep(other.ports, other.world, oldContext)
	assert(lost == "STALE_SESSION" and other.speed() == 0)
	local _, _, blocked = Player.dispatchDeath(other.world, lethal.death, "old", other.session.beginDeath)
	assert(blocked == "STALE_SESSION")
end

local function mockInteractionOwnership()
	local f = fixture()
	assert(f.send("Action.Begin", { intent = "HARVEST", targetId = "wrong" }).code == "INVALID_TARGET")
	assert(f.send("Action.Begin", { intent = "HARVEST", targetId = "mock-node" }).code == "OK")
	assert(f.world.read("resources", "mock-node") == 1)
	local drill = f.grant("BOSS-03")
	f.hold(drill)
	local previous = assert((f.world.read("regions", "A") :: Value.Dictionary)).hp
	assert(type(previous) == "number")
	assert(f.send("Action.Begin", { intent = "EXPLORE", targetId = "A" }).code == "OK")
	assert((f.world.read("regions", "A") :: Value.Dictionary).hp == previous - 20)
	assert(f.item(drill).durability == 399)
end

meleeAndReplay()
areaAndAtomicConflict()
rangedCostsAndInterrupts()
consumptionAndArmor()
hungerTimeAndRestore()
reloadReconnect()
storageDeathAndAuthority()
mockInteractionOwnership()
print("PROTO-01 passed: 8 scenario groups (CT-04/07, command replay, ownership and durable death).")
