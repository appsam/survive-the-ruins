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
            -- S01 has an inset visual envelope. At spawn its first supply route
            -- is closer than the off-route districts selected by the camera.
            local startBias=if key=="S01" and d<80 and math.abs(p.X)<40 and math.abs(p.Z)<40 then 36 else 0
            table.insert(list,{key=key,d=d,score=d-(if old then 8 else 0)-startBias})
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
-- Pilot02 owns three near sections plus their far equivalents. S02's light
-- strip is a separate placement, and A01/B01 reuse a mesh at different sites.
local pilot = {
    ["S01/Optimized/047"]=true, ["S01/Optimized/094"]=true,
    ["S01/Distant/045"]=true, ["S01/Distant/090"]=true,
    ["S02/Optimized/057"]=true, ["S02/Distant/055"]=true,
}
local function selection(plan:any,key:string,mode:string)
    local chosen:any={}
    local complete:any={}
    local rows=plan.blocks[key][mode]
    for _,r in rows do
        local house=string.match(r.owner,"^%u%d%d%-BL%d%d")
        local gate=house or (if r.layer=="static" and not string.match(r.owner,"^%u%d%d%-%u+%-%d+$") then "terrain" else r.owner)
        local host=pilot[r.key]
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

-- Demote before promoting so a crossing cannot strand two near tiles.
local function nextTile(list:any,resident:any,retries:any,now:number):any
    local fallback=nil
    local blocked=false
    for _,g in list do
        local old=resident[g.key]
        if old and old.mode==g.mode then continue end
        if old and old.mode=="Optimized" then
            if (retries[g.key] or 0)<=now then return g end
            blocked=true
        elseif (retries[g.key] or 0)<=now then
            fallback=fallback or g
        end
    end
    if blocked and fallback and fallback.mode=="Optimized" then return nil end
    return fallback
end

local function bindVisibility(s:any,part:any,house:any,layer:string)
    local controls={}
    local nearest:any=nil
    local distance=math.huge
    for _,p in house:GetChildren() do
        if not p:IsA("BasePart") then continue end
        if (layer=="roof" and p.Name:find("Roof")) or (layer=="FrontWall" and (p.Name=="FrontPier" or p.Name=="Lintel"))
            or (layer=="RearWall" and p.Name=="RearWall") then
            table.insert(controls,p)
            if layer=="roof" then break end -- Camera always hides all roof sheets together.
        elseif (layer=="EastWall" or layer=="WestWall") and p.Name=="SideWall" then
            local d=(p.Position-part.Position).Magnitude
            if d<distance then distance=d;nearest=p end
        end
    end
    if nearest then table.insert(controls,nearest) end
    assert(#controls>0,"missing visibility source")
    local function sync()
        if s.dead then return end
        local alpha=0
        for _,p in controls do alpha=math.max(alpha,p.LocalTransparencyModifier) end
        part.LocalTransparencyModifier=alpha
    end
    for _,p in controls do
        s.links[#s.links+1]=p:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(sync)
    end
    sync()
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
    local models:any={}
    local inFlight=0
    local limit=if mobile then 4 else 8
    local templates=script:FindFirstChild("NativePBR")
    local pending:any=nil
    local bridge:any=nil
    local base:any=nil
    local function state(key:string,mode:string)
        local s:any={key=key,mode=mode,gen=generation,model=Instance.new("Model"),links={},saved={},refs={},colors={},hosts={},workers={},pbr=0,color=0,solid=0,n=0}
        s.model.Name="ReleaseWorld_"..key
        return s
    end
    local function report(key:string,msg:string?)
        if source.Parent then (source :: any):SetAttribute("Error_"..key,msg) end
    end
    local function measure()
        if not source.Parent then return end
        local visible=(if bridge then bridge.n else 0)+(if base then base.n else 0)
        local pbr=if bridge then bridge.pbr else 0
        local color=if bridge then bridge.color else 0
        local solid=if bridge then bridge.solid else 0
        local hosts=if bridge then count(bridge.hosts) else 0
        for _,s in resident do
            visible+=s.n
            pbr+=s.pbr
            color+=s.color
            solid+=s.solid
            hosts+=count(s.hosts)
        end
        local prep=if pending then pending.n else 0
        local measurements:{[string]:number}={Shown=visible,Preparing=prep,PBR=pbr,ColorMapOnly=color,SolidColor=solid,ImageHosts=hosts,NativeTemplates=count(models),Images=0,Surfaces=pbr,NativePBR=pbr,Masked=count(masks),Blocks=count(resident)}
        for attr,val in measurements do
            if source:GetAttribute(attr)~=val then source:SetAttribute(attr,val) end
            if val>(source:GetAttribute("Peak"..attr) or -1) then source:SetAttribute("Peak"..attr,val) end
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
    local function release(s:any,mark:number)
        for i=#s.refs,mark+1,-1 do
            local t=s.refs[i]
            local ref=t[1][t[2]]
            ref.n-=1
            if ref.n==0 then ref.obj:Destroy();t[1][t[2]]=nil end
            s.refs[i]=nil
        end
    end
    local function drop(s:any)
        if not s or s.dead then return end
        s.dead=true
        for thread in s.workers do pcall(task.cancel,thread) end
        table.clear(s.workers)
        for host in s.hosts do host:Destroy() end
        table.clear(s.hosts)
        for _,group in s.colors do table.clear(group) end
        table.clear(s.colors)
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
        release(s,0)
        table.clear(s.links)
        table.clear(s.saved)
    end
    local function current(s:any)
        return running and not s.dead and generation==s.gen and map==workspace:FindFirstChild("RuinsDistrict")
    end
    local function retain(s:any,store:any,k:string,make:any):any
        assert(current(s),"cancelled")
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
    -- Display the mesh with its original tint first. Preloading a bare URI can
    -- fail for a usable image. Each host stays detached and belongs to one tile.
    local function loadColor(s:any,h:string)
        local loaded=false
        local failed=false
        local host:any=nil
        local ok=pcall(function()
            host=Instance.new("ImageLabel")
            s.hosts[host]=true
            host.Image=uri(h)
            measure()
            preload:PreloadAsync({host},function(_,status)
                if status==Enum.AssetFetchStatus.Success then loaded=true else failed=true end
            end)
        end)
        if host and s.hosts[host] then
            s.hosts[host]=nil
            host:Destroy()
        end
        if not current(s) then return end
        if ok and loaded and not failed then
            for i,part in s.colors[h] do
                if i%8==0 then task.wait() end
                if not current(s) then return end
                if part.Parent~=s.model then continue end
                local applied=pcall(function()
                    local texture=Content.fromUri(uri(h))
                    part.TextureContent=texture
                    assert(part.TextureContent==texture)
                end)
                if applied then
                    part:SetAttribute("MaterialMode","ColorMapOnly")
                    part:SetAttribute("ColorMapOnly",true)
                    s.solid-=1
                    s.color+=1
                end
            end
        end
        s.colors[h]=nil
        measure()
    end
    local function startColors(s:any)
        local queue:{string}={}
        for h in s.colors do table.insert(queue,h) end
        -- Only two concurrent image loads per mounted tile. No image request
        -- delays the visibility swap, and a departed tile cannot repaint its successor.
        for _=1,math.min(2,#queue) do
            local worker=task.defer(function()
                while current(s) do
                    local h=table.remove(queue)
                    if not h then break end
                    loadColor(s,h)
                end
                s.workers[coroutine.running()]=nil
            end)
            s.workers[worker]=true
        end
    end
    -- URI-backed SurfaceAppearance instances come only from the pinned build.
    -- Keep templates detached from gameplay. Check all channels before cloning
    -- and recheck on the clone before attaching it to this placement.
    local function checkMaps(surface:any,r:any)
        assert(surface:IsA("SurfaceAppearance") and surface.Name==r.mat)
        assert(#surface:GetChildren()==0)
        local channels=plan.materials[r.mat]
        for _,role in {"ColorMap","NormalMap","RoughnessMap","MetalnessMap"} do
            local expected=uri(channels[role])
            local actual=surface[role.."Content"]
            assert(actual==Content.fromUri(expected) or actual.Uri==expected,"material channel mismatch")
        end
    end
    local function applyNative(part:any,r:any):boolean
        if not templates or not templates:IsA("Folder") or templates.Parent~=script then return false end
        local copy:any=nil
        local ok=pcall(function()
            local original:any=assert(templates:FindFirstChild(r.mat))
            checkMaps(original,r)
            copy=assert(original:Clone())
            checkMaps(copy,r)
            if r.tint then copy.Color=Color3.fromRGB(table.unpack(r.tint)) end
            copy.Parent=part
            assert(copy.Parent==part)
        end)
        if not ok and copy then copy:Destroy() end
        return ok
    end
    local function acquire(s:any,r:any)
        assert(ready(plan,r))
        local info=plan.meshes[r.geometry]
        return retain(s,models,r.geometry,function()
            local p=services:CreateMeshPartAsync(Content.fromUri(uri(r.geometry)),{CollisionFidelity=Enum.CollisionFidelity.Box,RenderFidelity=Enum.RenderFidelity.Automatic})
            local configured,why=pcall(function()
                assert(current(s),"cancelled")
                assert(p.MeshId==uri(r.geometry),"unexpected mesh")
                p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false
                p.DoubleSided=true
                p.Size=Vector3.new(table.unpack(info.size))
            end)
            if not configured then p:Destroy();error(why) end
            return p
        end)
    end
    local function native(s:any,r:any,template:any)
        local m=plan.materials[r.mat]
        local part=template:Clone()
        part.Parent=s.model
        part.Name=r.owner
        part:SetAttribute("Layer",r.layer)
        part.CFrame=CFrame.new(table.unpack(r.center))
        if applyNative(part,r) then
            part:SetAttribute("NativeMaterialKey",r.mat)
            s.pbr+=1
            part:SetAttribute("MaterialMode","PBR")
        else
            if r.tint then part.Color=Color3.fromRGB(table.unpack(r.tint)) end
            part:SetAttribute("MaterialMode","SolidColor")
            s.solid+=1
            local h=m.ColorMap
            if not s.colors[h] then s.colors[h]={} end
            table.insert(s.colors[h],part)
        end
        if r.layer=="roof" or r.layer:find("Wall") then
            bindVisibility(s,part,assert(map.Buildings:FindFirstChild(r.owner)),r.layer)
        end
        s.n+=1
    end
    local function goals()
        local owner=game:GetService("Players").LocalPlayer
        local root=owner and owner.Character and owner.Character:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") then return targets(plan.blocks,resident,root.Position,mobile) end
        local cam=workspace.CurrentCamera
        return if cam then targets(plan.blocks,resident,cam.CFrame.Position,mobile) else {}
    end
    local function wanted(s:any)
        if not current(s) then return false end
        if s.key=="Bridge" then return true end
        for _,g in goals() do if g.key==s.key and g.mode==s.mode then return true end end
        return false
    end
    -- Keep one template reference per distinct geometry per tile. Engine calls
    -- can yield. Only the main loop clones/attaches and releases a pending tile.
    local function fetch(s:any,rows:any)
        local tickets:any={}
        local seen:any={}
        local cache:any={}
        for _,r in rows do
            if not seen[r.geometry] then
                seen[r.geometry]=true
                table.insert(tickets,r)
            end
        end
        if #tickets==0 then return cache end
        if #tickets==1 and inFlight<limit then
            local r=tickets[1]
            cache[r.geometry]=acquire(s,r)
            return cache
        end
        local cursor=1
        local pendingCount=0
        local failed:string?=nil
        local lastProgress=os.clock()
        local function load(r:any)
            local ok,item=pcall(acquire,s,r)
            inFlight-=1
            pendingCount-=1
            lastProgress=os.clock()
            if not ok then failed=tostring(item)
            elseif current(s) then cache[r.geometry]=item end
        end
        repeat
            assert(wanted(s),"cancelled")
            assert(os.clock()-lastProgress<12,"template load timeout")
            local issued=0
            while not failed and cursor<=#tickets and inFlight<limit and issued<limit do
                local ticket=tickets[cursor]
                cursor+=1
                pendingCount+=1
                inFlight+=1
                issued+=1
                coroutine.wrap(load)(ticket)
            end
            if failed then error(failed) end
            if cursor>#tickets and pendingCount==0 then break end
            task.wait()
        until false
        return cache
    end
    local function prepare(s:any)
        local rows,full
        if s.key=="Bridge" then rows={plan.bridge};full={}
        else rows,full=selection(plan,s.key,s.mode) end
        s.full=full
        if #rows>0 then
            task.wait()
            assert(wanted(s),"cancelled")
        end
        local cache=fetch(s,rows)
        local start=os.clock()
        local burst=0
        for i,r in rows do
            if burst>=4 or os.clock()-start>=.002 then
                task.wait()
                assert(wanted(s),"cancelled")
                start=os.clock()
                burst=0
            end
            native(s,r,assert(cache[r.geometry]))
            burst+=1
            if i%12==0 then measure() end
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
            startColors(s)
            retries[key]=nil
            report(key,nil)
        else
            drop(s)
            if running and s.gen==generation and map and tostring(msg):find("cancelled")==nil then
                retries[key]=os.clock()+6
                report(key,tostring(msg):sub(1,140))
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
        measure()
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
                    measure()
                end
                if not bridge and ready(plan,plan.bridge) then install("Bridge","Static") end
                if not running or not map then continue end
                local list=goals()
                local keep:any={}
                for _,g in list do keep[g.key]=true end
                local changed=false
                for k,s in resident do
                    if not keep[k] then drop(s);resident[k]=nil;changed=true end
                end
                local nextGoal=nextTile(list,resident,retries,os.clock())
                if nextGoal then install(nextGoal.key,nextGoal.mode)
                elseif changed or source:GetAttribute("Shown")==nil then measure() end
            end
            task.wait(.3)
        end
    end)
    return stop
end
return World
