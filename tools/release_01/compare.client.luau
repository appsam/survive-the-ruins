--!nonstrict
-- Local client fixture, never shipped. The *product Scene* discovers two local render markers.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local http=game:GetService("HttpService")
local svc=game:GetService("RunService")
local world=workspace.WorldView
local host=workspace.Content05LocalArt
local cam=workspace.CurrentCamera
assert(cam.ViewportSize.X>=640 and cam.ViewportSize.Y>=320)
local focus=Vector3.new(18,3,9)
local side=Vector3.new(1,0,-1).Unit
local depth=Vector3.new(1,0,1).Unit
local look=depth*math.cos(math.rad(55))+Vector3.yAxis*math.sin(math.rad(55))
local prefix="R01-test-"
assert(not workspace:FindFirstChild("R01Report"))
local result=Instance.new("Folder")
result.Name="R01Report"
result.Parent=workspace
local data={frames={},events={},size=tostring(cam.ViewportSize),fixture=true,fpsSource="PreRender",actors={}}
local actors={}
local function anchor(key,z)
    local p=Instance.new("Part")
    p.Name=key
    p.Size=Vector3.new(2,2,2)
    p.Anchored=true
    p.CanTouch=false
    p.CanQuery=false
    p.CanCollide=false
    p.Transparency=1
    p:SetAttribute("EntityId",prefix..key)
    p:SetAttribute("HP",100)
    p:SetAttribute("Activity","IDLE")
    p:SetAttribute("VisualAction","ATTACK")
    p:SetAttribute("ActionSequence",0)
    p.Position=focus-side*7+depth*z
    p.Parent=world.Entities
    table.insert(actors,{p=p,z=z,last=nil,m=nil,arm=nil,root=nil})
end
anchor("ENEMY-WALKER",-2.3)
anchor("BOT-01",2.3)
local function find(a)
    if a.m and a.m.Parent then return a.m end
    a.arm=nil
    for _,m in host:GetChildren() do
        if m:IsA("Model") and m:GetAttribute("EntityId")==prefix..a.p.Name then
            a.m=m
            a.arm=m:FindFirstChild("ArmR",true)
            return m
        end
    end
    return nil
end
local started=nil
local beginning=os.clock()
local function clock()return if started then os.clock()-started else 0 end
local function round(x)return math.round(x*1000)/1000 end
local function cleanup()
    svc:UnbindFromRenderStep("R01Camera")
    svc:UnbindFromRenderStep("R01Feed")
    svc:UnbindFromRenderStep("R01Log")
    for _,a in actors do a.p:Destroy() end
end
local function finish(reason)
    cleanup()
    data.reason=reason
    local raw=http:JSONEncode(data)
    for n=1,#raw,9000 do
        local v=Instance.new("StringValue")
        v.Name=string.format("%05d",(n-1)/9000)
        v.Value=raw:sub(n,n+8999)
        v.Parent=result
    end
    result:SetAttribute("Done",reason)
end
local function emit(a,x)
    a.p.Position=focus+side*x+depth*a.z
    a.p:SetAttribute("VisualAt",workspace:GetServerTimeNow())
end
svc:BindToRenderStep("R01Camera",Enum.RenderPriority.Camera.Value+5,function()
    local t=clock()
    local d=if t>=8 and t<12.4 then 48 else 20
    cam.CFrame=CFrame.lookAt(focus+look*d,focus)
    cam.Focus=CFrame.new(focus)
end)
local lastTick=-1
svc:BindToRenderStep("R01Feed",Enum.RenderPriority.First.Value+1,function()
    if not started then
        if os.clock()-beginning>30 then finish("unavailable");return end
        for i,a in actors do
            local m=find(a)
            if not m or not m:GetAttribute("RegisteredPilot") or not a.arm or not a.arm:IsA("Bone") then return end
            if i==1 and m:GetAttribute("ProductMeshLOD")~="LOD0" then return end
        end
        if result:GetAttribute("Go")~=true then result:SetAttribute("Ready",true);return end
        started=os.clock()
    end
    local t=clock()
    if t>=18.7 then finish("complete");return end
    local tick=if t>=8 and t<12.4 then 40+math.floor((t-8)*2)*2.5 else math.floor(t*5)
    if tick==lastTick then return end
    lastTick=tick
    local q=tick/5
    local function shuttle(x)
        local u=x%4
        return -7+7*math.min(u,4-u)
    end
    -- 200 ms near, 500 ms delayed samples, a short stall, return and stop.
    local x=if q<6 then shuttle(q) elseif q<8 then 7 elseif q<12.4 then shuttle(q-8+2) elseif q<14 then 7 elseif q<17 then shuttle(q-14+2) else 0
    for i,a in actors do
        emit(a,x)
        if tick>=30 and tick<35 then
            if i==1 then a.p:SetAttribute("ActionSequence",1) else a.p:SetAttribute("Activity","WORKING") end
        elseif tick>=35 and tick<40 then
            a.p:SetAttribute("HP",70)
            if i==2 then a.p:SetAttribute("Activity","CHARGING") end
        elseif tick>=40 then
            if i==2 then a.p:SetAttribute("Activity","IDLE") end
            if tick>=90 then a.p:SetAttribute("HP",0) end
        end
    end
    table.insert(data.events,{round(t),tick,round(x)})
end)
svc:BindToRenderStep("R01Log",Enum.RenderPriority.Last.Value,function(dt)
    if not started then return end
    local row={round(clock()),round(dt*1000)}
    for _,a in actors do
        local m=find(a)
        if m then
            local pt=m:GetPivot()
            local gap=((a.p.Position-pt.Position)*Vector3.new(1,0,1)).Magnitude
            local arm=a.arm
            local angle=if arm and arm:IsA("Bone") then select(2,arm.Transform:ToAxisAngle()) else -1
            local x=(pt.Position-focus):Dot(side)
            local nextState={round(x),round(gap),round(math.atan2(pt.LookVector.X,pt.LookVector.Z)),
                m:GetAttribute("Pose") or "-",m:GetAttribute("ProductMeshLOD") or "-",round(angle),
                m:GetAttribute("AssetMeshId") or "-",m:GetAttribute("RegisteredPilot")==true}
            table.insert(row,nextState)
        else table.insert(row,false) end
    end
    table.insert(data.frames,row)
end)
return "warmup"
