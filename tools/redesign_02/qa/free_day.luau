--!strict
-- Isolated Studio client. Empty start, normal clock. No fixtures or state mutations outside the public commands.
assert(game:GetService("RunService"):IsStudio() and game.PlaceId==0 and game.GameId==0)
local player=game.Players.LocalPlayer
local character=assert(player.Character)
local h=character.Humanoid
local root=character.HumanoidRootPart
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local ws=workspace.WorldView
local map=workspace.RuinsDistrict
local core=game.ReplicatedStorage.CoreRemotes
local reader=require(player.PlayerScripts.Client.ClientState).new()
assert(not player.PlayerGui:FindFirstChild("FreeDayResult"))
local result=Instance.new("StringValue")
result.Name="FreeDayResult"
result.Parent=player.PlayerGui
local function sec()return ws:GetAttribute("ActiveSeconds") or 0 end
local function live()return ws:GetAttribute("Phase")=="ACTIVE" and sec()<726 and h.Health>0 end
local view,reply,seq=nil,nil,60000
local links,events,frames,latencies,series={},{},{},{},{}
local route={fixture=false,source="Studio local Humanoid.MoveTo and real player commands",events=events,latency=latencies,positions=series}
local function hunger()
    local s=reader.read()
    return if s and s.fullSnapshot then s.fullSnapshot.hunger else nil
end
local function log(event,...)
    table.insert(events,{sec(),event,...})
    result:SetAttribute("Event",event)
end
local function nearest()
    local n,d=nil,1000
    for _,body in ws.Entities:GetChildren() do
        if body.Name:match("^ENEMY") and body:IsA("BasePart") and (body:GetAttribute("HP") or 0)>0 then
            local gap=(body.Position-root.Position).Magnitude
            if gap<d then n,d=body,gap end
        end
    end
    return n,d
end
local function qty(k)
    local total=0
    for _,i in view.items do if i.contentId==k then total+=i.quantity end end
    return total
end
local function amount(prefix)
    local n=0
    for _,i in view.items do if i.contentId:match("^"..prefix) then n+=i.quantity end end
    return n
end
local function cmd(op,args,why)
    if op=="Action.Begin" then
        assert(not (args.itemId and args.targetId))
        if args.intent=="HARVEST" then assert(args.targetId and not args.itemId) end
    end
    if not live() then return false end
    local t0=os.clock()
    seq+=1
    reply=nil
    core.Command:FireServer({v=1,seq=seq,runId=view.runId,sessionNonce=view.sessionNonce,command=op,payload=args})
    repeat task.wait(.025) until reply or os.clock()-t0>2.1 or not live()
    local data=reply
    table.insert(latencies,math.round(1000*(os.clock()-t0)))
    if op~="Action.KeepAlive" or not data or not data.ok then log(op,why,data and data.code or "TIMEOUT") end
    return data and data.ok,data and data.result
end
local function food()
    local before=hunger()
    local healing=h.Health<73 and amount("MED")>0
    if not before or ((before>46 or amount("FOOD")==0) and not healing) then return end
    for _,it in view.items do
        if it.contentId:match(if healing then "^MED" else "^FOOD") then
            local prior=qty(it.contentId)
            local old=h.Health
            local ok,res=cmd("Action.Begin",{intent="USE",itemId=it.id},it.contentId)
            if not ok or not res or not res.actionToken then return end
            local gone=false
            for _=1,16 do
                task.wait(.37)
                if not live() or qty(it.contentId)<prior then break end
                if not cmd("Action.KeepAlive",{actionToken=res.actionToken},"use") then gone=true break end
            end
            if live() and not gone and qty(it.contentId)==prior then cmd("Action.End",{actionToken=res.actionToken},"use") end
            local deadline=os.clock()+1.3
            repeat
                task.wait(.08)
            until not live() or os.clock()>=deadline or (qty(it.contentId)<prior and
                (if healing then h.Health>old else (hunger() or 0)>before))
            log("use",it.contentId,prior,qty(it.contentId),before,hunger(),math.round(old),math.round(h.Health))
            return
        end
    end
end
local armed=false
local function arm()
    if armed then return end
    for _,item in view.items do
        if (item.contentId:match("^MELEE") or item.contentId=="TOOL-02") and item.durability~=0 then
            if cmd("Inventory.SetQuickslot",{index=1,itemId=item.id},item.contentId)
                and cmd("Inventory.SelectQuickslot",{index=1},item.contentId) then armed=item.contentId end
            return
        end
    end
end
local function think()
    if not live() then return end
    arm()
    if not armed and qty("MAT-01")>=2 and #view.items<view.bagCapacity then
        if cmd("Craft.Instant",{recipeId="RECIPE-MELEE-01"},"MELEE-01") then task.wait(.32) arm() end
    end
    for _,it in view.items do
        if it.equipSlot then
            local empty=true
            for _,other in view.equipped do if it.equipSlot==other.equipSlot then empty=false end end
            if empty then cmd("Inventory.Equip",{itemId=it.id,equipSlot=it.equipSlot},it.contentId) task.wait(.2) end
        end
    end
    local _,d=nearest()
    if d>26 then food() end
end
local seen={}
local function desirable(it)
    local k=it.contentId
    if qty(k)>0 and (k=="MAT-01" or k=="MAT-02" or k=="MAT-03" or it.usable) then return true end
    if #view.items>=view.bagCapacity then return false end
    if it.equipSlot then
        for _,worn in view.equipped do if worn.equipSlot==it.equipSlot then return false end end
        return true
    end
    return k=="MAT-01" or k=="MAT-02" or k=="MAT-03" or (k:match("^MELEE") and not armed) or
        (k:match("^FOOD") and amount("FOOD")<4) or (k:match("^MED") and amount("MED")<3)
        or (k:match("^TOOL%-0[1257]") and qty(k)==0) or #view.items==0
end
local function loot()
    if not live() then return end
    local untilTime=os.clock()+1.1
    local entry=os.clock()
    -- Allow up to two public snapshots after crossing a loot site's access radius.
    repeat
        task.wait(.055)
    until not live() or (view.ground and #view.ground>0) or os.clock()>=untilTime
    log("loot-snapshot",math.round((os.clock()-entry)*1000),#(view.ground or {}))
    local _,range=nearest()
    if range<9 then return end
    for _,pile in view.ground or {} do
        for _,it in pile.items do
            if seen[it.id] or not live() then continue end
            local want=desirable(it)
            seen[it.id]=true
            log("offer",pile.siteId or pile.kind,it.contentId,it.quantity,want==true)
            if want then
                cmd("Loot.Take",{sourceContainerId=pile.id,itemId=it.id,quantity=it.quantity},it.contentId)
                task.wait(.18)
            end
            local _,d=nearest()
            if d<10 then return end
        end
    end
    think()
end
local function go(x,z)
    if not live() then return false end
    local goal=Vector3.new(x,3,z)
    local path=game.PathfindingService:CreatePath({AgentCanJump=false,AgentRadius=1.6,WaypointSpacing=10})
    local ok=pcall(function()path:ComputeAsync(root.Position,goal)end)
    local nodes=if ok and path.Status==Enum.PathStatus.Success then path:GetWaypoints() else {}
    path:Destroy()
    if #nodes==0 then log("path-failed",x,z) return false end
    for i=2,#nodes do
        if not live() then return false end
        local p=nodes[i].Position
        local function gap()return ((p-root.Position)*Vector3.new(1,0,1)).Magnitude end
        local stop=os.clock()+gap()/9+.66
        h:MoveTo(p)
        repeat task.wait(.04) until gap()<1.68 or os.clock()>stop or not live()
        if gap()>=2.2 then log("blocked",x,z,math.round(root.Position.X),math.round(root.Position.Z)) return false end
    end
    return true
end
local function play()
    table.insert(links,core.GameplayView.OnClientEvent:Connect(function(v)view=v end))
    table.insert(links,core.CommandResult.OnClientEvent:Connect(function(r)if r.seq==seq then reply=r end end))
    table.insert(links,core.StateSync.OnClientEvent:Connect(function(v)reader.receive(v)end))
    core.StateSync:FireServer()
    local deadline=os.clock()+5
    repeat task.wait(.12) until (view and hunger()) or os.clock()>deadline
    assert(view and live() and #view.items==0 and sec()<90,"need a fresh world")
    log("start",h.Health,hunger(),#view.items)
    controls:Disable()
    local tickAt=0
    local priorHP=100
    table.insert(links,game:GetService("RunService").PreRender:Connect(function(dt)
        table.insert(frames,math.round(dt*10000)/10)
        if os.clock()<tickAt then return end
        tickAt=os.clock()+.5
        local foe,d=nearest()
        if h.Health<priorHP then log("damage",math.round(h.Health),foe and foe.Name,math.round(d)) end
        priorHP=h.Health
        local p=root.Position
        table.insert(series,{sec(),math.round(p.X),math.round(p.Z),math.round(h.Health),hunger() or -1,#view.items,math.round(d)})
        if #series%6==1 then result:SetAttribute("Sample",game.HttpService:JSONEncode(series[#series])) end
    end))
    local stops={
        {-90,-37,true},{-102,-83},{-102,-150},{-144,-149},{-144,-133,true},{-155,-132,true},
        {-133,-119,true},{-144,-146},{-144,-179},{-144,-193,true},{-150,-200,true},{-136,-201,true},
        {-144,-183},{-164,-165},{-213,-167},{-256,-149},{-256,-134,true},{-269,-125,true},{-241,-120,true},
        {-256,-148},{-209,-155},{-181,-87},{-181,-67},{-178,-24},{-111,-22},{-75,-48}
    }
    for _,p in stops do
        if not live() then break end
        if go(p[1],p[2]) and p[3] then loot() end
        if h.Health<46 then break end
    end
    if live() then
        log("site",qty("MAT-01"),qty("MAT-03"),amount("FOOD"),armed)
        if (root.Position-Vector3.new(-75,3,-48)).Magnitude<15 then
            for _,b in {{"FAC-14",12,-17,-14},{"FAC-06",8,-19,-15}} do
                if qty("MAT-01")>=b[2] then cmd("Build.PlaceDirect",{recipeId="RECIPE-"..b[1],gridX=b[3],gridZ=b[4],rotation=0},b[1]) task.wait(.32) end
            end
        end
    end
    local roads={{-52,-23},{-11,-11},{88,-36,true},{109,-82},{144,-101},{144,-118,true},{150,-123,true},{144,-103},
        {105,-25},{65,1},{10,22},{-20,37},{-89,13},{-61,-19}}
    local tour=0
    local safety=os.clock()+750
    while live() and os.clock()<safety do
        tour+=1
        local nights=sec()>=528
        local track=if nights then {{-81,-18},{-101,-90},{-104,-167},{-36,-181},{64,-166},{105,-91},{105,-15},{112,61},{85,92},{7,98},{-94,92},{-105,35}} else roads
        local p=track[(tour-1)%#track+1]
        if go(p[1],p[2]) and p[3] and live() then loot() end
        local _,gap=nearest()
        local endAt=os.clock()+(if nights then .12 else 9)
        if gap>30 and not nights then think() end
        while live() and os.clock()<endAt and gap>29 and sec()<528 do
            task.wait(.3)
            _,gap=nearest()
        end
        task.wait(.04)
    end
end
task.spawn(function()
    local success,why=pcall(play)
    for _,link in links do link:Disconnect() end
    controls:Enable()
    route.phase=ws:GetAttribute("Phase")
    route.ok=success
    route.reason=tostring(why)
    route.ended=sec()
    route.bag={}
    for _,it in view and view.items or {} do table.insert(route.bag,{it.contentId,it.quantity}) end
    table.sort(frames)
    route.frames={#frames,frames[math.ceil(#frames*.5)],frames[math.ceil(#frames*.95)],frames[#frames]}
    result.Value=game.HttpService:JSONEncode(route)
    result:SetAttribute("Done",true)
end)
return "observing"
