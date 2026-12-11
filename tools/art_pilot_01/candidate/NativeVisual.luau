--!strict
-- A prepared visual contains only presentation objects. Authority and colliders remain on the host.
export type Contents = {meshes: {[string]: Content}, channels: {[string]: Content}}
local robotBones = {"Body", "Head", "Left", "Right", "ArmL", "ArmR"}
local r15 = {"Head","UpperTorso","LowerTorso","RightUpperArm","RightLowerArm","RightHand","LeftUpperArm","LeftLowerArm","LeftHand","RightUpperLeg","RightLowerLeg","RightFoot","LeftUpperLeg","LeftLowerLeg","LeftFoot"}
local function channels(surface: SurfaceAppearance): {[string]: Content}
    return {ColorMap=surface.ColorMapContent,NormalMap=surface.NormalMapContent,
        RoughnessMap=surface.RoughnessMapContent,MetalnessMap=surface.MetalnessMapContent,EmissiveMask=surface.EmissiveMaskContent}
end
local function fromUris(approved: {meshes:{[string]:string},channels:{[string]:string}}): Contents
    local contents: Contents={meshes={},channels={}}
    for name,uri in approved.meshes do contents.meshes[name]=Content.fromUri(uri) end
    for name,uri in approved.channels do contents.channels[name]=Content.fromUri(uri) end
    return contents
end
local function prepare(template: Model, expected: Contents, rig: string): (Model?, string?)
    if not next(expected.meshes) or not next(expected.channels) then return nil,"MISSING_APPROVAL" end
    if rig~="STATIC" and rig~="BOT-01" and rig~="R15" then return nil,"UNSUPPORTED_RIG" end
    local seen: {[string]:boolean}={}
    for _,node in template:GetDescendants() do
        if node:IsA("BaseScript") or node:IsA("ModuleScript") or node:IsA("BasePart") and not node:IsA("MeshPart") then
            return nil,"UNEXPECTED_OBJECT"
        elseif node:IsA("MeshPart") then
            local want=expected.meshes[node.Name]
            if not want or want==Content.none or node.MeshContent~=want or seen[node.Name] then return nil,"MESH_MISMATCH" end
            local surface=node:FindFirstChildOfClass("SurfaceAppearance")
            if not surface then return nil,"MISSING_SURFACE" end
            local actual=channels(surface)
            for key,value in expected.channels do
                if value==Content.none or actual[key]~=value then return nil,"MATERIAL_MISMATCH" end
            end
            seen[node.Name]=true
        elseif not (node:IsA("Model") or node:IsA("Folder") or node:IsA("Bone") or node:IsA("Attachment") or node:IsA("SurfaceAppearance")) then
            return nil,"UNEXPECTED_OBJECT"
        end
    end
    for key in expected.meshes do if not seen[key] then return nil,"MISSING_MESH" end end
    if rig=="R15" then
        for _,name in r15 do if not seen[name] then return nil,"MISSING_LIMB" end end
    elseif rig=="BOT-01" then
        local part=template:FindFirstChild("BOT-01",true)
        if not part or not part:IsA("MeshPart") then return nil,"MISSING_ROBOT" end
        local body=part:FindFirstChild("Body",true)
        if not body or not body:IsA("Bone") then return nil,"MISSING_BONE" end
        for _,key in robotBones do
            local bone=part:FindFirstChild(key,true)
            if not bone or not bone:IsA("Bone") or (key~="Body" and not bone:IsDescendantOf(body)) then return nil,"MISSING_BONE" end
        end
    end
    local model=template:Clone()
    for _,p in model:GetDescendants() do
        if p:IsA("MeshPart") then
            p.Anchored=true; p.CanCollide=false; p.CanTouch=false; p.CanQuery=false; p.Massless=true
        end
    end
    return model,nil
end
local function bindCharacter(visual: Model, rig: Model, offsets: {[string]: CFrame}): (() -> boolean)?
    local bindings = {}
    for _,name in r15 do
        local body=rig:FindFirstChild(name)
        local shell=visual:FindFirstChild(name,true)
        local offset=offsets[name]
        if not body or not body:IsA("BasePart") or not shell or not shell:IsA("MeshPart") or not offset then return nil end
        table.insert(bindings,{body=body,shell=shell,offset=offset})
    end
    return function()
        if not rig.Parent or not visual.Parent then return false end
        for _,b in bindings do if b.body.Parent~=rig or not b.shell:IsDescendantOf(visual) then return false end end
        for _,b in bindings do b.shell.CFrame=b.body.CFrame*b.offset end
        return true
    end
end
local function robotArm(visual: Model, pose: CFrame): boolean
    local arm=visual:FindFirstChild("ArmR",true)
    if not arm or not arm:IsA("Bone") then return false end
    arm.Transform=pose
    return true
end
return {prepare=prepare,fromUris=fromUris,bindCharacter=bindCharacter,robotArm=robotArm}
