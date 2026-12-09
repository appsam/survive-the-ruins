--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

RunService:BindToRenderStep("ChargeFixtureCamera", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = assert(workspace.CurrentCamera)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = 43
	camera.CFrame = CFrame.lookAt(Vector3.new(29, 63, 143), Vector3.new(-12, 0, 103))
end)

local ui = Instance.new("ScreenGui")
ui.Name = "ChargeFixture"
ui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
local status = Instance.new("TextLabel")
status.Size = UDim2.new(0.9, 0, 0, 62)
status.Position = UDim2.new(0.05, 0, 0, 24)
status.BackgroundColor3 = Color3.fromRGB(23, 35, 43)
status.TextColor3 = Color3.fromRGB(239, 246, 244)
status.Font = Enum.Font.GothamSemibold
status.TextSize = 17
status.TextWrapped = true
status.Parent = ui
local button = Instance.new("TextButton")
button.Size = UDim2.fromOffset(220, 36)
button.Position = UDim2.new(0.5, -225, 0, 96)
button.Text = "Run local charge fixture"
button.Parent = ui
local blocked = button:Clone()
blocked.Text = "Run blocked exit fixture"
blocked.Position = UDim2.new(0.5, 5, 0, 96)
blocked.Parent = ui
local function read()
	status.Text = tostring(workspace:GetAttribute("ChargeStatus") or "Preparing charge fixture")
end
workspace:GetAttributeChangedSignal("ChargeStatus"):Connect(read)
read()
local event = ReplicatedStorage:WaitForChild("ChargeFixtureStart") :: RemoteEvent
button.Activated:Connect(function() event:FireServer() end)
blocked.Activated:Connect(function() event:FireServer("blocked-exit") end)
workspace:GetAttributeChangedSignal("ChargeStatus"):Connect(function()
	local ready = workspace:GetAttribute("ChargeStatus") == "READY · charging only"
	button.Visible, blocked.Visible = ready, ready
end)
