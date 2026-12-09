--!strict

local HttpService = game:GetService("HttpService")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Data = require("./config/RuntimeData")
local Building = require("./services/BuildingService")
local Inventory = require("./services/InventoryService")
local Power = require("./services/PowerService")
local Robot = require("./services/RobotService")
local World = require("./services/WorldService")
local VerticalWorld = require("./bootstrap/VerticalWorld")
local CommandSchema = require("./security/CommandSchema")
local ChangeSet = require("./state/ChangeSet")
local PathQueue = require("./simulation/PathQueue")
local SpatialIndex = require("./simulation/SpatialIndex")

type Point = SpatialIndex.Point
type FixturePorts = {
	read map: VerticalWorld.Geometry, read spawn: Point, read computePath: PathQueue.Compute,
	read project: (World.World, nil) -> (),
}

local E = Power.unitsPerE
local function pt(x: number, z: number, y: number?): Point return { x = x, y = y or 3, z = z } end
local function vec(p: Point): Vector3 return Vector3.new(p.x, p.y, p.z) end
local function state(text: string) workspace:SetAttribute("ChargeStatus", text) end
local function log(label: string, value: { [string]: any })
	print("[CHARGE] " .. label .. " " .. HttpService:JSONEncode(value))
end

local function mark(name: string, point: Point, color: Color3)
	local p = Instance.new("Part")
	p.Name, p.Shape, p.Size, p.Position = name, Enum.PartType.Ball, Vector3.one, vec(point)
	p.Color, p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery = color, true, false, false, false
	p.Parent = workspace
end

local function run(ports: FixturePorts, blockExit: boolean)
	local clockStart, serial = os.clock(), 0
	local function newId(): string serial += 1; return string.format("charge-%04d", serial) end
	local tracePaths = false
	local pathCount, cancellations = 0, 0
	local observed: { [string]: boolean } = {}
	local function traceOnce(label: string, from: Point, to: Point, value: { [string]: any })
		local key = label .. string.format("%.1f,%.1f->%.1f,%.1f", from.x, from.z, to.x, to.z)
		if observed[key] then return end
		observed[key] = true
		value.from, value.to = from, to
		log(label, value)
	end
	local world: World.World
	local function instrumented(from: Point, to: Point, done: PathQueue.Complete, profile: PathQueue.Profile?): PathQueue.Cancel?
		pathCount += 1
		local revision, terrain, engine = world.revision(), ports.map.terrainVersion(), world.navigationVersion()
		local cancel = ports.computePath(from, to, function(waypoints)
			if tracePaths then
				local last = if waypoints then waypoints[#waypoints] else nil
				traceOnce("adapter-path", from, to, { result = if last then "Success" else "NoPath",
					gap = if last then (vec(last.point) - vec(to)).Magnitude else nil, waypoints = waypoints, profile = profile,
					revision = revision, finishRevision = world.revision(), terrain = terrain,
					terrainAtFinish = ports.map.terrainVersion(), engine = engine, engineAtFinish = world.navigationVersion() })
			end
			done(waypoints)
		end, profile)
		return function()
			cancellations += 1
			if tracePaths then traceOnce("cancel", from, to, { revision = revision, terrain = terrain, engine = engine }) end
			if cancel then cancel() end
		end
	end
	world = World.new({
		binding = { worldId = "charge-local", runId = "charge-run", worldOwnerUserId = 21,
			sessionNonce = "charge-nonce", leaseId = "charge-lease", leaseEpoch = 1 },
		rules = Data.rules.world, expansion = Data.rules.expansion, spawn = ports.spawn,
		nowMs = function() return (os.clock() - clockStart) * 5000 end, computePath = instrumented,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local function commit(batch: ChangeSet.Batch)
		local receipt, err = world.commit(world.context(), batch)
		assert(receipt, tostring(err))
	end
	commit(assert((Inventory.plan(world, { Inventory.openBag(21) }, newId))))
	local geometry = table.clone(ports.map)
	geometry.sweep = function(from, to, jump)
		local allowed = ports.map.sweep(from, to, jump)
		if tracePaths and not allowed then
			local params = RaycastParams.new()
			params.RespectCanCollide = true
			local hit = workspace:Blockcast(CFrame.new(vec(from)), Vector3.new(1.2, 1.5, 1.2), vec(to) - vec(from), params)
			traceOnce("blocked-segment", from, to, { jump = jump, terrain = ports.map.terrainVersion(),
				blocker = if hit then hit.Instance.Name else nil })
		end
		return allowed
	end
	local live = VerticalWorld.new(world, geometry, newId)
	-- These members are exposed by the fixture builder in the private Place only.
	local robot = (live :: any).chargeRobot :: ReturnTypeRobot
	local facilities = (live :: any).chargeFacilities :: Power.BuildingRead
	local function settle(onSlice: ((Power.Supply) -> ())?)
		local context = world.context()
		while true do
			local plan, err, supply = robot.planPower(context, facilities)
			assert(not err, tostring(err))
			if not plan then return end
			commit(plan)
			if onSlice and supply then onSlice(supply) end
		end
	end
	local function stepClock()
		assert(world.step())
		settle(nil)
	end
	local function actor(at: Point)
		local current = assert(world.read("player", "state"))
		local copy = table.clone(current :: { [string]: any })
		copy.position = { at.x, at.y, at.z }
		commit({ expectedRevision = world.revision(), plans = { { owner = "Player", writes = {
			{ scope = "player", key = "state", expected = current, nextValue = copy },
		} } } })
	end
	local seq = 0
	local function command(name: string, payload: { [string]: any })
		stepClock()
		seq += 1
		local ctx = world.context()
		local parsed, err = CommandSchema.parse({ v = 1, seq = seq, runId = ctx.runId,
			sessionNonce = ctx.sessionNonce, command = name, payload = payload })
		assert(parsed, name .. ":" .. tostring(err))
		local result = live.planners[name](ctx, parsed.command, world)
		assert(result.kind == "WRITE", name .. ":" .. tostring(if result.kind == "REJECT" then result.code else result.kind))
		commit(result.batch)
	end
	local function item(content: string, installed: boolean, id: string?): string
		local grant: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = content, quantity = 1,
			cost = if installed then { ["MAT-03"] = 1 } else nil, robotId = id }
		local plan, err = Inventory.plan(world, { grant }, newId)
		assert(plan, content .. ":" .. tostring(err))
		if id then
			for _, part in assert((Robot.planCreate(world, id, content))).plans do table.insert(plan.plans, part) end
		end
		commit(plan)
		local bag = assert((Inventory.readContainer(world, "bag")))
		for _, ref in bag.orderedSlotItemRefs do
			if assert(Inventory.readItem(world, ref)).contentId == content then return ref end
		end
		error("missing " .. content)
	end
	local function install(content: string, x: number, z: number): Building.Facility
		command("Build.PlaceItem", { itemId = item(content, true, nil), gridX = x, gridZ = z, rotation = 0 })
		local ids = Building.ids(world)
		return assert(Building.read(world, ids[#ids]))
	end
	local function place(content: string, id: string, at: Point)
		assert(ports.map.floor(at, 2, 2), "blocked setup for " .. id)
		actor(at)
		command("Robot.Place", { robotItemId = item(content, false, id), position = { at.x, at.y, at.z } })
	end

	actor(pt(-18, 99))
	commit(assert((Inventory.plan(world, {
		{ kind = "GRANT", to = "bag", contentId = "MAT-01", quantity = 12 },
	}, newId))))
	command("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = -6, gridZ = 23, rotation = 0 })
	local box = assert(Building.read(world, Building.ids(world)[1]))
	local solar = install("FAC-18", -5, 25)
	local battery = install("FAC-19", -2, 24)
	local charger = install("FAC-20", -3, 26)
	ports.project(world, nil)
	local dock = pt(charger.x, charger.z + charger.depth * Data.rules.building.gridStuds / 2 + 2, charger.y)
	local waiting = pt(dock.x, dock.z + 4, dock.y)
	mark("Charging dock", dock, Color3.fromRGB(255, 199, 74))
	mark("Waiting point", waiting, Color3.fromRGB(95, 187, 255))
	log("layout", { charger = charger, wait = waiting, dock = dock, solar = solar.id, battery = battery.id,
		waitFloor = ports.map.floor(waiting, 1.2, 1.2), dockFloor = ports.map.floor(dock, 1.2, 1.2),
		directSweep = ports.map.sweep(waiting, dock, false), terrain = ports.map.terrainVersion(), engine = world.navigationVersion() })
	-- Record raw native waypoints separately from Main's mapped waypoints.
	local function native(from: Point, to: Point)
		local path = PathfindingService:CreatePath()
		path:ComputeAsync(vec(from), vec(to))
		local points = {}
		for _, waypoint in path:GetWaypoints() do
			local p = waypoint.Position
			table.insert(points, { x = p.X, y = p.Y, z = p.Z, jump = waypoint.Action.Name })
		end
		log("native", { from = from, to = to, status = path.Status.Name, waypoints = points })
		path:Destroy()
	end
	native(waiting, dock)

	-- Place through the real commands, then consume a small test deficit through the real Power plan.
	-- The station receives energy only from the installed solar generator and battery.
	place("BOT-01", "worker", pt(box.x, box.z + box.depth * Data.rules.building.gridStuds / 2 + 1.5))
	command("Robot.Configure", { robotId = "worker", mode = "HARVEST", resourceId = "MAT-01", storageId = box.storageContainerId })
	command("Robot.Start", { robotId = "worker" })
	place("BOT-03", "guard", pt(-10, 96))
	command("Robot.Configure", { robotId = "guard", mode = "FOLLOW" })
	command("Robot.Start", { robotId = "guard" })
	local ids = { "worker", "guard" }
	local function bot(id: string): Robot.Record return assert(Robot.readRobot(world, id)) end
	local function energy(id: string): number return Power.readRobotEnergy(world, id, bot(id).definitionId) end
	for _, id in ids do
		local at = assert(bot(id).position)
		native(at, waiting)
		actor(at)
		local spent = assert((Power.planConsumeRobot(world, id, bot(id).definitionId, 120000, 0)))
		commit({ expectedRevision = world.revision(), plans = { spent } })
		command("Robot.RequestCharge", { robotId = id })
	end
	local followTarget = pt(7, 97)
	actor(followTarget)
	tracePaths = true
	local lastDock: string? = nil
	local order, completions = {}, {}
	local charged, exited, restored = {}, {}, {}
	local observedStates: { [string]: boolean } = {}
	local queuedTogether = false
	local blocker: Part? = nil
	local failedExitAt: number? = nil
	local reopened = false
	local storage = assert(box.storageContainerId)
	local totalSupplied = 0
	local startedAt = os.clock()
	local lastSample = 0
	while os.clock() - startedAt < 32 do
		task.wait(0.04)
		assert(world.step())
		local context = world.context()
		local beforeBattery = Power.readBattery(world, battery.id)
		local beforeEnergy: { [string]: number } = { worker = energy("worker"), guard = energy("guard") }
		settle(function(supply)
			local consumption = supply.consumption[charger.id]
			local used = if consumption then consumption.units else 0
			local generation = supply.generation[solar.id]
			local stored = Power.readBattery(world, battery.id)
			assert(stored == beforeBattery + (if generation then generation.units else 0) - used, "battery supply mismatch")
			beforeBattery = stored
			local reserved = Power.readDock(world, charger.id)
			if reserved ~= lastDock then
				log("slot", { previous = lastDock or "-", owner = reserved or "-", at = supply.throughActiveMs })
				lastDock = reserved
				if reserved then table.insert(order, reserved) end
			end
			if consumption and used > 0 then
				totalSupplied += consumption.units
				-- The final fully supplied slice releases the slot in this commit.
				local completion = supply.chargeCompleted[1]
				local owner = if completion then completion.robotId else reserved
				assert(owner and bot(owner).position and vec(assert(bot(owner).position)) == vec(dock))
				assert(energy(owner) - beforeEnergy[owner] == used, "robot supply mismatch")
				if not charged[owner] then
					charged[owner] = true
					log("energy-increase", { robot = owner, energy = energy(owner) / E,
						battery = Power.readBattery(world, battery.id) / E, supplied = consumption.units / E })
				end
			end
			for _, id in ids do beforeEnergy[id] = energy(id) end
			for _, result in supply.chargeCompleted do
				local id = result.robotId
				assert(energy(id) == (if id == "worker" then 100 else 150) * E)
				assert(not bot(id).charge and Power.readDock(world, charger.id) == nil)
				assert(bot(id).enabled)
				table.insert(completions, id)
				log("full-and-released", { robot = id, energy = energy(id) / E, at = supply.throughActiveMs })
				if blockExit and id == "worker" then
					local gate = Instance.new("Part")
					gate.Name, gate.Anchored = "R20 exit obstacle", true
					gate.Size, gate.Position = Vector3.new(4, 8, 3), vec(waiting) + Vector3.new(0, 1, 0)
					gate.Color = Color3.fromRGB(228, 85, 64)
					gate.Parent = workspace
					blocker = gate
					log("exit-obstacle", { at = supply.throughActiveMs, position = waiting })
				end
			end
		end)
		for _, id in ids do
			local plan, err = robot.planStep(context, id)
			assert(not err, tostring(err))
			if plan then commit(plan) end
			local row = bot(id)
			local status = row.activity
			if id == "worker" and blocker and status == "NO_PATH" then
				assert(row.route and row.route.kind == "UNDOCK" and #row.route.waypoints == 0, "R20: lost blocked exit intent")
				assert(vec(assert(row.position)) == vec(dock) and energy(id) == 100 * E and row.charge == nil
					and Power.readDock(world, charger.id) == nil, "R20: blocked exit changed energy, position or slot")
				if not failedExitAt then
					failedExitAt = os.clock()
					log("exit-blocked", { at = context.activeTimeMs, position = row.position, energy = energy(id) / E })
				elseif os.clock() - failedExitAt >= 0.8 then
					blocker:Destroy()
					blocker, reopened = nil, true
					log("exit-reopened", { at = context.activeTimeMs })
				end
			end
			if not observedStates[id .. status] then
				observedStates[id .. status] = true
				log("robot", { robot = id, activity = status, mode = row.mode, position = row.position, charge = row.charge,
					energy = energy(id) / E })
			end
			if table.find(completions, id) and row.position then
				if not exited[id] and vec(row.position) == vec(waiting) then
					exited[id] = true
					log("exit", { robot = id, at = context.activeTimeMs, position = row.position })
				end
				if id == "worker" then
					restored.worker = exited.worker and row.enabled and row.mode == "HARVEST"
				elseif row.enabled and row.mode == "FOLLOW"
					and (vec(row.position) - vec(followTarget)).Magnitude <= Data.rules.robot.followStopStuds + 0.01 then
					restored.guard = exited.guard
				end
			end
		end
		for _, id in ids do
			local other = if id == "worker" then "guard" else "worker"
			if bot(id).activity == "QUEUE_CHARGE" and bot(other).activity == "CHARGING" then queuedTogether = true end
		end
		ports.project(world, nil)
		local now = os.clock()
		if now - lastSample >= 1 then
			lastSample = now
			local at = context.activeTimeMs
			local powered = Power.readBattery(world, battery.id) / E
			state(string.format("BOT-01 %s %.2fE  |  BOT-03 %s %.2fE  |  slot %s  |  battery %.2fE",
				bot("worker").activity, energy("worker") / E, bot("guard").activity, energy("guard") / E, lastDock or "-", powered))
			log("power", { at = at, battery = powered, daylight = at < Data.rules.world.daylightMs,
				dock = lastDock or "-", paths = pathCount, cancellations = cancellations, supplied = totalSupplied / E })
		end
		local _, _, used = Inventory.readContainer(world, storage)
		if restored.worker and restored.guard and used and used > 0 then break end
	end
	workspace:SetAttribute("ChargeSlots", table.concat(order, ","))
	workspace:SetAttribute("ChargeFull", table.concat(completions, ","))
	assert(#order == 2 and order[1] ~= order[2] and #completions == 2 and completions[1] == order[1] and completions[2] == order[2],
		"sequential charge failed")
	assert(not blockExit or reopened, "R20: no blocked exit was observed and reopened")
	assert(queuedTogether, "the second robot never queued while the first was docked")
	assert(charged.worker and charged.guard and restored.worker and restored.guard and totalSupplied > 0, "energy or task resume failed")
	local _, _, used = Inventory.readContainer(world, storage)
	assert(used and used > 0 and not Power.readDock(world, charger.id), "harvest return or dock release failed")
	log("PASS", { order = order, completions = completions, supplied = totalSupplied / E, occupiedStorageSlots = used,
		queuedTogether = queuedTogether, recoveredExit = reopened })
	state(if blockExit then "PASS · blocked exit recovered, harvest resumed" else "PASS · sequential charge, full release, harvest + follow resumed")
end

type ReturnTypeRobot = typeof(Robot.new(nil :: never, nil :: never))

local Fixture = {}
function Fixture.attach(ports: FixturePorts)
	assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0)
	local running = false
	local function start(blockExit: boolean)
		if running then return end
		running = true
		state("RUNNING · charger geometry and native paths")
		task.defer(function()
			local ok, err = pcall(run, ports, blockExit)
			if not ok then
				log("FAIL", { error = tostring(err) })
				state("FAIL · " .. tostring(err))
			end
		end)
	end
	local trigger = Instance.new("RemoteEvent")
	trigger.Name = "ChargeFixtureStart"
	trigger.OnServerEvent:Connect(function(_, scenario)
		start(scenario == "blocked-exit")
	end)
	trigger.Parent = ReplicatedStorage
	workspace:GetAttributeChangedSignal("ChargeFixtureRun"):Connect(function()
		start(workspace:GetAttribute("ChargeFixtureRun") == "blocked-exit")
	end)
	state("READY · charging only")
end
return Fixture
