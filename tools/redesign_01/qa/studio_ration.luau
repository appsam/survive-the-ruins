-- Offline Studio only. Observe the real projection and issue ordinary commands through the existing server.
-- No player input injection, grants, fixture entities, teleportation, server writes or gameplay-clock changes.
assert(game:GetService("RunService"):IsStudio() and game.GameId==0 and game.PlaceId==0)
local player=game.Players.LocalPlayer
local root=player.Character.HumanoidRootPart
local humanoid=player.Character.Humanoid
local remotes=game.ReplicatedStorage.CoreRemotes
local world=workspace.WorldView
local map=workspace.RuinsDistrict
assert(not workspace:FindFirstChild("R01Report") and not workspace:FindFirstChild("DayBook"))
local result=Instance.new("StringValue")
result.Name="DayBook"
result.Parent=workspace
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local start=os.clock()
local view,seq=nil,62000
local replies,links={},{}
local route={source="Studio client MoveTo + gameplay commands",fixture=false,grants=0,actions={},steps={},guidance={},dt={},points={}}
local function elapsed()return math.floor((os.clock()-start)*1000)end
local function log(what)
    local p=root.Position
    table.insert(route.steps,{elapsed(),what,math.round(p.X),math.round(p.Z),math.round(humanoid.Health),world:GetAttribute("ActiveSeconds"),view and #view.items or -1})
end
local label=player.PlayerGui:FindFirstChild("FieldGuide",true)
local last=nil
table.insert(links,game:GetService("RunService").PreRender:Connect(function(dt)
    if #route.dt<60000 then table.insert(route.dt,math.round(dt*10000)/10) end
    local v=label and label.Visible and label.Text or ""
    if v~=last then last=v;table.insert(route.guidance,{elapsed(),v,label and label.TextFits or false}) end
end))
table.insert(links,remotes.GameplayView.OnClientEvent:Connect(function(v)view=v end))
table.insert(links,remotes.CommandResult.OnClientEvent:Connect(function(r)
    if r.seq==seq then replies[seq]=r end
end))
local function active()
    return world:GetAttribute("Phase")=="ACTIVE" and humanoid.Health>0 and elapsed()<750000 and (world:GetAttribute("ActiveSeconds") or 0)<724
end
local function send(op,args,id)
    assert(active(),"session ended")
    seq+=1
    local at=elapsed()
    remotes.Command:FireServer({v=1,seq=seq,runId=view.runId,sessionNonce=view.sessionNonce,command=op,payload=args})
    repeat task.wait(.03) until replies[seq] or elapsed()-at>2400 or not active()
    local r=replies[seq]
    local code=r and r.code or "NO_REPLY"
    table.insert(route.actions,{at,op,id,code,elapsed()-at})
    task.wait(.33)
    return code=="OK",r and r.result
end
local function walk(goal)
    local function step(pos,tol)
        local function d()return ((root.Position-pos)*Vector3.new(1,0,1)).Magnitude end
        local t=os.clock()+d()/10+1
        humanoid:MoveTo(pos)
        repeat task.wait(.045) until d()<tol or os.clock()>t or not active()
        return d()<tol
    end
    local path=game.PathfindingService:CreatePath({AgentCanJump=false,AgentRadius=2})
    local ok=pcall(function() path:ComputeAsync(root.Position,goal) end)
    local line=if ok and path.Status==Enum.PathStatus.Success then path:GetWaypoints() else {}
    path:Destroy()
    if #line==0 then log("no path");return false end
    for i=2,#line do if not active() or not step(line[i].Position,1.9) then log("walk stopped");return false end end
    return true
end
local lastSense=""
local since=0
local events={}
route.events=events
route.dt={}
local pgui=player:WaitForChild("PlayerGui")
local hud=pgui:FindFirstChild("SurvivalHUD")
local env=world.Entities
local function record(name,...)
    table.insert(events,{elapsed(),name,...})
end
local lastWarn=0
table.insert(links,game:GetService("RunService").Heartbeat:Connect(function(dt)
    since+=dt
    if since<.1 then return end
    since=0
    local sense=hud and hud:FindFirstChild("RDSense")
    local visible={}
    if sense and sense.Visible then
        for _,v in sense:GetChildren() do if v:IsA("GuiObject") and v.Visible then table.insert(visible,v.Name) end end
    end
    local now=table.concat(visible,",")
    if now~=lastSense then record("cues",now);lastSense=now end
    for _,actor in env:GetChildren() do
        local sound=actor:FindFirstChild("RDApproach")
        if sound and elapsed()-lastWarn>=150 then
            record("sound",sound.IsLoaded,sound.Playing,sound.PlaybackLoudness)
            lastWarn=elapsed()
        end
    end
end))
local function stack(id)
    local sum=0
    for _,item in view.items do if item.contentId==id then sum+=item.quantity end end
    return sum
end
-- The Studio observer has its own VM. Feed the identical owner protocol into a fresh reader.
local clientState=require(player.PlayerScripts.Client.ClientState).new()
table.insert(links,remotes.StateSync.OnClientEvent:Connect(function(msg)
    clientState.receive(msg)
end))
local function ration()
    local snapshot=clientState.read()
    local h=snapshot and snapshot.fullSnapshot and snapshot.fullSnapshot.hunger
    return if type(h)=="number" then h else nil
end
local function eat(limit)
    if not active() then return false end
    local before=ration()
    if not before then record("missing snapshot");return false end
    if before>=limit then return false end
    for _,item in view.items do
        if item.contentId:match("^FOOD") then
            local n=stack(item.contentId)
            record("meal-start",item.contentId,n,before,view.hunger~=nil)
            local ok,res=send("Action.Begin",{intent="USE",itemId=item.id},item.contentId)
            if not ok or not res or not res.actionToken then return false end
            for tick=1,10 do
                if not active() then break end
                task.wait(.14)
                if stack(item.contentId)<n then break end
                if not send("Action.KeepAlive",{actionToken=res.actionToken},"food") then break end
            end
            if active() and stack(item.contentId)==n then send("Action.End",{actionToken=res.actionToken},"food") end
            task.wait(1)
            record("meal-end",item.contentId,stack(item.contentId),ration())
            return stack(item.contentId)==n-1 and (ration() or 0)>before
        end
    end
    return false
end
local equipped=false
local function arm()
    if equipped then return end
    for _,v in view.items do
        if v.contentId:match("^MELEE") or v.contentId=="TOOL-02" then
            if send("Inventory.SetQuickslot",{index=1,itemId=v.id},v.contentId) and send("Inventory.SelectQuickslot",{index=1},v.contentId) then
                log("armed "..v.contentId)
                equipped=true
            end
            return
        end
    end
end
local function take(p,first)
    local id=p:GetAttribute("LootSiteId")
    local offset=(root.Position-p.Position)*Vector3.new(1,0,1)
    if offset.Magnitude>8 and not walk(p.Position+offset.Unit*3+Vector3.yAxis*2.7) then return end
    task.wait(.48)
    if not send("Loot.Open",{lootSiteId=id},id) then return end
    local t=elapsed()
    repeat task.wait(.06) until view.loot and view.loot.siteId==id or elapsed()-t>1000
    if not view.loot or view.loot.siteId~=id then log("site unavailable");return end
    log(id)
    for _,item in table.clone(view.loot.items) do
        local c=item.contentId
        record("offered",id,c,item.quantity)
        if (first and c~="") or c=="MAT-01" or c=="MAT-02" or c=="MAT-03" or c:match("^TOOL%-0[12]$") or c:match("^MELEE") or (c:match("^FOOD") and #view.items<8) then
            if send("Loot.Take",{sourceContainerId=view.loot.id,itemId=item.id,quantity=item.quantity},c) then log(c) end
        end
    end
    arm()
    if not equipped and stack("MAT-01")>=2 and #view.items<view.bagCapacity then
        if send("Craft.Instant",{recipeId="RECIPE-MELEE-01"},"MELEE-01") then log("craft");arm() end
    end
end
-- false for the full patrol. The short check tries one ordinary pickup and meal, without changing hunger.
local MEAL_ONLY=true
local function run()
    remotes.StateSync:FireServer()
    repeat task.wait(.075) until view or elapsed()>4500
    assert(view and active(),"session not active")
    route.before=#view.items
    log("start")
    assert(#view.items==0,"needs an empty account")
    controls:Disable()
    task.wait(1.5)
    if #view.items==0 then
        take(assert(map:FindFirstChild("Outdoor-06",true)),true)
        if MEAL_ONLY then
            local market=map.Buildings["S01-BL04"]
            assert(walk(market:GetAttribute("Entrance")+Vector3.yAxis*3),"entrance")
            for _,p in market.LootSites:GetChildren() do
                if not active() then break end
                take(p,false)
                if eat(100) then route.mealVerified=true;log("restored");break end
            end
            return
        end
        walk(Vector3.new(-102,3,-103))
        walk(Vector3.new(-102,3,-152))
    end
    local warehouse=map.Buildings["S01-BL06"]
    if walk(warehouse:GetAttribute("Entrance")+Vector3.yAxis*3) then
        log("warehouse")
        local sites=warehouse.LootSites:GetChildren()
        table.sort(sites,function(a,b)return a.Name<b.Name end)
        for _,p in sites do
            if not active() then break end
            take(p,false)
        end
        walk(warehouse:GetAttribute("Entrance")+Vector3.yAxis*3)
    end
    if active() then
        local market=map.Buildings["S01-BL04"]
        if walk(market:GetAttribute("Entrance")+Vector3.yAxis*3) then
            log("grocery")
            for _,p in market.LootSites:GetChildren() do
                if not active() then break end
                take(p,false)
                if #view.items>=6 then break end
            end
        end
    end
    if active() then
        walk(Vector3.new(-102,3,-154))
        walk(Vector3.new(-78,3,-54))
        log("lot")
        local wood=stack("MAT-01")
        local fac=if wood>=16 and stack("MAT-03")>=6 then "FAC-01" elseif wood>=12 then "FAC-14" elseif wood>=8 then "FAC-06" else nil
        if fac then send("Build.PlaceDirect",{recipeId="RECIPE-"..fac,gridX=-18,gridZ=-14,rotation=0},fac) end
        log("avoid duel")
    end
    if active() and humanoid.Health>0 then
        walk(Vector3.new(0,3,0))
        log("fork")
        walk(Vector3.new(110,3,-78))
        local garage=map.Buildings["S02-BL05"]
        if walk(garage:GetAttribute("Entrance")+Vector3.yAxis*3) then
            log("garage")
            if walk(Vector3.new(144,3,-122)) and walk(Vector3.new(150,3,-122)) then
                for _,p in garage.LootSites:GetChildren() do
                    if p:GetAttribute("LootSiteId")=="S02-BL05-CONTAINER-03" then take(p,false) end
                end
            end
            walk(garage:GetAttribute("Entrance")+Vector3.yAxis*3)
        end
        log("turn back")
    end
    -- Investigate escaping the first pursuit instead of forcing a duel.
    -- Follow the roads via the two outdoor sites, pause at a fork unless warned.
    local stops={{98,-54},{55,-24},{0,-27},{-59,-22},{-77,-48},{-102,-79},{-78,-52},{-29,-25},{0,-5},{55,-24}}
    local i=0
    local ate=0
    while active() do
        i=i%#stops+1
        local goal=stops[i]
        local reached=walk(Vector3.new(goal[1],3,goal[2]))
        log(if reached then "road "..i else "no route "..i)
        if i==5 and active() and not route.west then
            route.west=true
            local extra=map:FindFirstChild("Outdoor-07",true)
            if extra and (extra.Position-root.Position).Magnitude<160 then take(extra,false) end
        end
        local untilTime=elapsed()+(if reached then 14000 else 700)
        while active() and elapsed()<untilTime do
            if lastSense:find("Threat") then record("evade",i);break end
            if elapsed()>ate+18000 and (ration() or 100)<45 then
                ate=elapsed()
                eat(45)
            end
            task.wait(.18)
        end
        task.wait(.1)
    end
    route.after=#view.items
    route.inventory={}
    for _,item in view.items do table.insert(route.inventory,{item.contentId,item.quantity}) end
end
task.spawn(function()
    local ok,why=pcall(run)
    for _,c in links do c:Disconnect() end
    controls:Enable()
    log("end")
    route.executed=ok
    route.reason=tostring(why)
    route.phase=world:GetAttribute("Phase")
    result.Value=game.HttpService:JSONEncode(route)
end)
return "observing"
