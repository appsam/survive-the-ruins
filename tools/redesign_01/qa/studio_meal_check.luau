-- Offline Studio only. Observe the real projection and issue ordinary commands through the existing server.
-- No player input injection, grants, fixture entities, teleportation, server writes or gameplay-clock changes.
assert(game:GetService("RunService"):IsStudio() and game.GameId==0 and game.PlaceId==0)
local player=game.Players.LocalPlayer
local root=player.Character.HumanoidRootPart
local humanoid=player.Character.Humanoid
local remotes=game.ReplicatedStorage.CoreRemotes
local world=workspace.WorldView
local map=workspace.RuinsDistrict
assert(not workspace:FindFirstChild("R01Report") and not workspace:FindFirstChild("RationBook"))
local result=Instance.new("StringValue")
result.Name="RationBook"
result.Parent=workspace
local start=os.clock()
local view,seq=nil,65000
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
route.events={}
local function record(name,...)
    table.insert(route.events,{elapsed(),name,...})
end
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
task.spawn(function()
    local ok,why=pcall(function()
        remotes.StateSync:FireServer()
        repeat task.wait(.075) until (view and ration()) or elapsed()>4500
        assert(view and active() and ration(),"no active view")
        log("start")
        route.mealVerified=eat(100)
        log("end")
    end)
    for _,c in links do c:Disconnect() end
    route.executed=ok
    route.reason=tostring(why)
    route.phase=world:GetAttribute("Phase")
    result.Value=game.HttpService:JSONEncode(route)
end)
return "reading"
