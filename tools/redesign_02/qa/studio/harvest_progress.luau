local output={frames={},events={},label={},ok=false}
local root=player.Character.HumanoidRootPart
local human=player.Character.Humanoid
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local t0=os.clock()
local target="S01-SCRAP-04"
local view:any
local function time()return math.round((os.clock()-t0)*100)/100 end
local function amt()
    local n=0
    for _,it in view and view.items or {} do
        if it.contentId=="MAT-03" then n+=it.quantity end
    end
    return n
end
local function sample()
    local p=root.Position
    local tip=hud.FieldPrompt
    local f={t=time(),x=p.X,z=p.Z,hp=human.Health,notice=hud.Notice.Text,
        scrap=amt(),health=view and view.gatherHealth and view.gatherHealth[target],
        tip=tip.Visible and tip.Verb.Text or nil,frac=tip.Visible and tip.Work.Visible and tip.Work.Progress.Size.X.Scale or nil}
    if f.tip~=output.lastTip then
        table.insert(output.label,{time(),f.tip or "—"})
        output.lastTip=f.tip
    end
    table.insert(output.frames,f)
    return f
end
local l=game.ReplicatedStorage.CoreRemotes.GameplayView.OnClientEvent:Connect(function(v)view=v end)
local r=game.ReplicatedStorage.CoreRemotes.CommandResult.OnClientEvent:Connect(function(v)table.insert(output.events,{time(),v.code})end)
local function wait(s:number)
    local untilTime=os.clock()+s
    repeat task.wait(.075) sample() until os.clock()>=untilTime
end
local function go(x:number,z:number)
    local goal=Vector3.new(x,3,z)
    human:MoveTo(goal)
    local limit=os.clock()+3.6
    repeat wait(.07) until (root.Position-goal).Magnitude<1.25 or os.clock()>limit
end
controls:Disable()
local held=false
local function hold(want:boolean)
    if held==want then return end
    input:SendKey(want,Enum.KeyCode.E,false)
    held=want
end
local ok,msg=pcall(function()
    if panel.Visible then key("I")end
    wait(.55)
    output.before=amt()
    go(-104,-47)
    go(-118.8,-70.1)
    wait(.18)
    assert(hud.FieldPrompt.Visible)
    local h=human.Health
    local stop=time()+12
    hold(true)
    while time()<stop and amt()==output.before and world:GetAttribute("Phase")=="ACTIVE" do
        wait(.08)
        if human.Health<h then
            hold(false)
            wait(.40)
            h=human.Health
            if amt()==output.before and hud.FieldPrompt.Visible then hold(true) end
        end
    end
    hold(false)
    output.after=amt()
    wait(.28)
    if human.Health>0 and world:GetAttribute("Phase")=="ACTIVE" then go(-103,-41) go(-75,-32) end
    wait(.36)
end)
hold(false)
r:Disconnect()
l:Disconnect()
controls:Enable()
output.ok,output.error,output.finish=ok,tostring(msg),read()
return game.HttpService:JSONEncode(output)
