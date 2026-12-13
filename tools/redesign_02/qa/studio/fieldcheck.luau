local output={frames={},events={}}
local r=player.Character.HumanoidRootPart
local hum=player.Character.Humanoid
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local start=os.clock()
local function elapsed()return math.round((os.clock()-start)*1000)/1000 end
local l=game.ReplicatedStorage.CoreRemotes.CommandResult.OnClientEvent:Connect(function(v)
    table.insert(output.events,{elapsed(),v.seq,v.code})
end)
local function sample()
    local p=r.Position
    local d,foe=math.huge,nil
    local total=0
    for _,part in world.Entities:GetChildren() do
        if part.Name:find("ENEMY") and (part:GetAttribute("HP") or 0)>0 then
            local gap=(part.Position-p).Magnitude
            if gap<d then foe=part d=gap end
            if gap<12 then total+=1 end
        end
    end
    local tip=hud.FieldPrompt
    local f={t=elapsed(),px=p.X,pz=p.Z,hp=hum.Health,page=panel.Visible,tip=if tip.Visible then tip.Verb.Text else nil,
        total=total,red=hud.HitVignette.Edge1.BackgroundTransparency,notice=hud.Notice.Text}
    if foe then
        f.range,f.kind,f.enemyHp=d,foe.Name,foe:GetAttribute("HP")
        f.x,f.z=foe.Position.X,foe.Position.Z
        f.face=r.CFrame.LookVector:Dot((foe.Position-p).Unit)
    end
    table.insert(output.frames,f)
    return f
end
local function observe(duration:number)
    local t=elapsed()
    repeat task.wait(.065) sample() until elapsed()>t+duration
end
local function go(x:number,z:number)
    local goal=Vector3.new(x,3,z)
    hum:MoveTo(goal)
    local t=elapsed()
    repeat observe(.045) until (goal-r.Position).Magnitude<1.27 or elapsed()>t+3.4
end
controls:Disable()
local ok,msg=pcall(function()
    if panel.Visible then key("I") end
    observe(.35)
    go(-104,-47)
    go(-118.8,-70.1)
    observe(.6)
    if hud.FieldPrompt.Visible then
        key("E")
        observe(.8)
        if panel.Visible then
            local b=panel:FindFirstChild("RequiredBench",true)
            output.station=if b then b.Label.Text else nil
            output.recipe=find(panel,"Product").Text
            if b then
                press(b)
                output.nextRecipe=find(panel,"Product").Text
            end
            key("E")
        end
    end
    local f=sample()
    if f.x and f.range<7 and f.face<.45 then
        hum:MoveTo(Vector3.new(f.x,3,f.z))
        observe(.145)
        hum:MoveTo(r.Position)
        observe(.19)
    end
    if hum.Health>0 then
        local click=Vector2.new(workspace.CurrentCamera.ViewportSize.X*.6,workspace.CurrentCamera.ViewportSize.Y*.56)
        input:SendMousePosition(click)
        input:SendMouseButton(click,Enum.UserInputType.MouseButton1,true,0)
        observe(2.53)
        input:SendMouseButton(click,Enum.UserInputType.MouseButton1,false,0)
    end
    observe(.4)
    go(-104,-43)
    observe(.45)
end)
controls:Enable()
l:Disconnect()
output.ok,output.error,output.finish=ok,tostring(msg),read()
return game.HttpService:JSONEncode(output)
