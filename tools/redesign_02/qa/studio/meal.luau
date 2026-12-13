local report={source="Studio isolated, synthetic outdoor roll only, real UI and server validation",steps={},replies={},sample={}}
local view=nil
local start=os.clock()
local function stamp()return math.round((os.clock()-start)*100)/100 end
local function qty(code:string)
    for _,item in view and view.items or {} do
        if item.contentId==code then return item.quantity end
    end
    return 0
end
local function phase(step:string)
    table.insert(report.steps,{step=step,time=stamp(),items=view and #view.items or 0,wood=qty("MAT-01"),food=qty("FOOD-12"),club=qty("MELEE-01"),hammer=qty("TOOL-05"),
        hunger=hud.Vitals.HungerInstrument.Hunger.Text,tip=hud.Notice.Text,ui=if panel.Visible then panel.Title.Text else "HUD",
        progress=hud.Consume.Visible,rows=view and view.ground and #view.ground or 0})
end
local rs=game.ReplicatedStorage.CoreRemotes.GameplayView.OnClientEvent:Connect(function(v)view=v end)
local rr=game.ReplicatedStorage.CoreRemotes.CommandResult.OnClientEvent:Connect(function(r)table.insert(report.replies,{stamp(),r.seq,r.code})end)
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local root=player.Character.HumanoidRootPart
local h=player.Character.Humanoid
local function selectItem(id:string)
    for _,item in find(panel,"Grid"):GetChildren() do
        if item:GetAttribute("Item")==id then press(item) return end
    end
    error("Item missing: "..id)
end
local function byLabel(name:string)
    local list=find(panel,"Recipes")
    for _,b in list:GetChildren() do
        if b:GetAttribute("Output")==name then return b end
    end
    error("Cannot find "..name)
end
controls:Disable()
local ok,msg=pcall(function()
    task.wait(.5)
    phase("empty")
    if panel.Visible then key("I") end
    h:MoveTo(Vector3.new(-90,3,-37))
    task.wait(1.8)
    phase("around")
    assert(view and view.ground[1],"site out of reach")
    for i=1,3 do
        if #view.ground==0 then break end
        if i==2 then
            key("I")
            phase("nearby")
            press(find(find(panel,"Nearby"),"Pick1"))
            task.wait(.33)
            key("I")
        else
            key("E")
            task.wait(.16)
        end
        phase("take"..i)
    end
    assert(qty("FOOD-12")==2 and qty("TOOL-05")==1 and qty("MAT-01")==6,"take")
    key("I")
    selectItem("FOOD-12")
    phase("selected")
    press(find(find(panel,"SelectedItem"),"Primary"))
    phase("begin")
    for _=1,16 do
        task.wait(.16)
        table.insert(report.sample,{stamp(),qty("FOOD-12"),hud.Consume.Visible,hud.Vitals.HungerInstrument.Hunger.Text})
    end
    phase("finish")
    assert(qty("FOOD-12")==1,"use")
    key("F")
    phase("recipes")
    if find(panel,"Product").Text~="막대기" then press(byLabel("MELEE-01")) end
    press(find(panel,"Make"))
    task.wait(.5)
    phase("instant")
    assert(qty("MELEE-01")==1 and qty("MAT-01")==4,"craft")
    key("F")
    key("I")
    selectItem("TOOL-05")
    press(find(find(panel,"SelectedItem"),"Primary"))
    task.wait(.4)
    phase("hand")
    report.equip=false
    for _,v in view.items do if v.contentId=="TOOL-05" and table.find(view.quickslots,v.id) then report.equip=true end end
    assert(report.equip and not panel.Visible)
end)
rs:Disconnect()
rr:Disconnect()
controls:Enable()
report.ok,report.error=ok,tostring(msg)
return game.HttpService:JSONEncode(report)
