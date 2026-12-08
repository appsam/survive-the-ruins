--!strict

local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local RuntimeData = require("./config/RuntimeData")
local WorldService = require("./services/WorldService")
local Inventory = require("./services/InventoryService")
local PathQueue = require("./simulation/PathQueue")
local SpatialIndex = require("./simulation/SpatialIndex")

local view = Instance.new("Folder")
view.Name = "WorldView"
view:SetAttribute("Phase", "AWAITING_AUTHORITY")
view.Parent = workspace
Players.CharacterAutoLoads = false

-- The local bootstrap has no authority to open a published player's profile.
if not RunService:IsStudio() or RunService:IsRunMode() then
	return
end

local rules = RuntimeData.rules
local spawnXZ = RuntimeData.mapBuildings.spawnXZ
local spawn = { x = spawnXZ[1], y = 0, z = spawnXZ[2] }
local spawnLocation = Instance.new("SpawnLocation")
spawnLocation.Name = "LocalWorldSpawn"
spawnLocation.Anchored = true
spawnLocation.Duration = 0
spawnLocation.Position = Vector3.new(spawn.x, spawn.y, spawn.z)
spawnLocation.Parent = workspace

local function computePath(from: SpatialIndex.Point, to: SpatialIndex.Point, done: PathQueue.Complete): PathQueue.Cancel
	local path: Path? = nil
	local function release()
		local allocated = path
		path = nil
		if allocated then
			allocated:Destroy()
		end
	end

	local worker = task.defer(function()
		local ok, waypoints = pcall(function(): { PathQueue.Waypoint }?
			local computed = PathfindingService:CreatePath()
			path = computed
			computed:ComputeAsync(Vector3.new(from.x, from.y, from.z), Vector3.new(to.x, to.y, to.z))
			if computed.Status ~= Enum.PathStatus.Success then
				return nil
			end
			local result: { PathQueue.Waypoint } = {}
			for _, waypoint in computed:GetWaypoints() do
				local position = waypoint.Position
				table.insert(result, {
					point = { x = position.X, y = position.Y, z = position.Z },
					jump = waypoint.Action == Enum.PathWaypointAction.Jump,
				})
			end
			return result
		end)
		release()
		done(if ok then waypoints else nil)
	end)
	return function()
		pcall(task.cancel, worker)
		release()
	end
end

type World = typeof(WorldService.new(nil :: never))
local owner: Player? = nil
local world: World? = nil
local closing = false
local lastSecond: number? = nil
local lastPhase: string? = nil
local lastRevision: number? = nil

local function publish(current: World)
	local phase = current.context().phase
	local time = current.time()
	local second = math.floor(time.activeTimeMs / 1000)
	local revision = current.revision()
	if second ~= lastSecond then
		view:SetAttribute("ActiveSeconds", second)
		view:SetAttribute("Day", time.day)
		view:SetAttribute("Period", time.period)
		Lighting.ClockTime = if time.period == "DAY" then 6 + 12 * time.periodProgress
			else (18 + 12 * time.periodProgress) % 24
		lastSecond = second
	end
	if phase ~= lastPhase then
		view:SetAttribute("Phase", phase)
		lastPhase = phase
	end
	if revision ~= lastRevision then
		for _, id in { "S", "A", "B", "C", "D" } do
			view:SetAttribute("Region" .. id, current.region(id).status)
		end
		lastRevision = revision
	end
end

local function closeWorld()
	local current = world
	if current then
		current.transition(current.context(), "CLOSING")
		publish(current)
	end
end

local function start(player: Player)
	if closing or owner ~= nil then
		return
	end
	owner = player
	local session = WorldService.new({
		binding = {
			worldId = HttpService:GenerateGUID(false), runId = HttpService:GenerateGUID(false),
			worldOwnerUserId = player.UserId, sessionNonce = HttpService:GenerateGUID(false),
			leaseId = HttpService:GenerateGUID(false), leaseEpoch = 1,
		},
		rules = rules.world, expansion = rules.expansion, spawn = spawn,
		nowMs = function() return os.clock() * 1000 end,
		computePath = computePath,
	})
	world = session
	publish(session)
	player.RespawnLocation = spawnLocation
	local ok = pcall(function()
		player:LoadCharacterAsync()
	end)
	if closing or player.Parent ~= Players or session.context().phase ~= "LOADING" then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not ok or humanoid == nil or humanoid.Health <= 0 then
		closeWorld()
		return
	end
	humanoid.MaxHealth = rules.world.initialHP
	humanoid.Health = rules.world.initialHP
	humanoid.WalkSpeed = rules.world.initialSpeedStudsPerSec
	humanoid.Died:Connect(function()
		if session.transition(session.context(), "DEAD_PENDING") then
			publish(session)
		end
	end)
	session.transition(session.context(), "ACTIVE")
	local inventory = Inventory.plan(session, { Inventory.openBag(player.UserId) }, function()
		return HttpService:GenerateGUID(false)
	end)
	if inventory == nil or session.commit(session.context(), inventory) == nil then
		closeWorld()
		return
	end
	publish(session)
end

Players.PlayerAdded:Connect(start)
Players.PlayerRemoving:Connect(function(player)
	if player == owner then
		closeWorld()
	end
end)
game:BindToClose(function()
	closing = true
	closeWorld()
end)
RunService.Heartbeat:Connect(function()
	local current = world
	if current and current.context().phase == "ACTIVE" then
		local ok = current.step()
		if not ok then
			current.transition(current.context(), "CLOSING")
		end
		publish(current)
	end
end)
for _, player in Players:GetPlayers() do
	task.spawn(start, player)
end
