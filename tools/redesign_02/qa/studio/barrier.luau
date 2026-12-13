local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local r,h=player.Character.HumanoidRootPart,player.Character.Humanoid
local bin=workspace.RD02B_Solids.WasteSkip_02
local report={steps={},samples={},at=bin.Position.X}
local t=os.clock()
local function walk(at:string,x:number,z:number,secs:number)
    local deadline=os.clock()+secs
    local goal=Vector3.new(x,3,z)
    h:MoveTo(goal)
    repeat
        task.wait(.06)
        table.insert(report.samples,{at,math.round((os.clock()-t)*100)/100,r.Position.X,r.Position.Z})
    until os.clock()>deadline or (r.Position-goal).Magnitude<1.17
    table.insert(report.steps,{at,r.Position.X,r.Position.Z})
    return r.Position
end
controls:Disable()
local ok,msg=pcall(function()
    assert(world:GetAttribute('Phase')=='ACTIVE')
    task.wait(.45)
    walk("approach",-103,-45,2.4)
    walk("road",-103,-101,4)
    walk("line",-103,-132,2.65)
    local test=walk("straight",-118,-132,1.65)
    report.hit=test.X>bin.Position.X+bin.Size.X*.5 and test.X<bin.Position.X+bin.Size.X*.5+2
    walk("turn",-107,-138,1)
    -- The frozen S01-BL06 SideWall's outer face is x=-116. Do not target its interior.
    local p=RaycastParams.new()
    p.FilterType=Enum.RaycastFilterType.Include
    p.FilterDescendantsInstances={workspace.RuinsDistrict}
    p.RespectCanCollide=true
    local farEdge=bin.Position.X-bin.Size.X*.5
    local rear=assert(workspace:Raycast(Vector3.new(farEdge,2,-132),Vector3.new(-6,0,0),p))
    local mid=(farEdge+rear.Position.X)*.5
    report.bounds={shape=farEdge,wall=rear.Position.X,name=rear.Instance:GetFullName(),mid=mid}
    -- Humanoid.MoveTo may stop a stud before its goal. Center first, then turn into the gap.
    local approach=walk("around",mid,-138,1.5)
    local tStart=os.clock()
    if approach.X>mid+.1 then
        repeat
            h:Move(Vector3.new(-.20,0,0),false)
            task.wait()
            table.insert(report.samples,{"align",os.clock()-t,r.Position.X,r.Position.Z})
        until r.Position.X<=mid or os.clock()-tStart>.55
        h:Move(Vector3.zero,false)
        task.wait(.18)
    end
    report.aligned=r.Position.X
    local last=walk("destination",mid,-132,1.4)
    report.arrived=last.X>rear.Position.X and last.X<farEdge and math.abs(last.Z+132)<1.3
    local inside=0
    for _,s in report.samples do
        local v=bin.CFrame:PointToObjectSpace(Vector3.new(s[3],2,s[4]))
        if math.abs(v.X)<bin.Size.X*.5 and math.abs(v.Z)<bin.Size.Z*.5 then inside+=1 end
    end
    report.intersections=inside
    local alt=0
    for _,p in bin:GetChildren()do
        if p:IsA("BasePart") and p.Transparency<1 then alt+=1 end
    end
    report.alt=alt
    task.wait(.75)
end)
controls:Enable()
report.ok,report.error,report.finish=ok,tostring(msg),read()
return game.HttpService:JSONEncode(report)
