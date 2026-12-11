--!strict
local Native=require("./NativeVisual")
local Host=require("./PresentationHost")
local Catalog=require("./ApprovedCatalog")
local Gate=require("./DependencyGate")
local Transport=require("./ImageFetch")
export type CharacterBinding={rig: Model, offsets:{[string]:CFrame}}
local function new(profile:string, rows:{[string]:Catalog.Row}, target:Catalog.Target, parent:Instance, timeout:number)
    local gate=Gate.new(Transport.fetch,Transport.after,timeout)
    local current:Model?=nil
    local follow:(()->boolean)?=nil
    local hidden:{[Instance]:number}={}
    local function restoreBody()
        for node,old in hidden do
            if node.Parent and (node:IsA("BasePart") or node:IsA("Decal")) then node.LocalTransparencyModifier=old end
        end
        table.clear(hidden)
    end
    local function clear()
        restoreBody();follow=nil
        if current then current:Destroy();current=nil end
    end
    local function selectVisual(contentId:string,template:Model,cf:CFrame,character:CharacterBinding?,done:(boolean,string?)->())
        gate.cancel()
        local resources=Host.appearance(profile,rows,target,contentId)
        if not resources then done(false,"UNAPPROVED_RESOURCE");return end
        gate.load(resources,function(ready:boolean)
            if not ready or not parent.Parent then done(false,"DEPENDENCY_UNAVAILABLE");return end
            local stillApproved=Host.appearance(profile,rows,target,contentId)
            if not stillApproved then done(false,"UNAPPROVED_RESOURCE");return end
            for _,field in {"channels","meshes"} do
                for key,uri in resources[field] do
                    if stillApproved[field][key]~=uri then done(false,"MAPPING_CHANGED");return end
                end
            end
            local kind=if contentId=="BOT-01" then "BOT-01" elseif contentId=="DEFAULT_R15" then "R15" else "STATIC"
            local model,errorCode=Native.prepare(template,Native.fromUris(resources),kind)
            if not model then done(false,errorCode);return end
            local bind=nil
            if kind=="R15" then
                if not character or not character.rig.Parent then model:Destroy();done(false,"RIG_UNAVAILABLE");return end
                bind=Native.bindCharacter(model,character.rig,character.offsets)
                if not bind then model:Destroy();done(false,"RIG_MISMATCH");return end
            end
            model:PivotTo(cf);model.Parent=parent
            if bind and not bind() then model:Destroy();done(false,"RIG_CHANGED");return end
            clear();current=model;follow=bind
            if character and bind then
                for _,node in character.rig:GetDescendants() do
                    if not node:IsDescendantOf(model) and (node:IsA("BasePart") or node:IsA("Decal")) then
                        hidden[node]=node.LocalTransparencyModifier;node.LocalTransparencyModifier=1
                    end
                end
            end
            done(true,nil)
        end)
    end
    return {selectVisual=selectVisual,step=function()
        if follow and not follow() then clear() end
    end,robotPose=function(pose:CFrame)
        return if current then Native.robotArm(current,pose) else false
    end,close=function() gate.cancel();clear() end}
end
return {new=new}
