-- Edit command in an unpublished disposable Place, after importing S01_game.glb with Upload off.
assert(game:GetService("RunService"):IsStudio() and not game:GetService("RunService"):IsRunning())
assert(game.PlaceId == 0 and game.GameId == 0)
local scene = assert(workspace:FindFirstChild("Scene"), "Imported Scene is missing")
local function bounds(node)
    if node:IsA("Model") then return node:GetBoundingBox() end
    return node.CFrame,node.Size
end
local function apron(n)
    local name = string.format("Apron S01-BL%02d", n)
    for _,child in scene:GetChildren() do
        if child.Name==name or child.Name==name.."_Node" then return child end
    end
    error("Missing mesh anchor "..name)
end
local first,last=apron(1),apron(6)
local a=bounds(first).Position
local b=bounds(last).Position
local expected1,expected6=Vector3.new(table.unpack(expectedAprons[1])),Vector3.new(table.unpack(expectedAprons[6]))
-- Inputs for this placement come from glb_anchors.py; use measured original center separation.
local delta=expected6-expected1
local observed=b-a
local yaw=math.atan2(observed.Z,observed.X)-math.atan2(delta.Z,delta.X)
scene:PivotTo(CFrame.Angles(0,yaw,0)*scene:GetPivot())
local scale=delta.Magnitude/observed.Magnitude
if math.abs(scale-1)>.00001 then scene:ScaleTo(scene:GetScale()*scale) end
scene:PivotTo(scene:GetPivot()+expected1-bounds(first).Position)
local errors={}
local maxError=0
for i,expected in expectedAprons do
    local err=(bounds(apron(i)).Position-Vector3.new(table.unpack(expected))).Magnitude
    errors[i]=err
    maxError=math.max(maxError,err)
end
assert(maxError < .1,"Check all six aprons before moving visuals into Play")
local meshes,surfaces,schemes=0,0,{}
for _,p in scene:GetDescendants() do
    if p:IsA("BasePart") then
        p.CanCollide,p.CanTouch,p.CanQuery,p.Anchored=false,false,false,true
    end
    if p:IsA("MeshPart") then
        meshes+=1
        local scheme=p.MeshId:match("^([^:]+):") or "embedded"
        schemes[scheme]=(schemes[scheme] or 0)+1
    elseif p:IsA("SurfaceAppearance") then surfaces+=1 end
end
assert(meshes>0)
scene.Name="ArtS01NativeCandidate"
return {meshes=meshes,surfaces=surfaces,schemes=schemes,yawCorrectionDegrees=math.deg(yaw),scaleCorrection=scale,anchorErrorStuds=errors}
