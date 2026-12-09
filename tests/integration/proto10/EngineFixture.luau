--!strict

-- Installed only by build_t2_fixture.py. Every gameplay request uses the live server router.
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Player = require("./services/PlayerService")
local Enemy = require("./services/EnemyService")
local Building = require("./services/BuildingService")
local Resource = require("./services/ResourceService")
local Inventory = require("./services/InventoryService")
local Robot = require("./services/RobotService")
local Power = require("./services/PowerService")
local ChangeSet = require("./state/ChangeSet")
local WorldService = require("./services/WorldService")
local Session = require("./bootstrap/ServerSession")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Field = {}

type World = WorldService.World
type Binding = { read controller: Session.Controller, read player: Player, read id: number }
type Clock = { read read: () -> number, read step: (number) -> (), read rate: (number) -> () }
type Options = {
	read binding: () -> Binding?, read clock: Clock, read reconnect: () -> (),
	read revive: ({ number }) -> { number }?,
}

function Field.clock(seconds: () -> number): Clock
	local at, elapsed, rate = seconds(), 0, 1
	local function read(): number return elapsed + (seconds() - at) * 1000 * rate end
	return {
		read = read,
		step = function(duration) elapsed += duration end,
		rate = function(nextRate) elapsed, at, rate = read(), seconds(), nextRate end,
	}
end

local function id(): string return HttpService:GenerateGUID(false) end

function Field.attach(main: Script, opts: Options)
	assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0, "LOCAL fixture only")
	local responses: { string } = {}
	local busy = false
	local seq = 10000
	local function get(): (Binding, World)
		local entry = assert(opts.binding(), "no binding")
		return entry, assert(entry.controller.world())
	end
	local function report(label: string, data: unknown)
		local row = label .. " " .. HttpService:JSONEncode(data)
		table.insert(responses, row)
		print("[T2 ENGINE FIXTURE]", row)
	end
	local function waitFor(check: () -> boolean, description: string, deadline: number?)
		local limit = os.clock() + (deadline or 12)
		while not check() do
			assert(os.clock() < limit, description)
			task.wait(0.1)
		end
	end
	local function input(name: string, payload: Value.Dictionary): Protocol.CommandResult
		local entry, world = get()
		local context = world.context()
		seq += 1
		local reply = entry.controller.handle(entry.id, { v = 1, seq = seq, runId = context.runId,
			sessionNonce = context.sessionNonce, command = name, payload = payload })
		assert(reply.ok, name .. "=" .. reply.code)
		return reply
	end
	local function at(x: number, z: number, facing: number?)
		local entry = get()
		local character = assert(entry.player.Character)
		character:PivotTo(CFrame.new(x, 3, z) * CFrame.Angles(0, -(facing or 0), 0))
		entry.controller.trackPosition({ x, 3, z }, facing or 0)
	end
	local function findItem(world: World, content: string): Inventory.Item?
		local container = assert((Inventory.readContainer(world, "bag")))
		for _, ref in container.orderedSlotItemRefs do
			local row = assert(Inventory.readItem(world, ref))
			if row.contentId == content then return row end
		end
		return nil
	end
	local function grant(content: string, quantity: number, construction: boolean?, robotId: string?): Inventory.Item
		local _, world = get()
		local op: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = content, quantity = quantity,
			cost = if construction then { ["MAT-03"] = 1 } else nil, robotId = robotId }
		local effects = assert((Inventory.plan(world, { op }, id)))
		if robotId then
			local robot = assert((Robot.planCreate(world, robotId, content)))
			for _, plan in robot.plans do table.insert(effects.plans, plan) end
		end
		assert(world.commit(world.context(), effects))
		return assert(findItem(world, content))
	end
	local function install(content: string, x: number, z: number): Building.Facility
		local row = grant(content, 1, true)
		input("Build.PlaceItem", { itemId = row.itemId, gridX = x, gridZ = z, rotation = 0 })
		local _, world = get()
		local facilities = Building.ids(world)
		return assert(Building.read(world, facilities[#facilities]))
	end
	local function robot(content: string, x: number, z: number): string
		local robotId = id()
		local row = grant(content, 1, false, robotId)
		input("Robot.Place", { robotItemId = row.itemId, position = { x, 3, z } })
		return robotId
	end
	local function immunity(enabled: boolean?)
		local _, world = get()
		local state = table.clone(assert(Player.read(world)))
		state.reviveImmunityUntilActiveMs = if enabled == false then 0 else world.context().activeTimeMs + 3_600_000
		assert(world.commit(world.context(), {
			expectedRevision = world.revision(),
			plans = { { owner = "Player", writes = {
				{ scope = "player", key = "state", expected = world.read("player", "state"), nextValue = Value.snapshot(state) },
			} } },
		}))
	end
	local function snapshot()
		local _, world = get()
		local context = world.context()
		local _, capacity, bagUse = Inventory.readContainer(world, "bag")
		local bots = {}
		for _, robotId in Robot.ids(world) do
			local bot = assert(Robot.readRobot(world, robotId))
			table.insert(bots, { id = robotId, position = bot.position, hp = bot.hp, mode = bot.mode, activity = bot.activity,
				energy = Power.readRobotEnergy(world, robotId, bot.definitionId) / Power.unitsPerE })
		end
		local player = Player.read(world)
		return { phase = context.phase, activeMs = context.activeTimeMs, runId = context.runId,
			player = if player then { hp = player.hp, hunger = player.hunger, position = player.position, facing = player.facing } else nil,
			bagSlots = capacity, bagUse = bagUse, population = Enemy.population(world, context.activeTimeMs),
			robots = bots, facilities = #Building.ids(world), regionA = world.region("A").status }
	end

	local function economy()
		immunity()
		opts.clock.rate(5)
		at(-18, 99)
		grant("MAT-01", 12)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = -6, gridZ = 23, rotation = 0 })
		local _, world = get()
		local facilities = Building.ids(world)
		local row = assert(Building.read(world, facilities[#facilities]))
		local storage = assert(row.storageContainerId)
		local worker = robot("BOT-01", -20, 101)
		input("Robot.Configure", { robotId = worker, mode = "HARVEST", resourceId = "MAT-01", storageId = storage })
		input("Robot.Start", { robotId = worker })
		local solar = install("FAC-18", -5, 25)
		local battery = install("FAC-19", -2, 24)
		local charger = install("FAC-20", -3, 26)
		report("economy-setup", { worker = worker, storage = storage, solar = solar.id, battery = battery.id, charger = charger.id })
		waitFor(function()
			local _, _, used = Inventory.readContainer(world, storage)
			return used ~= nil and used > 0
		end, "BOT-01 did not deliver to the assigned container", 24)
		local box = assert((Inventory.readContainer(world, storage)))
		local wood = 0
		for _, ref in box.orderedSlotItemRefs do
			local item = assert(Inventory.readItem(world, ref))
			assert(item.contentId == "MAT-01")
			wood += item.quantity
		end
		report("haul", { wood = wood, node = Resource.readSite(world, "S01-WOOD-01"), energy = Power.readRobotEnergy(world, worker, "BOT-01"),
			battery = Power.readBattery(world, battery.id), robot = Robot.readRobot(world, worker) })
		at(-18, 100)
		local guard = robot("BOT-03", -14, 96)
		input("Robot.Configure", { robotId = guard, mode = "FOLLOW" })
		input("Robot.Start", { robotId = guard })
		at(-4, 97)
		waitFor(function()
			local current = assert(Robot.readRobot(world, guard))
			return current.position ~= nil and current.position.x > -12
		end, "BOT-03 did not follow", 16)
		report("follow", snapshot())
		local guardAt = assert(assert(Robot.readRobot(world, guard)).position)
		at(guardAt.x, guardAt.z)
		input("Robot.Configure", { robotId = guard, mode = "DEFEND" })
		input("Robot.Start", { robotId = guard })
		local targetId = assert(Enemy.ids(world)[1])
		local target = table.clone(assert(Enemy.read(world, targetId)))
		target.position = { x = guardAt.x + 2.5, y = 3, z = guardAt.z }
		target.origin = target.position
		target.attackedByPlayer = false
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = {
			{ owner = "Enemy", writes = { { scope = "enemies", key = "unit:" .. target.id,
				expected = world.read("enemies", "unit:" .. target.id), nextValue = Value.snapshot(target) } } },
		} }))
		waitFor(function()
			local current = Enemy.read(world, targetId)
			return not current or current.hp < target.hp
		end, "BOT-03 did not damage its attack target", 12)
		report("defend", { startHP = target.hp, afterHP = if Enemy.read(world, targetId) then assert(Enemy.read(world, targetId)).hp else 0 })

		for _, robotId in { worker, guard } do
			local row = assert(Robot.readRobot(world, robotId))
			local spot = assert(row.position)
			local spent = assert((Power.planConsumeRobot(world, robotId, row.definitionId, 30000, 0)))
			assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { spent } }))
			at(spot.x, spot.z)
			input("Robot.RequestCharge", { robotId = robotId })
		end
		local seen: { [string]: boolean } = {}
		local completed, failure = pcall(waitFor, function()
			local dock = Power.readDock(world, charger.id)
			if dock and not seen[dock] then
				seen[dock] = true
				report("dock", { robot = dock, activeMs = world.context().activeTimeMs })
			end
			local first = assert(Robot.readRobot(world, worker))
			local second = assert(Robot.readRobot(world, guard))
			return seen[worker] == true and seen[guard] == true and first.charge == nil and second.charge == nil
		end, "both robots did not take turns charging and return to work", 38)
		report("charge", { worker = Robot.readRobot(world, worker), guard = Robot.readRobot(world, guard),
			battery = Power.readBattery(world, battery.id), dock = Power.readDock(world, charger.id), completed = completed })
		assert(completed, tostring(failure))
		opts.clock.rate(1)
	end

	local function expansion()
		immunity()
		opts.clock.rate(4)
		at(84, -20.4)
		local _, world = get()
		assert(opts.revive({ 84, 3, -28 }) == nil, "locked arena accepted")
		local region = world.region("A")
		assert(world.hitBarrier(world.context(), "A", assert(region.hp) - 40, 2))
		local pick = grant("TOOL-04", 1)
		input("Inventory.SetQuickslot", { index = 1, itemId = pick.itemId })
		input("Action.Begin", { intent = "EXPLORE", targetId = "DEV-P07-BARRIER-A" })
		assert(world.region("A").hp == 30 and assert(Inventory.readItem(world, pick.itemId)).durability == assert(pick.durability) - 1)
		report("pick", { remainingHP = world.region("A").hp, durability = assert(Inventory.readItem(world, pick.itemId)).durability })
		local builder = robot("BOT-02", 88, -18)
		input("Robot.Configure", { robotId = builder, mode = "EXPLORE", targetId = "A" })
		input("Robot.Start", { robotId = builder })
		waitFor(function() return world.region("A").status == "OPEN" end, "BOT-02 did not open the barrier", 20)
		local model = workspace:WaitForChild("DEV-PROTO-07"):WaitForChild("BossArena")
		local gate = model:WaitForChild("ExpansionBarrier"):WaitForChild("Bulkhead") :: BasePart
		waitFor(function() return not gate.CanCollide end, "committed OPEN did not clear physical blocker")
		local path = game:GetService("PathfindingService"):CreatePath()
		path:ComputeAsync(Vector3.new(84, 3, -19), Vector3.new(84, 3, -65))
		local result = path.Status
		path:Destroy()
		assert(result == Enum.PathStatus.Success, "opened gate has no traversable path")
		assert(opts.revive({ 84, 3, -31 }) ~= nil and opts.revive({ 84, 3, -19 }) ~= nil, "open boundary blocks valid positions")
		report("expansion", { gateCollides = gate.CanCollide, record = world.region("A"), path = result.Name, robot = Robot.readRobot(world, builder) })

		local function checkEdge(from: number, blockedZ: number, allowedZ: number)
			local obstacles = Instance.new("Folder")
			obstacles.Name = "ReviveFixtureObstacles"
			obstacles.Parent = workspace
			for _, p in { Vector3.new(84, 5.35, from), Vector3.new(80, 5.35, from),
				Vector3.new(88, 5.35, from), Vector3.new(84, 5.35, blockedZ) } do
				local part = Instance.new("Part")
				part.Size, part.Position, part.Anchored = Vector3.new(2.5, 0.9, 2.5), p, true
				part.Parent = obstacles
			end
			local rejected = opts.revive({ 84, 3, from }) == nil
			local otherSide = opts.revive({ 84, 3, allowedZ }) ~= nil
			obstacles:Destroy()
			assert(rejected and otherSide, "candidate crossed an arena boundary")
			report("revive-edge", { originZ = from, denied = rejected, separatelyValidZ = allowedZ })
		end
		checkEdge(-27.3, -31.3, -23.3)
		checkEdge(-23.0, -19.0, -27.0)
		opts.clock.rate(1)
	end

	local function boss()
		immunity()
		opts.clock.rate(3)
		local _, world = get()
		if world.region("A").status ~= "OPEN" then expansion() end
		immunity()
		opts.clock.rate(3)
		local current: Enemy.Unit? = nil
		for _, enemyId in Enemy.ids(world) do
			local unit = assert(Enemy.read(world, enemyId))
			if unit.population == "BOSS" then current = unit; break end
		end
		local unit = assert(current, "trial boss not spawned")
		at(unit.position.x, unit.position.z + 14)
		local prepared = table.clone(unit)
		prepared.hp = 90
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = {
			{ owner = "Enemy", writes = { { scope = "enemies", key = "unit:" .. unit.id,
				expected = world.read("enemies", "unit:" .. unit.id), nextValue = Value.snapshot(prepared) } } },
		} }))
		local gun = grant("RANGED-09", 1)
		grant("AMMO-06", 5)
		input("Inventory.SetQuickslot", { index = 2, itemId = gun.itemId })
		input("Inventory.SelectQuickslot", { index = 2 })
		input("Combat.Reload", { weaponItemId = gun.itemId })
		waitFor(function() return (assert(Inventory.readItem(world, gun.itemId)).loadedAmmo or 0) > 0 end, "ranged reload did not complete")
		local aim = assert(Enemy.read(world, unit.id)).position
		local center = Vector3.new(aim.x, aim.y, aim.z)
		local character = assert((get()).player.Character)
		local ray = RaycastParams.new()
		ray.RespectCanCollide = true
		ray.FilterDescendantsInstances = { character }
		local firingPoint: Vector3? = nil
		for _, offset in { Vector3.zAxis, -Vector3.zAxis, Vector3.xAxis, -Vector3.xAxis } do
			local candidate = center + offset * 8
			if opts.revive({ candidate.X, candidate.Y, candidate.Z }) ~= nil
				and workspace:Raycast(candidate, center - candidate, ray) == nil then
				firingPoint = candidate
				break
			end
		end
		local spot = assert(firingPoint, "no clear firing point in the arena")
		at(spot.X, spot.Z, math.atan2(aim.x - spot.X, spot.Z - aim.z))
		immunity(false)
		local shot = input("Action.Begin", { intent = "ATTACK" })
		report("boss-shot", { station = { spot.X, spot.Y, spot.Z }, target = aim,
			remainingHP = if Enemy.read(world, unit.id) then assert(Enemy.read(world, unit.id)).hp else 0 })
		local entry = get()
		local context = world.context()
		local again = entry.controller.handle(entry.id, { v = 1, seq = seq, runId = context.runId,
			sessionNonce = context.sessionNonce, command = "Action.Begin", payload = { intent = "ATTACK" } })
		local rewardId = "defeat:" .. unit.id
		local reward = assert(Resource.readDrop(world, rewardId), "boss reward missing")
		assert(Enemy.read(world, unit.id) == nil and reward.kind == "BOSS" and reward.expiresAtMs == nil
			and again.stateRevision == shot.stateRevision)
		local count = 0
		for _, dropId in Resource.dropIds(world.snapshot().slices.resources) do
			if dropId == rewardId then count += 1 end
		end
		assert(count == 1)
		report("boss", { reward = rewardId, count = count, replayRevision = again.stateRevision,
			roundsAfter = assert(Inventory.readItem(world, gun.itemId)).loadedAmmo })
		opts.clock.rate(1)
	end

	local function destruction()
		immunity()
		opts.clock.rate(3)
		at(38, 98)
		grant("MAT-01", 14)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = 9, gridZ = 23, rotation = 0 })
		local _, world = get()
		local facilities = Building.ids(world)
		local row = assert(Building.read(world, facilities[#facilities]))
		local storage = assert(row.storageContainerId)
		input("Inventory.Move", { fromContainerId = "bag", toContainerId = storage, itemId = assert(findItem(world, "MAT-01")).itemId, quantity = 1 })
		local wounded = table.clone(row)
		wounded.hp = 1
		local targetId = assert(Enemy.ids(world)[1])
		local current = table.clone(assert(Enemy.read(world, targetId)))
		current.position = { x = row.x + 3, y = row.y, z = row.z }
		current.origin, current.attackedByPlayer, current.nextAttackAt = current.position, false, 0
		at(36, 4)
		local plans: { ChangeSet.Plan } = {
			{ owner = "Enemy", writes = { { scope = "enemies", key = "unit:" .. current.id,
				expected = world.read("enemies", "unit:" .. current.id), nextValue = Value.snapshot(current) } } },
			{ owner = "Building", writes = { { scope = "facilities", key = "facility:" .. row.id,
				expected = world.read("facilities", "facility:" .. row.id), nextValue = Value.snapshot(wounded) } } },
		}
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = plans }))
		waitFor(function() return Building.read(world, row.id) == nil end, "enemy did not destroy the storage facility")
		assert(Inventory.readContainer(world, storage) == nil)
		local pileId: string? = nil
		for _, key in Resource.dropIds(world.snapshot().slices.resources) do
			local drop = assert(Resource.readDrop(world, key))
			if drop.kind == "DESTROYED" and drop.position[1] == row.x and drop.position[3] == row.z then pileId = key; break end
		end
		local dropId = assert(pileId)
		local savedDrop = assert(Resource.readDrop(world, dropId))
		local deadline = assert(savedDrop.expiresAtMs)
		opts.reconnect()
		waitFor(function() local _, restored = get(); return restored.context().phase == "ACTIVE" end, "storage could not reopen after fixture reconnect")
		local _, restored = get()
		assert(assert(Resource.readDrop(restored, dropId)).expiresAtMs == deadline)
		opts.clock.step(deadline - restored.context().activeTimeMs + 5)
		waitFor(function() return Resource.readDrop(restored, dropId) == nil end, "destroyed contents did not expire")
		assert(Inventory.readContainer(restored, dropId) == nil)
		report("destruction", { id = row.id, drop = dropId, restoredDeadline = deadline, endedAt = restored.context().activeTimeMs })
		opts.clock.rate(1)
	end

	local function waves()
		immunity()
		local _, world = get()
		local before = world.context().activeTimeMs
		assert(before < 540000)
		local seen: { [string]: boolean } = {}
		for _, goal in { 540000, 600000, 660000 } do
			opts.clock.step(math.max(0, goal - world.context().activeTimeMs))
			task.wait(0.8)
			local now = world.context().activeTimeMs
			local status = Enemy.population(world, now)
			local newIds = 0
			for _, enemyId in Enemy.ids(world) do
				local enemy = assert(Enemy.read(world, enemyId))
				if enemy.population == "INVASION" and not seen[enemyId] then
					seen[enemyId] = true
					newIds += 1
				end
			end
			report("wave", { sampleMs = now, budgetPerWave = status.nightBudget / 3, spawned = status.waves, newIds = newIds })
		end
	end

	local function defense(trialDamage: number?)
		local _, world = get()
		local function wood(): number
			local item = findItem(world, "MAT-01")
			return if item then item.quantity else 0
		end
		local function hp(id: string): number
			local facility = Building.read(world, id)
			return if facility then facility.hp else 0
		end
		local function hit(pointA: Vector3, pointB: Vector3, block: boolean): RaycastResult?
			local ray = RaycastParams.new()
			ray.RespectCanCollide = true
			ray.FilterDescendantsInstances = { assert(get().player.Character) }
			local direction = pointB - pointA
			return if block then workspace:Blockcast(CFrame.new(pointA), Vector3.new(1.2, 1.5, 1.2), direction, ray)
				else workspace:Raycast(pointA, direction, ray)
		end
		grant("MAT-01", 24)
		local wrench = grant("TOOL-07", 1)
		local spear = grant("MELEE-08", 1)
		at(-46, 66)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = -13, gridZ = 16, rotation = 0 })
		local storage = assert(Building.ids(world)[1])
		assert(hp(storage) == 150 and wood() == 12)
		local wall = assert(hit(Vector3.new(-55, 3, 66), Vector3.new(-52, 3, 66), false))
		assert(wall.Instance.Name == "SideWall")
		local outside, inside = Vector3.new(-42, 2.8, 43), Vector3.new(-42, 2.8, 51)
		assert(hit(outside, inside, true) == nil, "doorway closed before placement")
		at(-42, 43)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-06", gridX = -11, gridZ = 11, rotation = 0 })
		local gate: string? = nil
		for _, id in Building.ids(world) do if id ~= storage then gate = id end end
		local barricade = assert(gate)
		assert(hp(barricade) == 200 and wood() == 4)
		waitFor(function()
			local collision = hit(outside, inside, true)
			return collision ~= nil and collision.Instance:GetAttribute("BarricadeId") == barricade
		end, "barricade failed to block the doorway lane")
		report("defense-geometry", { wall = wall.Instance.Name, openDoorBefore = true,
			blockedLaneAfter = true, storageWood = 12, barricadeWood = 8 })

		opts.clock.step(540000 - world.context().activeTimeMs)
		waitFor(function() return Enemy.population(world, world.context().activeTimeMs).waves[1] == 6 end, "wave did not spawn")
		at(38, 110)
		local walker: string? = nil
		for _, id in Enemy.ids(world) do
			if assert(Enemy.read(world, id)).population == "INVASION" then walker = id; break end
		end
		local attacker = assert(walker)
		local function stage(x: number, z: number, isolate: boolean?)
			local unit = table.clone(assert(Enemy.read(world, attacker)))
			unit.position = { x = x, y = 3, z = z }
			unit.origin, unit.nextAttackAt, unit.attackedByPlayer = unit.position, 0, false
			local writes: { ChangeSet.Write } = {
				{ scope = "enemies", key = "unit:" .. attacker,
					expected = world.read("enemies", "unit:" .. attacker), nextValue = Value.snapshot(unit) },
			}
			if isolate then
				table.insert(writes, { scope = "enemies", key = "units", expected = world.read("enemies", "units"),
					nextValue = { [attacker] = true } })
				for _, id in Enemy.ids(world) do
					if id ~= attacker then
						table.insert(writes, { scope = "enemies", key = "unit:" .. id, expected = world.read("enemies", "unit:" .. id) })
					end
				end
			end
			assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { { owner = "Enemy", writes = writes } } }))
		end
		stage(-55, 66, true)
		task.wait(0.7)
		assert(hp(storage) == 150 and hp(barricade) == 200, "walker damaged a facility through exterior wall")
		report("defense-wall", { storageBefore = 150, storageAfter = hp(storage), playerHP = assert(Player.read(world)).hp })

		local nextWalker = table.clone(assert(Enemy.read(world, attacker)))
		nextWalker.id = "enemy:fixture:" .. id()
		nextWalker.position = { x = -42, y = 3, z = 41.5 }
		nextWalker.origin, nextWalker.nextAttackAt = nextWalker.position, 0
		local roster: { [string]: boolean } = {}
		for _, enemyId in Enemy.ids(world) do if enemyId ~= attacker then roster[enemyId] = true end end
		roster[nextWalker.id] = true
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { { owner = "Enemy", writes = {
			{ scope = "enemies", key = "unit:" .. attacker, expected = world.read("enemies", "unit:" .. attacker) },
			{ scope = "enemies", key = "unit:" .. nextWalker.id, nextValue = Value.snapshot(nextWalker) },
			{ scope = "enemies", key = "units", expected = world.read("enemies", "units"), nextValue = Value.snapshot(roster) },
		} } } }))
		attacker = nextWalker.id
		local expectedDamage = trialDamage or 8
		local function repair(label: string, plannedMs: number?)
			at(-42, 49.2)
			input("Inventory.SetQuickslot", { index = 1, itemId = wrench.itemId })
			local beforeHP, beforeWood = hp(barricade), wood()
			local beforeWear = assert(Inventory.readItem(world, wrench.itemId)).durability
			assert(beforeHP > 0 and beforeHP < 200)
			local started = world.context().activeTimeMs
			local response = input("Action.Begin", { intent = "REPAIR", targetId = barricade })
			local token = assert(assert(response.result).actionToken)
			while hp(barricade) < 200 do
				task.wait(0.08)
				if hp(barricade) == 200 then break end
				assert(world.context().activeTimeMs < started + 4000, "repair did not finish")
				input("Action.KeepAlive", { actionToken = token })
			end
			local elapsed = world.context().activeTimeMs - started
			if plannedMs then assert(elapsed >= plannedMs and elapsed < plannedMs + 300) end
			local spent = math.ceil(4 * (200 - beforeHP) / 200)
			assert(wood() == beforeWood - spent and assert(Inventory.readItem(world, wrench.itemId)).durability == assert(beforeWear) - 1)
			report(label, { before = beforeHP, after = hp(barricade), wood = spent, wrenchWear = 1, elapsedMs = elapsed,
				attackerAlive = Enemy.read(world, attacker) ~= nil })
		end
		if trialDamage then
			waitFor(function() return hp(barricade) == 200 - expectedDamage end, "first facility attack missing")
			repair("survival-early-repair", 1000)
			assert(Enemy.read(world, attacker) ~= nil)
			at(38, 110)
		end
		local times: { number } = {}
		local previous = hp(barricade)
		while #times < 3 do
			waitFor(function() return hp(barricade) < previous end, "walker did not damage in-range barricade", 5)
			assert(previous - hp(barricade) == expectedDamage)
			previous = hp(barricade)
			table.insert(times, assert(Enemy.read(world, attacker)).nextAttackAt - 1400)
		end
		assert(times[2] - times[1] >= 1400 and times[3] - times[2] >= 1400)
		assert(hp(storage) == 150 and assert(Player.read(world)).hp == 100)
		report("defense-cadence", { hitsAtMs = times, damage = expectedDamage, remaining = previous, playerHP = 100 })

		local attackerPosition = assert(Enemy.read(world, attacker)).position
		at(-42, if trialDamage then attackerPosition.z - 2.25 else 38, math.pi)
		input("Inventory.SetQuickslot", { index = 1, itemId = spear.itemId })
		local damage: { number } = {}
		for strike = 1, 3 do
			local command = input("Action.Begin", { intent = "ATTACK" })
			local result = command.result and command.result.actionToken
			if result then input("Action.End", { actionToken = result }) end
			local unit = Enemy.read(world, attacker)
			table.insert(damage, if unit then unit.hp else 0)
			if strike == 1 and trialDamage then
				waitFor(function() return assert(Player.read(world)).hp < 100 end, "walker did not counterattack")
				local after = assert(Player.read(world)).hp
				assert(after == 90, "LOCAL profile altered player damage")
				report("survival-player-hit", { before = 100, after = after, damage = 100 - after })
			end
			task.wait(1.06)
		end
		assert(damage[1] == 38 and damage[2] == 16 and damage[3] == 0)
		assert(assert(Inventory.readItem(world, spear.itemId)).durability == 127)
		report("defense-strikes", { enemyHp = damage, spearWear = 3, playerHp = assert(Player.read(world)).hp })

		repair("defense-repair", if trialDamage then (if expectedDamage == 8 then 2000 else 1000) else nil)
		if trialDamage then
			local med = grant("MED-04", 1)
			local before = assert(Player.read(world)).hp
			local use = input("Action.Begin", { intent = "USE", itemId = med.itemId })
			local token = assert(assert(use.result).actionToken)
			local started = world.context().activeTimeMs
			while findItem(world, "MED-04") do
				task.wait(0.10)
				if not findItem(world, "MED-04") then break end
				assert(world.context().activeTimeMs < started + 6000, "medicine did not finish")
				input("Action.KeepAlive", { actionToken = token })
			end
			local after = assert(Player.read(world)).hp
			assert(before < 100 and after == math.min(100, before + 20))
			report("survival-medicine", { before = before, after = after, units = 1,
				elapsedMs = world.context().activeTimeMs - started })
		end
	end

	local function doorway()
		local entry, world = get()
		local ray = RaycastParams.new()
		ray.RespectCanCollide = true
		ray.FilterDescendantsInstances = { assert(entry.player.Character) }
		local function lanesBlocked(): number
			local blocked = 0
			for x = -45.25, -34.75, 0.25 do
				if workspace:Blockcast(CFrame.new(x, 2.9, 41), Vector3.new(1.2, 1.5, 1.2), Vector3.new(0, 0, 15), ray) then
					blocked += 1
				end
			end
			return blocked
		end

		at(-40, 43, math.pi)
		grant("MAT-01", 40)
		assert(lanesBlocked() == 0, "test doorway must start open")
		for _, x in { -12, -11, -10, -9 } do
			input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-06", gridX = x, gridZ = 12, rotation = 0 })
			waitFor(function()
				local entities = workspace:WaitForChild("WorldView"):WaitForChild("Entities")
				for _, entity in entities:GetChildren() do
					if entity:IsA("BasePart") and entity:GetAttribute("BarricadeId") and entity.Position.X == x * 4 + 2 then
						return true
					end
				end
				return false
			end, "barrier projection missing")
			if x == -10 then
				assert(lanesBlocked() > 0 and lanesBlocked() < 43, "three cells should leave an edge lane")
			end
		end
		assert(lanesBlocked() == 43, "four threshold cells must block the full doorway")
		assert(assert(findItem(world, "MAT-01")).quantity == 8, "wrong cost for four barricades")
		local path = game:GetService("PathfindingService"):CreatePath({ AgentCanJump = false })
		path:ComputeAsync(Vector3.new(-40, 2.9, 42), Vector3.new(-40, 3.24, 60))
		local status = path.Status
		path:Destroy()
		assert(status == Enum.PathStatus.NoPath, "walking path bypasses the sealed doorway")
		report("doorway", { blockedLanes = lanesBlocked(), walk = status.Name, barricades = 4, woodSpent = 32 })
	end

	local cases = { doorway = doorway, defense = function() defense(nil) end, economy = economy,
		expansion = expansion, waves = waves, boss = boss, destruction = destruction,
		["survival-8"] = function() defense(8) end, ["survival-6"] = function() defense(6) end }
	local command = Instance.new("BindableFunction")
	command.Name = "Proto10EngineFixture"
	command.OnInvoke = function(operation)
		if operation == "read" then return snapshot() end
		if operation == "log" then return { busy = busy, rows = table.clone(responses) } end
		if operation == "reconnect" then
			assert(not busy)
			local before = snapshot()
			opts.reconnect()
			waitFor(function() return snapshot().phase == "ACTIVE" end, "reconnect did not activate")
			local after = snapshot()
			assert(before.runId == after.runId and before.bagUse == after.bagUse
				and before.facilities == after.facilities and #before.robots == #after.robots)
			report("reconnect", { before = before, after = after })
			return after
		end
		local scenario = cases[operation]
		if not scenario or busy then return false end
		busy = true
		task.spawn(function()
			local ok, result = pcall(scenario)
			opts.clock.rate(1)
			report(operation, { ok = ok, error = if ok then nil else tostring(result) })
			busy = false
		end)
		return true
	end
	command.Parent = main
end

return table.freeze(Field)
