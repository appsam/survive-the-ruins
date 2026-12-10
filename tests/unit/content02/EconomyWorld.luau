--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Building = require("@game/ServerScriptService/Server/services/BuildingService")
local Crafting = require("@game/ServerScriptService/Server/services/CraftingService")
local Resource = require("@game/ServerScriptService/Server/services/ResourceService")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Robot = require("@game/ServerScriptService/Server/services/RobotService")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

type Code = Protocol.Code
type Batch = ChangeSet.Batch
type Recipe = {
	id: string,
	outputId: string,
	outputQuantity: number,
	materials: { { string | number } },
	mode: string,
	stationTypeId: string?,
	durationMs: number,
	blueprintId: string?,
	unlockBossId: string?,
}
local recipes: { [string]: Recipe } = {}
for _, row in Data.recipes.recipes do
	recipes[row.outputId] = (row :: unknown) :: Recipe
end
local outputs: { [string]: { string } } = {}
for _, row in Data.content.definitions do
	local stats = (row.stats :: unknown) :: { outputContentIds: { string }? }
	if stats.outputContentIds then
		outputs[row.id] = stats.outputContentIds
	end
end
type Creator = typeof(Robot.planCreate)
type Options = {
	restore: Coordinator.WorldSnapshot?,
	indoorClear: ((Coordinator.ReadPort, Resource.Target) -> boolean)?,
	createRobot: Creator?,
	pick: ((string, string, number) -> (number, number) -> number)?,
	robotRepair: Building.RobotRepair?,
}

local function new(options: Options?)
	local now, serial = 0, 0
	local flags = { position = { 0, 0, 0 }, blocked = false, blueprint = "" }
	local function newId(): string
		serial += 1
		return (if options and options.restore then "rejoin-" else "eco-") .. serial
	end
	local restore = if options then options.restore else nil
	local world = World.new({
		restore = restore,
		binding = {
			worldId = "eco",
			runId = "run",
			worldOwnerUserId = 81,
			sessionNonce = if restore then "rejoined" else "n",
			leaseId = "lease",
			leaseEpoch = 1,
		},
		rules = Data.rules.world,
		expansion = Data.rules.expansion,
		spawn = { x = 0, y = 0, z = 0 },
		nowMs = function()
			return now
		end,
		computePath = function()
			return nil
		end,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local function commit(b: Batch?, code: Code?)
		assert(b, tostring(code))
		local receipt, failure = world.commit(world.context(), b)
		assert(receipt, tostring(failure))
	end
	local function inventory(ops: { Inventory.Operation })
		commit(Inventory.plan(world, ops, newId))
	end
	if not restore then
		inventory({ Inventory.openBag(81) })
	end
	local function gate(): Code?
		return if flags.blocked then "BLOCKED" else nil
	end
	local resource = Resource.new({
		newId = newId,
		interactionRangeStuds = Data.rules.craft.accessStuds,
		indoorRefillClear = if options then options.indoorClear else nil,
		outdoorFloorIds = { "qa-outdoor" },
		randomForGeneration = if options and options.pick
			then options.pick
			else function(_: string, id: string, gen: number)
				local n = 81 + gen
				for i = 1, #id do
					n = (n * 31 + string.byte(id, i)) % 2147483647
				end
				return function(lo: number, hi: number)
					n = n * 48271 % 2147483647
					return lo + n % (hi - lo + 1)
				end
			end,
		sitePosition = function()
			return { 0, 0, 0 }
		end,
		actorPosition = function()
			return flags.position
		end,
		access = gate,
		spawnClear = function()
			return true
		end,
		dropClear = function()
			return true
		end,
		dropPosition = function()
			return flags.position
		end,
		robotAccess = gate,
		storagePosition = function()
			return nil
		end,
		producer = function(read, id)
			local f = Building.read(read, id)
			if f == nil or not outputs[f.definitionId] then
				return nil
			end
			return {
				definitionId = f.definitionId,
				position = { f.x, f.y, f.z },
				contentId = f.productionId or outputs[f.definitionId][1],
			}
		end,
	})
	local building = Building.new({
		newId = newId,
		resource = resource,
		robotRepair = if options then options.robotRepair else nil,
		planRetireStation = Crafting.planRetireStation,
		planDisconnect = Power.planDisconnect,
		access = gate,
		playerPosition = function()
			return flags.position
		end,
		placement = function()
			return 0, gate()
		end,
		dropPosition = function(_, f)
			return { f.x, f.y, f.z }
		end,
	})
	local craft = Crafting.new({
		newId = newId,
		building = building,
		planCreateRobot = if options and options.createRobot then options.createRobot else Robot.planCreate,
		unlocked = function(_, _, boss, blueprint)
			return blueprint == flags.blueprint and boss == recipes[string.sub(blueprint, 4)].unlockBossId
		end,
	})
	local function settle()
		while not Building.powerSettled(world, world.context()) do
			local power, code, supply = Power.planSupply(world, world.context(), function(read)
				return Building.powerFacilities(read, Crafting.powerDemand)
			end, function()
				return {}
			end)
			assert(power, tostring(code))
			commit(craft.planPowerSlice(world, world.context(), power, supply))
		end
	end
	local function advance(ms: number)
		now += ms
		assert(world.step())
	end
	local function findItem(container: string, content: string): Inventory.Item?
		local c = Inventory.readContainer(world, container)
		if c then
			for _, id in c.orderedSlotItemRefs do
				local item = assert(Inventory.readItem(world, id))
				if item.contentId == content then
					return item
				end
			end
		end
		return nil
	end
	local function quantity(container: string, content: string): number
		local n, c = 0, Inventory.readContainer(world, container)
		if c then
			for _, id in c.orderedSlotItemRefs do
				local item = assert(Inventory.readItem(world, id))
				if item.contentId == content then
					n += item.quantity
				end
			end
		end
		return n
	end
	local function grant(content: string, n: number, dur: number?, cost: { [string]: number }?)
		local grantOp: Inventory.Grant =
			{ kind = "GRANT", to = "bag", contentId = content, quantity = n, initialDurability = dur, cost = cost }
		inventory({ grantOp })
	end
	local function place(content: string, x: number, z: number): string
		local grid = { gridX = x, gridZ = z, rotation = 0 }
		flags.position = { x * 4 + 2, 0, z * 4 + 2 }
		local b: Batch?, code: Code?, id: string?
		if recipes[content].mode == "DIRECT_PLACEMENT" then
			b, code, id = building.planPlaceDirect(world, world.context(), recipes[content].id, grid)
		else
			b, code, id = building.planPlaceItem(world, world.context(), assert(findItem("bag", content)).itemId, grid)
		end
		commit(b, code)
		return assert(id)
	end
	local function at(id: string)
		local f = assert(Building.read(world, id))
		flags.position = { f.x, f.y, f.z }
	end
	local function prepared(content: string, x: number, z: number): string
		local row = recipes[content]
		if row.mode == "DIRECT_PLACEMENT" then
			for _, pair in row.materials do
				grant(pair[1] :: string, pair[2] :: number)
			end
		else
			grant(content, 1, nil, Building.materials(row.materials, 1, 1))
		end
		return place(content, x, z)
	end
	local function finish(station: string, job: string, ms: number)
		advance(ms)
		settle()
		local b, code = craft.planStep(world, world.context(), station)
		assert(code == nil, tostring(code))
		if b then
			commit(b, nil)
		end
		commit(craft.planClaim(world, world.context(), station, job))
	end
	settle()
	return {
		world = world,
		building = building,
		resource = resource,
		craft = craft,
		flags = flags,
		commit = commit,
		inventory = inventory,
		settle = settle,
		advance = advance,
		findItem = findItem,
		quantity = quantity,
		grant = grant,
		place = place,
		prepared = prepared,
		at = at,
		finish = finish,
		newId = newId,
	}
end
return { new = new, recipes = recipes }
