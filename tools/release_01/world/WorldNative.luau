--!strict
-- Standalone client visual overlay. The packet contains IDs only after receipt reconciliation.
local World = {}
local function targets(blocks:any, resident:any, p:any, mobile:boolean)
    local list:any = {}
    for key,zone in blocks do
        local x,z=zone.bounds[1],zone.bounds[3]
        local dx=p.X-math.clamp(p.X,x[1],x[2])
        local dz=p.Z-math.clamp(p.Z,z[1],z[2])
        local d=math.sqrt(dx*dx+dz*dz)
        local old=resident[key]
        if d < (if old then 220 else 180) then
            table.insert(list,{key=key,d=d,score=d-(if old then 8 else 0)})
        end
    end
    table.sort(list,function(a:any,b:any) return a.score<b.score or (a.score==b.score and a.key<b.key) end)
    while #list>2 do table.remove(list) end
    for i,g in list do
        local old=resident[g.key]
        local close=g.d < (if old and old.mode=="Optimized" then 100 else 80)
        g.mode=if i==1 and close and not mobile then "Optimized" else "Distant"
    end
    return list
end

local function ready(plan:any,row:any):boolean
    if not plan.assets[row.geometry] then return false end
    local m=plan.materials[row.mat]
    for _,role in {"ColorMap","NormalMap","RoughnessMap","MetalnessMap"} do
        if not plan.assets[m[role]] then return false end
    end
    return true
end

-- A04 retains ownership of its three installed front segments. The rest of a
-- building changes as a unit, including all of its loot, or keeps its current shell.
local function selection(plan:any,key:string,mode:string)
    local chosen:any={}
    local complete:any={}
    local rows=plan.blocks[key][mode]
    for _,r in rows do
        local house=string.match(r.owner,"^%u%d%d%-BL%d%d")
        local gate=house or (if r.layer=="static" and not string.match(r.owner,"^%u%d%d%-%u+%-%d+$") then "terrain" else r.owner)
        local host=r.layer=="FrontWall" and (house=="S01-BL04" or house=="S02-BL05")
        if not host then
            complete[gate]=complete[gate]~=false and ready(plan,r)
            table.insert(chosen,{gate=gate,row=r})
        end
    end
    local result={}
    for _,entry in chosen do
        if complete[entry.gate] then table.insert(result,entry.row) end
    end
    return result,complete
end

local function readPlan(source:Instance):any
    local text={}
    if source:IsA("StringValue") then
        text[1]=source.Value
    else
        for _,v in source:GetChildren() do
            if v:IsA("StringValue") then text[assert(tonumber(v.Name))]=v.Value end
        end
    end
    local p=game:GetService("HttpService"):JSONDecode(table.concat(text))
    assert(p.schema==1 and p.source=="4ff7daf690e630f4b9d98848e1a26d442bc35c7fca357e4083a73d07f1edbc67")
    for _,id in p.assets do assert(type(id)=="string" and string.match(id,"^[1-9]%d+$")) end
    return p
end

local function count(list:any)
    local n=0
    for _ in list do n+=1 end
    return n
end

function World.start(source:Instance)
    assert(game:GetService("RunService"):IsClient(),"client-only")
    local plan=readPlan(source)
    local services=game:GetService("AssetService")
    local preload=game:GetService("ContentProvider")
    local mobile=game:GetService("UserInputService").TouchEnabled
    local running=true
    local generation=0
    local map:any=nil
    local resident:any={}
    local retries:any={}
    local masks:any={}
    local textures:any={}
    local models:any={}
    local surfaces:any={}
    local pending:any=nil
    local bridge:any=nil
    local base:any=nil
    local function state(key:string,mode:string)
        local s:any={key=key,mode=mode,gen=generation,model=Instance.new("Model"),links={},saved={},refs={},n=0}
        s.model.Name="ReleaseWorld_"..key
        return s
    end
    local function measure()
        if not source.Parent then return end
        local visible=(if bridge then bridge.n else 0)+(if base then base.n else 0)
        for _,s in resident do visible+=s.n end
        local prep=if pending then pending.n else 0
        local measurements:{[string]:number}={Shown=visible,Preparing=prep,NativeTemplates=count(models),Images=count(textures),Masked=count(masks),Blocks=count(resident)}
        for attr,val in measurements do
            source:SetAttribute(attr,val)
            source:SetAttribute("Peak"..attr,math.max(source:GetAttribute("Peak"..attr) or 0,val))
        end
    end
    local function change(s:any,p:any,property:string,v:any)
        local entry=masks[p]
        if not entry then entry={};masks[p]=entry end
        local field=entry[property]
        if not field then field={was=p[property],applied=v,n=0};entry[property]=field end
        field.n+=1
        table.insert(s.saved,{p,property})
        p[property]=v
    end
    local function drop(s:any)
        if not s or s.dead then return end
        s.dead=true
        for _,c in s.links do c:Disconnect() end
        for _,pair in s.saved do
            local p,prop=pair[1],pair[2]
            local entry=masks[p]
            local field=entry[prop]
            field.n-=1
            if field.n==0 then
                if p.Parent and p[prop]==field.applied then p[prop]=field.was end
                entry[prop]=nil
                if not next(entry) then masks[p]=nil end
            end
        end
        s.model:Destroy()
        for i=#s.refs,1,-1 do
            local t=s.refs[i]
            local ref=t[1][t[2]]
            ref.n-=1
            if ref.n==0 then ref.obj:Destroy();t[1][t[2]]=nil end
        end
    end
    local function current(s:any)
        return running and not s.dead and generation==s.gen and map==workspace:FindFirstChild("RuinsDistrict")
    end
    local function retain(s:any,store:any,k:string,make:any):any
        local ref=store[k]
        if not ref then
            local obj=make()
            if not current(s) then obj:Destroy();error("obsolete generation") end
            ref={obj=obj,n=0}
            store[k]=ref
        end
        ref.n+=1
        table.insert(s.refs,{store,k})
        return ref.obj
    end
    local function uri(h:string)
        return "rbxassetid://"..assert(plan.assets[h])
    end
    local function native(s:any,r:any)
        assert(ready(plan,r))
        local info=plan.meshes[r.geometry]
        local template=retain(s,models,r.geometry,function()
            local p=services:CreateMeshPartAsync(Content.fromUri(uri(r.geometry)),{CollisionFidelity=Enum.CollisionFidelity.Box,RenderFidelity=Enum.RenderFidelity.Automatic})
            p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false
            p.DoubleSided=true
            p.Size=Vector3.new(table.unpack(info.size))
            return p
        end)
        local m=plan.materials[r.mat]
        local hasColor=false
        local ok,appearance=pcall(function()
            -- Retain images in each generation, including when reusing an existing style.
            local channels:any={}
            for _,role in {"ColorMap","NormalMap","RoughnessMap","MetalnessMap"} do
                local h=m[role]
                local image=retain(s,textures,h,function()
                    return assert(services:CreateEditableImageAsync(Content.fromUri(uri(h))),"image budget")
                end)
                if role=="ColorMap" then hasColor=true end
                channels[role]=Content.fromObject(image)
            end
            return retain(s,surfaces,r.mat,function()
                return services:CreateSurfaceAppearanceAsync(channels)
            end)
        end)
        assert(current(s))
        local part=template:Clone()
        part.Parent=s.model
        part.Name=r.owner
        part:SetAttribute("Layer",r.layer)
        part.CFrame=CFrame.new(table.unpack(r.center))
        if ok then
            local surf=appearance:Clone()
            if r.tint then surf.Color=Color3.fromRGB(table.unpack(r.tint)) end
            surf.Parent=part
        else
            part.TextureContent=Content.fromUri(uri(m.ColorMap))
            if r.tint then part.Color=Color3.fromRGB(table.unpack(r.tint)) end
            part:SetAttribute("ColorMapOnly",true)
            if not hasColor then
                local loaded=false
                preload:PreloadAsync({uri(m.ColorMap)},function(_,status) loaded=status==Enum.AssetFetchStatus.Success end)
                assert(loaded and current(s),"base map unavailable")
            end
        end
        if r.layer=="roof" or r.layer:find("Wall") then
            local house=assert(map.Buildings:FindFirstChild(r.owner))
            local best:any=nil
            local min=math.huge
            for _,p in house:GetChildren() do
                if not p:IsA("BasePart") then continue end
                local layer=r.layer
                if (layer=="roof" and p.Name:find("Roof")) or (layer=="FrontWall" and (p.Name=="FrontPier" or p.Name=="Lintel"))
                    or (layer=="RearWall" and p.Name=="RearWall") or ((layer=="EastWall" or layer=="WestWall") and p.Name=="SideWall") then
                    local d=(p.Position-part.Position).Magnitude
                    if d<min then min=d;best=p end
                end
            end
            assert(best,"missing visibility source")
            local function sync() part.LocalTransparencyModifier=best.LocalTransparencyModifier end
            s.links[#s.links+1]=best:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(sync)
            sync()
        end
        s.n+=1
    end
    local function goals()
        local cam=workspace.CurrentCamera
        return if cam then targets(plan.blocks,resident,cam.CFrame.Position,mobile) else {}
    end
    local function wanted(s:any)
        if not current(s) then return false end
        if s.key=="Bridge" then return true end
        for _,g in goals() do if g.key==s.key and g.mode==s.mode then return true end end
        return false
    end
    local function prepare(s:any)
        local rows,full
        if s.key=="Bridge" then rows={plan.bridge};full={}
        else rows,full=selection(plan,s.key,s.mode) end
        s.full=full
        for i,r in rows do
            if i%6==1 then task.wait();assert(wanted(s),"cancelled") end
            native(s,r)
            if i%6==0 then measure() end
        end
        assert(wanted(s),"cancelled")
    end
    -- The lightweight surface pass owns visual properties only. It never moves or
    -- clones the authority, attaches prompts, or changes collision, touch or queries.
    local function accent(s:any,cf:CFrame,dimensions:Vector3,color:Color3,material:Enum.Material,shape:Enum.PartType?)
        local part=Instance.new("Part")
        part.Name="WorldDetail"
        part.Anchored=true;part.CanCollide=false;part.CanTouch=false;part.CanQuery=false
        part.CastShadow=false;part.Material=material;part.Color=color
        if shape then part.Shape=shape end
        part.Size=dimensions;part.CFrame=cf;part.Parent=s.model
        s.n+=1
        return part
    end
    local function baseSurface(s:any)
        for _,p in map.Terrain:GetChildren() do
            if not p:IsA("Part") then continue end
            if p.Name=="Ground" then
                change(s,p,"Material",Enum.Material.Ground)
                change(s,p,"Color",Color3.fromRGB(113,112,83))
            elseif p.Name=="Road" then
                change(s,p,"Material",Enum.Material.Asphalt)
            elseif p.Name=="RetainingWall" then
                change(s,p,"Material",Enum.Material.Rock)
            end
        end
        if not ready(plan,plan.bridge) then
            -- Corresponds to the four Bridge03 zebra fans and faded median paint.
            local sand=Color3.fromRGB(186,173,133)
            for d=0,3 do
                local turn=CFrame.Angles(0,math.pi*d/2,0)
                for i=0,7 do
                    accent(s,turn*CFrame.new(-6.7+i*1.81,.091,10.5),Vector3.new(.91,.03,2.21),sand,Enum.Material.Asphalt)
                end
                for i=0,(if mobile then 3 else 7) do
                    accent(s,turn*CFrame.new(0,.091,18+i*13),Vector3.new(.36,.03,4.52),Color3.fromRGB(205,160,78),Enum.Material.Asphalt)
                end
            end
        end
        s.model.Parent=workspace
    end
    local function dress(s:any)
        local prefix=s.key.."-"
        local zone=plan.blocks[s.key]
        local floors={}
        for _,house in map.Buildings:GetChildren() do
            if house.Name:sub(1,4)~=prefix then continue end
            local floor=house:FindFirstChild("Floor")
            if floor and floor:IsA("BasePart") then table.insert(floors,floor) end
            if s.full[house.Name] then continue end
            for _,p in house:GetDescendants() do
                if not p:IsA("Part") then continue end
                local n=p.Name
                local material=nil
                if n:find("Roof") or n=="Canopy" then material=Enum.Material.CorrodedMetal
                elseif n=="ExposedBrick" or n=="RearWall" then material=Enum.Material.Brick
                elseif n=="FrontPier" or n=="SideWall" then material=Enum.Material.Plaster
                elseif n=="WindowGlaze" then material=Enum.Material.SmoothPlastic
                elseif n=="InteriorShelf" or n=="Top" or n=="BoardedWindow" then material=Enum.Material.WoodPlanks
                elseif n=="Floor" then material=Enum.Material.Cobblestone
                elseif p:GetAttribute("LootSiteId") then material=Enum.Material.Wood end
                if material then change(s,p,"Material",material) end
            end
        end
        for _,node in map.ResourceNodes:GetChildren() do
            if node.Name:sub(1,4)~=prefix or s.full[node.Name] then continue end
            for _,p in node:GetChildren() do
                if not p:IsA("Part") then continue end
                if p.Name=="Trunk" then change(s,p,"Material",Enum.Material.Wood)
                elseif p.Name=="Crown" then
                    change(s,p,"Material",Enum.Material.Grass)
                    if not p.CanCollide and not p.CanQuery and not p.CanTouch then change(s,p,"Shape",Enum.PartType.Ball) end
                elseif p.Name=="Base" or p.Name=="Seam" then
                    change(s,p,"Material",if node.Name:find("SCRAP") then Enum.Material.CorrodedMetal else Enum.Material.Slate)
                    if p.Name=="Seam" and not p.CanCollide and not p.CanTouch and not p.CanQuery and not node.Name:find("SCRAP") then
                        change(s,p,"Shape",Enum.PartType.Ball)
                    end
                end
            end
        end
        for _,p in map.Terrain:GetChildren() do
            if p.Name~="WornLine" or not p:IsA("BasePart") then continue end
            for _,rect in zone.roads do
                if math.abs(p.Position.X-rect[1])>=rect[3]/2 or math.abs(p.Position.Z-rect[2])>=rect[4]/2 then continue end
                local hide=s.full.terrain
                for _,floor in floors do
                    if math.abs(p.Position.X-floor.Position.X)<(floor.Size.X+p.Size.X)/2 and math.abs(p.Position.Z-floor.Position.Z)<(floor.Size.Z+p.Size.Z)/2 then hide=true;break end
                end
                if hide then change(s,p,"Transparency",1) end
                break
            end
        end
    end

    local function mount(s:any)
        if s.key~="Bridge" then
            dress(s)
            for _,folder in {map.Buildings,map.ResourceNodes} do
                for _,model in folder:GetChildren() do
                    if not s.full[model.Name] then continue end
                    local facade=model.Name=="S01-BL04" or model.Name=="S02-BL05"
                    for _,part in model:GetDescendants() do
                        if part:IsA("BasePart") and not (facade and (part.Name=="Lintel" or part.Name=="FrontPier")) then
                            change(s,part,"Transparency",1)
                        end
                    end
                end
            end
        end
        s.model.Parent=workspace
    end
    local function install(key:string,mode:string)
        if (retries[key] or 0)>os.clock() then return end
        local s=state(key,mode)
        pending=s
        local ok,msg=pcall(function()
            prepare(s)
            measure()
            mount(s)
        end)
        pending=nil
        if ok then
            if key=="Bridge" then bridge=s
            else
                local old=resident[key];resident[key]=s;drop(old)
            end
            source:SetAttribute("Error_"..key,nil)
        else
            drop(s)
            if running and s.gen==generation and map and tostring(msg):find("cancelled")==nil then
                retries[key]=os.clock()+6
                source:SetAttribute("Error_"..key,tostring(msg):sub(1,140))
            end
        end
        measure()
    end
    local function clear()
        generation+=1
        drop(pending);drop(bridge);drop(base)
        pending=nil;bridge=nil;base=nil
        for k,s in resident do drop(s);resident[k]=nil end
        table.clear(retries)
    end
    local function invalid(child:Instance)
        if child.Name=="RuinsDistrict" then clear();map=nil end
    end
    local add=workspace.ChildAdded:Connect(invalid)
    local remove=workspace.ChildRemoved:Connect(invalid)
    local function stop()
        if not running then return end
        running=false;add:Disconnect();remove:Disconnect();clear();measure()
    end
    task.spawn(function()
        while running do
            local world=workspace:FindFirstChild("RuinsDistrict")
            if world~=map then clear();map=world end
            if map and map:FindFirstChild("Terrain") and map:FindFirstChild("Buildings") and map:FindFirstChild("ResourceNodes") then
                if not base then
                    base=state("Base","Base")
                    baseSurface(base)
                end
                if not bridge and ready(plan,plan.bridge) then install("Bridge","Static") end
                if not running or not map then continue end
                local list=goals()
                local keep:any={}
                for _,g in list do keep[g.key]=true end
                for k,s in resident do if not keep[k] then drop(s);resident[k]=nil end end
                for _,g in list do
                    if not resident[g.key] or resident[g.key].mode~=g.mode then
                        install(g.key,g.mode)
                        break
                    end
                end
                measure()
            end
            task.wait(.3)
        end
    end)
    return stop
end
return World
