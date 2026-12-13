-- Unpublished Solo only. Approach the actual BL06 outside wall by normal movement.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local player=game.Players.LocalPlayer
local humanoid=player.Character.Humanoid
local root=humanoid.RootPart
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local start=os.clock()
local function active() return os.clock()-start<60 and humanoid.Health>0 end
local logdata={}
local function log(t) table.insert(logdata,{t,os.clock()-start,tostring(root.Position)}) end
local b=workspace.RuinsDistrict.Buildings["S01-BL06"]
local camera=workspace.CurrentCamera
local label=player.PlayerGui:FindFirstChild("FieldGuide",true)
local initial={}
for _,part in b:GetChildren() do
    if part:IsA("BasePart") then initial[part]={part.LocalTransparencyModifier,part.CanCollide,part.CanQuery,part.CanTouch} end
end
local samples={}
local result=Instance.new("StringValue")
result.Name="SightLog"
result.Parent=workspace
local function probe(name)
    task.wait(.65)
    local hidden=0
    local roofs=0
    local bad=0
    local changed=0
    for part,prev in initial do
        if part.CanCollide~=prev[2] or part.CanQuery~=prev[3] or part.CanTouch~=prev[4] then bad+=1 end
        if part.LocalTransparencyModifier~=prev[1] then changed+=1 end
        if part.Name:find("Roof",1,true) then
            roofs+=1
            if part.LocalTransparencyModifier==1 then hidden+=1 end
        end
    end
    local uv,onScreen=camera:WorldToViewportPoint(root.Position)
    local delta=root.Position-b.Floor.Position
    table.insert(samples,{stage=name,elapsed=os.clock()-start,at=tostring(root.Position),roofComponents=roofs,hidden=hidden,maskChanges=changed,collisionChanges=bad,
        phase=workspace.WorldView:GetAttribute("Phase"),onScreen=onScreen,inside=math.abs(delta.X)<b.Floor.Size.X/2 and math.abs(delta.Z)<b.Floor.Size.Z/2,guide=label.Text})
    result:SetAttribute("At",name)
    task.wait(2)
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
task.spawn(function()
    local ok,msg=pcall(function()
        controls:Disable()
        log("start")
        assert(walk(Vector3.new(-160,3,-151)),"approach")
        probe("outside-clear")
        assert(walk(Vector3.new(-160,3,-145.2)),"close")
        probe("outside-edge")
        assert(walk(Vector3.new(-169,3,-145.2)),"prior")
        probe("outside-fight")
        assert(walk(Vector3.new(-169,3,-160)),"exit")
        probe("restored")
        log("end")
    end)
    controls:Enable()
    result.Value=game.HttpService:JSONEncode({log=logdata,ok=ok,reason=tostring(msg),samples=samples})
end)
return "armed"
