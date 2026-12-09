--!strict

local Enemy = require("@game/ServerScriptService/Server/services/EnemyService")
local Combat = require("@game/ServerScriptService/Server/services/CombatService")
local Player = require("@game/ServerScriptService/Server/services/PlayerService")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local PathQueue = require("@game/ServerScriptService/Server/simulation/PathQueue")
local SpatialIndex = require("@game/ServerScriptService/Server/simulation/SpatialIndex")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local Save = require("@game/ServerScriptService/Server/services/SaveService")
local Session = require("@game/ServerScriptService/Server/persistence/WorldSession")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local Fake = require("./FakeDataStore")

type Vec = SpatialIndex.Point
type Read = Coordinator.ReadPort
type Owner = ChangeSet.Owner
type Scope = ChangeSet.Scope
type SessionPort = typeof(Session.attach(nil :: never))
type Settings = { persisted: boolean?, roaming: number?, invasion: boolean?, limit: number?, dayOneWalkerFacilityDamage: number? }
type Request = { from: Vec, goal: Vec, finish: PathQueue.Complete, cancelled: boolean }

local USER = 11
local START = { x = 0, y = 0, z = 0 }
local function at(x: number, z: number?): Vec return { x = x, y = 0, z = z or 0 } end

local function fixture(settings: Settings)
	local now, serial, epoch = 0, 0, 0
	local mock = Fake.new(function() return now end)
	local requests: { Request } = {}
	local terrainVersion = 0
	local wall, arenaBlocked, viewBlocked, denyLoot = false, false, false, false
	local barricade: string? = nil
	local robotIds: { [string]: boolean } = {}
	local facilityIds: { [string]: boolean } = {}
	local function newId(): string
		serial += 1
		return "fixture:" .. serial
	end
	local function computePath(from: Vec, goal: Vec, finish: PathQueue.Complete): PathQueue.Cancel
		local request: Request = { from = from, goal = goal, finish = finish, cancelled = false }
		table.insert(requests, request)
		return function() request.cancelled = true end
	end
	local function createWorld()
		return World.new({
			binding = { worldId = "world", runId = "run", worldOwnerUserId = USER,
				sessionNonce = "seed", leaseId = "seed", leaseEpoch = 1 },
			rules = Runtime.rules.world, expansion = Runtime.rules.expansion, spawn = START,
			nowMs = function() return now end, computePath = computePath,
		})
	end
	local function connect(): SessionPort
		epoch += 1
		local writer = Save.new({ userId = USER, leaseId = "lease:" .. epoch, store = mock.port, nowMs = function() return now end })
		assert(writer.open(function()
			assert(epoch == 1, "the existing Run must load")
			return createWorld().snapshot()
		end))
		return Session.attach({ writer = writer, rules = Runtime.rules.world, expansion = Runtime.rules.expansion,
			spawn = START, activeClockMs = function() return now end, computePath = computePath,
			newNonce = newId, newDeathId = newId, newRunId = newId })
	end
	local session = if settings.persisted then connect() else nil
	local world = if session then session.world() else createWorld()
	if not session then assert(world.transition(world.context(), "ACTIVE")) end

	local function lineClear(_: Read, from: Vec, to: Vec): boolean
		if not wall or (from.x < 35) == (to.x < 35) then return true end
		local fraction = (35 - from.x) / (to.x - from.x)
		return math.abs(from.z + (to.z - from.z) * fraction) > 2
	end
	local function targetPort(owner: Owner, scope: Scope, entries: { [string]: boolean }): Enemy.TargetPort
		local function read(read: Read, id: string): Enemy.Target?
			return (read.read(scope, id) :: unknown) :: Enemy.Target?
		end
		return {
			get = read,
			nearby = function(source)
				local out: { Enemy.Target } = {}
				for id in entries do
					local target = read(source, id)
					if target then table.insert(out, target) end
				end
				return out
			end,
			planDamage = function(source, _, id, damage)
				local target = read(source, id)
				if not target or target.hp <= 0 then return nil, "INVALID_TARGET" end
				local nextTarget = { id = target.id, position = target.position, hp = math.max(0, target.hp - damage),
					defense = target.defense, barricade = target.barricade, destructible = target.destructible }
				local plan: ChangeSet.Plan = { owner = owner, writes = { { scope = scope, key = id,
					expected = source.read(scope, id), nextValue = (nextTarget :: unknown) :: Value.Data } } }
				return { expectedRevision = source.revision(), plans = { plan } }, nil
			end,
		}
	end
	local map: Enemy.Map = {
		pathTerrainVersion = function() return terrainVersion end,
		spawn = function(_, request)
			if request.population == "BOSS" then return at(110) end
			if request.population == "ROAM" then
				if request.regionId ~= "S" or request.ordinal > (settings.roaming or 0) then return nil end
				return at(35 + request.ordinal)
			end
			if not settings.invasion then return nil end
			return at(45 + 8 * assert(request.wave), 20 + request.ordinal)
		end,
		regionAt = function(_, p): Ids.RegionId? return if p.x >= 100 then "A" elseif p.x < -100 then "B" else "S" end,
		spawnClear = function() return true end,
		inPlayerView = function() return viewBlocked end,
		lineClear = lineClear,
		stepClear = function(read, from, to) return lineClear(read, from, to) end,
		blockingBarricade = function() return barricade end,
		inArena = function(_, p) return p.x >= 100 and p.x <= 130 and math.abs(p.z) < 10 end,
		arenaEmpty = function(source)
			local actor = Player.read(source)
			return not arenaBlocked and (not actor or actor.position[1] < 100)
		end,
		hitRadius = function() return 0.5 end,
	}
	local function createEnemy(current: World.World)
		return Enemy.new({
			world = current, map = map, activeLimit = settings.limit or 80,
			dayOneWalkerFacilityDamage = settings.dayOneWalkerFacilityDamage,
			robots = targetPort("Robot", "robots", robotIds), buildings = targetPort("Building", "facilities", facilityIds),
			roll = function() return 0 end,
			planRewards = function(read, _, rewards)
				if denyLoot then return nil, "NOT_READY" end
				local ops: { Inventory.Operation } = {}
				local writes: { ChangeSet.Write } = {}
				for _, reward in rewards do
					local key = "loot:" .. reward.id
					if read.read("resources", key) then return nil, "CONFLICT" end
					local open: Inventory.Open = { kind = "OPEN", containerId = key,
						containerKind = if reward.kind == "BOSS" then "BOSS_REWARD" else "DROP",
						ownerRef = reward.id, slots = #reward.items }
					table.insert(ops, open)
					for _, item in reward.items do
						local grant: Inventory.Grant = { kind = "GRANT", to = key, contentId = item.contentId, quantity = item.quantity }
						table.insert(ops, grant)
					end
					local write: ChangeSet.Write = { scope = "resources", key = key, nextValue = (reward :: unknown) :: Value.Data }
					table.insert(writes, write)
				end
				local batch, err = Inventory.plan(read, ops, newId)
				if not batch then return nil, err end
				local resourcePlan: ChangeSet.Plan = { owner = "Resource", writes = writes }
				table.insert(batch.plans, resourcePlan)
				return batch, nil
			end,
		})
	end
	local service = createEnemy(world)
	local function commit(current: World.World, plan: ChangeSet.Plan)
		local receipt, failure = current.commit(current.context(), { expectedRevision = current.revision(), plans = { plan } })
		return assert(receipt, tostring(failure))
	end
	local function inventory(ops: { Inventory.Operation })
		local plan, err = Inventory.plan(world, ops, newId)
		assert(plan, tostring(err))
		local receipt, problem = world.commit(world.context(), plan)
		assert(receipt, tostring(problem))
	end
	inventory({ Inventory.openBag(USER) })
	local function grant(content: string): string
		local op: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = content, quantity = 1 }
		inventory({ op })
		for _, id in assert((Inventory.readContainer(world, "bag"))).orderedSlotItemRefs do
			if assert(Inventory.readItem(world, id)).contentId == content then return id end
		end
		error("fixture: missing inventory grant")
	end
	local router = Router.new(world, { planners = Combat.planners({
		enemy = service.combat,
		obstruction = function(trace)
			local origin, direction = trace.origin, trace.direction
			local finish = at(origin[1] + direction[1] * trace.rangeStuds, origin[3] + direction[3] * trace.rangeStuds)
			if not lineClear(world, at(origin[1], origin[3]), finish) then return math.abs((35 - origin[1]) / direction[1]) end
			return nil
		end,
	}) }, 16)
	local seq = 0
	local function send(command: string, payload: Value.Dictionary, replay: number?)
		if not replay then seq += 1 end
		local c = world.context()
		return router.handle(USER, { v = 1, seq = replay or seq, runId = c.runId, sessionNonce = c.sessionNonce,
			command = command, payload = payload })
	end
	local function pose(x: number, hp: number?, z: number?)
		local old = Player.read(world)
		local nextPlayer = table.clone(assert(old))
		nextPlayer.position = { x, 0, z or 0 }
		nextPlayer.facing = math.pi / 2
		if hp then nextPlayer.hp = hp end
		commit(world, { owner = "Player", writes = { { scope = "player", key = "state",
			expected = world.read("player", "state"), nextValue = (nextPlayer :: unknown) :: Value.Data } } })
	end
	local function advance(ms: number)
		now += ms
		assert(world.step())
	end
	local function step()
		local death, operation, failure = service.step(world.context())
		assert(failure == nil, tostring(failure))
		return death, operation
	end
	local function setTarget(role: "ROBOT" | "FACILITY", id: string, p: Vec, hp: number, barrier: boolean?)
		local scope: Scope = if role == "ROBOT" then "robots" else "facilities"
		local owner: Owner = if role == "ROBOT" then "Robot" else "Building"
		if role == "ROBOT" then robotIds[id] = true else facilityIds[id] = true end
		local value = { id = id, hp = hp, position = p, destructible = role == "FACILITY", barricade = barrier }
		commit(world, { owner = owner, writes = { { scope = scope, key = id, expected = world.read(scope, id),
			nextValue = (value :: unknown) :: Value.Data } } })
	end
	return {
		world = world, service = service, session = session, store = mock, connect = connect, createEnemy = createEnemy,
		requests = requests, pose = pose, inventory = inventory, grant = grant, send = send, advance = advance, step = step,
		target = setTarget, delay = function(ms: number) now += ms end,
		setWall = function(value: boolean)
			if wall ~= value then terrainVersion += 1 end
			wall = value
		end, setView = function(value: boolean) viewBlocked = value end,
		setArena = function(value: boolean) arenaBlocked = value end, setBarricade = function(id: string)
			barricade = id
			terrainVersion += 1
		end,
		denyLoot = function(value: boolean) denyLoot = value end,
		power = function(counter: number) commit(world, { owner = "Power", writes = { { scope = "power", key = "cursor",
			expected = world.read("power", "cursor"), nextValue = counter } } }) end,
	}
end

local function unit(world: World.World, id: number): Enemy.Unit
	return assert(Enemy.read(world, "enemy:" .. id))
end

local function attackClockAndWalls()
	local f = fixture({ roaming = 1 })
	f.step()
	local walker = unit(f.world, 1)
	assert(walker.definitionId == "ENEMY-WALKER" and walker.hp == 60 and walker.damage == 10 and walker.facilityDamage == 8)
	f.setWall(true)
	f.pose(33)
	f.advance(200)
	assert(f.step() == nil and assert(Player.read(f.world)).hp == 100)
	f.advance(800)
	f.step()
	local pending = f.requests[#f.requests]
	assert(pending and pending.goal.x == 33)
	f.target("FACILITY", "barrier", at(35.6), 20, true)
	f.setBarricade("barrier")
	f.advance(1000)
	f.step()
	local latest = f.requests[#f.requests]
	assert(latest ~= pending)
	latest.finish(nil)
	f.advance(200)
	f.step()
	assert(assert(Player.read(f.world)).hp == 100 and (f.world.read("facilities", "barrier") :: Value.Dictionary).hp == 12)
	f.setWall(false)
	f.advance(1399)
	f.step()
	assert(assert(Player.read(f.world)).hp == 100)
	f.advance(1)
	f.step()
	assert(assert(Player.read(f.world)).hp == 90)
	f.advance(1400)
	f.step()
	assert(assert(Player.read(f.world)).hp == 80)
end

local function offscreenDamageAndCadence(trialDamage: number?)
	local f = fixture({ roaming = 1, dayOneWalkerFacilityDamage = trialDamage })
	local expected = trialDamage or 8
	f.step()
	f.pose(-80)
	f.target("ROBOT", "robot", at(37), 10)
	f.target("FACILITY", "storage", at(38), 25)
	f.advance(200)
	f.step()
	assert((f.world.read("robots", "robot") :: Value.Dictionary).hp == 0)
	f.advance(1399)
	f.step()
	assert((f.world.read("facilities", "storage") :: Value.Dictionary).hp == 25)
	f.advance(1)
	f.step()
	assert((f.world.read("facilities", "storage") :: Value.Dictionary).hp == 25 - expected)
	local running = f.world.context()
	assert(f.world.transition(running, "PAUSED_STORAGE"))
	f.advance(60000)
	local _, _, stopped = f.service.step(f.world.context())
	assert(stopped == "STORAGE_UNAVAILABLE" and (f.world.read("facilities", "storage") :: Value.Dictionary).hp == 25 - expected)
	assert(f.world.transition(f.world.context(), "ACTIVE"))
	f.advance(1400)
	f.step()
	assert((f.world.read("facilities", "storage") :: Value.Dictionary).hp == 25 - 2 * expected)
	if trialDamage then
		local spawnDay = unit(f.world, 1).spawnDay
		f.advance(720000)
		f.step()
		assert(unit(f.world, 1).spawnDay == spawnDay and unit(f.world, 1).facilityDamage == 8)
		assert((f.world.read("facilities", "storage") :: Value.Dictionary).hp == 25 - 2 * expected - 8)
		print("[LAST-SURVIVAL] DAY 1 walker facility override, robot damage, cadence and DAY 2 reset passed")
	end
end

local function pathProgressAndInvalidation()
	local f = fixture({ roaming = 1 })
	f.setWall(true)
	f.step()
	local pending = f.requests[#f.requests]
	assert(pending ~= nil)
	f.advance(200)
	f.power(1)
	pending.finish({ { point = at(36, 5), jump = false }, { point = at(34, 5), jump = false },
		{ point = at(0), jump = false } })
	f.step()
	f.advance(200)
	f.power(2)
	f.step()
	assert(unit(f.world, 1).position.z > 0, "unrelated Power revisions cannot starve an enemy path")

	f = fixture({ roaming = 1 })
	f.setWall(true)
	f.step()
	local obsolete = f.requests[#f.requests]
	f.setWall(false)
	f.setWall(true)
	obsolete.finish({ { point = at(36, 5), jump = false }, { point = at(0), jump = false } })
	f.advance(200)
	f.step()
	f.advance(800)
	f.step()
	assert(f.requests[#f.requests] ~= obsolete and unit(f.world, 1).position.z == 0)
	local delayed = f.requests[#f.requests]
	local pausedFrom = f.world.context()
	assert(f.world.transition(pausedFrom, "PAUSED_STORAGE") and f.world.transition(f.world.context(), "ACTIVE"))
	delayed.finish({ { point = at(0), jump = false } })
	local _, _, stale = f.service.step(pausedFrom)
	assert(stale == "STALE_SESSION")
	f.step()
	local invalid = f.requests[#f.requests]
	assert(invalid ~= delayed)
	invalid.finish({ { point = at(0), jump = false } }) -- Claimed path intersects a solid wall.
	f.advance(200)
	f.step()
	f.advance(200)
	f.step()
	assert(unit(f.world, 1).position.x == 36)
	f.advance(600)
	f.step()
	local valid = f.requests[#f.requests]
	assert(valid ~= invalid)
	valid.finish({ { point = at(36, 5), jump = false }, { point = at(34, 5), jump = false },
		{ point = at(0), jump = false } })
	f.advance(200)
	f.step()
	f.advance(200)
	f.step()
	local position = unit(f.world, 1).position
	assert(position.x == 36 and math.abs(position.z - 1.8) < 0.001)
	f.pose(1) -- Any new target location invalidates the accepted route.
	f.advance(200)
	f.step()
	assert(unit(f.world, 1).position.z == position.z)
end

local function spawnBudgetAndDawn()
	local f = fixture({ roaming = 1, invasion = true, limit = 20 })
	local dusk, dawn = Runtime.rules.world.daylightMs, Runtime.rules.world.dayDurationMs
	f.setView(true)
	f.step()
	assert(Enemy.population(f.world, 0).active == 0)
	f.setView(false)
	f.advance(dusk - 1)
	f.step()
	local before = Enemy.population(f.world, dusk - 1)
	assert(before.active == 1 and before.nightBudget == 18 and before.waves[1] == 0)
	f.advance(1)
	f.step()
	f.step()
	assert(Enemy.population(f.world, dusk).active == 7 and Enemy.population(f.world, dusk).waves[1] == 6)
	local invader = unit(f.world, 2)
	assert(invader.rally and invader.rally.x == 0)
	local marching = false
	for _, job in f.requests do
		if job.from.x == invader.position.x and job.from.z == invader.position.z and job.goal.x == 0 then
			marching = true
			break
		end
	end
	assert(marching, "distant night spawn must request a route to its rally destination")
	f.advance(59999)
	f.step()
	assert(Enemy.population(f.world, dusk + 59999).active == 7)
	f.advance(1)
	f.step()
	assert(Enemy.population(f.world, dusk + 60000).active == 13)
	f.advance(60000)
	f.step()
	local night = Enemy.population(f.world, dusk + 120000)
	assert(night.active == 19 and night.byPopulation.INVASION == 18 and night.waves[3] == 6)
	f.advance(dawn - dusk - 120000)
	f.step()
	local nextDay = Enemy.population(f.world, dawn)
	assert(nextDay.active == 19 and nextDay.nightBudget == 21 and nextDay.waves[1] == 0)
	assert(unit(f.world, 1).damage == 10) -- Existing enemies retain spawn-day stats.
	f.advance(50 * dawn)
	f.step()
	assert(Enemy.population(f.world, 51 * dawn).nightBudget == 150)

	local constrained = fixture({ invasion = true, limit = 7 })
	constrained.advance(dusk + 120000)
	constrained.step()
	local limited = Enemy.population(constrained.world, dusk + 120000)
	assert(limited.active == 7 and limited.nightBudget == 18 and limited.waves[1] == 6 and limited.waves[2] == 1)
	constrained.advance(dawn - dusk - 120000)
	constrained.step()
	assert(Enemy.population(constrained.world, dawn).active == 7)
	local late = fixture({ roaming = 1 })
	late.advance(51 * dawn)
	late.step()
	assert(unit(late.world, 1).hp == 120 and unit(late.world, 1).damage == 15 and unit(late.world, 1).facilityDamage == 12)
end

local function invasionReconnect()
	local f = fixture({ invasion = true, persisted = true })
	local session = assert(f.session)
	for _ = 1, 18 do
		f.advance(30000)
		assert(session.tick())
	end
	f.step()
	local dusk = Runtime.rules.world.daylightMs
	assert(Enemy.population(f.world, dusk).waves[1] == 6)
	assert(session.close())
	f.delay(240000)
	local restored = f.connect()
	local world = restored.world()
	local service = f.createEnemy(world)
	assert(world.context().activeTimeMs == dusk)
	assert(not (service.step(world.context())) and Enemy.population(world, dusk).active == 6)
	for _ = 1, 2 do
		f.delay(30000)
		assert(world.step() and restored.tick())
	end
	assert(not (service.step(world.context())))
	local nextWave = Enemy.population(world, dusk + 60000)
	assert(nextWave.active == 12 and nextWave.waves[1] == 6 and nextWave.waves[2] == 6 and nextWave.waves[3] == 0)
end

local function combatKillAndRespawn()
	local f = fixture({ roaming = 1 })
	f.step()
	local hammer = f.grant("BOSS-04")
	f.inventory({ { kind = "QUICKSLOT", index = 1, itemId = hammer } })
	f.pose(33)
	f.setWall(true)
	local blocked = f.send("Action.Begin", { intent = "ATTACK" })
	assert(blocked.code == "INVALID_TARGET" and assert(Inventory.readItem(f.world, hammer)).durability == 320)
	f.setWall(false)
	f.denyLoot(true)
	assert(f.send("Action.Begin", { intent = "ATTACK" }).code == "NOT_READY")
	assert(unit(f.world, 1).hp == 60 and assert(Inventory.readItem(f.world, hammer)).durability == 320)
	f.denyLoot(false)
	local reply, receipt = f.send("Action.Begin", { intent = "ATTACK" })
	assert(reply.code == "OK" and receipt and #receipt.events == 2)
	assert(Enemy.read(f.world, "enemy:1") == nil and assert(Inventory.readItem(f.world, hammer)).durability == 319)
	local key = "loot:defeat:enemy:1"
	local reward = f.world.read("resources", key) :: Value.Dictionary
	assert(reward.expiresAtMs == Runtime.rules.resources.enemyLootExpiryMs)
	local container = assert((Inventory.readContainer(f.world, key)))
	local itemId = container.orderedSlotItemRefs[1]
	assert(assert(Inventory.readItem(f.world, itemId)).contentId == "MAT-03")
	local retry, replayReceipt = f.send("Action.Begin", { intent = "ATTACK" }, 3)
	assert(retry.code == "OK" and replayReceipt == nil and f.world.read("resources", key) == reward)
	assert(f.service.combat.planDamage(f.world, { { targetId = "enemy:1", damage = 65 } }) == nil)
	f.pose(0)
	f.advance(Runtime.rules.difficulty.respawnMs - 1)
	f.step()
	assert(Enemy.population(f.world, f.world.context().activeTimeMs).active == 0)
	f.advance(200)
	f.step()
	assert(unit(f.world, 2).hp == 60 and f.world.read("resources", key) == reward)
end

local function durablePlayerDeath()
	local f = fixture({ roaming = 1, persisted = true })
	local session = assert(f.session)
	f.step()
	local armor = f.grant("ARMOR-01")
	f.inventory({ { kind = ("EQUIP" :: "EQUIP"), slot = "ARMOR", itemId = armor } })
	f.pose(33, 5)
	f.advance(200)
	local death, operation = f.step()
	assert(death and operation and death.effects and assert(Player.read(f.world)).hp == 5)
	assert(assert(Inventory.readItem(f.world, armor)).durability == 80)
	f.store.controls.loseResponses = 1
	f.store.controls.failReads = 1
	local _, errorKind, denied = Player.dispatchDeath(f.world, death, operation, session.beginDeath)
	assert(errorKind == "UNAVAILABLE" and not denied and f.world.context().phase == "SAVING_TRANSITION")
	assert(assert(Inventory.readItem(f.world, armor)).durability == 80)
	f.delay(2000)
	assert(session.tick())
	local saved = assert((Schema.decode(f.store.raw("user:11"), USER)))
	assert(saved.run.status == "DEAD_PENDING" and saved.run.activeTimeMs == 200)
	local current = session.world()
	assert(assert(Inventory.readItem(current, armor)).durability == 79)
	assert(current.context().phase == "DEAD_PENDING" and assert(Player.read(current)).hp == 0)
	local _, _, stale = f.service.step(death.context)
	assert(stale == "STALE_SESSION")
	assert(session.close())
	f.delay(120000)
	local restored = f.connect().world()
	assert(restored.context().activeTimeMs == 200 and assert(Inventory.readItem(restored, armor)).durability == 79)
	assert(unit(restored, 1).hp == 60)
end

local function bossFightAndRestoration()
	local f = fixture({ persisted = true })
	local session = assert(f.session)
	local world = f.world
	f.step()
	assert(f.service.bossPhase() == "LOCKED")
	assert(world.hitBarrier(world.context(), "A", Runtime.rules.expansion.A.barrierHP, Runtime.rules.expansion.A.requiredGrade))
	f.setArena(true)
	f.advance(200)
	f.step()
	assert(f.service.bossPhase() == "WAIT_ARENA_EMPTY")
	f.setArena(false)
	f.advance(200)
	f.step()
	assert(unit(world, 1).hp == 4000 and f.service.bossPhase() == "AVAILABLE")
	local blocked, deny = f.service.combat.planDamage(world, { { targetId = "enemy:1", damage = 20 } })
	assert(not blocked and deny == "BLOCKED")
	f.pose(106)
	f.advance(200)
	f.step()
	assert(f.service.bossPhase() == "ENGAGED" and assert(Player.read(world)).hp == 80)
	local hit = assert((f.service.combat.planDamage(world, { { targetId = "enemy:1", damage = 70 } })))
	assert(world.commit(world.context(), hit) and unit(world, 1).hp == 3930)
	assert(session.close())
	f.delay(120000)
	local reconnect = f.connect()
	local nextWorld = reconnect.world()
	local controller = f.createEnemy(nextWorld)
	assert(nextWorld.context().activeTimeMs == 600 and controller.bossPhase() == "ENGAGED")
	assert(unit(nextWorld, 1).hp == 3930 and assert(Player.read(nextWorld)).hp == 80)
	assert(not (controller.step(nextWorld.context())))
	assert(assert(Player.read(nextWorld)).hp == 80)
	local enrage = assert((controller.combat.planDamage(nextWorld, { { targetId = "enemy:1", damage = 2740 } })))
	assert(nextWorld.commit(nextWorld.context(), enrage) and unit(nextWorld, 1).hp == 1190)
	f.delay(2000)
	assert(nextWorld.step())
	assert(not (controller.step(nextWorld.context())))
	assert(assert(Player.read(nextWorld)).hp == 60 and unit(nextWorld, 1).nextAttackAt == 4200)
	local finish = assert((controller.combat.planDamage(nextWorld, {
		{ targetId = "enemy:1", damage = 1190 }, { targetId = "enemy:1", damage = 1190 },
	})))
	local receipt = assert((nextWorld.commit(nextWorld.context(), finish)))
	assert(#receipt.events == 1 and controller.bossPhase() == "DEFEATED_WAIT")
	assert(not nextWorld.commit(nextWorld.context(), finish))
	assert(Enemy.hasBlueprint(nextWorld, "BP-BOSS-03") and Enemy.hasBlueprint(nextWorld, "BP-BOT-05"))
	local reward = nextWorld.read("resources", "loot:defeat:enemy:1") :: Value.Dictionary
	local items = reward.items :: Value.Dictionary
	assert(reward.expiresAtMs == nil and #items == 3 and (items[1] :: Value.Dictionary).contentId == "BOSS-01")
	for _ = 1, 24 do
		f.delay(30000)
		assert(nextWorld.step() and reconnect.tick())
	end
	assert(controller.bossPhase() == "WAIT_ARENA_EMPTY")
	-- Leaving the arena permits a new generation, while the earlier reward remains claimable.
	local actor = table.clone(assert(Player.read(nextWorld)))
	actor.position = { 0, 0, 0 }
	local plan: ChangeSet.Plan = { owner = "Player", writes = { { scope = "player", key = "state",
		expected = nextWorld.read("player", "state"), nextValue = (actor :: unknown) :: Value.Data } } }
	assert(nextWorld.commit(nextWorld.context(), { expectedRevision = nextWorld.revision(), plans = { plan } }))
	assert(not (controller.step(nextWorld.context())))
	assert(controller.bossPhase() == "AVAILABLE" and unit(nextWorld, 2).hp == 4000)
	assert(nextWorld.read("resources", "loot:defeat:enemy:1") == reward)
end

attackClockAndWalls()
offscreenDamageAndCadence(nil)
offscreenDamageAndCadence(6)
pathProgressAndInvalidation()
spawnBudgetAndDawn()
invasionReconnect()
combatKillAndRespawn()
durablePlayerDeath()
bossFightAndRestoration()
print("PROTO-02 passed: 8 scenario groups (CT-04/05/07 and RISK-PATH-01 reproduction).")
