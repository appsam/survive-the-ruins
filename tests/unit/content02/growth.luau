--!strict

-- This route starts empty and uses only ordinary rolled loot. World time and geometry are local test inputs.
local Harness = require("./EconomyWorld")
local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Building = require("@game/ServerScriptService/Server/services/BuildingService")
local Crafting = require("@game/ServerScriptService/Server/services/CraftingService")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Robot = require("@game/ServerScriptService/Server/services/RobotService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

local f = Harness.new()
local ctx = f.world.context
local pickups, opened = 0, 0
local function dispatch(command: Protocol.Command)
	local d = f.resource.planCommand(ctx(), command, f.world)
	if d.kind == "WRITE" then
		f.commit(d.batch, nil)
	else
		assert(d.kind == "READ", command.command)
	end
end
local function gather(content: string, amount: number)
	f.flags.position = { 0, 0, 0 }
	for _ = 1, 30 do
		for _, site in Data.mapLootSiteRefs.sites do
			local missing = amount - f.quantity("bag", content)
			if missing <= 0 then
				return
			end
			local state = assert(f.resource.readSite(f.world, site.id))
			if state.readyAtMs then
				if state.readyAtMs > ctx().activeTimeMs then
					continue
				end
				f.commit(f.resource.planRefill(f.world, ctx(), site.id))
			end
			local handle, container = f.resource.readLootSource(f.world, site.id)
			if not handle then
				dispatch({ v = 1, seq = 1, runId = "run", sessionNonce = "n", command = "Loot.Open", payload = {
					lootSiteId = site.id,
				} })
				handle, container = f.resource.readLootSource(f.world, site.id)
				opened += 1
			end
			local item = f.findItem(assert(container).containerId, content)
			if item then
				dispatch({
					v = 1,
					seq = 1,
					runId = "run",
					sessionNonce = "n",
					command = "Loot.Take",
					payload = {
						sourceContainerId = assert(handle),
						itemId = item.itemId,
						quantity = math.min(missing, item.quantity),
					},
				})
				pickups += 1
			end
		end
		if f.quantity("bag", content) >= amount then
			return
		end
		-- Clear searched floor slots through real pickup/discard so their next generation can roll.
		local cleared = 0
		for _, site in Data.mapLootSiteRefs.sites do
			if site.kind ~= "FLOOR" then
				continue
			end
			local handle, chest = f.resource.readLootSource(f.world, site.id)
			if not handle or not chest then
				continue
			end
			local original = assert(Inventory.readItem(f.world, chest.orderedSlotItemRefs[1]))
			dispatch({
				v = 1,
				seq = 1,
				runId = "run",
				sessionNonce = "n",
				command = "Loot.TakeAll",
				payload = { sourceContainerId = handle },
			})
			local carry = assert(f.findItem("bag", original.contentId))
			dispatch({
				v = 1,
				seq = 1,
				runId = "run",
				sessionNonce = "n",
				command = "Inventory.Drop",
				payload = { itemId = carry.itemId, quantity = math.min(original.quantity, carry.quantity) },
			})
			cleared += 1
			if cleared == 48 then
				break
			end
		end
		f.advance(Data.loot.refillMs)
	end
	error("insufficient ordinary loot in route: " .. content)
end
local function acquire(content: string)
	for _, pair in Harness.recipes[content].materials do
		gather(pair[1] :: string, pair[2] :: number)
	end
	f.settle()
end
local function craft(station: string, content: string)
	acquire(content)
	f.at(station)
	local row = Harness.recipes[content]
	local batch, code, job = f.craft.planStart(f.world, ctx(), station, row.id)
	f.commit(batch, code)
	f.finish(station, assert(job), row.durationMs)
end
assert(#assert((Inventory.readContainer(f.world, "bag"))).orderedSlotItemRefs == 0)
acquire("FAC-01")
local basic = f.place("FAC-01", 0, 0)
acquire("FAC-14")
local storage = f.place("FAC-14", 0, 1)
craft(basic, "FAC-02")
local machine = f.place("FAC-02", 2, 0)
craft(machine, "MEC-01")
craft(machine, "ELE-01")
craft(machine, "FAC-17")
local generator = f.place("FAC-17", 0, 2)
craft(machine, "FAC-19")
local battery = f.place("FAC-19", 2, 2)
craft(machine, "FAC-20")
local charger = f.place("FAC-20", 3, 2)
craft(basic, "FAC-05")
local bench = f.place("FAC-05", -2, 0)
gather("FUEL-01", 1)
f.settle()
f.at(generator)
local fuel, err = Power.planTransferFuel(f.world, ctx(), function(read)
	return Building.powerFacilities(read, Crafting.powerDemand)
end, {
	check = function(context, box)
		return f.building.checkAccess(f.world, context, box.ownerRef, Data.rules.craft.accessStuds)
	end,
}, generator, "DEPOSIT", 1, f.newId)
f.commit(fuel, err)
for _, content in { "BOT-01", "BOT-03" } do
	craft(bench, content)
	local id = assert(assert(f.findItem("bag", content)).robotId)
	assert(Inventory.readRobotLocation(f.world, id) == "CARRIED")
	assert(assert(Robot.readRobot(f.world, id)).hp > 0 and Power.readRobotEnergy(f.world, id, content) > 0)
end
assert(Building.read(f.world, storage) and Building.read(f.world, charger) and Power.readBattery(f.world, battery) > 0)
print(
	"CONTENT-02 growth PASS",
	opened,
	"ordinary sites opened,",
	pickups,
	"pickups,",
	ctx().activeTimeMs,
	"active ms; FAC-01/14/02/17/19/20/05, processing, BOT-01/03, battery units",
	Power.readBattery(f.world, battery)
)
