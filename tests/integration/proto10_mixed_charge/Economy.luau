	local function economy(rate: number, verifySavedExit: boolean?)
		immunity()
		opts.clock.rate(rate)
		local _, world = get()
		local startedWall, startedActive = os.clock(), world.context().activeTimeMs
		report("R21-clock", { rate = rate, wall = startedWall, active = startedActive })
		at(-18, 99)
		grant("MAT-01", 12)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = -6, gridZ = 23, rotation = 0 })
		local facilities = Building.ids(world)
		local storage = assert(assert(Building.read(world, facilities[#facilities])).storageContainerId)
		local solar = install("FAC-18", -5, 25)
		local battery = install("FAC-19", -2, 24)
		local charger = install("FAC-20", -3, 26)
		local worker = robot("BOT-01", -24, 103)
		input("Robot.Configure", { robotId = worker, mode = "HARVEST", resourceId = "MAT-01", storageId = storage })
		local waitPoint = Vector3.new(-8, 3, 118)
		local dockPoint = waitPoint - Vector3.new(0, 0, 4)
		report("R21-setup", { worker = worker, storage = storage, solar = solar.id, battery = battery.id,
			charger = charger.id, wait = { -8, 3, 118 }, dock = { -8, 3, 114 } })

		local function current(robotId: string): Robot.Record
			return assert(Robot.readRobot(world, robotId))
		end
		local function position(robotId: string): RobotPoint return assert(current(robotId).position) end
		local function energy(robotId: string): number
			return Power.readRobotEnergy(world, robotId, current(robotId).definitionId)
		end
		local function vector(point: RobotPoint): Vector3 return Vector3.new(point.x, point.y, point.z) end
		local function wood(): number
			local box = assert((Inventory.readContainer(world, storage)))
			local quantity = 0
			for _, ref in box.orderedSlotItemRefs do
				local item = assert(Inventory.readItem(world, ref))
				assert(item.contentId == "MAT-01")
				quantity += item.quantity
			end
			return quantity
		end
		local function probe(from: Vector3, canJump: boolean)
			local path = game:GetService("PathfindingService"):CreatePath({ AgentCanJump = canJump })
			path:ComputeAsync(from, waitPoint)
			local waypoints = {}
			local last: RobotPoint = { x = from.X, y = from.Y, z = from.Z }
			for _, row in path:GetWaypoints() do
				local native = row.Position
				local jump = row.Action == Enum.PathWaypointAction.Jump
				local nextPoint: RobotPoint = { x = native.X, y = if jump then native.Y else native.Y + 3, z = native.Z }
				table.insert(waypoints, { native = { native.X, native.Y, native.Z }, bodyY = nextPoint.y, jump = jump,
					clear = opts.sweep(last, nextPoint, jump) })
				last = nextPoint
			end
			local status = path.Status
			report("R21-native", { canJump = canJump, from = { from.X, from.Y, from.Z }, status = status.Name,
				terrain = opts.terrainVersion(), endpointGap = (vector(last) - waitPoint).Magnitude, waypoints = waypoints })
			path:Destroy()
			if not canJump then
				assert(status == Enum.PathStatus.Success and (vector(last) - waitPoint).Magnitude <= 2, "walk alternative missing")
				for _, row in waypoints do assert(not row.jump, "walking profile returned a jump") end
			end
		end
		probe(Vector3.new(-8.97, 3, 95.52), true)
		probe(Vector3.new(-8.97, 3, 95.52), false)

		at(-18, 100)
		local guard = robot("BOT-03", -14, 96)
		input("Robot.Configure", { robotId = guard, mode = "FOLLOW" })
		input("Robot.Start", { robotId = guard })
		local followingEnergy = energy(guard)
		at(-4, 97)
		waitFor(function() return position(guard).x > -12 end, "BOT-03 FOLLOW did not move", 20)
		assert(energy(guard) < followingEnergy and current(guard).mode == "FOLLOW")
		local guardAt = position(guard)
		report("R21-follow", { position = guardAt, movementUnits = followingEnergy - energy(guard) })
		at(guardAt.x, guardAt.z)
		input("Robot.Configure", { robotId = guard, mode = "DEFEND" })
		input("Robot.Start", { robotId = guard })

		at(-24, 103)
		input("Robot.Start", { robotId = worker })
		waitFor(function() return current(worker).activity == "WORKING" end, "BOT-01 did not begin harvesting", 35)
		local originalWood = wood()
		assert(originalWood == 0, "worker already delivered before charging")
		report("R21-prior-work", { worker = current(worker), guard = current(guard),
			liveEnemies = #Enemy.ids(world), active = world.context().activeTimeMs })

		local trace: Trace = { charger = charger.id, battery = battery.id, totals = {} }
		activeTrace, lastTrace = trace, trace
		local oldTerrain = opts.terrainVersion()
		local blocker: Part? = nil
		if rate == 1 then
			local wall = Instance.new("Part")
			wall.Name, wall.Anchored, wall.CanCollide = "R21TemporaryWaitBlocker", true, true
			wall.Size, wall.Position = Vector3.new(6, 20, 6), waitPoint + Vector3.new(0, 7, 0)
			wall.Parent = workspace
			blocker = wall
			waitFor(function() return opts.terrainVersion() > oldTerrain end, "map did not observe the blocker")
			task.wait(0.6)
		end
		local starts: { [string]: { point: RobotPoint, energy: number } } = {}
		for _, robotId in { worker, guard } do
			local row, spot = current(robotId), position(robotId)
			local spent = assert((Power.planConsumeRobot(world, robotId, row.definitionId, 30000, 0)))
			assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = { spent } }))
			starts[robotId] = { point = spot, energy = energy(robotId) }
			at(spot.x, spot.z)
			input("Robot.RequestCharge", { robotId = robotId })
		end
		at(-18, 110)
		report("R21-request", { robots = starts, battery = Power.readBattery(world, battery.id) })
		if blocker then
			waitFor(function()
				return current(worker).activity == "NO_PATH" and current(guard).activity == "NO_PATH"
			end, "temporary wait-point blocker did not produce NO_PATH", 12)
			assert(Power.readDock(world, charger.id) == nil)
			for _, robotId in { worker, guard } do
				local row = current(robotId)
				assert(row.charge and row.charge.requested and row.charge.stationId == nil)
				assert(energy(robotId) == starts[robotId].energy and (vector(position(robotId)) - vector(starts[robotId].point)).Magnitude < 0.01)
			end
			local blockedTerrain = opts.terrainVersion()
			report("R21-native-failure", { activity = current(guard).activity, requested = true,
				terrain = blockedTerrain, wait = { -8, 3, 118 }, energy = energy(guard), position = position(guard) })
			blocker:Destroy()
			waitFor(function() return opts.terrainVersion() > blockedTerrain end, "map did not observe the reopening")
			report("R21-reopened", { terrain = opts.terrainVersion() })
		end
		local seen: { [string]: boolean } = {}
		local approached: { [string]: boolean } = {}
		local exit: { [string]: boolean } = {}
		local waitOK, failure = pcall(waitFor, function()
			local dock = Power.readDock(world, charger.id)
			for _, robotId in { worker, guard } do
				local row, spot = current(robotId), position(robotId)
				if row.charge and not approached[robotId] and (vector(spot) - vector(starts[robotId].point)).Magnitude > 0.5 then
					assert(energy(robotId) < starts[robotId].energy, "physical movement used no energy")
					approached[robotId] = true
					report("R21-approach", { robot = robotId, position = spot, energy = energy(robotId), route = row.route })
				end
				if dock == robotId and row.charge and row.charge.dockedAt and not seen[robotId] then
					assert((vector(spot) - dockPoint).Magnitude < 0.01, "robot not at physical dock")
					seen[robotId] = true
					report("R21-dock", { robot = robotId, position = spot, energy = energy(robotId),
						active = world.context().activeTimeMs, battery = Power.readBattery(world, battery.id) })
				end
				if trace.totals[robotId] and trace.totals[robotId].fullAt and not exit[robotId]
					and (vector(spot) - dockPoint).Magnitude > 0.3 then
					assert(row.charge == nil and energy(robotId) < assert(trace.totals[robotId].completionEnergy))
					exit[robotId] = true
					report("R21-exit", { robot = robotId, position = spot, energy = energy(robotId),
						intent = if row.route then row.route.kind else nil })
				end
			end
			return exit[worker] == true and exit[guard] == true
		end, "both robots did not charge and exit", 85)
		report("R21-settlement", { ok = waitOK, totals = trace.totals, error = trace.error,
			worker = current(worker), guard = current(guard), dock = Power.readDock(world, charger.id) })
		assert(waitOK, tostring(failure))
		activeTrace = nil
		assert(not trace.error and seen[worker] and seen[guard] and approached[worker] and approached[guard])
		for robotId, fullE in { [worker] = 100, [guard] = 150 } do
			local total = assert(trace.totals[robotId])
			assert(total.samples > 1 and total.completionEnergy == fullE * Power.unitsPerE and total.released)
			assert(total.units == assert(total.completionEnergy) - assert(total.minEnergy))
		end
		assert(trace.totals[worker].fullAt ~= trace.totals[guard].fullAt and Power.readDock(world, charger.id) == nil)

		waitFor(function() return (vector(position(guard)) - vector(guardAt)).Magnitude <= 6 end,
			"BOT-03 did not return to its DEFEND post", 35)
		local targetId = assert(Enemy.ids(world)[1])
		local target = table.clone(assert(Enemy.read(world, targetId)))
		local origin = position(guard)
		local targetPoint: RobotPoint? = nil
		for _, offset in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
			local spot = vector(origin) + offset * 2.5
			local point = { x = spot.X, y = spot.Y, z = spot.Z }
			if opts.sweep(origin, point, false) then targetPoint = point; break end
		end
		target.position = assert(targetPoint, "no physical attack setup at the DEFEND post")
		target.origin, target.attackedByPlayer = target.position, false
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = {
			{ owner = "Enemy", writes = { { scope = "enemies", key = "unit:" .. target.id,
				expected = world.read("enemies", "unit:" .. target.id), nextValue = Value.snapshot(target) } } },
		} }))
		local defendEnergy = energy(guard)
		local function enemyHP()
			local enemy = Enemy.read(world, targetId)
			return if enemy then enemy.hp else 0
		end
		waitFor(function() return enemyHP() < target.hp end, "BOT-03 did not attack after charging", 15)
		assert(energy(guard) < defendEnergy and current(guard).mode == "DEFEND")
		report("R21-defend-return", { startHP = target.hp, endHP = enemyHP(), position = position(guard),
			anchor = guardAt, energySpent = defendEnergy - energy(guard) })

		waitFor(function() return wood() > originalWood end, "BOT-01 did not harvest and deliver after charging", 45)
		assert(current(worker).mode == "HARVEST" and current(worker).storageId == storage)
		report("R21-harvest-return", { beforeWood = originalWood, wood = wood(), storage = storage,
			node = Resource.readSite(world, "S01-WOOD-01"), energy = energy(worker), position = position(worker) })
		report("R21-pass", { rate = rate, wallSeconds = os.clock() - startedWall,
			activeMs = world.context().activeTimeMs - startedActive, liveEnemies = #Enemy.ids(world) })
		if not verifySavedExit then return end

		-- Restore the pre-profile failed-exit representation through the same local store.
		local obstruction = Instance.new("Part")
		obstruction.Name, obstruction.Anchored, obstruction.CanCollide = "R21SavedExitBlocker", true, true
		obstruction.Size, obstruction.Position = Vector3.new(6, 20, 6), waitPoint + Vector3.new(0, 7, 0)
		obstruction.Parent = workspace
		local saved = table.clone(current(worker))
		saved.position = { x = dockPoint.X, y = dockPoint.Y, z = dockPoint.Z }
		saved.route = { kind = "UNDOCK", target = charger.id, index = 1, waypoints = {},
			destination = { x = waitPoint.X, y = waitPoint.Y, z = waitPoint.Z } }
		saved.charge, saved.activity = nil, "NO_PATH"
		assert(world.commit(world.context(), { expectedRevision = world.revision(), plans = {
			{ owner = "Robot", writes = { { scope = "robots", key = "robot:" .. worker,
				expected = world.read("robots", "robot:" .. worker), nextValue = Value.snapshot(saved) } } },
		} }))
		local beforeContext, beforeEnergy = world.context(), energy(worker)
		local _, itemBefore = Inventory.readRobotLocation(world, worker)
		opts.reconnect()
		waitFor(function()
			local _, restored = get()
			return restored.context().phase == "ACTIVE"
		end, "saved exit reconnect did not activate")
		local _, restored = get()
		world = restored
		local restoredContext = world.context()
		local where, itemAfter = Inventory.readRobotLocation(world, worker)
		assert(restoredContext.runId == beforeContext.runId and restoredContext.sessionNonce ~= beforeContext.sessionNonce)
		assert(where == "DEPLOYED" and itemBefore == itemAfter and current(worker).hp == saved.hp and energy(worker) == beforeEnergy)
		local oldRoute = assert(current(worker).route)
		assert(oldRoute.kind == "UNDOCK" and #oldRoute.waypoints == 0 and (vector(position(worker)) - dockPoint).Magnitude < 0.01)
		assert(Power.readDock(world, charger.id) == nil)
		obstruction:Destroy()
		waitFor(function()
			local row = current(worker)
			return row.route ~= nil and row.route.kind == "UNDOCK" and #row.route.waypoints > 0
				and (vector(position(worker)) - dockPoint).Magnitude > 0.3
		end, "restored exit did not obtain a native walking route")
		local walking = assert(current(worker).route)
		for _, waypoint in walking.waypoints do assert(not waypoint.jump) end
		assert(energy(worker) < beforeEnergy)
		report("R21-saved-walk", { sameRun = true, newSession = true, preservedItem = true, oldWaypointCount = #oldRoute.waypoints,
			waypointCount = #walking.waypoints, moved = (vector(position(worker)) - dockPoint).Magnitude,
			energySpent = beforeEnergy - energy(worker) })
	end
