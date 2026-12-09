--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local compute = require(ReplicatedStorage.RouteProbe)
local player = Players.LocalPlayer
local control = require(player.PlayerScripts:WaitForChild("PlayerModule")):GetControls()
local root = Workspace:WaitForChild("DEV-PROTO-07") :: Model
local camera = Workspace.CurrentCamera
assert(camera)
local busy = false
local overhead = false

local function flat(point: Vector3): Vector3
	return Vector3.new(point.X, 0, point.Z)
end

local function tour()
	assert(root:GetAttribute("EngineStatus") == "LOCKED_PASS", "wait for server geometry checks")
	local character = player.Character or player.CharacterAdded:Wait()
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local avatar = character:WaitForChild("HumanoidRootPart") :: BasePart
	local oldSpeed = humanoid.WalkSpeed
	overhead = false
	camera.CameraType = Enum.CameraType.Custom
	control:Disable()
	humanoid.WalkSpeed = 24

	local function walk(to: Vector3)
		humanoid:MoveTo(to)
		assert(
			humanoid.MoveToFinished:Wait() and (flat(avatar.Position) - flat(to)).Magnitude < 3,
			"avatar failed to reach " .. tostring(to) .. " from " .. tostring(avatar.Position)
		)
	end

	local function navigate(to: Vector3)
		local status, points = compute(flat(avatar.Position), to, false)
		assert(status == Enum.PathStatus.Success, "no avatar route to " .. tostring(to))
		for _, point in points do
			if (flat(point.Position) - flat(avatar.Position)).Magnitude > 2 then
				if point.Action == Enum.PathWaypointAction.Jump then
					humanoid.Jump = true
				end
				walk(point.Position)
			end
		end
		walk(to)
	end

	local success, failure = pcall(function()
		print("[P07 WALK] real avatar from spawn, G tour started")
		local buildings = root:WaitForChild("Buildings"):GetChildren()
		table.sort(buildings, function(a, b)
			return a.Name < b.Name
		end)
		for index, building in buildings do
			local approach = building:GetAttribute("Approach") :: Vector3
			local inside = building:GetAttribute("Interior") :: Vector3
			local doorway = building:GetAttribute("Doorway") :: Vector3
			navigate(approach)
			walk(doorway)
			walk(inside)
			print("[P07 WALK]", building.Name, "entered", avatar.Position)
			if index == 1 then
				local inward = (inside - doorway).Unit
				humanoid:MoveTo(inside + inward * 20)
				task.wait(1.15)
				local distance = (flat(avatar.Position) - inside):Dot(inward)
				assert(distance > 5 and distance < 12, "avatar did not stop at the house rear wall")
				print("[P07 WALK] rear wall stops actual avatar PASS")
				walk(inside)
			end
			walk(doorway)
			walk(approach)
		end
		local spawn = root.Start.PlayerSpawn.Position
		navigate(flat(spawn))
		print("[P07 WALK] six physical entries and exits, returned to spawn PASS")
		navigate(root:GetAttribute("GateApproach") :: Vector3)
		local boss = root.BossArena:GetAttribute("Center") :: Vector3
		humanoid:MoveTo(boss)
		task.wait(1.25)
		assert(avatar.Position.Z > -24 and avatar.Position.Z < -18, "avatar did not stop at locked bulkhead")
		print("[P07 WALK] closed bulkhead stops actual avatar PASS")
		humanoid:MoveTo(avatar.Position)
		ReplicatedStorage.BarrierFixture:FireServer()
		local deadline = os.clock() + 9
		while root:GetAttribute("EngineStatus") ~= "OPEN_PASS" do
			assert(os.clock() < deadline, "fixture OPEN was not confirmed")
			task.wait(0.1)
		end
		walk(boss)
		print("[P07 WALK] avatar reached center of arena after mock OPEN", avatar.Position, "PASS")
	end)
	humanoid.WalkSpeed = oldSpeed
	control:Enable()
	root:SetAttribute("ClientProbe", if success then "PASS" else "FAIL")
	assert(success, failure)
end

UserInputService.InputBegan:Connect(function(input, consumed)
	if consumed or busy then
		return
	end
	if input.KeyCode == Enum.KeyCode.B then
		overhead = not overhead
		if overhead then
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = CFrame.lookAt(Vector3.new(155, 245, 225), Vector3.new(0, 0, -8))
		else
			camera.CameraType = Enum.CameraType.Custom
		end
	elseif input.KeyCode == Enum.KeyCode.G then
		busy = true
		local success, failure = pcall(tour)
		busy = false
		assert(success, failure)
	end
end)

print("[P07 WALK] Studio fixture controls: B map overview, G checks physical walk")
