--!strict

local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local EnemyService = require("@game/ServerScriptService/Server/services/EnemyService")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Resource = require("@game/ServerScriptService/Server/services/ResourceService")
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

type LogisticsPorts = {
	resource: Robot.ResourcePlans,
	sources: (Coordinator.ReadPort, string, string?) -> { Robot.Node },
}

local function fixture(restore: Coordinator.WorldSnapshot?, walking: boolean?, logistics: LogisticsPorts?)
	local time, serial = if restore then 900000 else 0, 0
	local controls = {
		obstacle = "", player = point(0), storage = true, nodeVisible = true, barrierVisible = true,
		enemy = (nil :: Point?), wall = false, terrainVersion = 0, failPaths = false, deferPaths = false, longDelivery = false,
		nodePoint = point(10), boxPoint = point(0), drop = (nil :: string?), jumpPaths = false, walkRequests = 0,
	}
	local group: { Robot.Enemy } = {}
	local held: { () -> () } = {}
	local profiles: { string } = {}
	local paths, cancellations = 0, 0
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
		computePath = function(from: Point, to: Point, done: PathQueue.Complete, profile: PathQueue.Profile?)
			table.insert(profiles, profile or "DEFAULT")
			paths += 1
			local route: { PathQueue.Waypoint } = {}
			if controls.longDelivery and from.x == 10 and to.x == 0 then
				table.insert(route, { point = point(0, 130), jump = false })
			end
			table.insert(route, { point = to, jump = controls.jumpPaths })
			if controls.deferPaths then
				table.insert(held, function() done(if controls.failPaths then nil else route) end)
				return function() cancellations += 1 end
			else
				done(if controls.failPaths then nil else route)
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
	local nodeSource = "resource:lumber"
	local function nodeGeneration(read: Coordinator.ReadPort): number
		local value = read.read("resources", "generation")
		return if type(value) == "number" then value else 1
	end
	local function realWorker(read: Coordinator.ReadPort, robotId: string): string
		assert(Inventory.readRobotLocation(read, robotId) == "DEPLOYED")
		local id = "cargo:" .. robotId
		local container = assert((Inventory.readContainer(read, id)))
		assert(container.kind == "ROBOT_CARGO" and container.ownerRef == robotId)
		return id
	end
	local function refillAfter(batch: Batch, activeMs: number, outcome: Inventory.Outcome?)
		if outcome and outcome.remainingQuantity == 0 then
			append(batch, change("resources", "readyAt", activeMs + Data.rules.resources.nodeRefillMs))
		end
	end
	local resource: Robot.ResourcePlans = {
		planRobotHarvest = function(read, context, robotId, targetId, generation)
			local destination = realWorker(read, robotId)
			local left = read.read("resources", "remaining")
			assert(targetId == "lumber" and generation == nodeGeneration(read))
			assert(type(left) == "number" and left > 0)
			local hp = read.read("resources", "hp")
			if type(hp) == "number" and hp > 15 then
				return change("resources", "hp", hp - 15), nil, nil
			end
			local ops: { Inventory.Operation } = {}
			if Inventory.readContainer(read, nodeSource) == nil then
				local open: Inventory.Open = { kind = "OPEN", containerKind = "LOOT",
					containerId = nodeSource, ownerRef = targetId, slots = 1 }
				table.insert(ops, open)
			end
			local grant: Inventory.Grant = { kind = "GRANT", to = nodeSource, contentId = "MAT-01", quantity = left }
			local take: Inventory.Operation = { kind = ("TAKE_ALL" :: "TAKE_ALL"), from = nodeSource, to = destination }
			table.insert(ops, grant)
			table.insert(ops, take)
			local inventory, err, outcome = Inventory.plan(read, ops, newId)
			if inventory == nil then return nil, err, nil end
			local batch = change("resources", "remaining", 0)
			append(batch, inventory)
			refillAfter(batch, context.activeTimeMs, outcome)
			return batch, nil, outcome
		end,
		planRobotTake = function(read, context, robotId, targetId, generation, pickup)
			local destination = realWorker(read, robotId)
			assert(targetId == "lumber" and read.read("resources", "remaining") == 0)
			if generation ~= nodeGeneration(read) then return nil, "INVALID_TARGET", nil end
			local take: Inventory.Transfer = { kind = "TRANSFER", from = nodeSource, to = destination,
				itemId = pickup.itemId, quantity = pickup.quantity, partial = true }
			local inventory, err, outcome = Inventory.plan(read, { take }, newId)
			if inventory == nil then return nil, err, nil end
			refillAfter(inventory, context.activeTimeMs, outcome)
			return inventory, nil, outcome
		end,
		planRobotDeliver = function(read, _, robotId, storageId, pickup)
			local source = realWorker(read, robotId)
			assert(storageId == "box")
			local delivery: Inventory.Transfer = { kind = "TRANSFER", from = source, to = storageId,
				itemId = pickup.itemId, quantity = pickup.quantity, partial = true, automatic = true }
			return Inventory.plan(read, { delivery }, newId)
		end,
		planDrop = function(read, context, kind, at, contents)
			assert(kind == "DESTROYED" and #contents > 0)
			local drop = "drop:" .. newId()
			local open: Inventory.Open = { kind = "OPEN", containerKind = "DROP", containerId = drop,
				ownerRef = drop, slots = #contents }
			local ops: { Inventory.Operation } = { open }
			for _, item in contents do
				local transfer: Inventory.Transfer = { kind = "TRANSFER", from = item.from, to = drop,
					itemId = item.itemId, quantity = item.quantity }
				table.insert(ops, transfer)
			end
			local inventory, err = Inventory.plan(read, ops, newId)
			if inventory == nil then return nil, err, nil end
			local composite = change("resources", "drop:" .. drop, {
				position = { at[1], at[2], at[3] }, expiresAtMs = context.activeTimeMs + Data.rules.resources.destroyedContentExpiryMs,
			})
			append(composite, inventory)
			composite.events = { { id = drop, kind = "RESOURCE_DROP_CREATED" } }
			return composite, nil, drop
		end,
	}
	local ports: Robot.Ports = {
		newId = newId, player = function() return controls.player end, placeable = function() return true end,
		traversable = function(_, from, to)
			return not wallBetween(from, to) and controls.obstacle ~= "blocked"
				and (controls.obstacle == "" or to.x < 1.1)
		end,
		pathTerrainVersion = function() return controls.terrainVersion end,
		requestWalkPath = if walking then function(context, id, from, to, validate)
			controls.walkRequests += 1
			return world.requestScopedPath(context, id, from, to, validate, "ROBOT_WALK")
		end else nil,
		visible = function(_, from, to) return not wallBetween(from, to) and (controls.obstacle ~= "occluded" or to.x < 4) end,
		nodes = function(read, content)
			if logistics then return logistics.sources(read, content, nil) end
			if not controls.nodeVisible or content ~= "MAT-01" then return {} end
			local left = read.read("resources", "remaining")
			local remainder: Robot.Pickup? = nil
			if left == 0 then
				local source = Inventory.readContainer(read, nodeSource)
				local itemId = if source then source.orderedSlotItemRefs[1] else nil
				local item = if itemId then Inventory.readItem(read, itemId) else nil
				if item then remainder = { itemId = item.itemId, quantity = item.quantity } end
			end
			if remainder or (type(left) == "number" and left > 0) then
				return { { id = "lumber", generation = nodeGeneration(read), point = controls.nodePoint,
					contentId = content, remainder = remainder } }
			end
			return {}
		end,
		producers = if logistics then function(read, kind, content) return logistics.sources(read, content, kind) end else nil,
		resource = if logistics then logistics.resource else resource,
		storage = function(_, id)
			return if controls.storage and id == "box" then { containerId = "box", point = controls.boxPoint } else nil
		end,
		enemies = function(read)
			if #group > 0 then return group end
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
			if controls.barrierVisible and id == "B" then return { point = point(-2), workPoints = { point(0), point(0, -2) } } end
			return if controls.barrierVisible and id == "A" then { point = point(2), workPoints = { point(0), point(0, 2) } } else nil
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
		world = world, group = group, service = service, controls = controls, held = held, profiles = profiles, stations = stations, facilities = facilities,
		inventory = inventory, command = command, send = send, resume = resume, change = change,
		timeBy = timeBy, tick = tick, step = step, settle = settle, read = read, create = create, commit = commit,
		useEnergy = useEnergy, pathCount = function() return paths end,
		cancelled = function() return cancellations end,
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
	assert(Robot.storageWaitReason(f.world,f.read("worker-a")) == "FULL")
	f.controls.storage = false
	f.tick("worker-a")
	assert(contents(f, "cargo:worker-a") == 8)
	f.controls.storage = true
	local clear: Inventory.Operation = { kind = "CONSUME", sources = { "box" }, materials = { ["MAT-02"] = 50 } }
	local filter: Inventory.Operation = { kind = "FILTER", containerId = "box", allowed = { "MAT-02" } }
	f.inventory({ clear, filter })
	f.tick("worker-a")
	assert(f.read("worker-a").activity == "WAIT_STORAGE")
	assert(Robot.storageWaitReason(f.world,f.read("worker-a")) == "FILTERED")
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
	local event = assert(destroy.events)[1]
	assert(event.kind == "RESOURCE_DROP_CREATED")
	local drop = f.world.read("resources", "drop:" .. event.id)
	assert(type(drop) == "table" and drop.expiresAtMs == f.world.context().activeTimeMs + 600000)
	assert(f.read("worker-a").hp == 0 and contents(f, event.id) == 4)
	assert(assert((Inventory.readContainer(f.world, event.id))).orderedSlotItemRefs[1] == cargoId)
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
local function undockedDepletion()
	local f = fixture()
	local portable = f.create("BOT-01", "stranded", point(0))
	f.create("BOT-01", "next", point(0))
	f.commit(assert((f.service.planDamage(f.world.context(), "stranded", 7))))
	table.insert(f.stations, { id = "charger", waitPoint = point(0), dockPoint = point(3), powered = true })
	table.insert(f.facilities, { id = "battery", definitionId = "FAC-19", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
	table.insert(f.facilities, { id = "charger", definitionId = "FAC-20", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
	f.commit({ expectedRevision = f.world.revision(), plans = { { owner = "Power", writes = {
		{ scope = "power", key = "battery:battery", nextValue = E },
	} } } })
	f.settle()
	f.useEnergy("stranded", 0, 200)
	f.useEnergy("next", 0, 5000)
	f.send("RequestCharge", { robotId = "stranded" })
	f.timeBy(200)
	f.settle()
	f.step("stranded")
	f.send("RequestCharge", { robotId = "next" })
	f.timeBy(200)
	f.settle()
	assert(Power.readDock(f.world, "charger") == "stranded")
	f.step("next")
	f.useEnergy("stranded", 0, 1199800)
	assert(f.energy("stranded") == 0 and assert(f.read("stranded").position).x == 0)

	for _ = 1, 9 do
		f.timeBy(200)
		f.settle()
		f.step("stranded")
		f.step("next")
	end
	assert(f.read("stranded").activity == "DEPLETED" and f.read("stranded").charge == nil
		and f.energy("stranded") == 0, "R14: depleted robot retained the slot while away from the dock")
	assert(f.energy("next") == 100 * E and Power.readDock(f.world, "charger") == nil, "R14: next robot did not finish charging")

	f.timeBy(Data.rules.robot.recallAfterDamageMs)
	f.settle()
	assert(f.send("BeginRecall", { robotId = "stranded" }))
	f.tick("stranded", Data.rules.robot.recallHoldMs)
	local carried, itemId = Inventory.readRobotLocation(f.world, "stranded")
	assert(carried == "CARRIED" and itemId == portable and f.read("stranded").hp == 93 and f.energy("stranded") == 0)
	f.settle()
	f.send("Place", { robotItemId = portable, position = { 3, 0, 0 } })
	assert(f.read("stranded").hp == 93 and f.energy("stranded") == 0 and f.read("stranded").activity == "CHARGING")
	assert(select(2, Inventory.readRobotLocation(f.world, "stranded")) == portable)
	f.timeBy(200)
	f.settle()
	assert(f.energy("stranded") == 50 * 200, "R14: genuinely docked depleted robot did not receive power")
	print("[R14] Depleted undocked reservation releases; the next robot charges and actual docking preserves HP/E/ID")
end

undockedDepletion()

local function lastMovementUnitDocks()
	local f = fixture()
	f.create("BOT-01", "worker", point(0))
	table.insert(f.stations, { id = "charger", waitPoint = point(0), dockPoint = point(1), powered = true })
	table.insert(f.facilities, { id = "battery", definitionId = "FAC-19", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
	table.insert(f.facilities, { id = "charger", definitionId = "FAC-20", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
	f.commit({ expectedRevision = f.world.revision(), plans = { { owner = "Power", writes = {
		{ scope = "power", key = "battery:battery", nextValue = E },
	} } } })
	f.settle()
	-- With 12 studs/s and 4 units/ms, the one-stud final approach costs 336 units.
	f.useEnergy("worker", (100 * E - 336) / 4, 0)
	f.send("RequestCharge", { robotId = "worker" })
	for _ = 1, 3 do
		f.timeBy(200)
		f.settle()
		f.step("worker")
	end
	assert(f.energy("worker") == 0 and assert(f.read("worker").position).x == 1)
	assert(f.read("worker").activity == "CHARGING" and assert(f.read("worker").charge).dockedAt ~= nil)
	f.timeBy(200)
	f.settle()
	assert(f.energy("worker") == 10000 and Power.readDock(f.world, "charger") == "worker")
	print("[R14] The final movement units can reach the dock and start charging at zero")
end

local function resourcePlanRemainder()
	local f = fixture()
	f.controls.nodePoint = point(0)
	f.create("BOT-01", "worker", point(0))
	configureHarvest(f, "worker")
	f.commit(f.change("resources", "remaining", 8))
	f.commit(f.change("resources", "generation", 17))
	f.commit(f.change("resources", "hp", 30))
	f.tick("worker")
	f.tick("worker")
	f.tick("worker", 1000)
	assert(f.world.read("resources", "hp") == 15 and contents(f, "cargo:worker") == 0)
	assert(f.energy("worker") == 100 * E - 5000)

	-- Compatible cargo enters after the hit was reserved. The Resource plan can fit only 3 of 8.
	local extra: Inventory.Grant = { kind = "GRANT", to = "cargo:worker", contentId = "MAT-01", quantity = 7 }
	f.inventory({ extra })
	f.timeBy(1000)
	local hit = assert((f.service.planStep(f.world.context(), "worker")))
	local duplicate = assert((f.service.planStep(f.world.context(), "worker")))
	f.commit(hit)
	local replay, conflict = f.world.commit(f.world.context(), duplicate)
	assert(not replay and conflict == "CONFLICT")
	assert(contents(f, "cargo:worker") == 10 and contents(f, "resource:lumber") == 5)
	assert(f.world.read("resources", "readyAt") == nil and f.energy("worker") == 100 * E - 10000)

	f.tick("worker")
	assert(contents(f, "box") == 10 and contents(f, "cargo:worker") == 0)
	f.tick("worker")
	f.tick("worker")
	f.tick("worker", 1000)
	assert(contents(f, "resource:lumber") == 0 and contents(f, "cargo:worker") == 5)
	local ready = f.world.read("resources", "readyAt")
	assert(type(ready) == "number" and ready == f.world.context().activeTimeMs + Data.rules.resources.nodeRefillMs)
	f.tick("worker")
	assert(contents(f, "box") == 15 and contents(f, "cargo:worker") == 0)
	f.tick("worker", ready - 1 - f.world.context().activeTimeMs)
	assert(f.read("worker").activity == "WAIT_RESOURCE" and f.energy("worker") == 100 * E - 15000)

	-- Resource owns regeneration. The next server publication must carry a fresh numeric generation.
	f.timeBy(1)
	local refill = f.change("resources", "generation", 18)
	append(refill, f.change("resources", "remaining", 8))
	f.commit(refill)
	f.step("worker")
	local held = f.world.read("robots", "node:lumber")
	assert(type(held) == "table" and held.generation == 18 and held.robotId == "worker")
	f.tick("worker")
	f.tick("worker", 1000)
	f.tick("worker")
	assert(contents(f, "box") == 23 and contents(f, "cargo:worker") == 0)
	print("[R15] Resource owns the partial award, remainder pickup, delivery and new generation; Robot commits power exactly once")
end

local function concurrentPaths(delayMs: number)
	local f = fixture()
	f.create("BOT-01", "worker", point(0))
	f.create("BOT-01", "peer", point(0))
	f.create("BOT-03", "follower", point(0, -1))
	configureHarvest(f, "worker")
	f.send("Configure", { robotId = "follower", mode = "FOLLOW" })
	f.send("Start", { robotId = "follower" })
	f.controls.player = point(24, -1)
	f.commit(f.change("resources", "remaining", 8))
	f.settle()
	f.controls.deferPaths = true
	local noTargets: EnemyService.TargetPort = { nearby = function() return {} end, get = function() return nil end,
		planDamage = function() return nil, "NOT_READY" end }
	local enemies = EnemyService.new({
		world = f.world, activeLimit = 2, robots = noTargets, buildings = noTargets,
		roll = function() return 0 end, planRewards = function() return nil, "NOT_READY" end,
		map = {
			pathTerrainVersion = function() return f.controls.terrainVersion end,
			spawn = function(_, request)
				return if request.population == "ROAM" and request.regionId == "S" then point(30, request.ordinal * 2) else nil
			end,
			spawnClear = function() return true end, inPlayerView = function() return false end,
			regionAt = function() return "S" end, lineClear = function() return true end, stepClear = function() return true end,
			blockingBarricade = function() return nil end, inArena = function() return false end,
			arenaEmpty = function() return true end, hitRadius = function() return 1 end,
		},
	})
	local due: { [number]: number } = {}
	local nextIndex = 1
	for at = 40, 1000, 40 do
		f.timeBy(40)
		if at % 200 == 0 then
			f.settle()
			f.commit(assert((f.service.planDamage(f.world.context(), "peer", 1))))
		end
		for i, expires in due do
			if at >= expires then f.held[i](); due[i] = nil end
		end
		f.step("worker")
		f.step("follower")
		local death, _, failure = enemies.step(f.world.context())
		assert(not death and not failure)
		while nextIndex <= #f.held do
			due[nextIndex] = at + delayMs
			nextIndex += 1
		end
	end
	assert(assert(f.read("worker").position).x > 0 and f.energy("worker") < 100 * E, "R16: worker starved with " .. delayMs .. "ms paths")
	assert(assert(f.read("follower").position).x > 0 and f.energy("follower") < 150 * E, "R16: concurrent follower starved")
	assert(f.read("peer").hp == 95 and f.world.read("power", "lastActiveMs") == 1000)
	for i = 1, 2 do
		local enemy = assert(EnemyService.read(f.world, "enemy:" .. i))
		assert(enemy.position.x < enemy.origin.x, "R16: enemy starved amid peer, Robot and Power updates")
	end
	print("[R16] " .. delayMs .. "ms paths move both robots and both enemies with 200ms Power settlement")
end

local function scopedQueueContract()
	local f = fixture()
	f.controls.deferPaths = true
	local world = f.world
	local from, to = point(0), point(12)
	f.commit(f.change("resources", "navigation", 1))
	local function valid(read: Coordinator.ReadPort): boolean
		return table.isfrozen(read) and read.read("resources", "navigation") == 1
	end
	local context = world.context()
	assert(world.requestPath(context, "legacy", from, to))
	assert(world.requestPath(context, "legacy-unread", from, to))
	assert(world.requestScopedPath(context, "scoped", from, to, valid, "ROBOT_WALK"))
	assert(f.profiles[1] == "DEFAULT" and f.profiles[2] == "DEFAULT" and f.profiles[3] == "ROBOT_WALK")
	f.held[2]()
	f.timeBy(200)
	f.settle()
	local waitingResult, waiting = world.takeScopedPath(world.context(), "scoped")
	assert(waitingResult == nil and waiting)
	assert(world.takePath(world.context(), "legacy-unread") == nil, "Legacy unread outcome crossed a revision")
	f.held[1]()
	f.held[3]()
	assert(world.takePath(world.context(), "legacy") == nil, "Legacy completion crossed a revision")
	f.timeBy(200)
	f.settle()
	local result, stillWaiting = world.takeScopedPath(world.context(), "scoped")
	assert(result and result.status == "FOUND" and not stillWaiting)
	assert(world.takeScopedPath(world.context(), "scoped") == nil)

	assert(world.requestScopedPath(world.context(), "finish", from, to, valid))
	assert(world.requestScopedPath(world.context(), "take", from, to, valid))
	f.held[5]()
	f.commit(f.change("resources", "navigation", 2))
	f.held[4]()
	f.commit(f.change("resources", "navigation", 1))
	assert(world.takeScopedPath(world.context(), "finish") == nil, "Invalid completion was retained")
	f.commit(f.change("resources", "navigation", 2))
	assert(world.takeScopedPath(world.context(), "take") == nil, "Unread result crossed changed scope")
	f.commit(f.change("resources", "navigation", 1))

	local yielded: thread? = nil
	assert(not world.requestScopedPath(world.context(), "yield", from, to, function()
		yielded = coroutine.running()
		return coroutine.yield(true)
	end))
	assert(yielded and coroutine.status(yielded) == "dead")
	assert(not world.requestScopedPath(world.context(), "error", from, to, function() error("invalid validator") end))
	local mode: "ok" | "yield" = "ok"
	assert(world.requestScopedPath(world.context(), "late-yield", from, to, function()
		if mode == "yield" then return coroutine.yield(true) end
		return true
	end))
	mode = "yield"
	f.held[6]()
	assert(world.takeScopedPath(world.context(), "late-yield") == nil)
	assert(#f.held == 6)

	local forgedFields: { [string]: Value.Data } = { runId = "other-run", sessionNonce = "other-nonce", leaseId = "other-lease", leaseEpoch = 9,
		phaseRevision = 9, phase = "LOADING" }
	for field, wrong in forgedFields do
		local forged = table.clone((world.context() :: unknown) :: { [string]: Value.Data })
		forged[field] = wrong
		assert(not world.requestScopedPath((forged :: unknown) :: WorldService.WorldContext, field, from, to, valid))
	end
	assert(world.requestScopedPath(world.context(), "old-phase", from, to, valid))
	local cancelled = f.cancelled()
	assert(world.transition(world.context(), "PAUSED_STORAGE"))
	f.resume()
	f.held[7]()
	assert(f.cancelled() == cancelled + 1 and world.takeScopedPath(world.context(), "old-phase") == nil)

	-- Both APIs use the same 32 slots, expiry and cancellation.
	for i = 1, 32 do
		assert(world.requestScopedPath(world.context(), "bounded-" .. i, from, to, valid, "ROBOT_WALK"))
	end
	assert(not world.requestPath(world.context(), "legacy-overflow", from, to))
	cancelled = f.cancelled()
	f.timeBy(5000)
	assert(f.cancelled() == cancelled + 32 and world.takeScopedPath(world.context(), "bounded-1") == nil)
	assert(world.requestScopedPath(world.context(), "explicit", from, to, valid))
	assert(world.invalidatePath(world.context(), "explicit"))
	f.held[#f.held]()
	assert(f.cancelled() == cancelled + 33 and world.takeScopedPath(world.context(), "explicit") == nil)
	print("[R16] Legacy revision, scoped completion/take, authority fields, non-yielding validation, shared capacity, expiry and cancel passed")
end

local function discardChangedRobotPaths()
	local function worker()
		local f = fixture()
		f.create("BOT-01", "worker", point(0))
		configureHarvest(f, "worker")
		f.commit(f.change("resources", "remaining", 8))
		f.controls.deferPaths = true
		f.tick("worker")
		assert(#f.held == 2)
		return f
	end
	local function noMotion(f: Fixture)
		local robot = f.read("worker")
		assert(assert(robot.position).x == 0 and robot.route == nil and robot.nodeId == nil)
		assert(f.energy("worker") == 100 * E and f.world.read("resources", "remaining") == 8)
	end

	local work = worker()
	work.send("Configure", { robotId = "worker", mode = "HARVEST", resourceId = "MAT-02", storageId = "box" })
	work.send("Start", { robotId = "worker" })
	for _, done in work.held do done() end
	work.tick("worker")
	noMotion(work)
	assert(work.read("worker").resourceId == "MAT-02")

	local target = worker()
	target.held[1]()
	target.commit(target.change("resources", "generation", 2))
	target.held[2]()
	target.tick("worker")
	noMotion(target)
	assert(#target.held == 4)
	target.held[3]()
	target.held[4]()
	target.tick("worker")
	assert(target.read("worker").route and target.world.read("robots", "node:lumber") ~= nil)

	local terrain = worker()
	for _, done in terrain.held do done() end
	terrain.controls.terrainVersion += 1
	terrain.controls.wall = true
	terrain.tick("worker")
	noMotion(terrain)
	assert(#terrain.held == 4)

	local region = worker()
	assert(region.world.hitBarrier(region.world.context(), "A", 18000, 2))
	for _, done in region.held do done() end
	region.tick("worker")
	noMotion(region)
	assert(#region.held == 4 and region.world.region("A").status == "OPEN")

	local enemy = fixture()
	enemy.create("BOT-03", "guard", point(0))
	enemy.controls.enemy = point(12)
	enemy.controls.deferPaths = true
	enemy.commit(enemy.change("enemies", "zombie", 40))
	enemy.tick("guard")
	assert(#enemy.held == 1)
	enemy.held[1]()
	enemy.controls.enemy = point(22)
	enemy.tick("guard")
	assert(assert(enemy.read("guard").position).x == 0 and enemy.read("guard").route == nil)
	assert(enemy.energy("guard") == 150 * E and enemy.world.read("enemies", "zombie") == 40)
	assert(#enemy.held == 2)
	print("[R16] Obsolete work, node generation, geometry, region and enemy destinations cannot move, spend, harvest or damage")
end

local function discardDestroyedAndOldSessionPaths()
	local f = fixture()
	local function start(id: string)
		f.create("BOT-01", id, point(0))
		configureHarvest(f, id)
		f.controls.deferPaths = true
		f.tick(id)
	end
	f.commit(f.change("resources", "remaining", 8))
	start("destroyed")
	assert(#f.held == 2)
	f.commit(assert((f.service.planDamage(f.world.context(), "destroyed", 100))))
	for i = 1, 2 do f.held[i]() end
	assert(f.service.planStep(f.world.context(), "destroyed") == nil)
	assert(f.read("destroyed").position == nil and f.read("destroyed").nodeId == nil)
	assert(f.energy("destroyed") == 100 * E and Inventory.readRobotLocation(f.world, "destroyed") == "DESTROYED")

	start("reconnecting")
	assert(#f.held == 4)
	local old = f.world.context()
	assert(f.world.transition(old, "SESSION_LOST"))
	local restored = fixture(f.world.snapshot())
	for i = 3, 4 do f.held[i]() end
	local stale, err = restored.service.planStep(old, "reconnecting")
	assert(stale == nil and err == "STALE_SESSION")
	assert(restored.read("reconnecting").route == nil and restored.energy("reconnecting") == 100 * E)
	restored.tick("reconnecting")
	restored.tick("reconnecting")
	assert(assert(restored.read("reconnecting").position).x > 0)
	print("[RISK-PATH-01] Late destruction and retired-session completions discarded; fresh session moves")
end

lastMovementUnitDocks()
resourcePlanRemainder()
concurrentPaths(240)
concurrentPaths(80)
scopedQueueContract()
discardChangedRobotPaths()
discardDestroyedAndOldSessionPaths()


local function undockRetry()
	local f = fixture()
	local base = assert((Schema.initial(f.world.snapshot())))
	local item = f.create("BOT-01", "worker", point(0))
	configureHarvest(f, "worker")
	f.commit(f.change("resources", "remaining", 8))
	local station: Robot.Station = { id = "charger", waitPoint = point(0), dockPoint = point(8), powered = true }
	local function attach(target: Fixture)
		table.insert(target.stations, station)
		table.insert(target.facilities, { id = "battery", definitionId = "FAC-19", hp = 1, x = 0, z = 0, installedAtActiveMs = 0 })
		table.insert(target.facilities, { id = station.id, definitionId = "FAC-20", hp = 1, x = 8, z = 0, installedAtActiveMs = 0 })
	end
	attach(f)
	f.commit(f.change("power", "battery:battery", E))
	f.settle()
	f.useEnergy("worker", 0, 4000)
	f.send("RequestCharge", { robotId = "worker" })
	for _ = 1, 30 do
		f.timeBy(200)
		f.settle()
		if f.energy("worker") == 100 * E then break end
		f.step("worker")
	end
	assert(f.energy("worker") == 100 * E and assert(f.read("worker").position).x == 8)
	assert(f.read("worker").charge == nil and Power.readDock(f.world, station.id) == nil)

	local function waitingForExit(target: Fixture, x: number, energy: number)
		local bot = target.read("worker")
		local route = bot.route
		assert(route and route.kind == "UNDOCK" and route.target == station.id
			and route.destination.x == 0 and #route.waypoints == 0, "R20: failed path discarded the exit intent")
		assert(bot.activity == "NO_PATH" and assert(bot.position).x == x and bot.charge == nil and bot.nodeId == nil)
		assert(target.energy("worker") == energy and Power.readDock(target.world, station.id) == nil)
	end
	local requests = f.pathCount()
	f.controls.failPaths = true
	f.tick("worker")
	waitingForExit(f, 8, 100 * E)
	f.tick("worker")
	waitingForExit(f, 8, 100 * E)
	assert(f.pathCount() >= requests + 2, "R20: native failure was not retried")

	local record = table.clone(assert((Schema.capture(base, f.world.snapshot()))))
	record.meta = table.clone(record.meta)
	record.meta.lease = table.clone(record.meta.lease)
	record.meta.storageRevision, record.meta.lease.epoch, record.meta.lastWriteId = 1, 1, "saved-undock"
	local wire = assert(Codec.pack(assert((Schema.seal(record, 21)))))
	local snapshot = Schema.runtime(assert((Schema.decode(wire, 21))))
	local function reconnect(walking: boolean?): Fixture
		local restored = fixture(snapshot, walking)
		attach(restored)
		waitingForExit(restored, 8, 100 * E)
		return restored
	end

	local resumed = reconnect(true)
	resumed.tick("worker") -- Install a fresh route from the saved position.
	resumed.tick("worker")
	assert(resumed.profiles[1] == "ROBOT_WALK")
	local progress = assert(resumed.read("worker").position).x
	assert(progress > 5 and progress < 8)
	local energy = resumed.energy("worker")
	resumed.controls.player = point(progress)
	local duplicate, denied = resumed.command("Robot.RequestCharge", { robotId = "worker" })
	assert(duplicate == nil and denied == "INVALID_STATE")
	resumed.controls.wall = true
	resumed.controls.terrainVersion += 1
	resumed.tick("worker")
	waitingForExit(resumed, progress, energy)
	resumed.tick("worker")
	waitingForExit(resumed, progress, energy)
	resumed.controls.wall = false
	resumed.controls.terrainVersion += 1
	for _ = 1, 10 do
		resumed.tick("worker")
		if assert(resumed.read("worker").position).x == 0 then break end
	end
	assert(assert(resumed.read("worker").position).x == 0 and resumed.read("worker").nodeId == nil)
	assert(resumed.energy("worker") == 100 * E - math.ceil(8 * 1000 / 12) * 4)
	resumed.tick("worker")
	assert(resumed.read("worker").nodeId == "lumber" and resumed.read("worker").charge == nil)

	local destroyed = reconnect()
	table.clear(destroyed.stations)
	table.remove(destroyed.facilities, 2)
	destroyed.tick("worker")
	assert(destroyed.read("worker").route == nil and destroyed.pathCount() == 0 and destroyed.energy("worker") == 100 * E)

	for _, command in { "Stop", "Configure" } do
		local stopped = reconnect()
		stopped.controls.player = point(8)
		local payload: Value.Dictionary = if command == "Stop" then { robotId = "worker" }
			else { robotId = "worker", mode = "HARVEST", resourceId = "MAT-01", storageId = "box" }
		stopped.send(command, payload)
		stopped.tick("worker")
		assert(stopped.read("worker").activity == "MANUAL_STOP" and stopped.read("worker").route == nil and stopped.pathCount() == 0)
		assert(stopped.send("BeginRecall", { robotId = "worker" }))
		stopped.tick("worker", Data.rules.robot.recallHoldMs)
		local where, carried = Inventory.readRobotLocation(stopped.world, "worker")
		assert(where == "CARRIED" and carried == item and stopped.read("worker").position == nil)
		assert(stopped.read("worker").route == nil and stopped.energy("worker") == 100 * E)
	end
	print("[R20] Native failure, live collision, saved pre-profile exit on ROBOT_WALK, exact movement energy, station removal and manual cancellation passed")
end

undockRetry()

local function walkingChargeRetry()
	local f = fixture(nil, true)
	f.create("BOT-01", "worker", point(0))
	table.insert(f.stations, { id = "charger", waitPoint = point(6), dockPoint = point(8), powered = true })
	f.useEnergy("worker", 1000, 0)
	f.send("RequestCharge", { robotId = "worker" })
	local energy = f.energy("worker")
	local function blocked()
		local bot = f.read("worker")
		assert(bot.activity == "NO_PATH", "R21: unreachable station reported an energy shortage")
		assert(bot.charge and bot.charge.requested and not bot.charge.stationId and not bot.route)
		assert(assert(bot.position).x == 0 and f.energy("worker") == energy and not Power.readDock(f.world, "charger"))
	end

	f.controls.failPaths = true
	f.tick("worker")
	blocked()
	f.controls.failPaths, f.controls.jumpPaths = false, true
	f.tick("worker")
	blocked()
	f.controls.jumpPaths = false
	f.tick("worker")
	assert(f.controls.walkRequests >= 6 and f.read("worker").activity == "RETURN_CHARGE")
	assert(f.energy("worker") == energy)
	f.tick("worker")
	assert(assert(f.read("worker").position).x > 0 and f.energy("worker") < energy)

	local drained = fixture()
	drained.create("BOT-01", "drained", point(0))
	table.insert(drained.stations, { id = "charger", waitPoint = point(6), dockPoint = point(8), powered = true })
	drained.useEnergy("drained", math.floor((100 * E - 400) / 4), 0)
	drained.send("RequestCharge", { robotId = "drained" })
	drained.tick("drained")
	assert(drained.read("drained").activity == "LOW_ENERGY" and drained.energy("drained") == 400)
	assert(not Power.readDock(drained.world, "charger"))
	print("[R21] Native failure, unsupported jump, walking retry and reachable energy shortage passed")
end

walkingChargeRetry()

local function fleetContracts()
	for _, row in Data.content.definitions do
		if row.category ~= "ROBOT" then continue end
		local f = fixture()
		local id = row.id
		local itemId = f.create(id, id, point(0))
		local spec = (row.stats :: unknown) :: { maxHP: number, maxEnergyE: number, activeEPerMin: number, cargoUnits: number? }
		assert(f.read(id).hp == spec.maxHP and f.energy(id) == E * spec.maxEnergyE)
		f.useEnergy(id, 1000, 1000)
		local energy = E * spec.maxEnergyE - 1000 * spec.activeEPerMin
		assert(f.energy(id) == energy)
		f.commit(assert((f.service.planDamage(f.world.context(), id, 3))))
		if f.read(id).enabled then f.send("Stop", {robotId = id}) end
		f.timeBy(Data.rules.robot.recallAfterDamageMs)
		f.send("BeginRecall", {robotId = id})
		f.tick(id, Data.rules.robot.recallHoldMs)
		f.settle()
		f.send("Place", {robotItemId = itemId, position = {0, 0, 0}})
		assert(f.read(id).hp == spec.maxHP - 3 and f.energy(id) == energy)
		if spec.cargoUnits then
			local _, capacity = Inventory.readContainer(f.world, "cargo:" .. id)
			assert(capacity == spec.cargoUnits)
			local grant: Inventory.Grant = { kind = "GRANT", to = "cargo:" .. id, contentId = "MAT-01", quantity = 2 }
			f.inventory({ grant })
		end
		local destruction = assert((f.service.planDamage(f.world.context(), id, spec.maxHP)))
		f.commit(destruction)
		assert(Inventory.readRobotLocation(f.world, id) == "DESTROYED" and f.service.planDamage(f.world.context(), id, 1) == nil)
		if spec.cargoUnits then assert(contents(f, assert(destruction.events)[1].id) == 2) end
	end
	local f = fixture()
	f.create("BOT-06", "heavy", point(0))
	for _, row in { { "e", 4 }, { "d", 3 }, { "b", 2 }, { "primary", 1 }, { "a", 2 }, { "a", 2 }, { "outside", 7 } } do
		local id, x = row[1] :: string, row[2] :: number
		table.insert(f.group, { id = id, point = point(x) })
		f.commit(f.change("enemies", id, 100))
	end
	f.tick("heavy")
	f.tick("heavy", 1499)
	assert(f.energy("heavy") == 300 * E)
	f.tick("heavy", 1)
	for _, id in { "primary", "a", "b", "d" } do assert(f.world.read("enemies", id) == 65) end
	assert(f.world.read("enemies", "e") == 100 and f.world.read("enemies", "outside") == 100)
	assert(f.energy("heavy") == 300 * E - 1500 * 12)
	f.controls.wall = true
	table.clear(f.group)
	for _, row in { { "primary", 1 }, { "occluded", 5 }, { "outside", 7 } } do
		local id, x = row[1] :: string, row[2] :: number
		table.insert(f.group, { id = id, point = point(x) })
	end
	f.commit(f.change("enemies", "occluded", 100))
	f.tick("heavy", 1500)
	assert(f.world.read("enemies", "primary") == 30 and f.world.read("enemies", "occluded") == 100)
	assert(f.world.read("enemies", "outside") == 100 and f.energy("heavy") == 300 * E - 3000 * 12)
	print("[CONTENT03] Six identities, cargo limits, canonical energy, recalls and destruction; four unique ordered hits with one debit passed")
end

local function independentBarriers()
	local f = fixture()
	for _, id in { "a1", "a2", "a3", "b1" } do
		f.create(if id == "a1" then "BOT-02" else "BOT-05", id, point(0))
		f.send("Configure", { robotId = id, mode = "EXPLORE", targetId = if id == "b1" then "B" else "A" })
		f.send("Start", { robotId = id })
	end
	for _ = 1, 20 do
		f.timeBy(200)
		for _, id in { "a1", "a2", "a3", "b1" } do f.step(id) end
	end
	assert(f.read("a1").barrierSlot == 1 and f.read("a2").barrierSlot == 2 and f.read("a3").barrierSlot == nil)
	assert(f.energy("a3") == 400 * E and f.read("b1").barrierSlot == 1)
	assert(assert(f.world.region("A").hp) < 18000 and assert(f.world.region("B").hp) < 36000)
	for _, id in { "a1", "a2", "a3" } do f.send("Stop", { robotId = id }) end
	for _ = 1, 600 do f.tick("b1", 1000) end
	assert(f.world.region("B").status == "OPEN" and f.world.region("A").hp == 18000)
	f.send("Start", { robotId = "a2" })
	for _ = 1, 305 do f.tick("a2", 1000) end
	assert(f.world.region("A").status == "OPEN")
	local restored = fixture(f.world.snapshot())
	assert(restored.world.region("A").hp == 0 and restored.world.region("B").hp == 0)
	print("[CONTENT03] A/B independent slots, recovery and full 18000/36000 HP to permanent open on restore passed")
end

local function savedJump()
	local f = fixture()
	local base = assert((Schema.initial(f.world.snapshot())))
	f.create("BOT-05", "exit", point(0))
	configureHarvest(f, "exit")
	local saved = table.clone(f.read("exit"))
	saved.route = { kind = "UNDOCK", target = "station", destination = point(6), index = 1, waypoints = {
		{ point = point(2), jump = false }, { point = point(4), jump = true }, { point = point(6), jump = false },
	} }
	f.commit(f.change("robots", "robot:exit", assert(Value.snapshot(saved))))
	local rec = table.clone(assert((Schema.capture(base, f.world.snapshot()))))
	rec.meta = table.clone(rec.meta)
	rec.meta.lease = table.clone(rec.meta.lease)
	rec.meta.storageRevision, rec.meta.lease.epoch, rec.meta.lastWriteId = 1, 1, "saved-jump"
	local wire = assert(Codec.pack(assert((Schema.seal(rec, 21)))))
	local restored = fixture(Schema.runtime(assert((Schema.decode(wire, 21)))), true)
	table.insert(restored.stations, { id = "station", waitPoint = point(6), dockPoint = point(0), powered = true })
	assert(assert(restored.read("exit").route).waypoints[2].jump)
	restored.tick("exit")
	local cleared = assert(restored.read("exit").route)
	assert(cleared.kind == "UNDOCK" and cleared.target == "station" and #cleared.waypoints == 0)
	assert(assert(restored.read("exit").position).x == 0 and restored.energy("exit") == 400 * E)
	for _ = 1, 8 do restored.tick("exit") end
	assert(restored.profiles[1] == "ROBOT_WALK" and assert(restored.read("exit").position).x == 6)
	assert(restored.energy("exit") == 400 * E - 2000 and restored.read("exit").mode == "HARVEST")
	print("[CONTENT03] Encoded nonempty legacy jump route recovered with physical walking and one debit")
end

fleetContracts()
independentBarriers()
savedJump()

-- Real generation, production-buffer and Inventory plans; only map access and navigation are fixture ports.
local function logisticsFixture(restore: Coordinator.WorldSnapshot?)
	local trees = { ["S01-WOOD-01"] = 2, ["S01-WOOD-02"] = 7 }
	local mills = { west = 1, east = 3 }
	local serial = 0
	local stock = Resource.new({
		newId = function() serial += 1; return (if restore then "restored-stock-" else "stock-") .. serial end,
		interactionRangeStuds = 8, randomForGeneration = function() return math.min end,
		sitePosition = function(_, id) return if trees[id] then { trees[id], 0, 0 } else nil end,
		actorPosition = function(read, actor)
			local row = if actor.robotId then Robot.readRobot(read, actor.robotId) else nil
			local p = if row then row.position else nil
			return if p then { p.x, p.y, p.z } else nil
		end,
		producer = function(_, id)
			return if mills[id] then { position = { mills[id], 0, 0 }, definitionId = "FAC-11", contentId = "MAT-01" } else nil
		end,
		storagePosition = function(_, id) return if id == "box" then { 0, 0, 0 } else nil end,
		robotAccess = function() return nil end, access = function() return nil end,
		spawnClear = function() return true end, dropPosition = function() return nil end, dropClear = function() return true end,
	})
	local function sources(read: Coordinator.ReadPort, content: string, kind: string?): { Robot.Node }
		local out: { Robot.Node } = {}
		if content ~= "MAT-01" or (kind and kind ~= "FAC-11") then return out end
		for id, x in (if kind then mills else trees) do
			local site = if kind then nil else Resource.readSite(read, id)
			if site and site.readyAtMs then continue end
			local container
			if kind then container = stock.readProduction(read, id)
			else container = select(2, stock.readLootSource(read, id)) end
			local itemId = if container then container.orderedSlotItemRefs[1] else nil
			local item = if itemId then Inventory.readItem(read, itemId) else nil
			if kind and not item then continue end
			table.insert(out, { id = id, generation = if site then site.generation else 1, point = point(x),
				contentId = content, remainder = if item then { itemId = item.itemId, quantity = item.quantity } else nil })
		end
		return out
	end
	local plans: Robot.ResourcePlans = {
		planRobotTake = stock.planRobotTake, planRobotHarvest = stock.planRobotHarvest, planRobotDeliver = stock.planRobotDeliver,
		planDrop = function(read, context, kind, pos, items) return stock.planDrop(read, context, kind, pos, items, nil) end,
	}
	local f = fixture(restore, true, { resource = plans, sources = sources })
	local function produce(id: string, cycle: number)
		f.commit(assert((stock.planProductionCycle(f.world, f.world.context(), id, cycle))))
	end
	local function collect(id: string)
		f.create("BOT-01", id, point(0))
		f.send("Configure", { robotId = id, mode = "COLLECT", targetId = "FAC-11", storageId = "box", resourceId = "MAT-01" })
		f.send("Start", { robotId = id })
	end
	return f, produce, collect, trees
end

local function loadAcrossNodes()
	local f = logisticsFixture()
	f.create("BOT-01", "worker", point(0))
	configureHarvest(f, "worker")
	local peak, firstPickup = 0, false
	for _ = 1, 100 do
		f.tick("worker", 1000)
		local carry = contents(f, "cargo:worker")
		peak = math.max(peak, carry)
		if carry == 8 and contents(f, "box") == 0 then firstPickup = true end
		if contents(f, "box") > 0 then break end
	end
	assert(firstPickup and peak == 10 and contents(f, "box") == 10, "R22: first trip must deliver 8 + 2 wood")
	assert(contents(f, "resource:S01-WOOD-02") == 6 and contents(f, "cargo:worker") == 0)
	assert(assert(Resource.readSite(f.world, "S01-WOOD-02")).readyAtMs == nil)
	for _ = 1, 40 do
		f.tick("worker", 1000)
		if contents(f, "box") == 16 then break end
	end
	assert(contents(f, "box") == 16 and contents(f, "resource:S01-WOOD-02") == 0)
	assert(assert(Resource.readSite(f.world, "S01-WOOD-02")).readyAtMs ~= nil)
end

local function producerRaceAndPartialDelivery()
	local f, produce, collect = logisticsFixture()
	collect("one")
	collect("two")
	produce("west", 1)
	produce("east", 1)
	for _, id in { "one", "two" } do f.tick(id); f.tick(id) end
	f.timeBy(1000)
	local one = assert((f.service.planStep(f.world.context(), "one")))
	local two = assert((f.service.planStep(f.world.context(), "two")))
	local untouched = f.energy("two")
	f.commit(one)
	local accepted, conflict = f.world.commit(f.world.context(), two)
	assert(not accepted and conflict == "CONFLICT" and f.energy("two") == untouched)
	f.send("Stop", { robotId = "two" })
	assert(contents(f, "production:west") == 0 and contents(f, "cargo:one") == 2)
	for _ = 1, 12 do
		f.tick("one", 1000)
		assert(contents(f, "box") == 0, "R22: returned before taking completed output from both producers")
		if contents(f, "cargo:one") == 4 then break end
	end
	assert(contents(f, "cargo:one") == 4 and contents(f, "production:east") == 0)

	-- 24 slots of 50. Leave room for exactly one more wood in the assigned box.
	local filler: Inventory.Grant = { kind = "GRANT", to = "box", contentId = "MAT-02", quantity = 1150 }
	local wood: Inventory.Grant = { kind = "GRANT", to = "box", contentId = "MAT-01", quantity = 49 }
	f.inventory({ filler, wood })
	f.tick("one")
	assert(contents(f, "box") == 1200 and contents(f, "cargo:one") == 3)
	f.tick("one")
	assert(f.read("one").activity == "WAIT_STORAGE")
	produce("west", 2)
	f = logisticsFixture(f.world.snapshot())
	assert(contents(f, "cargo:one") == 3 and f.read("one").storageId == "box")
	f.send("Stop", { robotId = "one" })
	local room: Inventory.Operation = { kind = "CONSUME", sources = { "box" }, materials = { ["MAT-02"] = 50 } }
	f.inventory({ room })
	f.tick("one")
	assert(contents(f, "cargo:one") == 3 and contents(f, "production:west") == 2)
	f.send("Start", { robotId = "one" })
	f.tick("one")
	assert(contents(f, "cargo:one") == 0 and contents(f, "box") == 1153 and contents(f, "production:west") == 2)
end

local function reconfigureWithCargo()
	local f, produce, collect = logisticsFixture()
	produce("west", 1)
	collect("one")
	for _ = 1, 10 do
		f.tick("one", 1000)
		if contents(f, "cargo:one") == 2 then break end
	end
	local function cargoRef()
		return assert((Inventory.readContainer(f.world, "cargo:one"))).orderedSlotItemRefs[1]
	end
	local ref = assert(cargoRef())
	f.send("Configure", { robotId = "one", mode = "HARVEST", resourceId = "MAT-01", storageId = "box" })
	f.tick("one")
	assert(f.read("one").activity == "MANUAL_STOP" and cargoRef() == ref and contents(f, "cargo:one") == 2)
	f.send("Start", { robotId = "one" })
	f.tick("one")
	assert(contents(f, "box") == 2 and contents(f, "cargo:one") == 0)
	assert(assert(Resource.readSite(f.world, "S01-WOOD-01")).hp == 80)
end

local function unreachableAdditionalPickup()
	local f, _, _, trees = logisticsFixture()
	trees["S01-WOOD-02"] = 130 -- Outside the assigned box's radius.
	f.create("BOT-01", "worker", point(0))
	configureHarvest(f, "worker")
	for _ = 1, 16 do
		f.tick("worker", 1000)
		if contents(f, "cargo:worker") == 8 then break end
	end
	assert(contents(f, "cargo:worker") == 8)
	trees["S01-WOOD-02"] = 10
	f.controls.longDelivery = true -- Real path result for source-to-box exceeds 240.
	f.tick("worker")
	assert(contents(f, "box") == 8 and assert(Resource.readSite(f.world, "S01-WOOD-02")).hp == 80)
end

loadAcrossNodes()
producerRaceAndPartialDelivery()
reconfigureWithCargo()
unreachableAdditionalPickup()
print("[R22] Two-node 8+2, six left on site, two producer buffers, racing plans, partial unload priority and path limits passed")

local function robotRepairs()
	for _, row in Data.content.definitions do
		if row.category ~= "ROBOT" then continue end
		local f = fixture()
		local id = row.id
		local item = f.create(id, id)
		local repair = Robot.newRepairPort(f.world)
		assert(not repair.readStopped(f.world, id))
		local spec = (row.stats :: unknown) :: { maxHP: number, cargoUnits: number? }
		f.send("Place", { robotItemId = item, position = { 1, 0, 2 } })
		f.send("Configure", { robotId = id, mode = if spec.cargoUnits then "HARVEST" else "FOLLOW",
			resourceId = if spec.cargoUnits then "MAT-01" else nil, storageId = if spec.cargoUnits then "box" else nil,
			displayName = "Field test" })
		if spec.cargoUnits then
			local grant: Inventory.Grant = { kind = "GRANT", to = "cargo:" .. id, contentId = "MAT-01", quantity = 2 }
			f.inventory({ grant })
		end
		f.useEnergy(id, 1000, 0)
		local energy, cargo = f.energy(id), Inventory.readContainer(f.world, "cargo:" .. id)
		local max = spec.maxHP
		assert(not repair.planRestore(f.world, f.world.context(), id, max, max))
		f.commit(assert((f.service.planDamage(f.world.context(), id, 7))))
		if id == "BOT-01" then
			-- Previously saved stopped robots acquire their first revision on their next owner write.
			local old = table.clone(f.read(id))
			old.repairRevision = nil
			f.commit(f.change("robots", "robot:" .. id, (old :: unknown) :: Value.Data))
			assert(assert(repair.readStopped(f.world, id)).damageRevision == 0)
		end
		local before = f.read(id)
		local target = assert(repair.readStopped(f.world, id))
		assert(target.definitionId == id and target.hp == max - 7 and target.position[1] == 1 and target.position[3] == 2)
		assert(not repair.planRestore(f.world, f.world.context(), id, max - 8, max))
		assert(not repair.planRestore(f.world, f.world.context(), id, max - 7, max + 1))
		local staleContext = f.world.context()
		assert(f.world.transition(staleContext, "PAUSED_STORAGE"))
		f.resume()
		assert(not repair.planRestore(f.world, staleContext, id, max - 7, max))
		local plan = assert((repair.planRestore(f.world, f.world.context(), id, max - 7, max)))
		assert(plan.owner == "Robot" and #plan.writes == 1 and plan.writes[1].expected == (before :: unknown))
		f.commit({ expectedRevision = f.world.revision(), plans = { plan } })
		local after = f.read(id)
		local expected = table.clone(before)
		expected.hp, expected.repairRevision = max, after.repairRevision
		assert(Value.equal((expected :: unknown) :: Value.Data, (after :: unknown) :: Value.Data))
		assert(assert(after.repairRevision) > target.damageRevision)
		assert(f.energy(id) == energy and Inventory.readContainer(f.world, "cargo:" .. id) == cargo)
		assert(select(2, Inventory.readRobotLocation(f.world, id)) == item)
		f.commit(assert((f.service.planDamage(f.world.context(), id, max))))
		assert(not repair.readStopped(f.world, id) and not repair.planRestore(f.world, f.world.context(), id, 0, max))
	end
end

robotRepairs()
print("[RobotRepair] Six real owner plans preserve identity, configuration, cargo and E; portable and destroyed targets rejected")

local function storageCorner()
	-- Storage approach lies just outside reach. A full sweep hits the box corner.
	for _, mode in { "corner", "blocked", "occluded" } do
		local f = fixture()
		f.controls.boxPoint = point(4.009)
		f.controls.obstacle = mode
		f.create("BOT-01", "carrier", point(0))
		configureHarvest(f, "carrier")
		local load: Inventory.Grant = { kind="GRANT", to="cargo:carrier", contentId="MAT-01", quantity=10 }
		f.inventory({load})
		for _ = 1, 5 do f.tick("carrier") end
		local x = assert(f.read("carrier").position).x
		if mode == "corner" then
			assert(x > 0 and x < 1.1, "carrier stuck outside delivery reach")
			assert(contents(f,"box")==10 and contents(f,"cargo:carrier")==0)
			assert(f.energy("carrier") < 100*E and f.energy("carrier") > 100*E-800)
		else
			assert(x==0 and contents(f,"box")==0 and contents(f,"cargo:carrier")==10)
			assert(f.energy("carrier")==100*E)
		end
	end
	print("[ART-PRODUCT-01] Storage corner, blocked sweep, occlusion and energy passed")
end
storageCorner()

return fixture
