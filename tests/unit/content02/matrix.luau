--!strict

local Harness = require("./EconomyWorld")
local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Building = require("@game/ServerScriptService/Server/services/BuildingService")
local Power = require("@game/ServerScriptService/Server/services/PowerService")
local Robot = require("@game/ServerScriptService/Server/services/RobotService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

type Stats = {
	maxDurability: number?,
	maxHP: number?,
	slots: number?,
	outputContentIds: { string }?,
	outputQuantity: number?,
}
local stats: { [string]: Stats } = {}
for _, def in Data.content.definitions do
	stats[def.id] = (def.stats :: unknown) :: Stats
end

local lootIds: { [string]: boolean } = {}
local buildingTypes: { [string]: string } = {}
for _, b in Data.mapBuildings.buildings do
	buildingTypes[b.id] = b.type
end
local floors: { [string]: string } = { OUTDOOR = "qa-outdoor" }
for _, site in Data.mapLootSiteRefs.sites do
	if site.kind == "FLOOR" then
		floors[buildingTypes[site.buildingId]] = site.id
	end
end
local rolls = 0
for _, weights in Data.loot.buildingWeights do
	local floor = assert(floors[weights.buildingType])
	local groupLo = 1
	for i, group in Data.loot.groups do
		assert(group.group == Data.loot.groupOrder[i])
		local entryLo = 1
		for _, entry in group.entries do
			if weights.weights[i] > 0 then
				for _, upper in { false, true } do
					local f = Harness.new({
						pick = function()
							local call = 0
							return function(lo, hi)
								call += 1
								if call == 1 then
									return groupLo + (if upper then weights.weights[i] - 1 else 0)
								end
								if call == 2 then
									return entryLo + (if upper then entry.weight - 1 else 0)
								end
								return if upper then hi else lo
							end
						end,
					})
					local cmd: Protocol.Command = {
						v = 1,
						seq = 1,
						runId = "run",
						sessionNonce = "n",
						command = "Loot.Open",
						payload = {
							lootSiteId = floor,
						},
					}
					f.flags.blocked = true
					assert(f.resource.planCommand(f.world.context(), cmd, f.world).kind == "REJECT")
					f.flags.blocked = false
					local open = f.resource.planCommand(f.world.context(), cmd, f.world)
					assert(open.kind == "WRITE")
					f.commit(open.batch, nil)
					local handle, c = f.resource.readLootSource(f.world, floor)
					assert(handle and c)
					local item = assert(f.findItem(c.containerId, entry.contentId))
					assert(item.quantity == (if upper then entry.max else entry.min))
					local max = stats[entry.contentId].maxDurability
					if max then
						local durability = if upper
							then math.floor(max * Data.loot.lootDurabilityMaxRatio)
							else math.ceil(max * Data.loot.lootDurabilityMinRatio)
						assert(item.durability == durability)
					end
					local take: Protocol.Command = {
						v = 1,
						seq = 1,
						runId = "run",
						sessionNonce = "n",
						command = "Loot.TakeAll",
						payload = { sourceContainerId = handle },
					}
					local decision = f.resource.planCommand(f.world.context(), take, f.world)
					assert(decision.kind == "WRITE")
					f.commit(decision.batch, nil)
					assert(f.quantity("bag", entry.contentId) == item.quantity)
					assert(f.resource.planCommand(f.world.context(), take, f.world).kind == "REJECT")
					lootIds[entry.contentId] = true
					rolls += 1
				end
			end
			entryLo += entry.weight
		end
		groupLo += weights.weights[i]
	end
end
local unique = 0
for _ in lootIds do
	unique += 1
end
assert(unique == 106)
print("106 ordinary IDs, 7 environments, weighted boundary rolls and stale pickups:", rolls)

local recipeCount, installed, fixtureRobotPlans = 0, 0, 0
for _, row in Harness.recipes do
	local f = Harness.new({
		createRobot = function(read, id, definition)
			local actual, reason = Robot.planCreate(read, id, definition)
			if
				actual
				or reason ~= "INVALID_TARGET"
				or (definition ~= "BOT-04" and definition ~= "BOT-05" and definition ~= "BOT-06")
			then
				return actual, reason
			end
			fixtureRobotPlans += 1
			-- C's approved base creates BOT-01..03. Exercise the same owner boundary for the other three.
			local power, denied = Power.planInitializeRobot(read, id, definition)
			if not power then
				return nil, denied
			end
			return {
				expectedRevision = read.revision(),
				plans = {
					power,
					{
						owner = "Robot",
						writes = {
							{
								scope = "robots",
								key = "robot:" .. id,
								nextValue = { id = id, definitionId = definition, hp = assert(stats[definition].maxHP) },
							},
						},
					},
				},
			},
				nil
		end,
	})
	local ctx = f.world.context
	local station, job = "", ""
	if row.mode == "TIMED_STATION" then
		station = f.prepared(assert(row.stationTypeId), 0, 0)
		assert(select(2, f.craft.planStart(f.world, ctx(), "missing", row.id)) == "INVALID_TARGET")
		if Building.workRate(assert(row.stationTypeId)) > 0 then
			f.prepared("FAC-18", 3, 0)
			f.prepared("FAC-19", 2, 0)
		end
		f.at(station)
	end
	local grid = { gridX = 0, gridZ = 0, rotation = 0 }
	local function plan()
		if row.mode == "DIRECT_PLACEMENT" then
			return f.building.planPlaceDirect(f.world, ctx(), row.id, grid)
		end
		if row.mode == "TIMED_STATION" then
			return f.craft.planStart(f.world, ctx(), station, row.id)
		end
		local b, code = f.craft.planInstant(f.world, ctx(), row.id)
		return b, code, nil
	end
	if row.blueprintId then
		assert(select(2, plan()) == "BLOCKED")
		f.flags.blueprint = row.blueprintId
	end
	local prior = f.world.revision()
	local failed, code = plan()
	assert(not failed and code == "INSUFFICIENT_ITEMS" and f.world.revision() == prior, row.id)
	for _, pair in row.materials do
		f.grant(pair[1] :: string, pair[2] :: number)
	end
	local b, err, id = plan()
	f.commit(b, err)
	for _, pair in row.materials do
		assert(f.quantity("bag", pair[1] :: string) == 0, row.id)
	end
	if row.mode == "TIMED_STATION" then
		job = assert(id)
		assert(select(2, plan()) == "STATION_BUSY")
		f.finish(station, job, row.durationMs)
		assert(select(2, f.craft.planClaim(f.world, ctx(), station, job)) == "INVALID_TARGET")
	end
	if row.mode ~= "DIRECT_PLACEMENT" then
		assert(f.quantity("bag", row.outputId) == row.outputQuantity, row.id)
		local item = assert(f.findItem("bag", row.outputId))
		if item.robotId then
			assert(Inventory.readRobotLocation(f.world, item.robotId) == "CARRIED")
			assert(assert(Robot.readRobot(f.world, item.robotId)).definitionId == row.outputId)
			assert(Power.readRobotEnergy(f.world, item.robotId, row.outputId) > 0)
		end
	end
	if string.sub(row.outputId, 1, 4) == "FAC-" then
		local facility = if row.mode == "DIRECT_PLACEMENT" then assert(id) else f.place(row.outputId, -3, 0)
		local built = assert(Building.read(f.world, facility))
		assert(built.hp == stats[row.outputId].maxHP)
		for _, pair in row.materials do
			assert(built.cost[pair[1] :: string] == pair[2])
		end
		if built.storageContainerId then
			local _, capacity = Inventory.readContainer(f.world, built.storageContainerId)
			assert(capacity == stats[row.outputId].slots)
		end
		local outputs = stats[row.outputId].outputContentIds
		if outputs then
			for cycle, content in outputs do
				f.at(facility)
				local decision = f.building.planCommand(ctx(), {
					v = 1,
					seq = 1,
					runId = "run",
					sessionNonce = "n",
					command = "Facility.SetProduction",
					payload = { facilityId = facility, resourceContentId = content },
				}, f.world)
				assert(decision.kind == "WRITE")
				f.commit(decision.batch, nil)
				f.commit(f.resource.planProductionCycle(f.world, ctx(), facility, cycle))
				assert(f.quantity("production:" .. facility, content) == stats[row.outputId].outputQuantity)
				assert(select(2, f.resource.planProductionCycle(f.world, ctx(), facility, cycle)) == "CONFLICT")
			end
		end
		local lethal = assert((f.building.planDamage(f.world, ctx(), facility, built.hp)))
		f.commit(lethal, nil)
		assert(not f.world.commit(ctx(), lethal) and Building.read(f.world, facility) == nil)
		installed += 1
	end
	recipeCount += 1
end
assert(recipeCount == 85 and installed == 21)
print(
	"85 recipe success/insufficient/replay, 21 facilities installed and destroyed; fixture robot plans",
	fixtureRobotPlans
)

type Repair = {
	contentId: string,
	mode: string,
	stationTypeId: string?,
	maxValue: number,
	fullLossDurationMs: number,
	fullLossMaterials: { { string | number } },
	fullLossWrenchMs: number,
}
local repairCount = 0
for _, raw in Data.repair.repairs do
	local row = (raw :: unknown) :: Repair
	local robot = string.sub(row.contentId, 1, 4) == "BOT-"
	local f = Harness.new({
		robotRepair = {
			readStopped = function(read, id)
				local hp = read.read("robots", "hp:" .. id)
				return if type(hp) == "number"
					then { hp = hp, definitionId = row.contentId, damageRevision = 1, position = { 2, 0, 2 } }
					else nil
			end,
			planRestore = function(read, _, id, hp, max)
				assert(read.read("robots", "hp:" .. id) == hp and max == row.maxValue)
				return {
					owner = "Robot",
					writes = { { scope = "robots", key = "hp:" .. id, expected = hp, nextValue = max } },
				},
					nil
			end,
		},
	})
	local ctx = f.world.context
	if row.mode == "BENCH" then
		local station = f.prepared(assert(row.stationTypeId), 0, 0)
		f.at(station)
		f.grant(row.contentId, 1, 1)
		local item = assert(f.findItem("bag", row.contentId))
		assert(select(2, f.craft.planStartRepair(f.world, ctx(), station, item.itemId)) == "INSUFFICIENT_ITEMS")
		for content, n in Building.materials(row.fullLossMaterials, row.maxValue - 1, row.maxValue) do
			f.grant(content, n)
		end
		local b, err, job = f.craft.planStartRepair(f.world, ctx(), station, item.itemId)
		f.commit(b, err)
		assert(f.findItem("bag", row.contentId) == nil)
		if Building.workRate(assert(row.stationTypeId)) > 0 then
			f.prepared("FAC-18", 3, 0)
			f.prepared("FAC-19", 2, 0)
			f.at(station)
		end
		local time = math.max(
			Data.repair.normalBenchMinMs,
			1000 * math.ceil(row.fullLossDurationMs * (row.maxValue - 1) / (row.maxValue * 1000))
		)
		f.finish(station, assert(job), time)
		local restored = assert(f.findItem("bag", row.contentId))
		assert(
			restored.itemId == item.itemId
				and restored.durability == row.maxValue
				and restored.loadedAmmo == item.loadedAmmo
		)
		assert(select(2, f.craft.planStartRepair(f.world, ctx(), station, item.itemId)) == "INVALID_STATE")
	else
		local id = "stopped-bot"
		if robot then
			f.commit({
				expectedRevision = f.world.revision(),
				plans = { { owner = "Robot", writes = { { scope = "robots", key = "hp:" .. id, nextValue = 1 } } } },
			}, nil)
			f.flags.position = { 2, 0, 2 }
		else
			id = f.prepared(row.contentId, 0, 0)
			f.at(id)
			f.commit(f.building.planDamage(f.world, ctx(), id, row.maxValue - 1))
		end
		assert(select(2, f.building.planBeginRepair(f.world, ctx(), id)) == "INVALID_TARGET")
		f.grant("TOOL-07", 1)
		local wrench = assert(f.findItem("bag", "TOOL-07"))
		f.inventory({ { kind = "QUICKSLOT", index = 1, itemId = wrench.itemId } })
		local duration = math.max(
			Data.repair.fieldMinMs,
			1000 * math.ceil(row.fullLossWrenchMs * (row.maxValue - 1) / (row.maxValue * 1000))
		)
		local function hold()
			local b, err, token = f.building.planBeginRepair(f.world, ctx(), id)
			f.commit(b, err)
			f.advance(duration)
			return assert(token)
		end
		local denied = hold()
		f.commit(f.building.planStepAction(f.world, ctx(), denied, true))
		assert(assert(Inventory.readItem(f.world, wrench.itemId)).durability == wrench.durability)
		for content, n in Building.materials(row.fullLossMaterials, row.maxValue - 1, row.maxValue) do
			f.grant(content, n)
		end
		local token = hold()
		f.commit(f.building.planStepAction(f.world, ctx(), token, true))
		assert(select(2, f.building.planStepAction(f.world, ctx(), token, true)) == "INVALID_TARGET")
		local hp = if robot then f.world.read("robots", "hp:" .. id) else assert(Building.read(f.world, id)).hp
		assert(
			hp == row.maxValue
				and assert(Inventory.readItem(f.world, wrench.itemId)).durability == assert(wrench.durability) - 1
		)
	end
	repairCount += 1
end
assert(repairCount == 64)
print("64 repair success and rejection paths (37 bench, 21 facility, 6 robot owner-port fixtures)")

-- Drive defense budgets through the real power allocator and combine the owner's hits with the same slice.
for _, definition in { "FAC-09", "FAC-10" } do
	local f = Harness.new()
	local turret = f.prepared(definition, 0, 0)
	local enemies: { Building.DefenseCandidate } = {}
	for i = 1, 6 do
		table.insert(enemies, { id = "enemy-" .. i, position = { 2 + i * 0.5, 0, 2 }, hp = 1 })
	end
	table.insert(enemies, { id = "far", position = { 150, 0, 2 }, hp = 1 })
	table.insert(enemies, { id = "dead", position = { 2, 0, 2 }, hp = 0 })
	local function visible(_: { number }, _: { number }, id: string): boolean
		return id ~= "enemy-1"
	end
	local view = assert(Building.readDefense(f.world, turret, enemies, visible))
	assert(#view.targetIds == (if definition == "FAC-09" then 1 else 4) and view.targetIds[1] == "enemy-2")
	local totalHits = 0
	local function step(ms: number)
		f.advance(ms)
		while not Building.powerSettled(f.world, f.world.context()) do
			local b, err, supply = Power.planSupply(f.world, f.world.context(), function(read)
				return Building.powerFacilities(read, function(state, id)
					if id == turret then
						return assert(Building.readDefense(state, id, enemies, visible)).demandSinceActiveMs, nil
					end
					return nil, nil
				end)
			end, function()
				return {}
			end)
			assert(b and supply, tostring(err))
			local flow = supply.consumption[turret]
			local action, denied = Building.planDefenseSlice(
				f.world,
				f.world.context(),
				turret,
				enemies,
				visible,
				supply.fromActiveMs,
				supply.throughActiveMs,
				if flow then flow.poweredMs else 0,
				function(read, _, ids, damage)
					assert(#ids == #view.targetIds and damage == view.damage)
					local hits = read.read("enemies", "test-hits")
					return {
						expectedRevision = read.revision(),
						plans = {
							{
								owner = "Enemy",
								writes = {
									{
										scope = "enemies",
										key = "test-hits",
										expected = hits,
										nextValue = (if type(hits) == "number" then hits else 0) + #ids,
									},
								},
							},
						},
					},
						nil
				end
			)
			assert(denied == nil, tostring(denied))
			if action then
				for _, plan in action.plans do
					table.insert(b.plans, plan)
				end
			end
			f.commit(b, nil)
			assert(not f.world.commit(f.world.context(), b))
		end
		local hits = f.world.read("enemies", "test-hits")
		totalHits = if type(hits) == "number" then hits else 0
	end
	step(view.intervalMs)
	assert(totalHits == 0)
	f.prepared("FAC-18", 3, 0)
	f.prepared("FAC-19", 2, 0)
	step(view.intervalMs - 1)
	assert(totalHits == 0)
	step(1)
	assert(totalHits == #view.targetIds)
	table.clear(enemies)
	step(view.intervalMs)
	assert(totalHits == #view.targetIds)
end
print("2 defense facilities: real power admission, target caps, line of sight, interval and commit replay")

-- A new process restores escrow, completion and the original boss drop from a world snapshot.
do
	local f = Harness.new()
	local station = f.prepared("FAC-01", 0, 0)
	f.at(station)
	f.grant("MAT-01", 2)
	local b, err, job = f.craft.planStart(f.world, f.world.context(), station, "RECIPE-PRC-01")
	f.commit(b, err)
	f.commit(f.resource.planRewards(f.world, f.world.context(), {
		{
			id = "core-a",
			kind = "BOSS",
			position = { 0, 0, 0 },
			items = { { contentId = "BOSS-01", quantity = 1 } },
		},
	}))
	f.advance(1000)
	f.commit(f.craft.planStep(f.world, f.world.context(), station))
	local running = Harness.new({ restore = f.world.snapshot() })
	running.at(station)
	assert(running.world.context().activeTimeMs == 1000 and running.quantity("bag", "MAT-01") == 0)
	assert(
		select(2, running.craft.planClaim(running.world, running.world.context(), station, assert(job)))
			== "INVALID_STATE"
	)
	running.finish(station, assert(job), 4000)
	local ready = Harness.new({ restore = running.world.snapshot() })
	assert(ready.quantity("bag", "PRC-01") == 1 and ready.quantity("core-a", "BOSS-01") == 1)
	assert(select(
		2,
		ready.resource.planRewards(ready.world, ready.world.context(), {
			{
				id = "core-a",
				kind = "BOSS",
				position = { 0, 0, 0 },
				items = { { contentId = "BOSS-01", quantity = 1 } },
			},
		})
	) == "CONFLICT")
end

do
	local empty = false
	local f = Harness.new({
		indoorClear = function(_, target)
			assert(target.buildingId == "S01-BL01")
			return empty
		end,
	})
	local floor = "S01-BL01-FLOOR-01"
	local opened = f.resource.planCommand(
		f.world.context(),
		{ v = 1, seq = 1, runId = "run", sessionNonce = "n", command = "Loot.Open", payload = { lootSiteId = floor } },
		f.world
	)
	assert(opened.kind == "WRITE")
	f.commit(opened.batch, nil)
	local taken = f.resource.planCommand(f.world.context(), {
		v = 1,
		seq = 2,
		runId = "run",
		sessionNonce = "n",
		command = "Loot.TakeAll",
		payload = { sourceContainerId = assert((f.resource.readLootSource(f.world, floor))) },
	}, f.world)
	assert(taken.kind == "WRITE")
	f.commit(taken.batch, nil)
	f.advance(Data.loot.refillMs)
	f.commit(f.resource.planRefill(f.world, f.world.context(), floor))
	assert(assert(f.resource.readSite(f.world, floor)).status == "WAIT_CLEARANCE")
	empty = true
	f.commit(f.resource.planRefill(f.world, f.world.context(), floor))
	assert(assert(f.resource.readSite(f.world, floor)).generation == 2)
end
print("Restored active job and unique boss reward; indoor occupancy gates the next generation")

-- Owner capability may change across a restore. No admission charge or stalled Power clock.
do
	local available = false
	local f = Harness.new({
		createRobot = function(read, id, def)
			if not available then
				return nil, "INVALID_TARGET"
			end
			return Robot.planCreate(read, id, def)
		end,
	})
	local station = f.prepared("FAC-05", 0, 0)
	f.prepared("FAC-18", 3, 0)
	f.prepared("FAC-19", 2, 0)
	f.at(station)
	local recipe = Harness.recipes["BOT-01"]
	for _, pair in recipe.materials do
		f.grant(pair[1] :: string, pair[2] :: number)
	end
	local prior = f.world.revision()
	local no, reason = f.craft.planStart(f.world, f.world.context(), station, recipe.id)
	assert(not no and reason == "INVALID_TARGET" and f.world.revision() == prior and f.quantity("bag", "MAT-03") == 36)
	available = true
	local job, code, id = f.craft.planStart(f.world, f.world.context(), station, recipe.id)
	f.commit(job, code)
	available = false
	f.advance(recipe.durationMs)
	f.settle()
	assert(f.findItem("output:" .. station, "BOT-01") == nil and Building.powerSettled(f.world, f.world.context()))
	assert(select(2, f.craft.planClaim(f.world, f.world.context(), station, assert(id))) == "INVALID_STATE")
	f.commit(f.craft.planCancel(f.world, f.world.context(), station, assert(id)))
	for _, pair in recipe.materials do
		assert(f.quantity("bag", pair[1] :: string) == pair[2])
	end
end

do
	local f = Harness.new()
	local reachable = table.clone(lootIds)
	for content in Harness.recipes do
		reachable[content] = true
	end
	for _, boss in Data.rules.bosses do
		local id = "reward-" .. boss.id
		f.commit(
			f.resource.planRewards(
				f.world,
				f.world.context(),
				{ { id = id, kind = "BOSS", position = { 0, 0, 0 }, items = { { contentId = boss.coreId, quantity = 1 } } } }
			)
		)
		assert(f.quantity(id, boss.coreId) == 1)
		reachable[boss.coreId] = true
	end
	local count, materials, tools = 0, 0, 0
	local categories = { MATERIAL = true, PROCESSED = true, MECHANICAL = true, ELECTRONIC = true, FUEL = true }
	for _, definition in Data.content.definitions do
		assert(reachable[definition.id], definition.id)
		count += 1
		if categories[definition.category] then
			materials += 1
		end
		if definition.category == "TOOL" then
			tools += 1
		end
	end
	assert(count == 137 and materials == 34 and tools == 8)
end
print("137 economic acquisition paths, 34 materials/fuel, 8 tools; owner admission and recovery")
