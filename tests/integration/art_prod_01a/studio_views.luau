-- Use on a disposable, unpublished Edit copy. Call with local mode = "day", "night" or "interior".
assert(game.PlaceId==0 and game.GameId==0 and not game:GetService("RunService"):IsRunning())
assert(mode=="day" or mode=="night" or mode=="interior")
local map = workspace:FindFirstChild("ArtS01Preview")
if not map then
    map = game.ServerStorage.ServerAssets.content04.RuinsDistrict:Clone()
    map.Name = "ArtS01Preview"
    map.Parent = workspace
end
local lighting = game:GetService("Lighting")
local night = mode == "night"
-- Captures use fixed endpoints of the approved presentation rig. Player sight and powered lamps require Play.
lighting.ClockTime = if night then 0 else 12
lighting.Brightness = if night then .10 else 2.3
lighting.Ambient = if night then Color3.fromRGB(8,12,18) else Color3.fromRGB(108,115,117)
lighting.OutdoorAmbient = if night then Color3.fromRGB(13,19,27) else Color3.fromRGB(143,150,151)
lighting.EnvironmentDiffuseScale = if night then .035 else .45
lighting.EnvironmentSpecularScale = if night then .04 else .32
local house = map.Buildings["S01-BL06"]
local interior = mode == "interior"
for _,p in house:GetDescendants() do
    if p:IsA("BasePart") and string.find(p.Name,"Roof",1,true) then
        p.LocalTransparencyModifier = if interior then 1 else 0
    end
end
local native = workspace:FindFirstChild("ArtS01NativeCandidate")
if native then
    for _,group in {map.Buildings,map.ResourceNodes} do
        for _,source in group:GetChildren() do
            if source.Name:match("^S01%-") then
                for _,part in source:GetDescendants() do
                    if part:IsA("BasePart") then part.LocalTransparencyModifier=1 end
                end
            end
        end
    end
    for _,group in native:GetChildren() do
        if group.Name:match("^S01%-BL06%.Roof") then
            for _,part in group:GetDescendants() do
                if part:IsA("BasePart") then part.LocalTransparencyModifier = if interior then 1 else 0 end
            end
        end
    end
end
local target = if interior then house.Floor.Position else Vector3.new(-200,2,-200)
local distance = if interior then 54 else 265
local pitch = math.rad(55)
local eye = Vector3.new(1,0,1).Unit*math.cos(pitch) + Vector3.yAxis*math.sin(pitch)
local camera = workspace.CurrentCamera
camera.CameraType = Enum.CameraType.Scriptable
camera.FieldOfView = 70
camera.CFrame = CFrame.lookAt(target + eye*distance,target)
camera.Focus = CFrame.new(target)
return {mode=mode, pitch=55, target={target.X,target.Y,target.Z}, distance=distance,
    clock=lighting.ClockTime, view={camera.ViewportSize.X,camera.ViewportSize.Y}}
