--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

if not RunService:IsStudio() or game.GameId ~= 0 or game.PlaceId ~= 0 then
	return
end
local player = Players.LocalPlayer
local pitch = math.rad(55)
local horizon = Vector3.new(1, 0, 1).Unit
local eye = horizon * math.cos(pitch) + Vector3.yAxis * math.sin(pitch)
local distance = 28
local subject: BasePart? = nil
local focus: Vector3? = nil
local hidden: { [BasePart]: number } = {}
local walls = RaycastParams.new()
walls.FilterType = Enum.RaycastFilterType.Include

local function restore(wanted: { [BasePart]: boolean })
	for part, old in hidden do
		if not wanted[part] then
			part.LocalTransparencyModifier = old
			hidden[part] = nil
		end
	end
	for part in wanted do
		if hidden[part] == nil then
			hidden[part] = part.LocalTransparencyModifier
			part.LocalTransparencyModifier = 1
		end
	end
end

local function buildingAt(position: Vector3): Model?
	local map = Workspace:FindFirstChild("DEV-PROTO-07")
	local buildings = if map then map:FindFirstChild("Buildings") else nil
	for _, building in if buildings then buildings:GetChildren() else {} do
		local floor = building:FindFirstChild("Floor")
		if building:IsA("Model") and floor and floor:IsA("BasePart") then
			local point = floor.CFrame:PointToObjectSpace(position)
			if
				math.abs(point.X) < floor.Size.X / 2 - 0.1
				and math.abs(point.Z) < floor.Size.Z / 2 - 0.1
				and point.Y >= 0
				and point.Y < 8
			then
				return building
			end
		end
	end
	return nil
end

local function occluders(building: Model, origin: Vector3, target: Vector3): { [BasePart]: boolean }
	local wanted: { [BasePart]: boolean } = {}
	local candidates: { Instance } = {}
	for _, geometry in building:GetChildren() do
		if geometry:IsA("BasePart") then
			if string.find(geometry.Name, "Roof", 1, true) then
				wanted[geometry] = true
			elseif table.find({ "FrontPier", "RearWall", "SideWall", "Lintel" }, geometry.Name) then
				table.insert(candidates, geometry)
			end
		end
	end
	local across = Vector3.new(horizon.Z, 0, -horizon.X)
	for _, offset in { -1, 0, 1 } do
		walls.FilterDescendantsInstances = candidates
		local direction = target + across * offset - origin
		local hit = Workspace:Raycast(origin, direction, walls)
		if hit and hit.Instance:IsA("BasePart") then
			wanted[hit.Instance] = true
		end
	end
	return wanted
end

UserInputService.InputChanged:Connect(function(input, consumed)
	if not consumed and input.UserInputType == Enum.UserInputType.MouseWheel then
		distance = math.clamp(distance - input.Position.Z * 2, 18, 40)
	end
end)

RunService:BindToRenderStep("STRQuarterView", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local camera = Workspace.CurrentCamera
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if humanoid then humanoid.RootPart else nil
	if not camera or not root then
		restore({})
		subject, focus = nil, nil
		return
	end
	local target = root.Position + Vector3.yAxis
	local nextFocus = if root == subject and focus then focus:Lerp(target, 1 - math.exp(-18 * dt)) else target
	subject, focus = root, nextFocus
	camera.CameraType = Enum.CameraType.Scriptable
	camera.Focus = CFrame.new(nextFocus)
	camera.CFrame = CFrame.lookAt(nextFocus + eye * distance, nextFocus)
	local building = buildingAt(root.Position)
	restore(if building then occluders(building, camera.CFrame.Position, root.Position) else {})
end)

script.Destroying:Connect(function()
	RunService:UnbindFromRenderStep("STRQuarterView")
	restore({})
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
end)
