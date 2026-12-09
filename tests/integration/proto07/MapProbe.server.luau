--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local assets = ServerStorage.ServerAssets.prototype
local Layout = require(script.Parent.Layout)
local compute = require(ReplicatedStorage.RouteProbe)
local fixture = ReplicatedStorage.BarrierFixture
assert(
	RunService:IsStudio()
		and RunService:IsRunning()
		and not RunService:IsRunMode()
		and game.GameId == 0
		and game.PlaceId == 0,
	"PROTO-07 requires a local unpublished Studio Play"
)
local root = assets[Layout.id]:Clone()
root.Parent = Workspace

local function projectRegionAOpen(isOpen: boolean)
	local barrier = root.BossArena:FindFirstChild("ExpansionBarrier")
	if isOpen and barrier then
		barrier:Destroy()
		root:SetAttribute("RegionAOpen", true)
	end
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
rayParams.FilterDescendantsInstances = { root }
rayParams.RespectCanCollide = true

local function clear(from: Vector3, to: Vector3, width: number): boolean
	local y = Vector3.new(0, 2.85, 0)
	return Workspace:Blockcast(CFrame.new(from + y), Vector3.new(width, 5, width), to - from, rayParams) == nil
end

local function available(from: Vector3, to: Vector3, robot: boolean): boolean
	local status = compute(from, to, robot)
	return status == Enum.PathStatus.Success
end

local function verifyLocked()
	assert(game.GameId == 0 and game.PlaceId == 0 and Layout.id == "DEV-PROTO-07")
	assert(root:GetAttribute("DevelopmentOnly") == true and root:GetAttribute("GridStuds") == 4)
	assert(root.Ground.Size == Vector3.new(250, 2, 250))
	assert(
		root.Start.PlayerSpawn.Position.X == Layout.spawn.X and root.Start.RecoverySupply:GetAttribute("RecoverySiteId")
	)
	assert(#root.ResourceNodes:GetChildren() == 4 and #root.Buildings:GetChildren() == 6)

	local previous = Layout.spawn
	local sites = 0
	for _, spec in Layout.buildings do
		local building = root.Buildings[spec.id]
		local approach = building:GetAttribute("Approach") :: Vector3
		local inside = building:GetAttribute("Interior") :: Vector3
		local doorway = building:GetAttribute("Doorway") :: Vector3
		local outward = (approach - doorway).Unit
		local side = Vector3.new(outward.Z, 0, -outward.X)
		assert(spec.x % Layout.grid == 0 and spec.z % Layout.grid == 0)
		assert(clear(approach, inside, 6), spec.id .. " threshold blocked")
		local wallOffset = side * (spec.width / 2 - 3)
		assert(
			not clear(approach + wallOffset, doorway + wallOffset - outward * 2, 2),
			spec.id .. " front wall is permeable"
		)
		for _, robot in { false, true } do
			assert(available(previous, approach, robot), spec.id .. " disconnected street")
			assert(available(approach, inside, robot), spec.id .. " entry agent robot=" .. tostring(robot))
			assert(available(inside, approach, robot), spec.id .. " exit agent robot=" .. tostring(robot))
		end
		for _, marker in building.LootSites:GetChildren() do
			assert(marker:IsA("BasePart") and marker:GetAttribute("LootSiteId") == spec.id .. "-" .. marker.Name)
			local groundXZ = Vector3.new(marker.Position.X, 0, marker.Position.Z)
			local difference = groundXZ - inside
			local standing = if marker.CanCollide then groundXZ - difference.Unit * 4 else groundXZ
			assert(available(inside, standing, false), spec.id .. " unreachable loot " .. marker.Name)
			sites += 1
		end
		previous = approach
		print("[P07 ENGINE]", spec.id, spec.exterior, "entry/exit, wall, player + robot routes PASS")
	end
	for _, robot in { false, true } do
		assert(available(previous, Layout.spawn, robot), "return leg unavailable")
		assert(available(Layout.spawn, Layout.gateApproach, robot), "gate approach unavailable")
		assert(not available(Layout.gateApproach, Layout.bossCenter, robot), "closed gate found a detour")
		for _, node in Layout.nodes do
			local target = Vector3.new(node.x, 0, node.z + 8)
			assert(available(Layout.spawn, target, robot), node.id .. " approach unavailable")
		end
	end
	assert(sites == 28, "site count differs from S01 reference slots")
	assert(not clear(Layout.gateApproach, Layout.bossCenter, 6), "closed bulkhead permits traversal")
	assert(root.BossArena:GetAttribute("BossId") == "ENEMY-BOSS-A")
	print("[P07 ENGINE] 28 reachable loot sites, 4 resource approaches, return loop, locked gate PASS")
end

-- A single local test signal substitutes for the future committed Region A projection.
fixture.OnServerEvent:Connect(function(player)
	if root:GetAttribute("EngineStatus") ~= "LOCKED_PASS" then
		return
	end
	local character = player.Character
	local avatar = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not avatar or not avatar:IsA("BasePart") or (avatar.Position - Layout.gateCenter).Magnitude > 9 then
		return
	end
	root:SetAttribute("EngineStatus", "CHECKING_OPEN")
	projectRegionAOpen(true)
	projectRegionAOpen(true)
	task.wait(0.5)
	assert(clear(Layout.gateApproach, Layout.bossCenter, 6), "open gate has lingering collider")
	for _, robot in { false, true } do
		local deadline = os.clock() + 5
		while not available(Layout.gateApproach, Layout.bossCenter, robot) do
			assert(os.clock() < deadline, "opened gate did not refresh the navmesh")
			task.wait(0.25)
		end
	end
	assert(root:GetAttribute("RegionAOpen") == true and not root.BossArena:FindFirstChild("ExpansionBarrier"))
	print("[P07 ENGINE] mock committed OPEN, clear bulkhead, player + robot route to arena PASS")
	root:SetAttribute("EngineStatus", "OPEN_PASS")
end)

task.wait(1)
verifyLocked()
root:SetAttribute("EngineStatus", "LOCKED_PASS")
