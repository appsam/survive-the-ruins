--!strict

local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Environment = require("./bootstrap/Environment")
local ServerSession = require("./bootstrap/ServerSession")
local MemoryDataStore = require("./persistence/MemoryDataStore")
local Data = require("./config/RuntimeData")
local Inventory = require("./services/InventoryService")
local LocalReviveMock = require("./bootstrap/LocalReviveMock")
local PlayerState = require("./services/PlayerService")
local PathQueue = require("./simulation/PathQueue")
local SpatialIndex = require("./simulation/SpatialIndex")

Players.CharacterAutoLoads = false
if not Environment.localStudio(RunService:IsStudio(), RunService:IsRunMode(), game.GameId, game.PlaceId) then
	return
end
assert(Environment.validateData(), "invalid common data versions or rules")

local function unixMs(): number
	return DateTime.now().UnixTimestampMillis
end
local function newId(): string
	return HttpService:GenerateGUID(false)
end
local store = MemoryDataStore(unixMs)
local rules = Data.rules
local fixture = script:GetAttribute("Proto09StudioFixture") == true
local spawnXZ = Data.mapBuildings.spawnXZ
local spawn = { x = spawnXZ[1], y = 3, z = spawnXZ[2] }

local view = Instance.new("Folder")
view.Name = "WorldView"
view:SetAttribute("Phase", "AWAITING_AUTHORITY")
view.Parent = workspace

local floor = Instance.new("Part")
floor.Name = "LocalPreviewFloor"
floor.Anchored = true
floor.Size = Vector3.new(128, 1, 128)
floor.Position = Vector3.new(spawn.x, -0.5, spawn.z)
floor.Parent = workspace

local spawnLocation = Instance.new("SpawnLocation")
spawnLocation.Name = "LocalWorldSpawn"
spawnLocation.Anchored = true
spawnLocation.CanCollide = false
spawnLocation.Transparency = 1
spawnLocation.Duration = 0
spawnLocation.Position = Vector3.new(spawn.x, spawn.y, spawn.z)
spawnLocation.Parent = workspace

local remotes = Instance.new("Folder")
remotes.Name = "CoreRemotes"
local command = Instance.new("RemoteEvent")
command.Name = "Command"
command.Parent = remotes
local commandResult = Instance.new("RemoteEvent")
commandResult.Name = "CommandResult"
commandResult.Parent = remotes
local stateSync = Instance.new("RemoteEvent")
stateSync.Name = "StateSync"
stateSync.Parent = remotes

-- The prototype's physical map is anchored BasePart geometry. Moving actors do not rebuild it.
local navigationRevision = 0
local geometryConnections: { [BasePart]: { RBXScriptConnection } } = {}
local function watchGeometry(instance: Instance)
	if not instance:IsA("BasePart") or geometryConnections[instance] then return end
	local part = instance
	local blocking = part.Anchored and part.CanCollide
	if blocking then navigationRevision += 1 end
	local function changed()
		local nextBlocking = part.Anchored and part.CanCollide
		if blocking or nextBlocking then navigationRevision += 1 end
		blocking = nextBlocking
	end
	local connections: { RBXScriptConnection } = {}
	for _, property in { "CFrame", "Size", "CanCollide", "Anchored", "CollisionGroup" } do
		table.insert(connections, part:GetPropertyChangedSignal(property):Connect(changed))
	end
	geometryConnections[part] = connections
end
for _, instance in workspace:GetDescendants() do watchGeometry(instance) end
workspace.DescendantAdded:Connect(watchGeometry)
workspace.DescendantRemoving:Connect(function(instance)
	if not instance:IsA("BasePart") then return end
	local connections = geometryConnections[instance]
	if not connections then return end
	geometryConnections[instance] = nil
	for _, connection in connections do connection:Disconnect() end
	if instance.Anchored and instance.CanCollide then navigationRevision += 1 end
end)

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


type Binding = {
	player: Player, id: number, controller: ServerSession.Controller, closing: boolean, saving: boolean,
	characterNonce: string?, deathConnection: RBXScriptConnection?, spawning: boolean, nextPositionSample: number,
}
local binding: Binding? = nil
local shuttingDown = false
local lastSecond: number? = nil
local lastPhase: string? = nil
local lastRevision: number? = nil
local lastViewNonce: string? = nil
local nextSavePoll = 0

local function setCharacterActive(player: Player, active: boolean)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		humanoid.WalkSpeed = if active then rules.world.initialSpeedStudsPerSec else 0
		local root = humanoid.RootPart
		if root then root.Anchored = not active end
	end
end

local function trackCharacter(entry: Binding)
	local character = entry.player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		local p = root.Position
		entry.controller.trackPosition({ p.X, p.Y, p.Z })
	end
end

local function bindCharacter(entry: Binding, request: ServerSession.CharacterPreparation): (boolean, (() -> boolean)?)
	local player = entry.player
	local world = entry.controller.world()
	local context = request.context
	local function valid(): boolean
		return binding == entry and not entry.closing and player.Parent == Players and request.isCurrent()
	end
	if world == nil or entry.spawning or not valid() then return false, nil end
	entry.spawning = true
	setCharacterActive(player, false)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local ok = true
	if humanoid == nil or humanoid.Health <= 0 then
		player.RespawnLocation = spawnLocation
		ok = pcall(function() player:LoadCharacterAsync() end)
		character = player.Character
		humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	end
	entry.spawning = false
	local root = if humanoid then humanoid.RootPart else nil
	if not ok or not valid() or character == nil or humanoid == nil or root == nil
		or not root:IsDescendantOf(character) then return false, nil end

	-- Applying placement/health and acknowledging readiness are non-yielding.
	setCharacterActive(player, false)
	character:PivotTo(CFrame.new(table.unpack(request.position)))
	humanoid.MaxHealth = rules.world.initialHP
	humanoid.Health = request.hp
	local function stillReady(): boolean
		return binding == entry and not entry.closing and player.Parent == Players and player.Character == character
			and humanoid.RootPart == root and humanoid.Health == request.hp and root.Anchored
	end
	if not stillReady() then return false, nil end
	entry.characterNonce = context.sessionNonce
	if entry.deathConnection then entry.deathConnection:Disconnect() end
	entry.deathConnection = humanoid.Died:Once(function()
		if binding == entry and not entry.closing and player.Character == character
			and entry.characterNonce == context.sessionNonce and entry.controller.world() == world
			and world.context().phase == "ACTIVE" then
			trackCharacter(entry)
			setCharacterActive(player, false)
			if entry.controller.damage("HumanoidDied", rules.world.initialHP * 2) == "BLOCKED" then
				entry.characterNonce = nil
			end
		end
	end)
	return true, stillReady
end

local function safeRevivePosition(player: Player, position: { number }): { number }?
	local cast = RaycastParams.new()
	local overlap = OverlapParams.new()
	local ignore: { Instance } = { spawnLocation }
	if player.Character then table.insert(ignore, player.Character) end
	cast.FilterDescendantsInstances, overlap.FilterDescendantsInstances = ignore, ignore
	cast.RespectCanCollide, overlap.RespectCanCollide = true, true
	local origin = Vector3.new(table.unpack(position))
	local offsets = { Vector3.zero, Vector3.new(4, 0, 0), Vector3.new(-4, 0, 0), Vector3.new(0, 0, 4), Vector3.new(0, 0, -4) }
	for _, offset in offsets do
		local at = origin + offset
		local ground = workspace:Raycast(at + Vector3.new(0, 3, 0), Vector3.new(0, -14, 0), cast)
		if ground and ground.Instance.Anchored and ground.Normal.Y >= 0.65 then
			local center = ground.Position + Vector3.new(0, 3, 0)
			if math.abs(center.Y - at.Y) <= 5 and #workspace:GetPartBoundsInBox(CFrame.new(center), Vector3.new(3, 5, 3), overlap) == 0
				and (offset == Vector3.zero or workspace:Raycast(origin, center - origin, cast) == nil) then
				return { center.X, center.Y, center.Z }
			end
		end
	end
	return nil
end

local function publishView(entry: Binding)
	local world = entry.controller.world()
	if world == nil then return end
	local context, time, revision = world.context(), world.time(), world.revision()
	if lastViewNonce ~= context.sessionNonce then
		lastViewNonce = context.sessionNonce
		lastSecond, lastPhase, lastRevision = nil, nil, nil
	end
	local phase = context.phase
	local second = math.floor(time.activeTimeMs / 1000)
	if second ~= lastSecond then
		lastSecond = second
		view:SetAttribute("ActiveSeconds", second)
		view:SetAttribute("Day", time.day)
		view:SetAttribute("Period", time.period)
		Lighting.ClockTime = if time.period == "DAY" then 6 + 12 * time.periodProgress
			else (18 + 12 * time.periodProgress) % 24
	end
	if phase ~= lastPhase then
		lastPhase = phase
		setCharacterActive(entry.player, phase == "ACTIVE" and entry.characterNonce == context.sessionNonce)
		view:SetAttribute("Phase", phase)
		print("[CORE06][LOCAL_FAKE] phase", phase)
	end
	if revision ~= lastRevision then
		lastRevision = revision
		for _, id in { "S", "A", "B", "C", "D" } do
			view:SetAttribute("Region" .. id, world.region(id).status)
		end
	end
end

local function close(entry: Binding)
	entry.closing = true
	local deadline = os.clock() + 8
	repeat
		local saved, failure = entry.controller.close()
		publishView(entry)
		if saved or (failure ~= "BUSY" and failure ~= "RETRY_PENDING" and failure ~= "UNAVAILABLE") then
			if entry.deathConnection then entry.deathConnection:Disconnect() end
			print("[CORE06][LOCAL_FAKE] close", if saved then "LEASE_RELEASED" else failure or "NOT_READY")
			if binding == entry then binding = nil end
			return
		end
		task.wait(0.1)
	until os.clock() >= deadline
	warn("[CORE06][LOCAL_FAKE] close SAVE_UNCONFIRMED")
	if binding == entry then binding = nil end
end

local function start(player: Player)
	while binding and binding.closing and not shuttingDown and player.Parent == Players do
		task.wait(0.1)
	end
	if shuttingDown or binding or player.Parent ~= Players then return end

	-- Local multi-client Studio may use negative synthetic Player.UserId values.
	local userId = if player.UserId > 0 then player.UserId else 9000000000000 - player.UserId
	local pendingEntry: Binding? = nil
	local controller = ServerSession.new({
		userId = userId, store = store, unixMs = unixMs, activeMs = function() return os.clock() * 1000 end,
		newId = newId, computePath = computePath, spawn = spawn,
		navigationVersion = function() return navigationRevision end,
		publish = function(sync) if player.Parent == Players then stateSync:FireClient(player, sync) end end,
		prepareCharacter = function(request, complete)
			task.defer(function()
				local entry = pendingEntry
				if entry == nil then
					complete(false)
					return
				end
				local ready, stillReady = bindCharacter(entry, request)
				complete(ready, stillReady)
			end)
		end,
		resolveProduct = if fixture then LocalReviveMock.resolve else function() return nil end,
		mockPurchase = if fixture then LocalReviveMock.purchase else nil,
		survival = true,
		resolveRevivePosition = function(position) return safeRevivePosition(player, position) end,
	})
	local entry: Binding = { player = player, id = userId, controller = controller, closing = false, saving = false,
		spawning = false, nextPositionSample = 0 }
	pendingEntry, binding = entry, entry
	lastSecond, lastPhase, lastRevision = nil, nil, nil
	local deadline = os.clock() + 8
	local opened, failure = controller.acquire()
	while not opened and (failure == "BUSY" or failure == "UNAVAILABLE" or failure == "RETRY_PENDING" or failure == "LOCKED")
		and os.clock() < deadline and player.Parent == Players and not entry.closing do
		task.wait(0.1)
		opened, failure = controller.acquire()
	end
	if entry.closing or player.Parent ~= Players then return end
	if not opened then
		view:SetAttribute("Phase", "LOAD_FAILED")
		warn("[CORE06][LOCAL_FAKE] load", failure)
		close(entry)
		return
	end
	local world = assert(controller.world())
	publishView(entry)
	if not controller.activate() then close(entry); return end
	local _, capacity, occupancy = Inventory.readContainer(world, "bag")
	print("[CORE06][LOCAL_FAKE] initialized", world.snapshot().status, "day", world.time().day,
		"bag", capacity or 0, "occupied", occupancy or 0)
	publishView(entry)
end

command.OnServerEvent:Connect(function(player, raw)
	local current = binding
	if current and current.player == player then
		local reply, delivery = current.controller.handle(current.id, raw)
		publishView(current)
		commandResult:FireClient(player, reply)
		if delivery == "FAILED" then
			warn("[CORE06][LOCAL_FAKE] commit receipt consumer failed at revision", reply.stateRevision)
		end
	else
		commandResult:FireClient(player, { v = 1, ok = false, code = "NOT_READY" })
	end
end)
stateSync.OnServerEvent:Connect(function(player, ...)
	local current = binding
	if select("#", ...) == 0 and current and current.player == player then
		current.controller.requestSnapshot(current.id)
	end
end)
remotes.Parent = ReplicatedStorage
if fixture then
	local damage = Instance.new("BindableEvent")
	damage.Name = "Proto09Damage"
	damage.Event:Connect(function(amount: number)
		local current = binding
		if current and not current.closing then
			trackCharacter(current)
			current.controller.damage("StudioCombat", amount)
			publishView(current)
		end
	end)
	damage.Parent = script
end

Players.PlayerAdded:Connect(start)
Players.PlayerRemoving:Connect(function(player)
	local current = binding
	if current and current.player == player and not current.closing then
		close(current)
	end
end)
game:BindToClose(function()
	shuttingDown = true
	local current = binding
	if current then close(current) end
end)

RunService.Heartbeat:Connect(function()
	local current = binding
	if current and not current.closing then
		local now = os.clock()
		local world = current.controller.world()
		if world then
			local context = world.context()
			if context.phase == "ACTIVE" then
				if now >= current.nextPositionSample and not current.spawning then
					current.nextPositionSample = now + 0.25
					if current.characterNonce == context.sessionNonce then
						trackCharacter(current)
					else
						-- Replace a native avatar lost during immunity without reopening the Run.
						local state = PlayerState.read(world)
						if state and state.hp > 0 then
							local request: ServerSession.CharacterPreparation = {
								context = context, position = state.position, hp = state.hp,
								isCurrent = function()
									return current.controller.world() == world and world.checkAuthority(context) == nil
								end,
							}
							task.spawn(function()
								if bindCharacter(current, request) then setCharacterActive(current.player, true) end
							end)
						end
					end
				end
			end
		end
		publishView(current)
		if not current.saving and now >= nextSavePoll then
			nextSavePoll = now + 1
			current.saving = true
			task.defer(function()
				local ok, failure = pcall(current.controller.save)
				current.saving = false
				if not ok then warn("[CORE06][LOCAL_FAKE] save exception", failure) end
			end)
		end
		current.controller.watchdog()
		publishView(current)
	end
end)
for _, player in Players:GetPlayers() do
	task.spawn(start, player)
end
