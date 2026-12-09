--!strict

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local PlayerState = require("./services/PlayerService")
local Inventory = require("./services/InventoryService")
local Enemy = require("./services/EnemyService")
local Building = require("./services/BuildingService")
local Crafting = require("./services/CraftingService")
local Robot = require("./services/RobotService")
local Power = require("./services/PowerService")
local ChangeSet = require("./state/ChangeSet")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Session = require("./bootstrap/ServerSession")
local WorldService = require("./services/WorldService")

type Binding = { read player: Player, read controller: Session.Controller }
type Clock = { read rate: (number) -> (), read step: (number) -> () }
type World = WorldService.World
local Fixture = {}
local watch = {
	["Action.Begin"] = true, ["Action.KeepAlive"] = true, ["Action.End"] = true,
	["Loot.Open"] = true, ["Inventory.SetQuickslot"] = true, ["Inventory.SelectQuickslot"] = true,
	["Craft.Start"] = true, ["Craft.Claim"] = true, ["Build.PlaceDirect"] = true, ["Build.PlaceItem"] = true,
	["Robot.Place"] = true, ["Robot.Configure"] = true, ["Robot.Start"] = true, ["Robot.Stop"] = true,
	["Robot.RequestCharge"] = true, ["Run.NewGame"] = true,
}
local responses: { string } = {}

function Fixture.record(raw: unknown, reply: Protocol.CommandResult)
	if type(raw) ~= "table" or type(raw.command) ~= "string" or not watch[raw.command] then return end
	local info = {
		command = raw.command, payload = raw.payload, seq = reply.seq, ok = reply.ok,
		code = reply.code, revision = reply.stateRevision, result = reply.result,
	}
	local row = HttpService:JSONEncode(info)
	table.insert(responses, row)
	print("[MOBILE RESPONSE]", row)
end

local function id(): string return HttpService:GenerateGUID(false) end

function Fixture.attach(main: Script, binding: () -> Binding?, clock: Clock)
	assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0 and not RunService:IsRunMode())
	local targetId: string? = nil
	local workerId = "mobile-guard"
	local function get(): (Binding, World)
		local entry = assert(binding(), "load the world first")
		return entry, assert(entry.controller.world())
	end

	local function fightTarget(world: World, x: number, z: number)
		local target = assert(targetId)
		local previous = assert(Enemy.read(world, target))
		local unit = table.clone(previous)
		unit.position = { x = x, y = 3, z = z }
		unit.origin = unit.position
		unit.nextAttackAt, unit.attackedByPlayer = 0, false
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { {
			owner = "Enemy", writes = { { scope = "enemies", key = "unit:" .. target,
				expected = world.read("enemies", "unit:" .. target), nextValue = Value.snapshot(unit) } },
		} } }))
	end

	local function park(world: World)
		local writes: { ChangeSet.Write } = {}
		for index, ref in Enemy.ids(world) do
			local key = "unit:" .. ref
			local unit = table.clone(assert(Enemy.read(world, ref)))
			unit.position = { x = -108 + (index % 7) * 4, y = 3, z = -108 + math.floor(index / 7) * 4 }
			unit.origin, unit.attackedByPlayer = unit.position, false
			table.insert(writes, { scope = "enemies", key = key,
				expected = world.read("enemies", key), nextValue = Value.snapshot(unit) })
		end
		assert(#writes >= 2, "wait for initial enemy population")
		assert(world.commit(world.context(), { expectedRevision = world.revision(),
			plans = { { owner = "Enemy", writes = writes } } }))
	end

	local function prepareVitals(world: World, hp: number, hunger: number)
		local player = table.clone(assert(PlayerState.read(world)))
		player.hp, player.hunger = hp, hunger
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { {
			owner = "Player", writes = { { scope = "player", key = "state",
				expected = world.read("player", "state"), nextValue = Value.snapshot(player) } },
		} } }))
	end

	local function pose(entry: Binding, x: number, z: number, facing: number)
		local character = assert(entry.player.Character)
		character:PivotTo(CFrame.new(x, 3, z) * CFrame.Angles(0, -facing, 0))
		entry.controller.trackPosition({ x, 3, z }, facing)
	end

	local function seed(world: World)
		local batch = assert((Inventory.plan(world, {
			{ kind = "GRANT", to = "bag", contentId = "MELEE-02", quantity = 1 },
			{ kind = "GRANT", to = "bag", contentId = "FOOD-01", quantity = 1 },
			{ kind = "GRANT", to = "bag", contentId = "MED-04", quantity = 1 },
			{ kind = "GRANT", to = "bag", contentId = "MAT-01", quantity = 20 },
			{ kind = "GRANT", to = "bag", contentId = "MAT-03", quantity = 6 },
			{ kind = "GRANT", to = "bag", contentId = "PRC-01", quantity = 2 },
			{ kind = "GRANT", to = "bag", contentId = "MAT-12", quantity = 1 },
			{ kind = "GRANT", to = "bag", contentId = "BOT-03", quantity = 1, robotId = workerId },
		}, id)))
		local create = assert((Robot.planCreate(world, workerId, "BOT-03")))
		for _, plan in create.plans do table.insert(batch.plans, plan) end
		assert(world.commit(world.context(), batch))
	end

	local function inspect(entry: Binding, world: World)
		local bag = assert((Inventory.readContainer(world, "bag")))
		local items = {}
		for _, ref in bag.orderedSlotItemRefs do
			local item = assert(Inventory.readItem(world, ref))
			items[item.contentId] = { quantity = item.quantity, durability = item.durability }
		end
		local hand = Inventory.activeHand(world)
		local facilities, jobs = {}, {}
		for _, key in Building.ids(world) do
			table.insert(facilities, Building.read(world, key))
			local job = Crafting.readJob(world, key)
			if job then table.insert(jobs, job) end
		end
		local player = assert(PlayerState.read(world))
		local ctx = world.context()
		local avatar = entry.player.Character
		local location = Inventory.readRobotLocation(world, workerId)
		return { phase = ctx.phase, run = ctx.runId, revision = world.revision(),
			hp = player.hp, hunger = player.hunger, facing = player.facing, position = player.position,
			avatarLook = if avatar then tostring(avatar:GetPivot().LookVector) else nil,
			selected = player.selectedSlot, hand = if hand then hand.contentId else nil,
			items = items, facilities = facilities, jobs = jobs, robot = Robot.readRobot(world, workerId),
			robotLocation = location, energy = Power.readRobotEnergy(world, workerId, "BOT-03"),
			target = if targetId then Enemy.read(world, targetId) else nil }
	end

	local driver = Instance.new("BindableFunction")
	driver.Name = "Proto10MobileFixture"
	driver.OnInvoke = function(operation)
		if operation == "log" then return table.clone(responses) end
		local entry, world = get()
		if operation == "inspect" then return inspect(entry, world) end
		if operation == "seed" then
			assert(targetId == nil, "start a fresh Play to repeat setup")
			clock.rate(0)
			park(world)
			targetId = assert(Enemy.ids(world)[1])
			seed(world)
			prepareVitals(world, 55, 65)
			pose(entry, 48, 64, math.pi)
			fightTarget(world, 48, 61)
		elseif operation == "face" then
			pose(entry, 48, 64, 0)
		elseif operation == "work" then
			park(world)
			pose(entry, -12, 86, 0)
			clock.rate(1)
		elseif operation == "station" then
			local row = assert(Building.read(world, assert(Building.ids(world)[1])))
			assert(row.definitionId == "FAC-01")
			pose(entry, row.x, row.z + 6.5, 0)
		elseif operation == "robot" then
			pose(entry, 10, 91, 0)
		elseif operation == "charge-setup" then
			local robot = assert(Robot.readRobot(world, workerId))
			local plan = assert((Power.planConsumeRobot(world, workerId, robot.definitionId, 60_000, 0)))
			assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { plan } }))
		elseif operation == "death-setup" then
			prepareVitals(world, 5, 65)
			pose(entry, 20, 91, 0)
			fightTarget(world, 20, 88.5)
		else
			error("unknown fixture operation")
		end
		return inspect(entry, world)
	end
	driver.Parent = main
end

return table.freeze(Fixture)
