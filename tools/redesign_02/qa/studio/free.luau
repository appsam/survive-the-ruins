-- Normal Studio Play. No inventory edits, teleport, time changes or mock replies.
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local playerRoot=player.Character.HumanoidRootPart
local thumb=find(hud,"LeftMouse")
local output={events={},states={},input="Studio virtual input and Humanoid.MoveTo"}
local view:any
local time=os.clock()
local function now()return math.round((os.clock()-time)*100)/100 end
local frames={}
local heartbeat=game:GetService("RunService").RenderStepped:Connect(function(dt)table.insert(frames,math.round(dt*100000)/100)end)
local con=game.ReplicatedStorage.CoreRemotes.GameplayView.OnClientEvent:Connect(function(x)view=x end)
local msgs=game.ReplicatedStorage.CoreRemotes.CommandResult.OnClientEvent:Connect(function(r)
    table.insert(output.events,{now(),r.ok,r.seq,r.code})
end)
local function record(action:string)
    local state=read()
    state.action=action
    state.t=now()
    state.mouse=thumb.Visible and thumb.Parent.Visible
    state.leftLit=thumb.LeftSwitch.BackgroundColor3==Color3.fromRGB(255,198,102)
    state.hints=hud.Controls.Visible
    state.bag={}
    for _,it in view and view.items or {} do state.bag[it.contentId]=it.quantity end
    state.warnings={}
    for _,f in hud:GetDescendants() do
        if not f:IsA("TextLabel") or f.Text=="" or f.TextFits then continue end
        local p=f
        local shown=true
        repeat if not p.Visible then shown=false break end p=p.Parent until p==hud
        if shown and #state.warnings<5 then table.insert(state.warnings,{f.Name,f.Text}) end
    end
    table.insert(output.states,state)
    return state
end
controls:Disable()
local ok,reason=pcall(function()
    task.wait(.82)
    local boot=record("start")
    assert(boot.mouse and boot.leftLit)
    local goal=Vector3.new(-90,3,-37)
    player.Character.Humanoid:MoveTo(goal)
    local deadline=os.clock()+5
    repeat task.wait(.1) until (hud.Vicinity.Visible and view and view.ground[1]) or os.clock()>deadline
    task.wait(.48)
    local near=record("at ground item")
    assert(near.hudVisible and near.mouse)
    key("I")
    task.wait(.4)
    assert(record("I") and panel.Visible)
    key("E")
    assert(not panel.Visible)
    record("E closes bag")
    key("E")
    task.wait(.7)
    record("E pickup")
    assert(#view.items>0)
    key("I")
    local bag=record("I after pickup")
    assert(panel.Visible)
    local selected=find(panel,"SelectedItem")
    output.button=selected.Primary.Label.Text
    output.note=find(selected,"Notes").Text
    task.wait(.4)
    key("I")
    assert(not panel.Visible)
    record("I closes bag")
    key("F")
    task.wait(.33)
    assert(panel.Visible)
    record("F")
    key("F")
    assert(not panel.Visible)
    record("F closes crafting")
    key("M")
    assert(panel.Visible)
    record("M")
    key("M")
    assert(not panel.Visible)
    record("M closes menu")
    key("Tab")
    assert(panel.Visible)
    record("Tab")
    key("Tab")
    assert(not panel.Visible)
    record("Tab closes bag")
    local p=Vector2.new(hud.AbsoluteSize.X*.62,hud.AbsoluteSize.Y*.55)
    input:SendMouseButton(p,Enum.UserInputType.MouseButton1,true,0)
    task.wait(.37)
    record("pressed")
    input:SendMouseButton(p,Enum.UserInputType.MouseButton1,false,0)
    task.wait(.32)
    record("released")
end)
heartbeat:Disconnect()
controls:Enable()
con:Disconnect()
msgs:Disconnect()
output.ok,output.error,output.frames=ok,tostring(reason),frames
return game.HttpService:JSONEncode(output)
