-- Offline Studio only. Observe the real projection and issue ordinary commands through the existing server.
-- No player input injection, grants, fixture entities, teleportation, server writes or gameplay-clock changes.
assert(game:GetService("RunService"):IsStudio() and game.GameId==0 and game.PlaceId==0)
local player=game.Players.LocalPlayer
local root=player.Character.HumanoidRootPart
local humanoid=player.Character.Humanoid
local remotes=game.ReplicatedStorage.CoreRemotes
local world=workspace.WorldView
local map=workspace.RuinsDistrict
assert(not workspace:FindFirstChild("R01Report") and not workspace:FindFirstChild("NextLog"))
local result=Instance.new("StringValue")
result.Name="NextLog"
result.Parent=workspace
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local start=os.clock()
local view,seq=nil,55000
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
local selected=nil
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
        if not (string.match(i.contentId,"^MELEE") or i.contentId=="TOOL-02" or i.contentId=="TOOL-07") then continue end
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
                selected=i.contentId
            end
        end
    end
end
local function run()
    remotes.StateSync:FireServer()
    repeat task.wait(.075) until view or elapsed()>4500
    assert(view and active() and #view.items>0 and workspace:FindFirstChild("RouteLog"),"no prior Run")
    route.before=#view.items
    log("continue previous run")
    controls:Disable()
    local entry=map.Buildings["S01-BL04"]:GetAttribute("Entrance")+Vector3.yAxis*3
    walk(entry)
    for _,key in {"S01-BL06","S01-BL02","S01-BL03"} do
        local h=map.Buildings[key]
        local door=h:GetAttribute("Entrance")+Vector3.yAxis*3
        if walk(door) then
            for _,s in h.LootSites:GetChildren() do
                if not active() or armed or elapsed()>49000 then break end
                take(s)
            end
            if active() then walk(door) end
        end
        if armed or not active() or elapsed()>49000 then break end
    end
    local function enemy()
        local best,dist=nil,96
        for _,e in world.Entities:GetChildren() do
            if e.Name:match("^ENEMY") and (e:GetAttribute("HP") or 0)>0 then
                local d=(e.Position-root.Position).Magnitude
                if d<dist then best,dist=e,d end
            end
        end
        return best,dist
    end
    -- MoveTo within the ordinary play world. Reject sample if target is stale or out of reach.
    if armed and active() then
        local reach=({["MELEE-01"]=3,["MELEE-02"]=4,["MELEE-03"]=4,["MELEE-04"]=2.5,["MELEE-05"]=3,["MELEE-06"]=4,["MELEE-07"]=4,["MELEE-08"]=6,["MELEE-09"]=4.5,["MELEE-10"]=4,["TOOL-02"]=4})[selected]
        local blows=0
        local deadline=elapsed()+13200
        while active() and elapsed()<deadline and blows<5 and humanoid.Health>=40 do
            local e,dist=enemy()
            if not e then break end
            humanoid:MoveTo(e.Position)
            if dist<reach-.25 then
                local hp=e:GetAttribute("HP")
                local d=(e.Position-root.Position)*Vector3.new(1,0,1)
                if d.Magnitude>.1 then root.CFrame=CFrame.lookAt(root.Position,root.Position+d) end
                task.wait(.06)
                if e.Parent and (e:GetAttribute("HP") or 0)>0 and (e.Position-root.Position).Magnitude<reach then
                    local ok,res=send("Action.Begin",{intent="ATTACK"},selected)
                    if ok and res and res.actionToken then send("Action.End",{actionToken=res.actionToken},selected) end
                    log(e.Name.." HP "..hp.." -> "..tostring(e:GetAttribute("HP")))
                    blows+=1
                    task.wait(.68)
                end
            end
            task.wait(.07)
        end
    end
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
