--!strict
-- The application owns character, simulation, damage and collision. This host owns display clones only.
local Host = require("./PresentationHost")
local Select = require("./Selection")
local Native = require("./NativeVisual")
local Appearance = require("./Appearance")
local Layout = require("./Layout")

local function new(scope: any, templates: Instance?, transport: any, deadline: number)
    local profile, rows, target = scope.profile,scope.rows,scope.target
    local models: {[string]:any}={}
    local closed=false
    local function prepare(id:string): Model?
        if closed then return nil end
        local resources=Host.appearance(profile,rows,target,id)
        if not resources then return nil end
        local state=models[id]
        if state and (state.ready or state.busy or os.clock()<state.retry) then return state.ready end
        local root=templates or game:GetService("ReplicatedStorage"):FindFirstChild("PilotTemplates")
        local template=root and root:FindFirstChild(id)
        if not template or not template:IsA("Model") then return nil end
        state={ready=nil :: Model?,busy=true,gate=Select.new(transport,deadline),retry=0}
        models[id]=state
        state.gate.start(resources,function(loaded:boolean)
            state.busy=false
            state.retry=os.clock()+deadline
            if closed or models[id]~=state or not loaded or template.Parent~=root then return end
            local ok,model=pcall(function()
                return Appearance.prepare(template,Native.fromUris(resources),id)
            end)
            if ok and model then state.ready=model end
        end)
        return state.ready
    end

    -- Only the approved LOD0 is provisioned. Never synthesize a second asset ID.
    local function entity(id:string,level:string?,scale:number): Model?
        if (id~="BOT-01" and id~="FAC-17") or level~="LOD0" then return nil end
        local prototype=prepare(id)
        if not prototype then return nil end
        local model=prototype:Clone()
        model.Name=id
        model:ScaleTo(scale)
        model:SetAttribute("ContentId",id)
        model:SetAttribute("RenderPath","GLB_MESHPART")
        model:SetAttribute("RegisteredPilot",true)
        model:SetAttribute("ProductMeshLOD","LOD0")
        local count=0
        if id=="BOT-01" then
            for _,name in {"Body","Head","Left","Right","ArmL","ArmR"} do
                local bone=model:FindFirstChild(name,true)
                if not bone or not bone:IsA("Bone") then model:Destroy();return nil end
                model:SetAttribute(name.."Bind",bone.CFrame.Position)
                count+=1
            end
        end
        model:SetAttribute("BindCount",count)
        return model
    end

    local function slot(tile:ImageLabel,id:string)
        local uri,rect=Host.slot(profile,rows,target,id)
        if not uri or not rect or not tile.Parent or closed then return end
        local job=Select.new(transport,deadline)
        tile.Destroying:Once(job.clear)
        job.start({meshes={},channels={atlas=uri}},function(ok:boolean)
            if not ok or closed or not tile.Parent or tile:GetAttribute("ContentId")~=id then return end
            tile.ImageRectOffset=Vector2.new(rect[1],rect[2])
            tile.ImageRectSize=Vector2.new(rect[3],rect[4])
            tile.Image=uri
            tile:SetAttribute("TilePixels",rect[3])
            tile:SetAttribute("DisplayMode","RegisteredAtlas")
            local raster=tile:FindFirstChild("FieldRaster")
            if raster then raster:Destroy() end
        end)
    end

    -- Each visible detail has its own lifetime. Keep the local fallback until preloading succeeds.
    local function detail(id:string,attach:any,paint:any): ()->()
        local live=true
        local detach: (()->())?=attach()
        local view=Host.nativeImages(profile,rows,target,{
            showSlot=function() end,
            showDetail=function(selected,uri)
                if closed or not live or selected~=id then return end
                if detach then detach();detach=nil end
                paint(uri)
            end,
        },transport,deadline)
        if view then view.selectItem(id) end
        return function()
            live=false
            if view then view.close() end
            if detach then detach();detach=nil end
        end
    end

    local outfit:Model?=nil
    local bound:Model?=nil
    local follow:(()->boolean)?=nil
    local restore:(()->())?=nil
    local wall:Model?=nil
    local building:Instance?=nil
    local original:{[BasePart]:number}={}
    local function clearBody()
        if restore then restore() end
        if outfit then outfit:Destroy() end
        outfit=nil;bound=nil;follow=nil;restore=nil
    end
    local function clearWall()
        if wall then wall:Destroy();wall=nil end
        for part,alpha in original do if part.Parent then part.Transparency=alpha end end
        table.clear(original)
        building=nil
    end
    local function scene(avatar:Model?,themed:boolean,district:Instance?,container:Instance)
        if closed then return end
        local hum=avatar and avatar:FindFirstChildOfClass("Humanoid")
        if themed or bound~=avatar or not hum or hum.RigType~=Enum.HumanoidRigType.R15 then clearBody() end
        if not bound and not themed and avatar and hum and hum.RigType==Enum.HumanoidRigType.R15 then
            local source=prepare("DEFAULT_R15")
            if source then
                local shell=source:Clone()
                local step,undo=Appearance.character(shell,avatar,Layout.fit)
                if step and undo then
                    shell.Parent=container
                    if step() then
                        follow=step;restore=undo;bound=avatar;outfit=shell
                    else undo();shell:Destroy() end
                else shell:Destroy() end
            end
        end
        local buildings=district and district:FindFirstChild("Buildings")
        local house=buildings and buildings:FindFirstChild("S01-BL04")
        if building~=house then clearWall() end
        if house and not wall then
            local front=prepare("S01-BL04.FrontWall")
            if front then
                local proposed=front:Clone()
                local pivot=Vector3.new(table.unpack(Layout.pivot))
                local lintel=false
                local piers=0
                local parts:{BasePart}={}
                for _,part in house:GetChildren() do
                    if part:IsA("BasePart") and (part.Name=="FrontPier" or part.Name=="Lintel") then
                        table.insert(parts,part)
                        if part.Name=="Lintel" then lintel=true else piers+=1 end
                    end
                end
                if not lintel or piers<2 then proposed:Destroy();return end
                proposed:PivotTo(CFrame.new(pivot))
                proposed.Parent=container
                wall=proposed;building=house
                for _,part in parts do
                    original[part]=part.Transparency
                    part.Transparency=1
                end
            end
        end
    end
    local function step()
        if follow and not follow() then clearBody() end
        if wall then
            local alpha=0
            for part in original do
                if not part.Parent then clearWall();return end
                alpha=math.max(alpha,part.LocalTransparencyModifier)
            end
            for _,p in wall:GetDescendants() do
                if p:IsA("MeshPart") then p.LocalTransparencyModifier=alpha end
            end
        end
    end
    local function close()
        closed=true
        clearBody();clearWall()
        for _,state in models do
            state.gate.clear()
            if state.ready then state.ready:Destroy() end
        end
        table.clear(models)
    end
    return {enabled=true,entity=entity,slot=slot,detail=detail,scene=scene,step=step,close=close,
        replace=Select.replace,canUpgrade=function(id:string,level:string?)
            return level=="LOD0" and (id=="FAC-17" or id=="BOT-01") and prepare(id)~=nil
        end}
end
return {new=new}
