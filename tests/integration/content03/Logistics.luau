	local function logistics(collect: boolean)
		immunity()
		opts.clock.rate(5)
		local _, world = get()
		at(-18, 99)
		grant("MAT-01", 12)
		input("Build.PlaceDirect", { recipeId = "RECIPE-FAC-14", gridX = -6, gridZ = 23, rotation = 0 })
		local box = assert(assert(Building.read(world, Building.ids(world)[1])).storageContainerId)
		local material = if collect then "MAT-03" else "MAT-01"
		local function quantity(containerId: string): number
			local container = Inventory.readContainer(world, containerId)
			local total = 0
			if container then
				for _, ref in container.orderedSlotItemRefs do
					local item = assert(Inventory.readItem(world, ref))
					if item.contentId == material then total += item.quantity end
				end
			end
			return total
		end
		local sources: { string } = {}
		if collect then
			install("FAC-18", -5, 25)
			install("FAC-19", -2, 24)
			at(-32, 90)
			table.insert(sources, "production:" .. install("FAC-12", -9, 21).id)
			at(-40, 90)
			table.insert(sources, "production:" .. install("FAC-12", -11, 21).id)
			waitFor(function() return quantity(sources[1]) == 1 and quantity(sources[2]) == 1 end,
				"both producers must finish one powered cycle", 30)
		else
			for _, id in { "S01-WOOD-01", "S01-WOOD-02", "S01-WOOD-03" } do
				table.insert(sources, "resource:" .. id)
			end
		end
		local x, z = if collect then -32 else -24, if collect then 94 else 103
		at(x, z + 2)
		local worker = robot("BOT-01", x, z)
		input("Robot.Configure", { robotId = worker, mode = if collect then "COLLECT" else "HARVEST",
			targetId = if collect then "FAC-12" else nil, resourceId = material, storageId = box })
		local samples = {}
		local lastCargo = 0
		local function observe(id: string)
			if id ~= worker then return end
			local cargo = quantity("cargo:" .. id)
			if cargo == lastCargo then return end
			lastCargo = cargo
			local stock = {}
			for _, container in sources do stock[container] = quantity(container) end
			table.insert(samples, { cargo = cargo, delivered = quantity(box), sources = stock,
				at = assert(Robot.readRobot(world, worker)).position, energy = Power.readRobotEnergy(world, worker, "BOT-01") })
		end
		cargoObserver = observe
		input("Robot.Start", { robotId = worker })
		local ok, failure = pcall(waitFor, function() return quantity(box) > 0 end, "no first delivery", 35)
		cargoObserver = nil
		report("R22-trip", { mode = if collect then "COLLECT" else "HARVEST", samples = samples, storage = box })
		assert(ok, tostring(failure))
		local expected = if collect then 2 else 10
		assert(#samples == 3 and samples[1].cargo == (if collect then 1 else 8) and samples[2].cargo == expected)
		assert(samples[1].delivered == 0 and samples[2].delivered == 0 and samples[3].delivered == expected and samples[3].cargo == 0)
		local left = 0
		for _, n in samples[2].sources do left += n end
		assert(left == (if collect then 0 else 6))
	end
