--!strict
-- Decorative only. The authoritative item, generation, distance and line of sight live on the server.
local Floor={}
local light=Color3.fromRGB(253,201,103)
local fresh=Color3.fromRGB(130,231,183)
local function piece(root:any,name:string,cf:CFrame,size:Vector3,color:Color3,mat:Enum.Material):BasePart
    local p=Instance.new("Part")
    p.Name=name
    p.Size=size
    p.CFrame=cf
    p.Anchored=true
    p.CanCollide=false
    p.CanQuery=false
    p.CanTouch=false
    p.CastShadow=false
    p.Color=color
    p.Material=mat
    p.Parent=root
    return p
end
local function floor(at:Vector3)
    local params=RaycastParams.new()
    params.RespectCanCollide=true
    local player=game.Players.LocalPlayer
    if player.Character then params.FilterDescendantsInstances={player.Character} end
    local ray=workspace:Raycast(Vector3.new(at.X,3.55,at.Z),-Vector3.yAxis*5,params)
    return Vector3.new(at.X,if ray then math.max(ray.Position.Y,.16)+.055 else .25,at.Z)
end
local function base(parent:Instance,p:Vector3,id:string,index:number)
    local m=Instance.new("Model")
    m.Name="Loose_"..id
    m.Parent=parent
    local cf=CFrame.new(floor(p))*CFrame.Angles(0,math.rad((index*137)%63-32),0)
    local tint=if string.match(id,"^FOOD") or string.match(id,"^MED") then fresh else light
    -- Small brackets define the footprint, independently of the pickup's silhouette.
    for _,dir in {-1,1} do
        piece(m,"Edge",cf*CFrame.new(.755*dir,.018,.54*dir),Vector3.new(.26,.026,.055),tint,Enum.Material.Neon)
        piece(m,"Edge",cf*CFrame.new(.865*dir,.018,.44*dir),Vector3.new(.045,.026,.24),tint,Enum.Material.Neon)
    end
    local tag=piece(m,"Glint",cf*CFrame.new(0,.33,0)*CFrame.Angles(0,0,.785),Vector3.new(.27,.27,.22),tint,Enum.Material.Neon)
    return m,cf,tag
end
local function mount(record:any,visual:Model)
    local pivot,bounds=visual:GetBoundingBox()
    local maxSize=math.max(bounds.X,bounds.Y,bounds.Z)
    if maxSize<=.001 or not record.model.Parent then visual:Destroy() return end
    local target=if bounds.Y>math.max(bounds.X,bounds.Z)*1.85 then 1.87 else 1.61
    visual:ScaleTo(visual:GetScale()*math.clamp(target/maxSize,.026,7))
    for _,node in visual:GetDescendants() do
        if node:IsA("BasePart") then
            node.Anchored=true
            node.CanCollide=false
            node.CanTouch=false
            node.CanQuery=false
            node.CastShadow=false
        end
    end
    pivot,bounds=visual:GetBoundingBox()
    local spin=if bounds.Y>math.max(bounds.X,bounds.Z)*1.85 then CFrame.Angles(0,0,math.pi/2) else CFrame.identity
    local height=if spin~=CFrame.identity then bounds.X else bounds.Y
    visual:PivotTo(record.cf*CFrame.new(0,height*.5+.02,0)*spin*pivot:ToObjectSpace(visual:GetPivot()))
    visual.Parent=record.model
    record.tag:Destroy()
    record.model:SetAttribute("VisibleModel",true)
end

function Floor.new(art:Instance?)
    local folder=Instance.new("Folder")
    folder.Name="RD02_Ground"
    folder.Parent=workspace
    local active:{[string]:any}={}
    local seen:{[string]:boolean}={}
    local busy=false
    local function load()
        if busy or not art then return end
        local bridge=art:FindFirstChild("AcquireVisual")
        if not bridge or not bridge:IsA("BindableFunction") then return end
        for _,item in active do
            if item.asked then continue end
            item.asked=true
            busy=true
            task.spawn(function()
                local ok,result=pcall(function()return bridge:Invoke(item.id,1,"LOD1") end)
                if ok and typeof(result)=="Instance" and result:IsA("Model") then
                    local good=pcall(mount,item,result)
                    if not good then result:Destroy() end
                end
                busy=false
            end)
            break
        end
    end
    local function update(view:any)
        table.clear(seen)
        local rendered=0
        local sets={}
        for _,group in (view and view.ground or {}) do table.insert(sets,group) end
        for _,p in (view and view.scattered or {}) do
            local rows={}
            for _,code in p.ids do table.insert(rows,{contentId=code}) end
            table.insert(sets,{siteId=p.siteId,at=p.at,items=rows})
        end
        for _,group in sets do
            for i,it in group.items do
                if rendered>=10 then break end
                local id=it.contentId
                if not id then continue end
                local key=(group.siteId or group.id).."/"..id.."/"..i.."/"..#group.items
                rendered+=1
                seen[key]=true
                if active[key] then continue end
                local n=math.min(3,#group.items)
                local p=group.at
                local x=(i-1)%n-(n-1)*.5
                local z=math.floor((i-1)/n)-math.floor((#group.items-1)/n)*.5
                local origin=Vector3.new(p[1],p[2],p[3])
                local offset=Vector3.new(x*1.48,0,z*1.18)
                local ray=RaycastParams.new()
                ray.RespectCanCollide=true
                if game.Players.LocalPlayer.Character then ray.FilterDescendantsInstances={game.Players.LocalPlayer.Character} end
                if offset.Magnitude>.03 and workspace:Raycast(origin,offset*1.24,ray) then offset*=.25 end
                local m,cf,tag=base(folder,origin+offset,id,i)
                active[key]={model=m,cf=cf,tag=tag,id=id}
            end
        end
        for k,v in active do
            if not seen[k] then v.model:Destroy() active[k]=nil end
        end
        load()
    end
    return {update=update,destroy=function()folder:Destroy()table.clear(active)end}
end
return table.freeze(Floor)
