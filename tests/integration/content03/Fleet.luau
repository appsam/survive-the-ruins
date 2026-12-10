	local function fleet()
		immunity()
		opts.clock.rate(5)
		local _, world = get()
		at(-18, 99)
		grant("MAT-01", 12)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = -6, gridZ = 23, rotation = 0 })
		local storage = assert(assert(Building.read(world, Building.ids(world)[1])).storageContainerId)
		install("FAC-18", -5, 25)
		local battery = install("FAC-19", -2, 24)
		local charger = install("FAC-20", -3, 26)
		at(-32, 88)
		local producer = install("FAC-12", -9, 21)
		at(-15, 89)
		local lamp = install("FAC-21", -4, 22)
		at(lamp.x, lamp.z + 3)
		input("Facility.SetLight", { facilityId = lamp.id, enabled = true })
		local function place(kind: string, x: number, z: number): string
			at(x, z + 3)
			return robot(kind, x, z)
		end
		local lumber = place("BOT-01", -24, 103)
		local stone = place("BOT-02", 28, 105)
		local collector = place("BOT-05", -32, 93)
		local melee = place("BOT-03", -14, 96)
		local ranged = place("BOT-04", 45, 85)
		local area = place("BOT-06", 0, 60)
		local function command(bot: string, name: string, args: Value.Dictionary)
			local p = assert(assert(Robot.readRobot(world, bot)).position)
			at(p.x, p.z)
			args.robotId = bot
			input(name, args)
		end
		for _, pair in { { lumber, "MAT-01" }, { stone, "MAT-02" } } do
			command(pair[1], "Robot.Configure", { mode = "HARVEST", storageId = storage, resourceId = pair[2] })
			command(pair[1], "Robot.Start", {})
		end
		command(collector, "Robot.Configure", { mode = "COLLECT", storageId = storage, targetId = "FAC-12", resourceId = "MAT-03" })
		command(collector, "Robot.Start", {})
		local spent = assert((Power.planConsumeRobot(world, melee, "BOT-03", 60000, 0)))
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { spent } }))
		command(melee, "Robot.RequestCharge", {})
		local trace: Trace = { charger = charger.id, battery = battery.id, totals = {} }
		activeTrace = trace
		local ids = Enemy.ids(world)
		assert(#ids >= 5)
		local writes: { ChangeSet.Write } = {}
		for index = 1, 5 do
			local unit = table.clone(assert(Enemy.read(world, ids[index])))
			local where = if index == 5 then { x = 61, y = 3, z = 85 } else { x = index - 2, y = 3, z = 62 }
			unit.hp, unit.position, unit.origin = if index == 5 then 15 else 35, where, where
			table.insert(writes, { scope = "enemies", key = "unit:" .. unit.id, expected = world.read("enemies", "unit:" .. unit.id),
				nextValue = Value.snapshot(unit) })
		end
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { { owner = "Enemy", writes = writes } } }))
		local e4 = Power.readRobotEnergy(world, ranged, "BOT-04")
		local e6 = Power.readRobotEnergy(world, area, "BOT-06")
		table.clear(samples)
		local frames: { number } = {}
		local timer = RunService.Heartbeat:Connect(function(dt) table.insert(frames, dt * 1000) end)
		local started = os.clock()
		local function totals(): { [string]: number }
			local out: { [string]: number } = {}
			for _, ref in assert((Inventory.readContainer(world, storage))).orderedSlotItemRefs do
				local item = assert(Inventory.readItem(world, ref))
				out[item.contentId] = (out[item.contentId] or 0) + item.quantity
			end
			return out
		end
		local ok, failure = pcall(waitFor, function()
			local amounts = totals()
			if not (amounts["MAT-01"] and amounts["MAT-02"] and amounts["MAT-03"]) then return false end
			for index = 1, 5 do if Enemy.read(world, ids[index]) then return false end end
			return trace.totals[melee] ~= nil and trace.totals[melee].released == true
		end, "fleet actions did not finish", 65)
		timer:Disconnect()
		activeTrace = nil
		local function distribution(data: { number })
			table.sort(data)
			return { n = #data, medianMs = data[math.ceil(#data * 0.5)], p95Ms = data[math.ceil(#data * 0.95)], maxMs = data[#data] }
		end
		local remaining = {}
		for i = 1, 5 do remaining[i] = if Enemy.read(world, ids[i]) then assert(Enemy.read(world, ids[i])).hp else 0 end
		local light: PointLight? = nil
		for _, part in workspace:GetDescendants() do
			if part:GetAttribute("FacilityId") == lamp.id then light = part:FindFirstChildOfClass("PointLight"); break end
		end
		report("CONTENT03-fleet", { robots = #Robot.ids(world), enemiesAtSetup = #ids, facilities = #Building.ids(world),
			wallSeconds = os.clock() - started, clockRate = 5, robotPlanner = distribution(samples), heartbeat = distribution(frames),
			stock = totals(), targetHP = remaining, charge = trace.totals[melee], snapshot = snapshot(),
			producer = Building.read(world, producer.id), lampRadius = if light then light.Range else nil,
			lampOn = light ~= nil and light.Enabled, rangedUsed = e4 - Power.readRobotEnergy(world, ranged, "BOT-04"),
			areaUsed = e6 - Power.readRobotEnergy(world, area, "BOT-06") })
		assert(ok, tostring(failure))
		assert(not trace.error and light and light.Enabled and light.Range == 24)
		assert(e4 > Power.readRobotEnergy(world, ranged, "BOT-04") and e6 > Power.readRobotEnergy(world, area, "BOT-06"))
	end

	local function barrierB()
		immunity()
		local _, world = get()
		assert(world.region("A").hp == 18000 and world.region("B").hp == 36000)
		local wall = Instance.new("Part")
		wall.Name, wall.Size = "Content03BarrierB", Vector3.new(8, 12, 2)
		wall.Anchored, wall.Position, wall.Parent = true, Vector3.new(0, 6, 60), workspace
		local from, to = { x = 0, y = 3, z = 63 }, { x = 0, y = 3, z = 57 }
		waitFor(function() return not opts.sweep(from, to, false) end, "B fixture has no wall")
		at(0, 68)
		local heavy = robot("BOT-05", 0, 67)
		input("Robot.Configure", { robotId = heavy, mode = "EXPLORE", targetId = "B" })
		input("Robot.Start", { robotId = heavy })
		local energy = Power.readRobotEnergy(world, heavy, "BOT-05")
		assert(world.hitBarrier(world.context(), "B", 35940, 2))
		waitFor(function() return world.region("B").status == "OPEN" end, "no physical BOT-05 final hit")
		local row = assert(Robot.readRobot(world, heavy))
		assert(row.position and row.position.z == 63 and energy - Power.readRobotEnergy(world, heavy, "BOT-05") >= 8000)
		assert(world.region("A").hp == 18000)
		waitFor(function() return not wall.CanCollide and opts.sweep(from, to, false) end, "committed B not traversable")
		local context = world.context()
		opts.reconnect()
		waitFor(function() local _, w = get(); return w.context().phase == "ACTIVE" end, "restore failed")
		local _, restored = get()
		assert(restored.context().runId == context.runId and restored.context().sessionNonce ~= context.sessionNonce)
		assert(restored.region("B").status == "OPEN" and restored.region("A").hp == 18000 and opts.sweep(from, to, false))
		report("CONTENT03-B-open", { hpA = restored.region("A").hp, hpB = restored.region("B").hp, sameRun = true,
			blockedBefore = true, traversableAfter = true, geometry = "test B port", workerAt = row.position })
	end

	local function followLoad()
		immunity()
		local _, world = get()
		local robots: { string } = {}
		for _, count in { 10, 20, 30, 50 } do
			while #robots < count do
				local x, z = -3 + #robots % 6, 64 + math.floor(#robots / 6) % 5
				at(x, z + 1)
				local id = robot("BOT-03", x, z)
				input("Robot.Configure", { robotId = id, mode = "FOLLOW" })
				input("Robot.Start", { robotId = id })
				table.insert(robots, id)
				task.wait(0.12)
			end
			table.clear(samples)
			local frames: { number } = {}
			local clock = os.clock()
			local timer = RunService.Heartbeat:Connect(function(dt) table.insert(frames, dt * 1000) end)
			local energyBefore: { [string]: number } = {}
			for _, id in robots do energyBefore[id] = Power.readRobotEnergy(world, id, "BOT-03") end
			for _, x in { -10, 12, -10, 12 } do
				at(x, 67)
				task.wait(1.5)
			end
			timer:Disconnect()
			local acted = 0
			for _, id in robots do
				if Power.readRobotEnergy(world, id, "BOT-03") < energyBefore[id] then acted += 1 end
			end
			table.sort(frames)
			table.sort(samples)
			report("CONTENT03-follow-load", { robots = count, activeBots = acted, liveEnemies = #Enemy.ids(world),
				facilities = #Building.ids(world), wallSeconds = os.clock() - clock, clockRate = 1,
				frames = #frames, heartbeatP95Ms = frames[math.ceil(#frames * 0.95)],
				steps = #samples, plannerP95Ms = samples[math.ceil(#samples * 0.95)] })
			assert(acted > 0 and #frames > 0 and #samples >= count)
		end
	end
