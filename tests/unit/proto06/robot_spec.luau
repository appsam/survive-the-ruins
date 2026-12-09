--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Robot = require("@game/ServerScriptService/Server/services/RobotService")
local WorldService = require("@game/ServerScriptService/Server/services/WorldService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")
local Schema = require("@game/ServerScriptService/Server/persistence/SaveSchema")
local Codec = require("@game/ServerScriptService/Server/persistence/Codec")
local CommandSchema = require("@game/ServerScriptService/Server/security/CommandSchema")
local SpatialIndex = require("@game/ServerScriptService/Server/simulation/SpatialIndex")
local PathQueue = require("@game/ServerScriptService/Server/simulation/PathQueue")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

type Point = SpatialIndex.Point
type Batch = ChangeSet.Batch
local E = Power.unitsPerE

local function point(x: number, z: number?): Point return { x = x, y = 0, z = z or 0 } end

local function append(left: Batch, right: Batch)
	assert(left.expectedRevision == right.expectedRevision)
	for _, plan in right.plans do table.insert(left.plans, plan) end
end

local function fixture(restore: Coordinator.WorldSnapshot?)
	local time, serial = if restore then 900000 else 0, 0
	local controls = {
		player = point(0), storage = true, nodeVisible = true, barrierVisible = true,
		enemy = (nil :: Point?), wall = false, deferPaths = false, longDelivery = false,
		nodePoint = point(10), boxPoint = point(0), drop = (nil :: string?),
	}
	local held: { () -> () } = {}
	local paths = 0
	local stations: { Robot.Station } = {}
	local facilities: { Power.Facility } = {}
	local function newId(): string
		serial += 1
		return (if restore then "restored-" else "fixture-") .. serial
	end
	local world = WorldService.new({
		binding = { worldId = "world-test", runId = "run-test", worldOwnerUserId = 21,
			sessionNonce = if restore then "nonce-restored" else "nonce-test", leaseId = if restore then "other" else "lease-test",
			leaseEpoch = if restore then 2 else 1 },
		spawn = point(0), nowMs = function() return time end, restore = restore, rules = Data.rules.world,
		expansion = Data.rules.expansion,
		computePath = function(from: Point, to: Point, done: PathQueue.Complete)
			paths += 1
			local route: { PathQueue.Waypoint } = {}
			if controls.longDelivery and from.x == 10 and to.x == 0 then
				table.insert(route, { point = point(0, 130), jump = false })
			end
			table.insert(route, { point = to, jump = false })
			if controls.deferPaths then
				table.insert(held, function() done(route) end)
			else
				done(route)
			end
			return nil
		end,
	})
	local function commit(change: Batch)
		local receipt, err = world.commit(world.context(), change)
		assert(receipt, tostring(err))
	end
	local function change(scope: ChangeSet.Scope, key: string, nextValue: Value.Data): Batch
		return { expectedRevision = world.revision(), plans = {
			{ owner = ChangeSet.owners[scope], writes = {
				{ scope = scope, key = key, expected = world.read(scope, key), nextValue = nextValue },
			} },
		} }
	end
	local function inventory(operations: { Inventory.Operation })
		local plan, err = Inventory.plan(world, operations, newId)
		assert(plan, tostring(err))
		commit(plan)
	end
	local function wallBetween(from: Point, to: Point): boolean
		return controls.wall and ((from.x < 5 and to.x >= 5) or (from.x >= 5 and to.x < 5))
	end
	local ports: Robot.Ports = {
		newId = newId, player = function() return controls.player end, placeable = function() return true end,
		traversable = function(_, from, to) return not wallBetween(from, to) end,
		visible = function(_, from, to) return not wallBetween(from, to) end,
		nodes = function(read, content)
			local left = read.read("resources", "remaining")
			if controls.nodeVisible and content == "MAT-01" and type(left) == "number" and left > 0 then
				return { { id = "lumber", generation = "generation-1", point = controls.nodePoint, contentId = content } }
			end
			return {}
		end,
		harvest = function(read, _, node, damage, capacity)
			local left = read.read("resources", "remaining")
			assert(node.generation == "generation-1" and node.id == "lumber" and damage == 15)
			assert(type(left) == "number" and left > 0)
			local moved = math.min(left, capacity)
			if moved == 0 then return nil, nil, "INVENTORY_FULL" end
			return change("resources", "remaining", left - moved), { contentId = node.contentId, quantity = moved }, nil
		end,
		storage = function(_, id)
			return if controls.storage and id == "box" then { containerId = "box", point = controls.boxPoint } else nil
		end,
		enemies = function(read)
			local hp = read.read("enemies", "zombie")
			local enemy = controls.enemy
			return if enemy and type(hp) == "number" and hp > 0 then { { id = "zombie", point = enemy } } else {}
		end,
		hitEnemy = function(read, _, id, damage)
			local hp = read.read("enemies", id)
			if type(hp) ~= "number" or hp <= 0 then return nil, "INVALID_TARGET" end
			return change("enemies", id, math.max(0, hp - damage)), nil
		end,
		stations = function() return stations end,
		barrier = function(_, id)
			return if controls.barrierVisible and id == "A" then { point = point(2), workPoints = { point(0), point(0, 2) } } else nil
		end,
		cargoDrop = function(_, context, drop, at, expiry)
			assert(expiry == 600000)
			return change("resources", "drop", { id = drop, expiresAt = context.activeTimeMs + expiry, x = at.x }), nil
		end,
	}
	local service = Robot.new(world, ports)
	local function resume()
		assert(world.transition(world.context(), "ACTIVE"))
	end
	local function timeBy(ms: number)
		time += ms
		assert(world.step())
	end
	local function read(id: string): Robot.Record return assert(Robot.readRobot(world, id)) end

	local function command(name: string, payload: Value.Dictionary): (Batch?, Protocol.Code?, Protocol.PublicResult?)
		local ctx = world.context()
		local parsed = assert((CommandSchema.parse({ v = Protocol.VERSION, sessionNonce = ctx.sessionNonce,
			runId = ctx.runId, seq = 1, command = name, payload = payload })))
		return service.planCommand(ctx, parsed.command)
	end
	local function send(name: string, payload: Value.Dictionary): Protocol.PublicResult?
		local plan, err, result = command("Robot." .. name, payload)
		assert(plan, tostring(err))
		commit(plan)
		return result
	end
	local function step(id: string)
		local plan, err = service.planStep(world.context(), id)
		if plan then commit(plan) else assert(err == nil, tostring(err)) end
	end
	local function tick(id: string, ms: number?)
		timeBy(ms or 200)
		step(id)
	end
	local function settle()
		local n = 0
		while true do
			local plan, err = service.planPower(world.context(), function() return facilities end)
			assert(not err, tostring(err))
			if plan == nil then return end
			commit(plan)
			n += 1
			assert(n < 5000, "power cursor did not converge")
		end
	end
	resume()
	if restore == nil then
		local open: Inventory.Open = { kind = "OPEN", containerKind = "STORAGE", containerId = "box",
			ownerRef = "store", definitionId = "FAC-14" }
		inventory({ Inventory.openBag(21), open })
	end
	local function create(definitionId: string, id: string, at: Point?): string
		local created = assert((Robot.planCreate(world, id, definitionId)))
		local grant: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = definitionId, quantity = 1, robotId = id }
		append(created, assert((Inventory.plan(world, { grant }, newId))))
		commit(created)
		local location, item = Inventory.readRobotLocation(world, id)
		assert(location == "CARRIED" and item)
		assert(Robot.planCreate(world, id, definitionId) == nil)
		if at then
			send("Place", { robotItemId = item, position = { at.x, at.y, at.z } })
		end
		return item
	end

	local function useEnergy(id: string, moveMs: number, activeMs: number)
		local plan, err = Power.planConsumeRobot(world, id, read(id).definitionId, moveMs, activeMs)
		assert(plan, tostring(err))
		commit({ expectedRevision = world.revision(), plans = { plan } })
	end

	return {
		world = world, service = service, controls = controls, held = held, stations = stations, facilities = facilities,
		inventory = inventory, command = command, send = send, resume = resume, change = change,
		timeBy = timeBy, tick = tick, step = step, settle = settle, read = read, create = create, commit = commit,
		useEnergy = useEnergy, pathCount = function() return paths end,
		energy = function(id: string) return Power.readRobotEnergy(world, id, read(id).definitionId) end,
	}
end

type Fixture = typeof(fixture())

local function configureHarvest(f: Fixture, id: string)
	f.send("Configure", { robotId = id, mode = "HARVEST", resourceId = "MAT-01", storageId = "box" })
	f.send("Start", { robotId = id })
end

local function contents(f: Fixture, container: string): number
	local stored = assert((Inventory.readContainer(f.world, container)))
	local total = 0
	for _, id in stored.orderedSlotItemRefs do total += assert(Inventory.readItem(f.world, id)).quantity end
	return total
end

local function workAndDelivery()
	local f = fixture()
	f.create("BOT-01", "worker-a", point(0))
	f.create("BOT-01", "worker-b", point(0))
	configureHarvest(f, "worker-a")
	configureHarvest(f, "worker-b")
	f.commit(f.change("resources", "remaining", 8))
	f.controls.longDelivery = true
	f.tick("worker-a")
	assert(f.read("worker-a").activity == "NO_PATH" and f.world.read("robots", "node:lumber") == nil)
	f.controls.longDelivery = false
	f.tick("worker-a")
	f.step("worker-b")
	assert(f.read("worker-a").nodeId == "lumber" and f.read("worker-b").nodeId == nil)
	assert(assert(f.read("worker-a").position).x == 0 and f.energy("worker-a") == 100 * E)
	f.tick("worker-a")
	assert(math.abs(assert(f.read("worker-a").position).x - 2.4) < 0.00001)
	assert(f.energy("worker-a") == 100 * E - 800)
	for _ = 1, 4 do f.tick("worker-a") end
	assert(f.read("worker-a").activity == "WORKING")
	f.timeBy(1000)
	local grant, err = f.service.planStep(f.world.context(), "worker-a")
	assert(grant and err == nil)
	local replay = assert((f.service.planStep(f.world.context(), "worker-a")))
	f.commit(grant)
	local rejected, reason = f.world.commit(f.world.context(), replay)
	assert(not rejected and reason == "CONFLICT")
	assert(f.world.read("resources", "remaining") == 0 and contents(f, "cargo:worker-a") == 8)
	assert(contents(f, "cargo:worker-b") == 0 and f.world.read("robots", "node:lumber") == nil)
	assert(f.energy("worker-a") == 100 * E - 2400 - 5000)

	-- A filled box, a changed filter and destruction leave the same item in cargo.
	local fill: Inventory.Grant = { kind = "GRANT", to = "box", contentId = "MAT-02", quantity = 1200 }
	f.inventory({ fill })
	f.tick("worker-a")
	assert(f.read("worker-a").activity == "WAIT_STORAGE")
	f.controls.storage = false
	f.tick("worker-a")
	assert(contents(f, "cargo:worker-a") == 8)
	f.controls.storage = true
	local clear: Inventory.Operation = { kind = "CONSUME", sources = { "box" }, materials = { ["MAT-02"] = 50 } }
	local filter: Inventory.Operation = { kind = "FILTER", containerId = "box", allowed = { "MAT-02" } }
	f.inventory({ clear, filter })
	f.tick("worker-a")
	assert(f.read("worker-a").activity == "WAIT_STORAGE")
	local allow: Inventory.Operation = { kind = "FILTER", containerId = "box", allowed = { "MAT-01" } }
	f.inventory({ allow })
	f.controls.player = assert(f.read("worker-a").position)
	f.send("Stop", { robotId = "worker-a" })
	for _ = 1, 4 do f.tick("worker-a") end
	assert(contents(f, "cargo:worker-a") == 8 and f.read("worker-a").activity == "MANUAL_STOP")
	f.send("Start", { robotId = "worker-a" })
	for _ = 1, 5 do f.tick("worker-a") end
	assert(contents(f, "cargo:worker-a") == 0 and contents(f, "box") == 1158)
	print("[PROTO06] Mock path work/delivery with real reservation, Inventory, Power and revision checks passed")
end

local function movementAndCombat()
	local f = fixture()
	f.create("BOT-03", "guard", point(0))
	f.controls.enemy = point(10)
	f.commit(f.change("enemies", "zombie", 40))
	f.controls.wall = true
	for _ = 1, 8 do f.tick("guard") end
	assert(assert(f.read("guard").position).x < 5 and f.world.read("enemies", "zombie") == 40)
	f.controls.wall = false
	for _ = 1, 8 do f.tick("guard") end
	assert(f.world.read("enemies", "zombie") == 20)
	f.tick("guard", 1000)
	assert(f.world.read("enemies", "zombie") == 0)
	assert(f.energy("guard") == 150 * E - 1600 - 16000)
	f.controls.player = assert(f.read("guard").position)
	f.send("Configure", { robotId = "guard", mode = "FOLLOW" })
	f.send("Start", { robotId = "guard" })
	local before = assert(f.read("guard").position).x
	f.controls.player = point(before + 20)
	f.tick("guard")
	f.tick("guard")
	assert(math.abs(assert(f.read("guard").position).x - before - 4.4) < 0.00001)
	assert(f.energy("guard") == 150 * E - 2400 - 16000)
	for _ = 1, 6 do f.tick("guard") end
	local gap = f.controls.player.x - assert(f.read("guard").position).x
	assert(gap >= 6 - 1e-6 and gap <= 6 + 1e-6)
	local stopped = assert(f.read("guard").position).x
	f.controls.player = point(stopped + 9)
	f.tick("guard")
	assert(assert(f.read("guard").position).x == stopped)
	f.controls.player = point(stopped + 8)
	f.send("Configure", { robotId = "guard", mode = "DEFEND" })
	assert(assert(f.read("guard").anchor).x == stopped and not f.read("guard").enabled)
	print("[PROTO06] BOT-03 defense, obstruction, valid hit energy, follow catch-up and hysteresis passed")
end

local function chargeAndOwnership()
	local f = fixture()
	local itemA = f.create("BOT-01", "worker-a", point(0))
	f.create("BOT-01", "worker-b", point(0, 1))
	f.useEnergy("worker-a", 100, 200)
	assert(f.energy("worker-a") == 100 * E - 1000)
	f.useEnergy("worker-b", 200, 100)
	assert(f.energy("worker-b") == 100 * E - 900)
	table.insert(f.stations, { id = "charger", waitPoint = point(0), dockPoint = point(0), powered = true })
	table.insert(f.facilities, { id = "battery", definitionId = "FAC-19", hp = 300, x = 0, z = 0, installedAtActiveMs = 0 })
	table.insert(f.facilities, { id = "charger", definitionId = "FAC-20", hp = 250, x = 0, z = 0, installedAtActiveMs = 0 })
	f.commit({ expectedRevision = f.world.revision(), plans = { { owner = "Power", writes = {
		{ scope = "power", key = "battery:battery", nextValue = E },
	} } } })
	f.settle()
	f.send("RequestCharge", { robotId = "worker-a" })
	f.send("RequestCharge", { robotId = "worker-b" })
	f.timeBy(200)
	f.settle()
	f.step("worker-a")
	f.step("worker-b")
	local firstFull: string? = nil
	for _ = 1, 7 do
		f.timeBy(200)
		f.settle()
		if firstFull == nil then
			if f.energy("worker-a") == 100 * E then firstFull = "worker-a" end
			if firstFull == nil and f.energy("worker-b") == 100 * E then firstFull = "worker-b" end
		end
		f.step("worker-a")
		f.step("worker-b")
	end
	assert(firstFull == "worker-a")
	assert(f.energy("worker-a") == 100 * E and f.energy("worker-b") == 100 * E)
	assert(f.read("worker-a").activity == "MANUAL_STOP" and f.read("worker-b").activity == "MANUAL_STOP")
	assert(Power.readBattery(f.world, "battery") < E - 1900 and Power.readDock(f.world, "charger") == nil)

	-- Only recall and placement can put a depleted robot in the empty dock.
	f.useEnergy("worker-a", 0, 1200000)
	assert(f.energy("worker-a") == 0)
	local started = f.send("BeginRecall", { robotId = "worker-a" })
	assert(started and started.actionToken)
	f.tick("worker-a", 2999)
	assert(Inventory.readRobotLocation(f.world, "worker-a") == "DEPLOYED")
	f.tick("worker-a", 1)
	local location, carried = Inventory.readRobotLocation(f.world, "worker-a")
	assert(location == "CARRIED" and carried == itemA and f.energy("worker-a") == 0)
	f.settle()
	f.send("Place", { robotItemId = itemA, position = { 0, 0, 0 } })
	assert(f.read("worker-a").activity == "CHARGING" and f.energy("worker-a") == 0)
	f.timeBy(200)
	f.settle()
	assert(f.energy("worker-a") > 0)
	f.send("Stop", { robotId = "worker-a" })
	local grant: Inventory.Grant = { kind = "GRANT", to = "cargo:worker-a", contentId = "MAT-01", quantity = 4 }
	f.inventory({ grant })
	local bin = assert((Inventory.readContainer(f.world, "cargo:worker-a")))
	local cargoId = bin.orderedSlotItemRefs[1]
	local destroy = assert((f.service.planDamage(f.world.context(), "worker-a", 100)))
	f.commit(destroy)
	local destroyed, sameItem = Inventory.readRobotLocation(f.world, "worker-a")
	assert(destroyed == "DESTROYED" and sameItem == itemA)
	local drop = f.world.read("resources", "drop")
	assert(type(drop) == "table" and type(drop.id) == "string")
	assert(f.read("worker-a").hp == 0 and contents(f, drop.id) == 4)
	assert(assert((Inventory.readContainer(f.world, drop.id))).orderedSlotItemRefs[1] == cargoId)
	assert(Inventory.readContainer(f.world, "cargo:worker-a") == nil)
	assert(table.find(Robot.ids(f.world), "worker-a") == nil)
	assert(f.service.planDamage(f.world.context(), "worker-a", 1) == nil)
	print("[PROTO06] Max-rate consumption, integrated charging, depleted recall, docking and cargo-preserving destruction passed")
end

local function automaticChargeAndRevalidation()
	local far = fixture()
	far.create("BOT-01", "worker", point(0))
	configureHarvest(far, "worker")
	far.commit(far.change("resources", "remaining", 2))
	far.useEnergy("worker", 0, 948000)
	assert(far.energy("worker") == 21 * E)
	table.insert(far.stations, { id = "far", waitPoint = point(3000), dockPoint = point(3000), powered = true })
	far.tick("worker")
	assert(far.read("worker").activity == "RETURN_CHARGE" and far.read("worker").nodeId == nil)
	far.tick("worker")
	assert(assert(far.read("worker").position).x > 0 and far.energy("worker") == 21 * E - 800)

	local near = fixture()
	near.create("BOT-01", "worker", point(0))
	configureHarvest(near, "worker")
	near.commit(near.change("resources", "remaining", 2))
	near.useEnergy("worker", 0, 200)
	table.insert(near.stations, { id = "charger", waitPoint = point(0), dockPoint = point(0), powered = true })
	table.insert(near.facilities, { id = "battery", definitionId = "FAC-19", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
	table.insert(near.facilities, { id = "charger", definitionId = "FAC-20", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
	near.settle()
	near.send("RequestCharge", { robotId = "worker" })
	for _ = 1, 4 do
		near.timeBy(200)
		near.settle()
		near.step("worker")
	end
	assert(Power.readDock(near.world, "charger") == "worker" and near.energy("worker") == 100 * E - 1000)
	assert(near.read("worker").activity == "CHARGING")
	near.controls.storage = false
	near.commit({ expectedRevision = near.world.revision(), plans = { { owner = "Power", writes = {
		{ scope = "power", key = "battery:battery", nextValue = 1000 },
	} } } })
	near.timeBy(200)
	near.settle()
	assert(near.energy("worker") == 100 * E and Power.readBattery(near.world, "battery") == 0)
	near.timeBy(200)
	near.settle()
	near.step("worker")
	assert(near.read("worker").activity == "WAIT_STORAGE" and near.read("worker").nodeId == nil)
	near.controls.storage = true
	near.timeBy(200)
	near.settle()
	near.step("worker")
	assert(near.read("worker").nodeId == "lumber")
	print("[PROTO06] Actual path-length early return, blackout hold, exact full charge and condition recheck passed")
end

local function exploration()
	local f = fixture()
	f.create("BOT-01", "ordinary", point(0))
	local denied, err = f.command("Robot.Configure", { robotId = "ordinary", mode = "EXPLORE", targetId = "A" })
	assert(denied == nil and err == "INVALID_TARGET")
	f.create("BOT-02", "heavy", point(0))
	f.send("Configure", { robotId = "heavy", mode = "EXPLORE", targetId = "A" })
	f.send("Start", { robotId = "heavy" })
	f.tick("heavy")
	f.tick("heavy", 1000)
	assert(f.world.region("A").hp == 17970 and f.energy("heavy") == 200 * E - 6000)
	f.send("Stop", { robotId = "heavy" })
	f.tick("heavy", 14999)
	assert(f.world.region("A").hp == 17970)
	f.tick("heavy", 1)
	assert(f.world.region("A").hp == 18000 and f.energy("heavy") == 200 * E - 6000)

	-- Isolated TOOL-04 port fixture: use the real Inventory wear plan and World barrier permit.
	local pick: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "TOOL-04", quantity = 1 }
	f.inventory({ pick })
	local bag = assert((Inventory.readContainer(f.world, "bag")))
	local pickId = bag.orderedSlotItemRefs[1]
	local quick: Inventory.Operation = { kind = ("QUICKSLOT" :: "QUICKSLOT"), index = 1, itemId = pickId }
	f.inventory({ quick })
	local tool = assert(Inventory.activeHand(f.world))
	type ToolStats = { explore: { grade: number, damage: number } }
	local exploreStats: ToolStats? = nil
	for _, definition in Data.content.definitions do
		if definition.id == tool.contentId and tool.contentId == "TOOL-04" then
			exploreStats = (definition.stats :: unknown) :: ToolStats
			break
		end
	end
	local spec = assert(exploreStats).explore
	local oneHit = assert((f.world.planBarrierHit(f.world.context(), "A", spec.damage, spec.grade)))
	local wear: Inventory.Operation = { kind = ("WEAR" :: "WEAR"), itemId = tool.itemId, by = 1 }
	append(oneHit, assert((Inventory.plan(f.world, { wear }, function() error("no IDs expected") end))))
	f.commit(oneHit)
	assert(f.world.region("A").hp == 17990 and assert(Inventory.readItem(f.world, tool.itemId)).durability == 239)
	assert(f.world.planBarrierHit(f.world.context(), "A", spec.damage, 1) == nil)

	assert(f.world.hitBarrier(f.world.context(), "A", 17960, 2))
	f.send("Start", { robotId = "heavy" })
	f.tick("heavy")
	f.tick("heavy", 1000)
	assert(f.world.region("A").status == "OPEN" and f.world.region("A").hp == 0)
	f.tick("heavy", 60000)
	assert(f.world.region("A").status == "OPEN" and f.world.region("B").hp == 36000)
	print("[PROTO06] Real World barrier permit with heavy E and pickaxe wear, grade gate, recovery and permanent opening passed")
end

local function stalePathAndRestore()
	local f = fixture()
	local baseRecord = assert((Schema.initial(f.world.snapshot())))
	local item = f.create("BOT-01", "worker", point(0))
	configureHarvest(f, "worker")
	f.commit(f.change("resources", "remaining", 8))
	f.controls.deferPaths = true
	f.tick("worker")
	assert(#f.held == 2)
	local old = f.world.context()
	f.send("Stop", { robotId = "worker" })
	for _, done in f.held do done() end
	f.tick("worker")
	assert(f.read("worker").nodeId == nil and f.energy("worker") == 100 * E)
	assert(f.service.planStep(old, "worker") == nil)
	f.controls.deferPaths = false
	f.send("Start", { robotId = "worker" })
	f.tick("worker")
	f.tick("worker")
	f.commit(assert((f.service.planDamage(f.world.context(), "worker", 7))))
	local before = f.read("worker")
	assert(before.hp == 93)
	local energy = f.energy("worker")
	assert(f.world.transition(f.world.context(), "PAUSED_STORAGE"))
	f.timeBy(400000)
	assert(f.service.planStep(f.world.context(), "worker") == nil)
	local snapshot = f.world.snapshot()
	local record = table.clone(assert((Schema.capture(baseRecord, snapshot))))
	record.meta = table.clone(record.meta)
	record.meta.lease = table.clone(record.meta.lease)
	record.meta.storageRevision, record.meta.lease.epoch, record.meta.lastWriteId = 1, 1, "saved-robot"
	local wire = assert(Codec.pack(assert((Schema.seal(record, 21)))))
	local restored = fixture(Schema.runtime(assert((Schema.decode(wire, 21)))))
	assert(restored.world.time().activeTimeMs == snapshot.activeTimeMs)
	assert(restored.energy("worker") == energy and restored.read("worker").hp == before.hp)
	assert(assert(restored.read("worker").position).x == assert(before.position).x)
	local location, restoredItem = Inventory.readRobotLocation(restored.world, "worker")
	assert(location == "DEPLOYED" and restoredItem == item)
	local rejected, err = restored.service.planStep(old, "worker")
	assert(rejected == nil and err == "STALE_SESSION")
	print("[PROTO06] Late path rejected after stop and stale lease; saved HP/E/ID, position and active time round-trip passed")
end

workAndDelivery()
movementAndCombat()
chargeAndOwnership()
automaticChargeAndRevalidation()
exploration()
stalePathAndRestore()
