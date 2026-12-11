--!strict
-- Validate the actual imported template before calling the frozen pilot's mesh and bind checks.
local Native = require("./NativeVisual")
local binding = require("./PilotBindings")
local robot = {Body=true,Head=true,Left=true,Right=true,ArmL=true,ArmR=true}
local function prepare(template: Model, expected: Native.Contents, id: string): (Model?,string?)
    if not template.Archivable or template:FindFirstChildOfClass("Humanoid") then return nil,"TEMPLATE" end
    local count=0
    local bones: {[string]: boolean}={}
    for _,p in template:GetDescendants() do
        if not p.Archivable then return nil,"NOT_CLONEABLE" end
        if p:IsA("MeshPart") then
            if p.TextureContent~=Content.none or p.Transparency>=1 then return nil,"EXTRA_OR_HIDDEN_TEXTURE" end
            local surfaces=0
            for _,child in p:GetChildren() do if child:IsA("SurfaceAppearance") then surfaces+=1 end end
            if surfaces~=1 then return nil,"SURFACE_COUNT" end
        elseif p:IsA("SurfaceAppearance") then
            if not p.Parent or not p.Parent:IsA("MeshPart") then return nil,"SURFACE_PARENT" end
            if not expected.channels.EmissiveMask and p.EmissiveMaskContent~=Content.none then return nil,"EXTRA_CHANNEL" end
        elseif p:IsA("Bone") then
            if id~="BOT-01" or not robot[p.Name] or bones[p.Name] then return nil,"UNEXPECTED_BONE" end
            bones[p.Name]=true
            count+=1
        end
    end
    if id=="BOT-01" and count~=6 then return nil,"BONE_COUNT" end
    local kind=if id=="DEFAULT_R15" then "R15" elseif id=="BOT-01" then id else "STATIC"
    return Native.prepare(template,expected,kind)
end

-- Limit masking to the direct R15 body and face. Tool handles, Accessories, root and attachments are untouched.
local function character(shell: Model, rig: Model, fit: any): ((() -> boolean)?, (() -> ())?)
    local offsets: {[string]: CFrame}={}
    local saved: {[any]: number}={}
    for name in binding.DEFAULT_R15.meshes do
        local body=rig:FindFirstChild(name)
        local part=shell:FindFirstChild(name,true)
        local info=fit[name]
        if not (info and body and body:IsA("BasePart") and part and part:IsA("MeshPart")) then return nil,nil end
        local scale=body.Size/Vector3.new(table.unpack(info.size))
        if name=="Head" then scale=Vector3.one*math.min(scale.y,scale.z) end
        part.Size*=scale
        offsets[name]=CFrame.Angles(0,math.pi,0)*CFrame.new(Vector3.new(table.unpack(info.center))*scale)
        saved[body]=body.LocalTransparencyModifier
        for _,c in body:GetChildren() do
            if c:IsA("Decal") then saved[c]=c.LocalTransparencyModifier end
        end
    end
    local step=Native.bindCharacter(shell,rig,offsets)
    if not step then return nil,nil end
    local function restore()
        for node,old in saved do if node.Parent then node.LocalTransparencyModifier=old end end
        table.clear(saved)
    end
    local function follow(): boolean
        if not step() then restore();return false end
        for node in saved do if node.Parent then node.LocalTransparencyModifier=1 end end
        return true
    end
    return follow,restore
end
return {prepare=prepare,character=character}
