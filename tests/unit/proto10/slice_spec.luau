--!strict

local Memory = require("@game/ServerScriptService/Server/persistence/MemoryDataStore")
local LocalStart = require("@game/ServerScriptService/Server/bootstrap/LocalStart")
local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Vertical = require("@game/ServerScriptService/Server/bootstrap/VerticalWorld")
local View = require("@game/ServerScriptService/Server/bootstrap/VerticalView")
local Building = require("@game/ServerScriptService/Server/services/BuildingService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Resource = require("@game/ServerScriptService/Server/services/ResourceService")
local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Enemy = require("@game/ServerScriptService/Server/services/EnemyService")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local user, wall, active, serial = 9010, 0, 0, 0
local spawn = { x = 0, y = 3, z = 100 }
local bag = "bag"
local site = "S01-BL03-FLOOR-01"
local recovery = "DEV-P07-RECOVERY-01"
local blocked = false
local function newId(): string
	serial += 1
	return "slice-" .. serial
end
local function now(): number return wall end
local store = Memory(now)
local function geometryFor(profile: number): Vertical.Geometry
	return {
		sites = {
			{ id = site, point = { x = 4, y = 3, z = 100 }, loot = true },
			{ id = recovery, point = { x = 0, y = 3, z = 104 }, loot = true },
		},
		recoverySupply = LocalStart.supplies,
		dayOneRoamers = LocalStart.dayOneRoamers(profile),
		arenaCenter = { x = 84, y = 3, z = -72 },
		barrier = { point = { x = 84, y = 3, z = -24 }, workPoints = {} },
		inside = function(p) return math.abs(p.x) < 123 and math.abs(p.z) < 123 end,
		inArena = function(p) return p.x > 54 and p.x < 114 and p.z < -26 end,
		clear = function() return not blocked end,
		sweep = function() return not blocked end,
		floor = function() return if blocked then nil else 3 end,
		trace = function() return nil end,
		terrainVersion = function() return 0 end,
		barricade = function() return nil end,
	}
end
local map = geometryFor(8)
type Live = typeof(Vertical.new(nil :: never, nil :: never, nil :: never))
local mounted: Live? = nil
local attempt: Session.CharacterPreparation? = nil
local complete: Session.CompleteCharacter? = nil
local failMount = true
local function new(storeOverride: typeof(store)?, layoutOverride: Vertical.Geometry?)
	return Session.new({
		userId = user, store = storeOverride or store, unixMs = now, activeMs = function() return active end, newId = newId, spawn = spawn,
		prepareCharacter = function(request, callback) attempt, complete = request, callback end,
		computePath = function(_, to, done) done({ { point = to, jump = false } }); return nil end,
		gameplay = function(world)
			if failMount then failMount = false; error("fixture mount error") end
			local live = Vertical.new(world, layoutOverride or map, newId)
			mounted = live
			return live
		end,
		resolveProduct = function() return nil end,
		publish = function() end,
	})
end

local server = new()
assert(server.acquire() and server.activate())
local world = assert(server.world())
assert(world.context().phase == "LOADING")
local old = assert(attempt)
local stale = assert(complete)
active = 16000
server.watchdog()
assert(not old.isCurrent() and assert(attempt) ~= old and world.time().activeTimeMs == 0)
stale(true)
server.watchdog()
assert(world.context().phase == "LOADING")
assert(complete)(true, function() error("failed readiness check") end)
server.watchdog()
assert(world.context().phase == "LOADING")
active += 1001
server.watchdog()
assert(complete)(true)
server.watchdog()
assert(world.context().phase == "LOADING")
active += 1001
server.watchdog()
assert(world.context().phase == "ACTIVE")
local run = world.context().runId
local originalLive = assert(mounted)
local sequence = 0
local function input(name: string, payload: Value.Dictionary)
	local context = world.context()
	sequence += 1
	return server.handle(user, { v = 1, seq = sequence, runId = context.runId, sessionNonce = context.sessionNonce,
		command = name, payload = payload })
end
local function public(rev: number)
	return View.read(world, map, assert(mounted), rev)
end

-- Normal route uses only a valid canonical loot roll, never a generated starting item.
assert(#public(1).items == 0 and public(1).bagCapacity == Data.rules.inventory.baseSlots)
assert(input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-06", gridX = 2, gridZ = 24, rotation = 0 }).code == "INSUFFICIENT_ITEMS")
blocked = true
assert(input("Loot.Open", { lootSiteId = site }).code == "BLOCKED")
assert(input("Loot.Open", { lootSiteId = recovery }).code == "BLOCKED")
assert(public(2).loot == nil)
blocked = false
assert(input("Loot.Open", { lootSiteId = site }).ok)
local display = assert(public(3).loot)
assert(display.siteId == site and #display.items > 0)
assert(input("Loot.TakeAll", { sourceContainerId = display.id }).ok)
assert(#public(4).items > 0 and public(4).loot == nil and assert(Resource.readSite(world, site)).readyAtMs)
assert(input("Loot.Open", { lootSiteId = recovery }).ok)
local recovered = assert(public(5).loot)
local sample = recovered.items[1]
assert(sample.contentId == assert(Inventory.readItem(world,sample.id)).contentId and sample.contentId ~= sample.id)
assert(recovered.siteId == recovery and #recovered.items == 1)
assert(recovered.items[1].name == "막대기" and recovered.items[1].quantity == 1)
assert(input("Loot.TakeAll", { sourceContainerId = recovered.id }).ok)
assert(input("Loot.TakeAll", { sourceContainerId = recovered.id }).code == "INVALID_TARGET")
assert(input("Loot.Open", { lootSiteId = recovery }).code == "COOLDOWN")
local recoveryDeadline = assert(Resource.readSite(world, recovery)).readyAtMs
assert(recoveryDeadline == world.time().activeTimeMs + Data.rules.resources.lootRefillMs)
for _, profile in { 8, 12, 30 } do
	local population = Enemy.population(world, 0, LocalStart.dayOneRoamers(profile))
	assert(population.roamingTarget == profile and population.nightBudget == 18)
	assert(Enemy.population(world, Data.rules.world.dayDurationMs, profile).roamingTarget
		== Enemy.population(world, Data.rules.world.dayDurationMs).roamingTarget)
end
assert(not pcall(LocalStart.dayOneRoamers, 9))
print("[PROTO10] LOCAL recovery ownership, real loot pickup, cooldown and roaming profile isolation PASS")
print("[PROTO10] Router, blocked/open canonical loot, owner view, pickup and empty spawn PASS")

-- Isolated headless fixture. Only this test creates supplies and skips active time.
local wood: Inventory.Grant = { kind = "GRANT", to = bag, contentId = "MAT-01", quantity = 36 }
local scrap: Inventory.Grant = { kind = "GRANT", to = bag, contentId = "MAT-03", quantity = 10 }
local supplies: { Inventory.Operation } = { wood, scrap }
assert(world.commit(world.context(), assert((Inventory.plan(world, supplies, newId)))))
assert(input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-01", gridX = -2, gridZ = 24, rotation = 0 }).ok)
assert(input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = 1, gridZ = 24, rotation = 0 }).ok)
assert(input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-06", gridX = 2, gridZ = 23, rotation = 0 }).ok)
assert(#Building.ids(world) == 3 and public(5).station ~= nil and public(5).storage ~= nil)
local bench = assert(public(6).station)
local extraWood: Inventory.Grant = {kind="GRANT", to=bag, contentId="MAT-01", quantity=2}
assert(world.commit(world.context(),assert((Inventory.plan(world,{extraWood},newId)))))
assert(input("Craft.Start",{stationId=bench.id,recipeId="RECIPE-PRC-01"}).ok)
local job = assert(public(7).jobProgress)
local refund = assert(job.cancelReturn)
assert(#refund == 1 and refund[1].contentId == "MAT-01" and refund[1].quantity == 2 and refund[1].destination == bag)
assert(input("Craft.Cancel",{stationId=bench.id,jobId=job.jobId}).ok)
assert(public(8).jobProgress == nil)
assert(server.suspendCharacter())
assert(world.context().phase == "LOADING" and world.context().runId == run)
local paused = world.time().activeTimeMs
assert(input("Loot.Open", { lootSiteId = site }).code == "NOT_READY")
active += 7000
server.watchdog()
assert(world.time().activeTimeMs == paused and #Building.ids(world) == 3)
assert(complete)(true)
server.watchdog()
assert(world.context().phase == "ACTIVE" and originalLive == mounted)
assert(input("Inventory.SelectQuickslot", { index = 2 }).ok)
assert(server.close())
local reconnect = new()
assert(reconnect.acquire() and reconnect.activate())
assert(complete)(true)
reconnect.watchdog()
local restored = assert(reconnect.world())
assert(restored.context().runId == run and restored.time().activeTimeMs == paused and #Building.ids(restored) == 3)
assert(#View.read(restored, map, assert(mounted), 10).items > 0)
assert(assert(Resource.readSite(restored, recovery)).readyAtMs == recoveryDeadline)
assert(Enemy.population(restored, paused).roamingTarget == Data.rules.difficulty.roamingTargets[1][2])
print("[PROTO10 FIXTURE] real compose, build costs, active character loss, save/reacquire, and offline freeze PASS")

local function install(definition: string, gridX: number, gridZ: number): string
	local grant: Inventory.Grant = { kind = "GRANT", to = bag, contentId = definition, quantity = 1, cost = { ["MAT-03"] = 1 } }
	assert(restored.commit(restored.context(), assert((Inventory.plan(restored, { grant }, newId)))))
	local itemId: string? = nil
	for _, id in assert((Inventory.readContainer(restored, bag))).orderedSlotItemRefs do
		if assert(Inventory.readItem(restored, id)).contentId == definition then itemId = id; break end
	end
	local context = restored.context()
	sequence += 1
	local reply = reconnect.handle(user, { v = 1, seq = sequence, runId = context.runId, sessionNonce = context.sessionNonce,
		command = "Build.PlaceItem", payload = { itemId = assert(itemId), gridX = gridX, gridZ = gridZ, rotation = 0 } })
	assert(reply.ok, reply.code)
	local ids = Building.ids(restored)
	return ids[#ids]
end
local solar = install("FAC-18", -2, 25)
local battery = install("FAC-19", 0, 25)
local light = install("FAC-21", 1, 25)
local context = restored.context()
sequence += 1
assert(reconnect.handle(user, { v = 1, seq = sequence, runId = context.runId, sessionNonce = context.sessionNonce,
	command = "Facility.SetLight", payload = { facilityId = light, enabled = true } }).ok)
active += 200
reconnect.watchdog()
local flow = assert(assert(mounted).power())
assert(flow.generation[solar].units == 60 * 200 and flow.consumption[light].units == 2 * 200)
assert(Power.readBattery(restored, battery) == (60 - 2) * 200)
local meters = assert(View.read(restored,map,assert(mounted),11).power)
assert(meters.windowEndMs - meters.windowStartMs == 200)
local seen = {}
for _, row in meters.meters do
	if row.facilityId == solar then assert(row.generatedE == flow.generation[solar].units / Power.unitsPerE)
	elseif row.facilityId == light then assert(row.consumedE == flow.consumption[light].units / Power.unitsPerE)
	elseif row.facilityId == battery then assert(row.storedE == Power.readBattery(restored,battery) / Power.unitsPerE and row.capacityE)
	else continue end
	assert(row.gridId == battery)
	seen[row.facilityId] = true
end
assert(seen[solar] and seen[battery] and seen[light])
print("[PROTO10 FIXTURE] composed solar generation, battery and light demand PASS")

for wave, offset in Data.rules.difficulty.waveOffsetsMs do
	local target = Data.rules.world.daylightMs + offset
	active += target - restored.time().activeTimeMs
	reconnect.watchdog()
	local population = Enemy.population(restored, target)
	assert(population.waves[wave] > 0 and population.nightBudget == Data.rules.difficulty.nightBudgetStart)
	assert(population.active >= population.byPopulation.INVASION)
end
assert(reconnect.close())
print("[PROTO10 FIXTURE] three invasion waves at canonical time boundaries PASS")

for _, profile in { 8, 12, 30 } do
	local trial = new(Memory(now), geometryFor(profile))
	assert(trial.acquire() and trial.activate())
	assert(complete)(true)
	trial.watchdog()
	active += 200
	trial.watchdog()
	local fresh = assert(trial.world())
	local population = Enemy.population(fresh, fresh.time().activeTimeMs, profile)
	assert(population.byPopulation.ROAM == profile and population.roamingSpawned == profile)
	assert(population.byPopulation.INVASION == 0 and population.nightBudget == 18)
	assert(trial.close())
end
print("[PROTO10] Three LOCAL profiles spawn 8/12/30 actual composed units before the first night PASS")
