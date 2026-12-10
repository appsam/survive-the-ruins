-- LocalScript in a disposable Play copy. Toggle ArtAShowCandidate on this client for paired captures.
local Run = game:GetService("RunService")
assert(Run:IsStudio() and game.PlaceId == 0 and game.GameId == 0)
local sample = workspace:WaitForChild("ArtS01NativeCandidate")
local map = workspace:WaitForChild("RuinsDistrict")
local source = map:WaitForChild("Buildings")
local originals, meshes, roofs = {}, {}, {}
for _,group in {source,map:WaitForChild("ResourceNodes")} do
    for _,model in group:GetChildren() do
        if not model.Name:match("^S01%-") then continue end
        for _,part in model:GetDescendants() do
            if part:IsA("BasePart") then originals[part] = part.Transparency end
        end
    end
end
for _,p in sample:GetDescendants() do
    if not p:IsA("MeshPart") then continue end
    assert(not p.CanCollide and not p.CanTouch and not p.CanQuery, p.Name)
    table.insert(meshes, p)
    local layer = p
    while layer ~= sample do
        local id = layer.Name:match("^(S01%-BL%d+)%.Roof")
        if id then
            for _,r in source[id]:GetChildren() do
                if r:IsA("BasePart") and r.Name:find("Roof",1,true) then roofs[p]=r; break end
            end
            break
        end
        layer = layer.Parent
    end
end
local function visible()
    return sample:GetAttribute("ArtAShowCandidate") ~= false
end
local function display()
    local enabled = visible()
    for p, transparency in originals do p.Transparency = if enabled then 1 else transparency end
    for _,p in meshes do
        local roof = roofs[p]
        p.LocalTransparencyModifier = if not enabled then 1 elseif roof then roof.LocalTransparencyModifier else 0
    end
end
local bound=0
for part,roof in roofs do
    bound+=1
    roof:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function()
        if visible() then part.LocalTransparencyModifier=roof.LocalTransparencyModifier end
    end)
end
sample:GetAttributeChangedSignal("ArtAShowCandidate"):Connect(display)
display()
sample:SetAttribute("VisualMeshCount",#meshes)
sample:SetAttribute("RoofPartsBound",bound)
