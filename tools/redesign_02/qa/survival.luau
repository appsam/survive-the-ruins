--!strict
-- Isolated navigation experiment, concatenated into free_day.luau before play().
-- No inventory, clock, player attributes or health are ever written. Only the
-- normal client command port and Humanoid:MoveTo are used for gameplay.
local function approachTree(x,z)
    local goal=Vector3.new(x,root.Position.Y,z)
    local p=(root.Position-goal)*Vector3.new(1,0,1)
    local first=math.atan2(p.Z,p.X)
    for _,offset in {0,math.pi/2,-math.pi/2,math.pi} do
        if not live() then break end
        local dir=Vector3.new(math.cos(first+offset),0,math.sin(first+offset))
        local staging=goal+dir*6.5
        if not go(staging.X,staging.Z) then continue end
        h:MoveTo(goal+dir*2.9)
        local stop=os.clock()+1.1
        repeat task.wait(.04) until (root.Position-goal).Magnitude<=3.35 or os.clock()>stop or not live()
        task.wait(.13)
        if (root.Position-goal).Magnitude<=3.82 then return true end
    end
    return false
end
local function timber()
    if qty("TOOL-01")+qty("TOOL-02")==0 and qty("MAT-01")>=4 and qty("MAT-02")>=4 then
        if cmd("Craft.Instant",{recipeId="RECIPE-TOOL-01"},"TOOL-01") then task.wait(.3) end
    end
    local axe=nil
    for _,j in view.items do
        if j.contentId=="TOOL-01" or j.contentId=="TOOL-02" then axe=j break end
    end
    if not axe then return end
    if not cmd("Inventory.SetQuickslot",{index=2,itemId=axe.id},axe.contentId)
        or not cmd("Inventory.SelectQuickslot",{index=2},axe.contentId) then return end
    for _,node in {{"S01-WOOD-01",-184,-56},{"S01-WOOD-02",-232,-72},{"S01-WOOD-04",-296,-56}} do
        if not live() or qty("MAT-01")>=20 then break end
        if not approachTree(node[2],node[3]) then log("approach-failed",node[1]) continue end
        local ready=os.clock()+1.1
        repeat task.wait(.08) until not live() or os.clock()>=ready or (view.gatherHealth and view.gatherHealth[node[1]])
        if not (view.gatherHealth and view.gatherHealth[node[1]]) then log("not-visible",node[1]) continue end
        local _,dist=nearest()
        if dist<27 then log("skip-danger",node[1],math.round(dist)) continue end
        local before=qty("MAT-01")
        local ok,reply=cmd("Action.Begin",{intent="HARVEST",targetId=node[1]},node[1])
        if not ok or not reply or not reply.actionToken then continue end
        local gone=false
        for _=1,21 do
            task.wait(.34)
            local _,risk=nearest()
            if not live() or qty("MAT-01")>before or risk<10 then break end
            if not view.gatherHealth or not view.gatherHealth[node[1]] then gone=true break end
            if not cmd("Action.KeepAlive",{actionToken=reply.actionToken},node[1]) then gone=true break end
        end
        if live() and not gone and qty("MAT-01")==before then cmd("Action.End",{actionToken=reply.actionToken},node[1]) end
        task.wait(.32)
        log("harvest",node[1],before,qty("MAT-01"))
    end
    if armed then cmd("Inventory.SelectQuickslot",{index=1},armed) end
end

local function camp()
    if not live() or qty("MAT-01")<8 then return end
    if not go(-206,-55) then return end
    task.wait(.26)
    for _,f in {{"FAC-14",12,-53,-13},{"FAC-06",8,-51,-13}} do
        if qty("MAT-01")>=f[2] then
            local was=qty("MAT-01")
            local ok=cmd("Build.PlaceDirect",{recipeId="RECIPE-"..f[1],gridX=f[3],gridZ=f[4],rotation=0},f[1])
            task.wait(.36)
            log("camp",f[1],ok,was,qty("MAT-01"))
        end
    end
end

local lastHit=-10
local function swing(foe,dist)
    if not foe or not armed or dist>4.4 or os.clock()-lastHit<1.5 then return end
    local look=foe.Position-root.Position
    if look.Magnitude<.01 or root.CFrame.LookVector:Dot(look.Unit)<.82 then return end
    lastHit=os.clock()
    local hp=foe:GetAttribute("HP")
    local ok,ack=cmd("Action.Begin",{intent="ATTACK"},armed)
    task.wait(.11)
    if ok and ack and ack.actionToken then cmd("Action.End",{actionToken=ack.actionToken},armed) end
    log("observed HP",foe.Name,hp,foe.Parent and foe:GetAttribute("HP") or "gone")
end

local params=RaycastParams.new()
params.FilterDescendantsInstances={character,ws}
params.RespectCanCollide=true
local heading=Vector3.new(1,0,0)
local decisions=0
local function steer()
    local p=root.Position
    local enemies={}
    local closest=100
    for _,part in ws.Entities:GetChildren() do
        if part:IsA("BasePart") and part.Name:match("^ENEMY") and (part:GetAttribute("HP") or 0)>0 then
            local q=(part.Position-p)*Vector3.new(1,0,1)
            if q.Magnitude<48 then table.insert(enemies,q);closest=math.min(closest,q.Magnitude) end
        end
    end
    local best,dir,space=-math.huge,nil,0
    for k=1,16 do
        local d=Vector3.new(math.cos(k*math.pi/8),0,math.sin(k*math.pi/8))
        local forward=d*21
        local hit=workspace:Blockcast(CFrame.new(p-Vector3.yAxis*.25),Vector3.new(2.45,3,2.45),forward,params)
        local len=if hit then math.max(0,hit.Distance-.6) else 21
        if len<3 then continue end
        local landing=p+d*len
        local center=(landing-Vector3.new(0,p.Y,0)).Magnitude
        local cost=math.max(0,center-78)*.34+math.max(0,center-118)*.65
        local value=d:Dot(heading)*3.2+math.min(len,16)*.65-cost
        local safe=25
        for _,q in enemies do
            local sample=math.clamp(q:Dot(d),0,len)
            local clearance=(q-d*sample).Magnitude
            safe=math.min(safe,(q-d*math.min(len,14)).Magnitude)
            value-=math.max(0,9-clearance)*1.25
        end
        value+=safe*1.3
        if value>best then best,dir,space=value,d,len end
    end
    if not dir then
        log("stuck",math.round(p.X),math.round(p.Z))
        go(0,0)
        return
    end
    heading=dir
    decisions+=1
    h:MoveTo(p+dir*space)
    if decisions%45==1 then log("steer",math.round(p.X),math.round(p.Z),#enemies,math.round(closest)) end
    task.wait(.29)
end

local function survive()
    local early={
        {-93,-39,true},{-115,-24},{-178,-25},{-208,-53},{-211,-152},
        {-256,-148},{-256,-135,true},{-267,-126,true},{-241,-121,true},{-256,-150},
        {-215,-165},{-144,-156},{-144,-134,true},{-154,-132,true},{-131,-121,true},
        {-144,-150},{-144,-179},{-144,-192,true},{-150,-199,true},{-139,-198,true},
        {-144,-164},{-208,-159},{-206,-75}
    }
    for _,step in early do
        if not live() or h.Health<46 then break end
        if go(step[1],step[2]) and step[3] then loot() end
    end
    if live() then
        log("stock",qty("MAT-01"),qty("MAT-02"),qty("MAT-03"),amount("FOOD"),armed)
        timber()
        camp()
    end
    if not live() then return end
    go(-100,-25)
    local route={{-89,-36,true},{-50,-23},{10,-7},{88,-36,true},{95,-62},{70,4},{-23,26},{-70,13}}
    local i=0
    local untilTime=os.clock()+770
    while live() and os.clock()<untilTime do
        local enemy,near=nearest()
        if sec()>=535 or near<27 then
            swing(enemy,near)
            steer()
        else
            i+=1
            local dest=route[1+(i-1)%#route]
            if go(dest[1],dest[2]) and dest[3] and live() then loot() end
            local _,gap=nearest()
            if live() and gap>32 then think() end
            local check=os.clock()+10
            while live() and gap>29 and os.clock()<check and sec()<535 do
                task.wait(.29)
                _,gap=nearest()
            end
        end
    end
    route=nil
    log("steering steps",decisions)
end
