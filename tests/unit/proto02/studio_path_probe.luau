local services = game:GetService("ServerScriptService").Server.services
local data = require(game:GetService("ServerScriptService").Server.config.RuntimeData)
local Enemy = require(services.EnemyService)
local Player = require(services.PlayerService)
local World = require(services.WorldService)
local pathfinding = game:GetService("PathfindingService")
local scene = Instance.new("Folder")
scene.Name = "Proto02PathProbe"
scene.Parent = workspace

local function run()
	local function block(name, center, size)
		local part = Instance.new("Part")
		part.Name, part.Position, part.Size = name, center, size
		part.Anchored = true
		part.Parent = scene
	end
	-- Offset from the local character spawn and existing Baseplate.
	block("Floor", Vector3.new(20, 19, 80), Vector3.new(100, 2, 80))
	block("Wall", Vector3.new(18, 26, 80), Vector3.new(2, 12, 14))
	task.wait(0.25)
	local function vector(point)
		return Vector3.new(point.x, point.y, point.z)
	end
	local function point(vector3)
		return { x = vector3.X, y = vector3.Y, z = vector3.Z }
	end
	local start = Vector3.new(36, 23, 80)
	local goal = Vector3.new(0, 23, 80)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { scene.Wall }
	local function clear(_, from, to)
		local begin, finish = vector(from), vector(to)
		return workspace:Raycast(begin, finish - begin, params) == nil
	end
	assert(not clear(nil, point(start), point(goal)), "the wall must block the direct line")
	local now, found, detoured = 0, 0, false
	local world = World.new({
		binding = { worldId = "studio-probe", runId = "path-probe", worldOwnerUserId = 11,
			sessionNonce = "studio-nonce", leaseId = "studio-lease", leaseEpoch = 1 },
		rules = data.rules.world, expansion = data.rules.expansion, spawn = point(goal),
		nowMs = function() return now end,
		computePath = function(from, to, complete)
			local path = pathfinding:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = false })
			local worker = task.defer(function()
				local ok, points = pcall(function()
					path:ComputeAsync(vector(from), vector(to))
					if path.Status ~= Enum.PathStatus.Success then return nil end
					found += 1
					local result = {}
					for _, waypoint in path:GetWaypoints() do
						if math.abs(waypoint.Position.Z - 80) > 7 then detoured = true end
						table.insert(result, { point = point(waypoint.Position), jump = false })
					end
					return result
				end)
				path:Destroy()
				complete(if ok then points else nil)
			end)
			return function()
				pcall(task.cancel, worker)
				path:Destroy()
			end
		end,
	})
	assert(world.transition(world.context(), "ACTIVE"))
	local noTargets = {
		nearby = function() return {} end,
		get = function() return nil end,
		planDamage = function() return nil, "NOT_READY" end,
	}
	local service = Enemy.new({
		world = world, activeLimit = 1, robots = noTargets, buildings = noTargets,
		roll = function() return 0 end, planRewards = function() return nil, "NOT_READY" end,
		map = {
			pathTerrainVersion = function() return 0 end,
			spawn = function(_, request) return if request.population == "ROAM" then point(start) else nil end,
			spawnClear = function() return true end, inPlayerView = function() return false end,
			regionAt = function() return "S" end, lineClear = clear, stepClear = clear,
			blockingBarricade = function() return nil end, inArena = function() return false end,
			arenaEmpty = function() return true end, hitRadius = function() return 0.5 end,
		},
	})
	local crossed = false
	for _ = 1, 120 do
		assert(world.step())
		local _, _, failure = service.step(world.context())
		assert(not failure, tostring(failure))
		local zombie = assert(Enemy.read(world, "enemy:1"))
		if zombie.position.x < 17 then crossed = true end
		local hp = assert(Player.read(world)).hp
		if hp ~= 100 then
			assert(found > 0 and detoured and crossed and hp == 90)
			assert(clear(world, zombie.position, point(goal)))
			assert((vector(zombie.position) - goal).Magnitude <= data.rules.enemies[1].rangeStuds)
			return string.format("[PROTO02 STUDIO] PASS paths=%d detour=%s crossed=%s hp=%d activeMs=%d",
				found, tostring(detoured), tostring(crossed), hp, world.context().activeTimeMs)
		end
		now += 100
		task.wait(0.04)
	end
	local zombie = assert(Enemy.read(world, "enemy:1"))
	error(string.format("route did not yield a hit: paths=%d detour=%s at (%.1f, %.1f, %.1f)", found,
		tostring(detoured), zombie.position.x, zombie.position.y, zombie.position.z))
end

local ok, result = pcall(run)
scene:Destroy()
assert(ok, result)
print(result)
return result
