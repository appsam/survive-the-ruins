local Run = game:GetService("RunService")
local player = game.Players.LocalPlayer
local scene = workspace:WaitForChild("RuinsDistrict")
local world = workspace:WaitForChild("WorldView")
repeat task.wait(.1) until world:GetAttribute("Phase") == "ACTIVE" and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
local cam = workspace.CurrentCamera
local lookAt = Vector3.new(-144, 2, -124)
local yaw, pitch, distance = math.rad(45), math.rad(55), 65
local vector = Vector3.new(math.cos(pitch)*math.cos(yaw), math.sin(pitch), math.cos(pitch)*math.sin(yaw))
local pose = CFrame.lookAt(lookAt + distance*vector, lookAt)
Run:BindToRenderStep("ArtBaselineView", Enum.RenderPriority.Last.Value, function() cam.CFrame = pose end)
local stats = game:GetService("Stats")
local function sample(fn)
    local ok,value = pcall(fn)
    return if ok then value else "unavailable"
end
task.wait(2)
local samples, mapObjects = {}, {}
for _, obj in scene:GetDescendants() do
    mapObjects[obj.ClassName] = (mapObjects[obj.ClassName] or 0)+1
end
for _ = 1, 180 do table.insert(samples, Run.RenderStepped:Wait()*1000) end
table.sort(samples)
local row = {frames=#samples, ms50=samples[90], ms95=samples[171], memoryMB=stats:GetTotalMemoryUsageMb(), resolution={cam.ViewportSize.X,cam.ViewportSize.Y}, fov=cam.FieldOfView, period=world:GetAttribute("Period"), mapParts=mapObjects.Part or 0, mapMeshParts=mapObjects.MeshPart or 0, savedQuality=sample(function() return UserSettings().GameSettings.SavedQualityLevel.Name end), drawcalls=sample(function() return stats.SceneDrawcallCount end)}
print("[ART-A-FRAMES]",game.HttpService:JSONEncode(row))
Run:UnbindFromRenderStep("ArtBaselineView")
