local services = script.Parent.services
local data = require(script.Parent.config.RuntimeData)
local Enemy = require(services.EnemyService)
local Player = require(services.PlayerService)
local World = require(services.WorldService)

return function(computePath, navigationVersion)
	local runService = game:GetService("RunService")
	assert(runService:IsStudio() and runService:IsRunning() and game.GameId == 0 and game.PlaceId == 0)
	local scene = Instance.new("Folder")
	scene.Name = "IntegrationR16"
	scene.Parent = workspace

	local function block(name, center, size)
		local part = Instance.new("Part")
		part.Name, part.Position, part.Size = name, center, size
		part.Anchored = true
		part.Parent = scene
		return part
	end
	local function vector(p) return Vector3.new(p.x, p.y, p.z) end
	local function point(v) return { x = v.X, y = v.Y, z = v.Z } end
	local function run()
		block("Floor", Vector3.new(20, 19, 80), Vector3.new(100, 2, 80))
		local wall = block("Wall", Vector3.new(18, 26, 80), Vector3.new(2, 12, 14))
		task.wait(0.4)
		local from = point(Vector3.new(36, 23, 80))
		local goal = point(Vector3.new(0, 23, 80))
		local ray = RaycastParams.new()
		ray.FilterType = Enum.RaycastFilterType.Include
		ray.FilterDescendantsInstances = { wall }
		local function clear(_, a, b)
			return workspace:Raycast(vector(a), vector(b) - vector(a), ray) == nil
		end
		assert(not clear(nil, from, goal))
		local now, routes, detour, crossed = 0, 0, false, false
		local world = World.new({
			binding = { worldId = "studio-r16", runId = "r16", worldOwnerUserId = 11,
				sessionNonce = "probe", leaseId = "probe", leaseEpoch = 1 },
			rules = data.rules.world, expansion = data.rules.expansion, spawn = goal,
			navigationVersion = navigationVersion, nowMs = function() return now end,
			computePath = function(a, b, complete)
				return computePath(a, b, function(path)
					if path then
						routes += 1
						for _, waypoint in path do
							if math.abs(waypoint.point.z - 80) > 7 then detour = true end
						end
					end
					complete(path)
				end)
			end,
		})
		assert(world.transition(world.context(), "ACTIVE"))
		assert(world.requestScopedPath(world.context(), "outdated", from, goal, function() return true end))
		local old = navigationVersion()
		wall.Size = Vector3.new(2, 12, 16)
		task.wait(0.4)
		assert(navigationVersion() > old, "Main must track the actual wall size change")
		local obsolete, waiting = world.takeScopedPath(world.context(), "outdated")
		assert(not obsolete and not waiting, "route calculated against the old wall survived")
		local noTargets = { nearby = function() return {} end, get = function() return nil end,
			planDamage = function() return nil, "NOT_READY" end }
		local enemy = Enemy.new({
			world = world, activeLimit = 1, robots = noTargets, buildings = noTargets,
			roll = function() return 0 end, planRewards = function() return nil, "NOT_READY" end,
			map = {
				pathTerrainVersion = function() return 0 end,
				spawn = function(_, request) return if request.population == "ROAM" then from else nil end,
				spawnClear = function() return true end, inPlayerView = function() return false end,
				regionAt = function() return "S" end, lineClear = clear, stepClear = clear,
				blockingBarricade = function() return nil end, inArena = function() return false end,
				arenaEmpty = function() return true end, hitRadius = function() return 1 end,
			},
		})
		for _ = 1, 140 do
			assert(world.step())
			local _, _, failure = enemy.step(world.context())
			assert(not failure, tostring(failure))
			local walker = assert(Enemy.read(world, "enemy:1"))
			if walker.position.x < 17 then crossed = true end
			if assert(Player.read(world)).hp == 90 then
				assert(detour and crossed and routes > 0 and clear(nil, walker.position, goal))
				print("[R16 STUDIO PASS] physical wall revision discarded a path; the walker took a fresh engine route and dealt one hit")
				return
			end
			now += 100
			task.wait(0.04)
		end
		error(string.format("R16 engine route failed: calculated=%d detour=%s crossed=%s", routes, tostring(detour), tostring(crossed)))
	end
	local ok, failure = pcall(run)
	scene:Destroy()
	assert(ok, tostring(failure))
end
