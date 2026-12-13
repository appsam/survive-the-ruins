-- Offline Studio only. Observe the real projection and issue ordinary commands through the existing server.
-- No player input injection, grants, fixture entities, teleportation, server writes or gameplay-clock changes.
assert(game:GetService("RunService"):IsStudio() and game.GameId==0 and game.PlaceId==0)
local player=game.Players.LocalPlayer
local root=player.Character.HumanoidRootPart
local humanoid=player.Character.Humanoid
local remotes=game.ReplicatedStorage.CoreRemotes
local world=workspace.WorldView
local map=workspace.RuinsDistrict
assert(not workspace:FindFirstChild("R01Report") and not workspace:FindFirstChild("RouteLog"))
local result=Instance.new("StringValue")
result.Name="RouteLog"
result.Parent=workspace
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local start=os.clock()
local view,seq=nil,51000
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
    table.insert(route.dt,math.round(dt*10000)/10)
    local v=label and label.Visible and label.Text or ""
    if v~=last then last=v;table.insert(route.guidance,{elapsed(),v,label and label.TextFits or false}) end
end))
table.insert(links,remotes.GameplayView.OnClientEvent:Connect(function(v)view=v end))
table.insert(links,remotes.CommandResult.OnClientEvent:Connect(function(r)
    if r.seq==seq then replies[seq]=r end
end))
local function active()
    return world:GetAttribute("Phase")=="ACTIVE" and humanoid.Health>0 and elapsed()<67000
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
local armed=false
local function take(site)
    local id=site:GetAttribute("LootSiteId")
    local delta=(root.Position-site.Position)*Vector3.new(1,0,1)
    if not walk(site.Position+delta.Unit*3+Vector3.yAxis*2.8) then return end
    task.wait(.56)
    log("approach "..id)
    if not send("Loot.Open",{lootSiteId=id},id) then return end
    local untilAt=elapsed()+1500
    while (not view.loot or view.loot.siteId~=id) and elapsed()<untilAt do task.wait(.1) end
    if not view.loot or view.loot.siteId~=id then log("site mismatch");return end
    local items=table.clone(view.loot.items)
    table.insert(route.points,{id,#items,math.floor((site.Position-root.Position).Magnitude*10)/10})
    for _,i in items do
        if #view.items>=view.bagCapacity-1 then break end
        if send("Loot.Take",{sourceContainerId=view.loot.id,itemId=i.id,quantity=i.quantity},i.contentId) then
            log(i.contentId)
        end
    end
    for _,i in view.items do
        if not armed and (i.contentId:match("^MELEE") or i.contentId=="TOOL-02") then
            armed=send("Inventory.SetQuickslot",{index=1,itemId=i.id},i.contentId)
            if armed then
                send("Inventory.SelectQuickslot",{index=1},i.contentId)
                task.wait(.36)
                local ok,res=send("Action.Begin",{intent="ATTACK"},i.contentId)
                if ok and res and res.actionToken then send("Action.End",{actionToken=res.actionToken},i.contentId) end
            end
        end
    end
end
local function run()
    remotes.StateSync:FireServer()
    repeat task.wait(.075) until view or elapsed()>4500
    assert(view and active() and #view.items==0,"expected fresh account")
    route.before=#view.items
    log("empty start")
    controls:Disable()
    task.wait(1.5)
    local site
    for _,p in map:GetDescendants() do
        if p:IsA("BasePart") and p:GetAttribute("LootSiteId")=="Outdoor-06" then site=p;break end
    end
    take(assert(site))
    task.wait(.75)
    local building=map.Buildings["S01-BL04"]
    if walk(building:GetAttribute("Entrance")+Vector3.yAxis*3) then
        log("grocery entrance")
        if walk(Vector3.new(-130,3,-178)) then
            log("east pier approach")
            local minimum=999
            humanoid:MoveTo(Vector3.new(-130,3,-192))
            local untilTime=os.clock()+1.5
            repeat task.wait(.035);minimum=math.min(minimum,root.Position.Z) until os.clock()>=untilTime
            log("east pier contact")
            route.nearestPierZ=minimum
            assert(minimum> -184.0,"crossed solid pier")
            assert(walk(Vector3.new(-144,3,-179)),"door approach blocked")
            log("free doorway")
        end
        for _,s in building.LootSites:GetChildren() do
            if not active() or #view.items>=view.bagCapacity-1 then break end
            take(s)
            if armed and #route.points>=3 then break end
        end
    end
    task.wait(1)
    route.after=#view.items
    route.slot1=view.quickslots[1]~=""
    route.inventory={}
    for _,item in view.items do table.insert(route.inventory,{item.contentId,item.quantity}) end
end
task.spawn(function()
    local ok,reason=pcall(run)
    log("end")
    for _,c in links do c:Disconnect() end
    controls:Enable()
    route.executed=ok
    route.reason=tostring(reason)
    route.phase=world:GetAttribute("Phase")
    result.Value=game.HttpService:JSONEncode(route)
end)
return "armed"
