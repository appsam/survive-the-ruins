--!strict

local Building = require("@game/ServerScriptService/Server/services/BuildingService")
local Crafting = require("@game/ServerScriptService/Server/services/CraftingService")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Robot = require("@game/ServerScriptService/Server/services/RobotService")
local fixture = require("./robot_spec")

-- Placement, demolition and facility retirement are outside the field repair action.
local function unused(): never error("unexpected facility port") end
type RepairRecipe = { contentId: string, maxValue: number, fullLossMaterials: { { string | number } }, fullLossWrenchMs: number }

local count = 0
for _, recipe in Data.repair.repairs do
	local row = (recipe :: unknown) :: RepairRecipe
	local id = row.contentId
	if string.sub(id, 1, 4) ~= "BOT-" then continue end
	local f = fixture()
	local world, ctx = f.world, f.world.context
	local repair: Building.RobotRepair = Robot.newRepairPort(world)
	local serial, distance = 0, 4
	local building = Building.new({
		robotRepair = repair, newId = function() serial += 1; return "field-" .. serial end,
		playerPosition = function() return { distance, 0, 0 } end, access = function() return nil end,
		placement = function() return unused(), nil end, dropPosition = unused,
		planRetireStation = Crafting.planRetireStation, planDisconnect = Power.planDisconnect,
		resource = { planDrop = function() return unused(), nil, nil end,
			planRetireProduction = function() return unused(), nil end },
	})
	local item = f.create(id, id, { x = 0, y = 0, z = 0 })
	if f.read(id).enabled then f.send("Stop", { robotId = id }) end
	local max = row.maxValue
	f.commit(assert((f.service.planDamage(ctx(), id, 1))))
	local function grant(content: string, quantity: number)
		local op: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = content, quantity = quantity }
		f.inventory({ op })
	end
	local function quantity(content: string): number
		local n = 0
		for _, ref in assert((Inventory.readContainer(world, "bag"))).orderedSlotItemRefs do
			local entry = assert(Inventory.readItem(world, ref))
			if entry.contentId == content then n += entry.quantity end
		end
		return n
	end
	grant("TOOL-07", 1)
	local wrench = assert((Inventory.readContainer(world, "bag"))).orderedSlotItemRefs[1]
	local equip: Inventory.Operation = { kind = "QUICKSLOT", index = 1, itemId = wrench }
	f.inventory({ equip })
	local durability = assert(assert(Inventory.readItem(world, wrench)).durability)
	distance = 4.01
	assert(select(2, building.planBeginRepair(world, ctx(), id)) == "OUT_OF_RANGE")
	distance = 4
	local function begin(): string
		local plan, err, token = building.planBeginRepair(world, ctx(), id)
		assert(plan, tostring(err))
		f.commit(plan)
		return assert(token)
	end
	local function finish(token: string)
		f.timeBy(row.fullLossWrenchMs)
		return assert((building.planStepAction(world, ctx(), token, true)))
	end
	-- Insufficient materials cancels the hold without wrench wear or HP restoration.
	f.commit(finish(begin()))
	assert(f.read(id).hp == max - 1 and assert(Inventory.readItem(world, wrench)).durability == durability)
	local materials = Building.materials(row.fullLossMaterials, 2, max)
	for content, n in materials do grant(content, n) end
	local interrupted = begin()
	local stale = finish(interrupted)
	f.commit(assert((f.service.planDamage(ctx(), id, 1))))
	local receipt, failure = world.commit(ctx(), stale)
	assert(not receipt and failure == "CONFLICT")
	f.commit(finish(interrupted))
	assert(f.read(id).hp == max - 2 and assert(Inventory.readItem(world, wrench)).durability == durability)

	if id == "BOT-03" then
		-- Same-coordinate re-deploy and a start/stop cycle can restore every public hold field except the revision.
		local recalled = begin()
		f.send("BeginRecall", { robotId = id })
		assert(not repair.readStopped(world, id))
		f.tick(id, Data.rules.robot.recallHoldMs)
		assert(Inventory.readRobotLocation(world, id) == "CARRIED")
		f.send("Place", { robotItemId = item, position = { 0, 0, 0 } })
		f.send("Stop", { robotId = id })
		f.commit(finish(recalled))
		assert(f.read(id).hp == max - 2)
		local restarted = begin()
		f.send("Start", { robotId = id })
		assert(not repair.readStopped(world, id))
		f.send("Stop", { robotId = id })
		f.commit(finish(restarted))
		assert(f.read(id).hp == max - 2)
		f.send("Configure", { robotId = id, mode = "FOLLOW" })
		local moved = begin()
		f.send("Start", { robotId = id })
		f.controls.player = { x = 20, y = 0, z = 0 }
		f.tick(id)
		local beforeMove = assert(f.read(id).repairRevision)
		for _ = 1, 2 do f.tick(id) end
		assert(assert(f.read(id).repairRevision) > beforeMove)
		local pos = assert(f.read(id).position)
		assert(pos.x > 0 and not repair.readStopped(world, id))
		f.controls.player = pos
		f.send("Stop", { robotId = id })
		f.commit(finish(moved))
		assert(f.read(id).hp == max - 2)
		distance = pos.x
	end
	for content, n in materials do assert(quantity(content) == n) end
	local complete = begin()
	-- An unrelated committed change during the hold must allow normal completion.
	grant("MAT-01", 1)
	local energy = f.energy(id)
	local batch = finish(complete)
	local owners: { [string]: boolean } = {}
	for _, plan in batch.plans do owners[plan.owner] = true end
	assert(owners.Building and owners.Inventory and owners.Robot)
	f.commit(batch)
	assert(f.read(id).hp == max and f.energy(id) == energy and select(2, Inventory.readRobotLocation(world, id)) == item)
	assert(assert(Inventory.readItem(world, wrench)).durability == durability - 1)
	for content in materials do assert(quantity(content) == 0) end
	assert(not world.commit(ctx(), batch) and not building.planStepAction(world, ctx(), complete, true))
	if id == "BOT-01" then
		f.commit(assert((f.service.planDamage(ctx(), id, 2))))
		for content, n in materials do grant(content, n) end
		local destroyed = begin()
		f.commit(assert((f.service.planDamage(ctx(), id, max))))
		f.commit(finish(destroyed))
		assert(f.read(id).hp == 0 and Inventory.readRobotLocation(world, id) == "DESTROYED")
		assert(assert(Inventory.readItem(world, wrench)).durability == durability - 1)
		for content, n in materials do assert(quantity(content) == n) end
	end
	count += 1
end
assert(count == 6)
print("[RobotRepair overlay] 6/6 real Building, Robot and Inventory plans: 4-stud range, holds, interruption, atomic payment/wear/HP and replay passed")
