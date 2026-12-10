--!strict
-- Appended to Main only in a disposable, unpublished Studio Play place.
assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0)
local probe = Instance.new("BindableFunction")
probe.Name = "EconomyRoute"
local seq, rounds, pickups = 10000, 0, 0
local active = false
local notes = {}
local recipes = {}
for _, r in Data.recipes.recipes do
	recipes[r.outputId] = r
end
local function record(stage)
	table.insert(notes, stage)
	probe:SetAttribute("Stage", stage)
	print("[CONTENT02][STUDIO]", stage)
end
local function route()
	local entry = assert(binding)
	local world, live = assert(entry.controller.world()), assert(entry.live)
	local function at(x, z)
		local character = assert(entry.player.Character)
		character:PivotTo(CFrame.new(x, 3, z))
		entry.controller.trackPosition({ x, 3, z }, 0)
	end
	local function input(name, payload)
		seq += 1
		local ctx = world.context()
		local reply = entry.controller.handle(
			entry.id,
			{ v = 1, seq = seq, runId = ctx.runId, sessionNonce = ctx.sessionNonce, command = name, payload = payload }
		)
		return reply
	end
	local function check(name, payload)
		local reply = input(name, payload)
		assert(reply.ok, name .. " " .. reply.code)
		return reply.result
	end
	local function bag(content)
		local amount, first = 0, nil
		for _, id in assert(Inventory.readContainer(world, "bag")).orderedSlotItemRefs do
			local item = assert(Inventory.readItem(world, id))
			if item.contentId == content then
				amount += item.quantity
				first = item
			end
		end
		return amount, first
	end
	local function step(ms)
		qaExtraMs += ms
		entry.controller.watchdog()
		while not Building.powerSettled(world, world.context()) do
			assert(world.context().phase == "ACTIVE", world.context().phase)
			live.beforeCommand()
		end
	end
	local want = {}
	local order =
		{ "FAC-01", "FAC-14", "FAC-02", "MEC-01", "ELE-01", "FAC-17", "FAC-19", "FAC-20", "FAC-05", "BOT-01", "BOT-03" }
	for _, output in order do
		for _, pair in recipes[output].materials do
			want[pair[1]] = (want[pair[1]] or 0) + pair[2]
		end
	end
	want["FUEL-01"] = 1
	local function visit(marker)
		at(marker.point.x, marker.point.z)
		local opened = input("Loot.Open", { lootSiteId = marker.id })
		if not opened.ok then
			return
		end
		local handle, c = live.readLootSource(world, marker.id)
		if not handle or not c then
			return
		end
		for _, itemId in c.orderedSlotItemRefs do
			local original = assert(Inventory.readItem(world, itemId))
			local keep = math.clamp((want[original.contentId] or 0) - bag(original.contentId), 0, original.quantity)
			local pick =
				input("Loot.Take", { sourceContainerId = handle, itemId = itemId, quantity = original.quantity })
			if pick.ok then
				pickups += 1
				local surplus = assert(pick.result).acceptedQuantity - keep
				while surplus > 0 do
					local _, carried = bag(original.contentId)
					local n = math.min(assert(carried).quantity, surplus)
					check("Inventory.Drop", { itemId = carried.itemId, quantity = n })
					surplus -= n
				end
			end
		end
	end
	local function farm(cost)
		local function enough()
			for _, pair in cost do
				if bag(pair[1]) < pair[2] then
					return false
				end
			end
			return true
		end
		while not enough() do
			for _, marker in sites do
				if marker.loot and string.match(marker.id, "^S%d+") then
					visit(marker)
				end
				if enough() then
					break
				end
			end
			if not enough() then
				rounds += 1
				assert(rounds < 130, "ordinary route exceeded 130 refill rounds")
				at(-20, 106)
				step(Data.loot.refillMs + 1001)
				if rounds % 5 == 0 then
					record("refills " .. rounds .. " pickups " .. pickups)
				end
				task.wait()
			end
		end
	end
	local built = {}
	local function place(output)
		local before = {}
		for _, id in Building.ids(world) do
			before[id] = true
		end
		for z = 22, 27 do
			for x = -10, 8 do
				at(x * 4 + 2, z * 4 + 2)
				local reply
				if recipes[output].mode == "DIRECT_PLACEMENT" then
					reply = input(
						"Build.PlaceDirect",
						{ recipeId = recipes[output].id, gridX = x, gridZ = z, rotation = 0 }
					)
				else
					local _, item = bag(output)
					reply =
						input("Build.PlaceItem", { itemId = assert(item).itemId, gridX = x, gridZ = z, rotation = 0 })
				end
				if reply.ok then
					for _, id in Building.ids(world) do
						if not before[id] then
							built[output] = id
							return
						end
					end
					error("installed facility missing")
				end
			end
		end
		error("no valid starter grid for " .. output)
	end
	for _, output in order do
		local recipe = recipes[output]
		farm(recipe.materials)
		if output == "BOT-01" then
			farm({ { "FUEL-01", 1 } })
			local g = assert(Building.read(world, built["FAC-17"]))
			at(g.x, g.z)
			check("Facility.TransferFuel", { facilityId = g.id, direction = "DEPOSIT", quantity = 1 })
			want["FUEL-01"] = 0
		end
		if recipe.mode == "TIMED_STATION" then
			local station = assert(Building.read(world, built[recipe.stationTypeId]))
			at(station.x, station.z)
			local job = assert(check("Craft.Start", { recipeId = recipe.id, stationId = station.id })).jobId
			step(recipe.durationMs + 1001)
			-- The bounded Power slices may finish after the first scheduling pass.
			step(1001)
			check("Craft.Claim", { stationId = station.id, jobId = job })
		end
		if string.sub(output, 1, 4) == "FAC-" then
			place(output)
		end
		for _, pair in recipe.materials do
			want[pair[1]] -= pair[2]
		end
		record(output .. " activeMs=" .. world.context().activeTimeMs .. " pickups=" .. pickups)
		task.wait()
	end
	for _, id in { "BOT-01", "BOT-03" } do
		local _, item = bag(id)
		local bot = assert(assert(item).robotId)
		assert(Inventory.readRobotLocation(world, bot) == "CARRIED" and assert(Robot.readRobot(world, bot)).hp > 0)
		assert(Power.readRobotEnergy(world, bot, id) > 0)
	end
	assert(Power.readBattery(world, built["FAC-19"]) > 0)
	publishView(entry)
	record("PASS live router 7 facilities, processing, fuel, BOT-01/03; refills=" .. rounds .. " pickups=" .. pickups)
end
probe.OnInvoke = function(cmd)
	if cmd == "read" then
		return table.concat(notes, "\n")
	end
	if cmd == "run" and not active then
		active = true
		task.defer(function()
			local ok, err = xpcall(route, debug.traceback)
			if not ok then
				record("FAIL " .. tostring(err))
			end
		end)
	end
	return active
end
probe.Parent = script
