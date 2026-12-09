--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local Building = require("@game/ServerScriptService/Server/services/BuildingService")
local Crafting = require("@game/ServerScriptService/Server/services/CraftingService")
local Resource = require("@game/ServerScriptService/Server/services/ResourceService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local State = require("@game/ServerScriptService/Server/state/ServerState")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local USER = 18
local SITE = "S01-BL01-CONTAINER-01"
local SPACE = { 0, 0, 0 }

type Batch = ChangeSet.Batch
type Context = State.CommandContext
type Operation = Inventory.Operation
type Code = Protocol.Code
type Recipe = { outputId: string, durationMs: number, materials: { { string | number } } }
local catalog: { [string]: { maxHP: number?, maxEnergyE: number?, role: string? } } = {}
for _, definition in Data.content.definitions do
	catalog[definition.id] = (definition.stats :: unknown) :: { maxHP: number?, maxEnergyE: number?, role: string? }
end
local recipes: { [string]: Recipe } = {}
for _, row in Data.recipes.recipes do recipes[row.id] = (row :: unknown) :: Recipe end

local function fixture()
	local time, serial, seq = 0, 0, 0
	local flags = { position = SPACE, blocked = false, locked = false, obstruction = false, hasGrid = true, rollContent = "MAT-01" }
	local function newId(): string
		serial += 1
		return "t" .. serial
	end
	local world = World.new({
		binding = { worldId = "world", runId = "run", worldOwnerUserId = USER, sessionNonce = "nonce", leaseId = "lease", leaseEpoch = 1 },
		rules = Data.rules.world, expansion = Data.rules.expansion, spawn = { x = 0, y = 0, z = 0 },
		nowMs = function() return time end, computePath = function() return nil end,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local function commit(planned: Batch?, denied: Code?)
		assert(planned, tostring(denied))
		local receipt, err = world.commit(world.context(), planned)
		assert(receipt, tostring(err))
		return receipt
	end
	local function inventory(operations: { Operation })
		local plan, err = Inventory.plan(world, operations, newId)
		return commit(plan, err)
	end
	inventory({ Inventory.openBag(USER) })

	local resourcePorts: Resource.Options = {
		newId = newId, interactionRangeStuds = 4,
		randomForGeneration = function()
			local entryGroup, entryRoll, lookup, groupRoll = "", 0, 0, 0
			for i, row in Data.loot.groups do
				if row.group == Data.loot.groupOrder[i] then
					local subtotal = 0
					for _, entry in row.entries do
						if entry.contentId == flags.rollContent then
							entryGroup, entryRoll, groupRoll = row.group, subtotal + 1, lookup + 1
							break
						end
						subtotal += entry.weight
					end
				end
				if entryGroup ~= "" then break end
				lookup += Data.loot.buildingWeights[1].weights[i]
			end
			assert(entryGroup ~= "", flags.rollContent)
			local index = 0
			return function(_, max)
				index += 1
				if index == 1 then return 1 end
				if index == 2 then return groupRoll end
				if index == 3 then return entryRoll end
				return max
			end
		end,
		sitePosition = function(_, id) return if id == SITE then SPACE else nil end,
		actorPosition = function() return flags.position end,
		access = function() return nil end,
		spawnClear = function() return true end,
		dropPosition = function() return flags.position end,
		dropClear = function() return true end,
		producer = function(read, id)
			local f = Building.read(read, id)
			if f == nil or f.definitionId ~= "FAC-11" then return nil end
			return { definitionId = f.definitionId, contentId = "MAT-01", position = { f.x, f.y, f.z } }
		end,
		storagePosition = function() return nil end,
		robotAccess = function() return "BLOCKED" end,
	}
	local resource = Resource.new(resourcePorts)
	local building = Building.new({
		newId = newId, resource = resource, planRetireStation = Crafting.planRetireStation,
		playerPosition = function() return flags.position end,
		access = function(): Code? return if flags.obstruction then "BLOCKED" else nil end,
		placement = function(): (number?, Code?)
			if flags.locked then return nil, "REGION_LOCKED" end
			if not flags.hasGrid or flags.blocked then return nil, "BLOCKED" end
			return 0, nil
		end,
		dropPosition = function(_, f) return { f.x, f.y, f.z } end,
		planDisconnect = function(read, id)
			local writes: { ChangeSet.Write } = {}
			for _, key in { "battery:" .. id, "oil:" .. id, "dock:" .. id } do
				local current = read.read("power", key)
				if current then
					local write: ChangeSet.Write = { scope = "power", key = key, expected = current, nextValue = nil }
					table.insert(writes, write)
				end
			end
			return { owner = "Power", writes = writes }
		end,
	})
	local crafting = Crafting.new({
		newId = newId, building = building,
		planCreateRobot = function(read, id, definition)
			local stats = catalog[definition]
			assert(Inventory.readRobotLocation(read, id) == nil and read.read("robots", "robot:" .. id) == nil)
			local before = read.read("robots", "ids")
			local ids = if before then table.clone((before :: unknown) :: { string }) else {}
			table.insert(ids, id)
			table.sort(ids)
			local robot: ChangeSet.Plan = { owner = "Robot", writes = {
				{ scope = "robots", key = "robot:" .. id, nextValue = { id = id, definitionId = definition, hp = assert(stats.maxHP) } },
				{ scope = "robots", key = "ids", expected = before, nextValue = (ids :: unknown) :: Value.Data },
			} }
			local power: ChangeSet.Plan = { owner = "Power", writes = {
				{ scope = "power", key = "robot:" .. id, nextValue = assert(stats.maxEnergyE) * 60000 },
			} }
			return { expectedRevision = read.revision(), plans = { robot, power } }, nil
		end,
	})
	local router = Router.new(world, { planners = {
		["Craft.Instant"] = crafting.planCommand, ["Craft.Start"] = crafting.planCommand,
		["Craft.StartRepair"] = crafting.planCommand, ["Craft.Cancel"] = crafting.planCommand,
		["Craft.Claim"] = crafting.planCommand, ["Build.PlaceDirect"] = building.planCommand,
		["Build.PlaceItem"] = building.planCommand, ["Build.BeginDemolish"] = building.planCommand, ["Build.CancelDemolish"] = building.planCommand,
		["Loot.Open"] = resource.planCommand, ["Loot.TakeAll"] = resource.planCommand, ["Loot.Take"] = resource.planCommand,
		["Inventory.Drop"] = resource.planCommand,
	} }, 16)

	local function send(name: string, payload: Value.Dictionary)
		seq += 1
		local context = world.context()
		return router.handle(USER, { v = 1, runId = context.runId, sessionNonce = context.sessionNonce,
			seq = seq, command = name, payload = payload })
	end
	local function advance(ms: number)
		time += ms
		assert(world.step())
	end
	local function settle(on: boolean?)
		local from = world.read("power", "lastActiveMs")
		local ctx = world.context()
		local through = ctx.activeTimeMs
		if from == through then return end
		local power: ChangeSet.Plan = { owner = "Power", writes = {
			{ scope = "power", key = "lastActiveMs", expected = from, nextValue = through },
		} }
		local supply: Crafting.Supply? = nil
		if type(from) == "number" then
			local consumption: { [string]: { read poweredMs: number } } = {}
			for _, facility in Building.powerFacilities(world, Crafting.powerDemand) do
				local start, finish = facility.demandSinceActiveMs, facility.demandUntilActiveMs
				if start and finish then
					local grant = if on then math.max(0, math.min(through, finish) - math.max(start, from)) else 0
					local row: { read poweredMs: number } = { poweredMs = grant }
					consumption[facility.id] = row
				end
			end
			supply = { fromActiveMs = from, throughActiveMs = through, consumption = consumption }
		end
		commit(crafting.planPowerSlice(world, ctx, { expectedRevision = world.revision(), plans = { power } }, supply))
	end
	local function quantity(containerId: string, contentId: string): number
		local container = Inventory.readContainer(world, containerId)
		local amount = 0
		if container then
			for _, id in container.orderedSlotItemRefs do
				local item = assert(Inventory.readItem(world, id))
				if item.contentId == contentId then amount += item.quantity end
			end
		end
		return amount
	end
	local function item(containerId: string, contentId: string): Inventory.Item
		local container = assert((Inventory.readContainer(world, containerId)))
		for _, id in container.orderedSlotItemRefs do
			local item = assert(Inventory.readItem(world, id))
			if item.contentId == contentId then return item end
		end
		error("missing " .. contentId .. " at " .. containerId)
	end
	local function grant(container: string, contentId: string, count: number, durability: number?, cost: { [string]: number }?)
		local op: Inventory.Grant = { kind = "GRANT", to = container, contentId = contentId, quantity = count,
			initialDurability = durability, cost = cost }
		inventory({ op })
	end
	local function move(from: string, to: string, content: string, count: number)
		local transfer: Inventory.Transfer = { kind = "TRANSFER", from = from, to = to, itemId = item(from, content).itemId, quantity = count }
		inventory({ transfer })
	end
	local function at(facility: string)
		local f = assert(Building.read(world, facility))
		flags.position = { f.x, f.y, f.z }
	end
	local function direct(recipe: string, x: number, z: number, rotation: number?): string
		local plan, denied, id = building.planPlaceDirect(world, world.context(), recipe, { gridX = x, gridZ = z, rotation = rotation or 0 })
		commit(plan, denied)
		return assert(id)
	end
	local function install(content: string, x: number, z: number): string
		local plan, denied, id = building.planPlaceItem(world, world.context(), item("bag", content).itemId,
			{ gridX = x, gridZ = z, rotation = 0 })
		commit(plan, denied)
		return assert(id)
	end
	local function start(station: string, recipe: string): string
		local result = send("Craft.Start", { stationId = station, recipeId = recipe })
		assert(result.ok, result.code)
		return assert(assert(result.result).jobId)
	end
	local function claim(station: string, id: string)
		return send("Craft.Claim", { stationId = station, jobId = id })
	end
	return {
		world = world, building = building, crafting = crafting, resource = resource, flags = flags,
		commit = commit, inventory = inventory, quantity = quantity, item = item, grant = grant, move = move,
		advance = advance, settle = settle, at = at, direct = direct, install = install, start = start,
		claim = claim, send = send,
	}
end

type Fixture = typeof(fixture())

local function buildingAndInstant()
	local f = fixture()
	local grid = { gridX = 0, gridZ = 0, rotation = 90, recipeId = "RECIPE-FAC-01" }
	local function place(code: Code)
		local prior = f.world.revision()
		assert(f.send("Build.PlaceDirect", grid).code == code)
		assert(f.world.revision() == prior)
	end
	place("NOT_READY")
	f.settle()
	place("INSUFFICIENT_ITEMS")
	f.grant("bag", "MAT-01", 40)
	f.grant("bag", "MAT-03", 15)
	f.flags.position = { 40, 0, 0 }
	place("OUT_OF_RANGE")
	f.flags.position = SPACE
	f.flags.locked = true
	place("REGION_LOCKED")
	f.flags.locked, f.flags.blocked = false, true
	place("BLOCKED")
	f.flags.blocked, f.flags.obstruction = false, true
	place("BLOCKED")
	f.flags.obstruction = false
	assert(f.quantity("bag", "MAT-01") == 40 and f.quantity("bag", "MAT-03") == 15)
	assert(f.send("Build.PlaceDirect", { gridX = 0, gridZ = 0, rotation = 45, recipeId = "RECIPE-FAC-01" }).code == "BAD_REQUEST")
	local station = f.direct("RECIPE-FAC-01", 0, 0, 90)
	local build = assert(Building.read(f.world, station))
	assert(build.width == 1 and build.depth == 2 and build.x == 2 and build.z == 4 and build.cost["MAT-01"] == 16)
	assert(f.quantity("bag", "MAT-01") == 24 and f.quantity("bag", "MAT-03") == 9)
	place("BLOCKED")
	local storage = f.direct("RECIPE-FAC-14", 1, 0)
	local _, capacity = Inventory.readContainer(f.world, assert(Building.read(f.world, storage)).storageContainerId :: string)
	assert(capacity == 24)

	f.grant("bag", "FAC-07", 1, nil, { ["MAT-03"] = 12 })
	local kit = f.item("bag", "FAC-07")
	assert(f.send("Build.PlaceItem", { itemId = kit.itemId, gridX = 0, gridZ = 0, rotation = 0 }).code == "BLOCKED")
	assert(f.item("bag", "FAC-07").itemId == kit.itemId)
	local installed = f.install("FAC-07", 2, 0)
	assert(assert(Building.read(f.world, installed)).cost["MAT-03"] == 12)
	assert(f.quantity("bag", "MAT-03") == 9 and Inventory.readItem(f.world, kit.itemId) == nil)

	assert(f.send("Craft.Instant", { recipeId = "RECIPE-PRC-05" }).code == "INSUFFICIENT_ITEMS")
	f.grant("bag", "MAT-06", 2)
	assert(f.send("Craft.Instant", { recipeId = "RECIPE-PRC-01" }).code == "INVALID_TARGET")
	assert(f.send("Craft.Instant", { recipeId = "RECIPE-PRC-05" }).ok)
	assert(f.quantity("bag", "PRC-05") == 1 and f.quantity("bag", "MAT-06") == 0)
end

local function craftingRace()
	local f = fixture()
	f.settle()
	f.grant("bag", "MAT-01", 30)
	f.grant("bag", "MAT-03", 6)
	local station = f.direct("RECIPE-FAC-01", 0, 0)
	local chest = f.direct("RECIPE-FAC-14", 0, 1)
	local storage = assert(assert(Building.read(f.world, chest)).storageContainerId)
	f.move("bag", storage, "MAT-01", 1)
	f.at(station)
	f.flags.obstruction = true
	assert(f.send("Craft.Start", { stationId = station, recipeId = "RECIPE-PRC-01" }).code == "BLOCKED")
	f.flags.obstruction = false
	assert(f.send("Craft.Start", { stationId = station, recipeId = "RECIPE-PRC-02" }).code == "INVALID_TARGET")
	local first = f.start(station, "RECIPE-PRC-01")
	local work = assert(Crafting.readJob(f.world, station))
	assert(work.consumedFrom.bag["MAT-01"] == 1 and work.consumedFrom[storage]["MAT-01"] == 1)
	assert(f.quantity("bag", "MAT-01") == 0 and f.quantity(storage, "MAT-01") == 0)
	assert(f.send("Craft.Start", { stationId = station, recipeId = "RECIPE-PRC-01" }).code == "STATION_BUSY")
	f.grant("bag", "TOOL-01", 12)
	local den = f.send("Craft.Cancel", { stationId = station, jobId = first })
	assert(den.code == "INVENTORY_FULL" and Crafting.readJob(f.world, station) == work)
	assert(f.send("Inventory.Drop", { itemId = f.item("bag", "TOOL-01").itemId, quantity = 1 }).ok)
	f.advance(5000)
	local complete = assert((f.crafting.planStep(f.world, f.world.context(), station)))
	local cancel = assert((f.crafting.planCancel(f.world, f.world.context(), station, first)))
	f.commit(cancel, nil)
	local lost, conflict = f.world.commit(f.world.context(), complete)
	assert(lost == nil and conflict == "CONFLICT" and f.quantity("bag", "MAT-01") == 2)
	assert(Crafting.readJob(f.world, station) == nil and f.quantity("bag", "PRC-01") == 0)
	local second = f.start(station, "RECIPE-PRC-01")
	f.advance(5000)
	f.commit(f.crafting.planStep(f.world, f.world.context(), station))
	assert(f.send("Craft.Cancel", { stationId = station, jobId = second }).code == "INVALID_STATE")
	f.flags.position = { 60, 0, 0 }
	assert(f.claim(station, second).code == "OUT_OF_RANGE")
	f.at(station)
	local claim = assert((f.crafting.planClaim(f.world, f.world.context(), station, second)))
	assert(f.claim(station, second).ok and not f.world.commit(f.world.context(), claim))
	assert(f.quantity("bag", "PRC-01") == 1 and Crafting.readJob(f.world, station) == nil)
end

local function readyAndRepair()
	local f = fixture()
	f.settle()
	f.grant("bag", "FAC-03", 1, nil, { ["MAT-03"] = 10 })
	local bench = f.install("FAC-03", 0, 0)
	f.at(bench)
	f.grant("bag", "RANGED-03", 1, 70)
	f.grant("bag", "AMMO-03", 3)
	f.grant("bag", "MAT-03", 6)
	f.grant("bag", "MEC-01", 2)
	local gun = f.item("bag", "RANGED-03").itemId
	local reload: Operation = { kind = "RELOAD", itemId = gun, rounds = 3 }
	f.inventory({ reload })
	local function begin()
		local response = f.send("Craft.StartRepair", { stationId = bench, itemId = gun })
		assert(response.ok, response.code)
		return assert(assert(response.result).jobId)
	end
	local cancelled = begin()
	assert(assert(Inventory.readItem(f.world, gun)).location.kind == "CONTAINER")
	assert(f.item("input:" .. bench, "RANGED-03").itemId == gun and f.quantity("bag", "RANGED-03") == 0)
	local fire: Operation = { kind = "FIRE", itemId = gun, rounds = 1 }
	local blocked, err = Inventory.plan(f.world, { fire }, function() error("no allocation expected") end)
	assert(blocked == nil and err == "INVALID_TARGET")
	assert(f.send("Craft.Cancel", { stationId = bench, jobId = cancelled }).ok)
	assert(f.item("bag", "RANGED-03").durability == 70 and f.item("bag", "RANGED-03").loadedAmmo == 3)
	assert(f.quantity("bag", "MAT-03") == 6 and f.quantity("bag", "MEC-01") == 2)

	local repaired = begin()
	local job = assert(Crafting.readJob(f.world, bench))
	assert(job.remainingActiveMs == 8000 and f.quantity("bag", "MAT-03") == 3 and f.quantity("bag", "MEC-01") == 1)
	f.advance(7999)
	f.commit(f.crafting.planStep(f.world, f.world.context(), bench))
	assert(Crafting.readJob(f.world, bench) and f.item("input:" .. bench, "RANGED-03").durability == 70)
	f.advance(1)
	f.commit(f.crafting.planStep(f.world, f.world.context(), bench))
	assert(f.item("output:" .. bench, "RANGED-03").durability == 140)
	assert(f.claim(bench, repaired).ok)
	local restored = f.item("bag", "RANGED-03")
	assert(restored.itemId == gun and restored.loadedAmmo == 3 and restored.durability == 140)

	local wear: Operation = { kind = "WEAR", itemId = gun, by = 70 }
	f.inventory({ wear })
	begin()
	f.settle()
	local destroyed, failure, dropId = f.building.planDamage(f.world, f.world.context(), bench, 1000)
	f.commit(destroyed, failure)
	assert(Building.read(f.world, bench) == nil and Crafting.readJob(f.world, bench) == nil)
	local dropped = f.item(assert(dropId), "RANGED-03")
	assert(dropped.itemId == gun and dropped.loadedAmmo == 3 and dropped.durability == 70)
	assert(f.quantity("bag", "MAT-03") == 0 and f.quantity("bag", "MEC-01") == 0)
	assert(f.send("Loot.TakeAll", { sourceContainerId = dropId }).ok)
	assert(Inventory.readContainer(f.world, assert(dropId)) == nil and Resource.readDrop(f.world, assert(dropId)) == nil)
	assert(f.item("bag", "RANGED-03").itemId == gun)
end

local function fieldAndRemoval()
	local f = fixture()
	f.settle()
	f.grant("bag", "MAT-01", 12)
	local barrier = f.direct("RECIPE-FAC-06", 0, 0)
	f.at(barrier)
	f.commit(f.building.planDamage(f.world, f.world.context(), barrier, 100))
	assert(f.send("Build.BeginDemolish", { facilityId = barrier }).code == "INVALID_STATE")
	f.grant("bag", "TOOL-07", 1)
	local tool = f.item("bag", "TOOL-07")
	local select: Operation = { kind = "QUICKSLOT", index = 1, itemId = tool.itemId }
	f.inventory({ select })
	local function begin()
		local batch, denied, token = f.building.planBeginRepair(f.world, f.world.context(), barrier)
		f.commit(batch, denied)
		return assert(token)
	end
	local interrupted = begin()
	f.advance(2000)
	local hit: ChangeSet.Plan = { owner = "Player", writes = { { scope = "player", key = "lastHit", nextValue = 1 } } }
	f.commit({ expectedRevision = f.world.revision(), plans = { hit } }, nil)
	f.commit(f.building.planStepAction(f.world, f.world.context(), interrupted, true))
	assert(f.quantity("bag", "MAT-01") == 4 and f.item("bag", "TOOL-07").durability == 120)
	assert(assert(Building.read(f.world, barrier)).hp == 100)

	local released = begin()
	f.commit(f.building.planStepAction(f.world, f.world.context(), released, false))
	local step = begin()
	f.advance(4999)
	assert(f.building.planStepAction(f.world, f.world.context(), step, true) == nil)
	f.advance(1)
	f.commit(f.building.planStepAction(f.world, f.world.context(), step, true))
	assert(assert(Building.read(f.world, barrier)).hp == 200)
	assert(f.quantity("bag", "MAT-01") == 2 and f.item("bag", "TOOL-07").durability == 119)

	local response = f.send("Build.BeginDemolish", { facilityId = barrier })
	local demolish = assert(assert(response.result).actionToken)
	f.advance(2999)
	assert(f.building.planStepAction(f.world, f.world.context(), demolish, true) == nil)
	f.advance(1)
	local before, notSettled = f.building.planStepAction(f.world, f.world.context(), demolish, true)
	assert(before == nil and notSettled == "NOT_READY")
	f.settle()
	f.commit(f.building.planStepAction(f.world, f.world.context(), demolish, true))
	assert(f.quantity("bag", "MAT-01") == 8 and Building.read(f.world, barrier) == nil)
end

local function partialClaim()
	local f = fixture()
	f.settle()
	f.grant("bag", "FAC-02", 1, nil, { ["MAT-03"] = 20 })
	local station = f.install("FAC-02", 0, 0)
	f.at(station)
	f.grant("bag", "MAT-05", 2)
	f.grant("bag", "MAT-08", 1)
	f.grant("bag", "ELE-01", 49)
	f.grant("bag", "TOOL-01", 9)
	local job = f.start(station, "RECIPE-ELE-01")
	f.grant("bag", "TOOL-01", 2)
	f.advance(8000)
	f.commit(f.crafting.planStep(f.world, f.world.context(), station))
	local original = f.item("output:" .. station, "ELE-01").itemId
	local partial = f.claim(station, job)
	assert(partial.code == "PARTIAL" and partial.result and partial.result.acceptedQuantity == 1 and partial.result.remainingQuantity == 1)
	assert(f.item("output:" .. station, "ELE-01").itemId == original and f.quantity("bag", "ELE-01") == 50)
	assert(f.send("Craft.Start", { stationId = station, recipeId = "RECIPE-ELE-01" }).code == "STATION_BUSY")
	assert(f.send("Inventory.Drop", { itemId = f.item("bag", "TOOL-01").itemId, quantity = 1 }).ok)
	assert(f.claim(station, job).ok and Crafting.readJob(f.world, station) == nil)
	local remaining = assert(Inventory.readItem(f.world, original))
	assert(remaining.quantity == 1 and remaining.location.kind == "CONTAINER" and remaining.location.containerId == "bag")
end

local function powerSupplyAndRobotDrops()
	local f = fixture()
	f.settle()
	local cost = { ["MAT-03"] = 30, ["MEC-01"] = 6, ["ELE-02"] = 4 }
	f.grant("bag", "FAC-05", 2, nil, cost)
	local first = f.install("FAC-05", 0, 0)
	local second = f.install("FAC-05", 2, 0)
	f.grant("bag", "MAT-03", 72)
	f.grant("bag", "MEC-01", 8)
	f.grant("bag", "ELE-02", 4)
	f.grant("bag", "ELE-03", 2)
	f.at(first)
	local left = f.start(first, "RECIPE-BOT-01")
	f.at(second)
	local right = f.start(second, "RECIPE-BOT-01")
	f.advance(1000)
	local noDestroy, unsettled = f.building.planDamage(f.world, f.world.context(), second, 1000)
	assert(noDestroy == nil and unsettled == "NOT_READY")
	assert(f.crafting.planStep(f.world, f.world.context(), first) == nil)
	f.settle(false)
	assert(assert(Crafting.readJob(f.world, first)).status == "WAIT_POWER")
	assert(assert(Crafting.readJob(f.world, first)).remainingActiveMs == 60000)
	f.advance(30000)
	f.settle(true)
	assert(assert(Crafting.readJob(f.world, second)).status == "RUNNING")
	assert(assert(Crafting.readJob(f.world, second)).remainingActiveMs == 30000)
	f.advance(1000)
	f.settle(false)
	assert(assert(Crafting.readJob(f.world, second)).status == "WAIT_POWER")
	assert(assert(Crafting.readJob(f.world, second)).remainingActiveMs == 30000)
	f.advance(30000)
	f.settle(true)
	local leftItem = f.item("output:" .. first, "BOT-01")
	local rightItem = f.item("output:" .. second, "BOT-01")
	local leftId, rightId = assert(leftItem.robotId), assert(rightItem.robotId)
	assert(leftId ~= rightId and Inventory.readRobotLocation(f.world, leftId) == "JOB_OUTPUT")
	local robotIds = (f.world.read("robots", "ids") :: unknown) :: { string }
	assert(#robotIds == 2 and table.find(robotIds, leftId) and table.find(robotIds, rightId))
	assert((f.world.read("robots", "robot:" .. leftId) :: Value.Dictionary).hp == 100)
	assert(f.world.read("power", "robot:" .. rightId) == 100 * 60000)

	f.at(first)
	assert(f.claim(first, left).ok)
	f.grant("bag", "MAT-01", 15)
	f.flags.position = SPACE
	local chest = f.direct("RECIPE-FAC-14", 0, 2)
	local storage = assert(assert(Building.read(f.world, chest)).storageContainerId)
	f.move("bag", storage, "BOT-01", 1)
	f.move("bag", storage, "MAT-01", 3)
	local destroyed, denied, expiring = f.building.planDamage(f.world, f.world.context(), chest, 1000)
	local receipt = f.commit(destroyed, denied)
	local mixed = assert(expiring)
	assert(#receipt.events == 1 and receipt.events[1].id == mixed)
	assert(Inventory.readContainer(f.world, storage) == nil)
	assert(f.item(mixed, "BOT-01").itemId == leftItem.itemId and f.item(mixed, "MAT-01").quantity == 3)
	assert(assert(Resource.readDrop(f.world, mixed)).expiresAtMs == f.world.context().activeTimeMs + 600000)
	assert(f.quantity("bag", "MAT-01") == 0)
	local destroyedBench, err, robotDrop = f.building.planDamage(f.world, f.world.context(), second, 1000)
	f.commit(destroyedBench, err)
	local stranded = assert(robotDrop)
	assert(f.item(stranded, "BOT-01").itemId == rightItem.itemId)
	assert(Inventory.readContainer(f.world, "input:" .. second) == nil)
	assert(Inventory.readContainer(f.world, "output:" .. second) == nil)
	assert(f.claim(second, right).code == "INVALID_TARGET")

	f.advance(599999)
	assert(f.resource.planExpireDrop(f.world, f.world.context(), mixed) == nil)
	f.flags.position = { 2, 0, 10 }
	assert(f.send("Loot.TakeAll", { sourceContainerId = mixed }).ok)
	assert(Inventory.readContainer(f.world, mixed) == nil)
	assert(Inventory.readRobotLocation(f.world, leftId) == "CARRIED" and f.item("bag", "BOT-01").itemId == leftItem.itemId)
	assert((f.world.read("robots", "robot:" .. leftId) :: Value.Dictionary).hp == 100)
	assert(f.world.read("power", "robot:" .. leftId) == 100 * 60000)
	f.advance(1)
	assert(f.resource.planExpireDrop(f.world, f.world.context(), mixed) == nil)
	f.commit(f.resource.planExpireDrop(f.world, f.world.context(), stranded))
	assert(Inventory.readContainer(f.world, stranded) == nil and Inventory.readItem(f.world, rightItem.itemId) == nil)
	assert(Inventory.readRobotLocation(f.world, rightId) == nil)
	assert(f.world.read("robots", "robot:" .. rightId) == nil and f.world.read("power", "robot:" .. rightId) == nil)
	for _, id in (f.world.read("robots", "ids") :: unknown) :: { string } do assert(id ~= rightId) end
end

local function productionBufferDestruction()
	local f = fixture()
	f.settle()
	f.grant("bag", "FAC-11", 1, nil, { ["MAT-03"] = 20 })
	local producer = f.install("FAC-11", 0, 0)
	f.at(producer)
	f.commit(f.resource.planProductionCycle(f.world, f.world.context(), producer, 1))
	local container, _, used = f.resource.readProduction(f.world, producer)
	assert(container and used == 2)
	assert(f.send("Build.BeginDemolish", { facilityId = producer }).code == "BLOCKED")
	local hit, denied, drop = f.building.planDamage(f.world, f.world.context(), producer, 301)
	f.commit(hit, denied)
	assert(f.quantity(assert(drop), "MAT-01") == 2 and f.quantity("bag", "MAT-03") == 0)
	assert(f.world.read("resources", "production:" .. producer) == nil)
	assert(f.quantity(assert(container).containerId, "MAT-01") == 0)
end

local function actualGrowthFromLoot()
	local f = fixture()
	f.settle()
	local function gather(contentId: string, count: number)
		f.flags.rollContent = contentId
		f.flags.position = SPACE
		while f.quantity("bag", contentId) < count do
			local site = assert(Resource.readSite(f.world, SITE))
			if site.readyAtMs then
				local wait = site.readyAtMs - f.world.context().activeTimeMs
				if wait > 0 then f.advance(wait) end
				f.commit(f.resource.planRefill(f.world, f.world.context(), SITE))
			else
				local result = f.send("Loot.Open", { lootSiteId = SITE })
				assert(result.ok, result.code)
			end
			local handle = assert((f.resource.readLootSource(f.world, SITE)))
			local result = f.send("Loot.TakeAll", { sourceContainerId = handle })
			assert(result.ok and result.code ~= "PARTIAL", result.code)
		end
	end
	local function acquire(recipeId: string)
		for _, material in recipes[recipeId].materials do gather(material[1] :: string, material[2] :: number) end
	end
	local function craft(station: string, recipeId: string, powered: boolean?)
		acquire(recipeId)
		f.settle()
		f.at(station)
		local id = f.start(station, recipeId)
		f.advance(recipes[recipeId].durationMs)
		if powered then
			local hasGenerator, hasBattery = false, false
			for _, record in Building.powerFacilities(f.world, Crafting.powerDemand) do
				if record.definitionId == "FAC-17" and record.fuelContainerId then
					hasGenerator = f.quantity(record.fuelContainerId, "FUEL-01") > 0
				elseif record.definitionId == "FAC-19" then hasBattery = true end
			end
			assert(hasGenerator and hasBattery, "mock production requires the crafted power facilities and looted fuel")
			f.settle(true)
		else
			f.commit(f.crafting.planStep(f.world, f.world.context(), station))
		end
		assert(f.claim(station, id).ok)
	end

	assert(f.quantity("bag", "MAT-01") == 0)
	acquire("RECIPE-FAC-01")
	f.settle()
	local basic = f.direct("RECIPE-FAC-01", 0, 0)
	acquire("RECIPE-FAC-14")
	f.settle()
	local storage = f.direct("RECIPE-FAC-14", 0, 1)
	craft(basic, "RECIPE-FAC-02")
	f.settle()
	local machine = f.install("FAC-02", 2, 0)
	craft(machine, "RECIPE-MEC-01")
	craft(machine, "RECIPE-ELE-01")
	craft(machine, "RECIPE-FAC-17")
	f.settle()
	local generator = f.install("FAC-17", 0, 2)
	craft(machine, "RECIPE-FAC-19")
	f.settle()
	local battery = f.install("FAC-19", 2, 2)
	craft(machine, "RECIPE-FAC-20")
	f.settle()
	local charger = f.install("FAC-20", 3, 2)
	craft(basic, "RECIPE-FAC-05")
	f.settle()
	local robotBench = f.install("FAC-05", -2, 0)
	gather("FUEL-01", 1)
	local fuel = assert(assert(Building.read(f.world, generator)).fuelContainerId)
	f.move("bag", fuel, "FUEL-01", 1)
	craft(robotBench, "RECIPE-BOT-01", true)
	craft(robotBench, "RECIPE-BOT-03", true)
	local worker, defender = f.item("bag", "BOT-01"), f.item("bag", "BOT-03")
	assert(worker.robotId and defender.robotId and worker.robotId ~= defender.robotId)
	assert(Inventory.readRobotLocation(f.world, worker.robotId) == "CARRIED")
	assert(Inventory.readRobotLocation(f.world, defender.robotId) == "CARRIED")
	assert(Building.read(f.world, battery) and Building.read(f.world, charger) and Building.read(f.world, storage))
end

buildingAndInstant()
craftingRace()
partialClaim()
readyAndRepair()
fieldAndRemoval()
powerSupplyAndRobotDrops()
productionBufferDestruction()
actualGrowthFromLoot()
print("PROTO-04 passed: 8 scenario groups (CT-02/03/06, actual loot/craft/install path, mocked C power and robot plans).")
