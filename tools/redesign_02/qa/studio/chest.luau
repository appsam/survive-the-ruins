local r=player.Character.HumanoidRootPart
local h=player.Character.Humanoid
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local out={events={},steps={},synthetic="Outdoor floor roll only"}
local start=os.clock()
local v=nil
local function t()return math.round(100*(os.clock()-start))/100 end
local function phase(k:string)
    local b=panel:FindFirstChild("Make",true)
    local line=panel:FindFirstChild("Product",true)
    local mt={}
    if v then for _,it in v.items do mt[it.contentId]=it.quantity end end
    table.insert(out.steps,{k=k,t=t(),items=mt,ui=if panel.Visible then panel.Title.Text else "HUD",
        target=line and line.Text,btn=b and b.Label.Text,tip=hud.Notice.Text,at={r.Position.X,r.Position.Z},
        station=v and v.station and v.station.definitionId,crafting=v and v.station and v.station.jobId~=nil or false})
end
local a=game.ReplicatedStorage.CoreRemotes.GameplayView.OnClientEvent:Connect(function(s)v=s end)
local b=game.ReplicatedStorage.CoreRemotes.CommandResult.OnClientEvent:Connect(function(s)table.insert(out.events,{t(),s.code,s.seq})end)
local function walk(x:number,z:number,secs:number)
    local pos=Vector3.new(x,3,z)
    h:MoveTo(pos)
    local endAt=os.clock()+secs
    repeat task.wait(.1) until (pos-r.Position).Magnitude<1.14 or os.clock()>endAt
end
local function selectRecipe(k:string)
    for _,x in find(panel,"Recipes"):GetChildren() do
        if x:GetAttribute("Output")==k then press(x) return end
    end
    error(k.." not visible")
end
controls:Disable()
local ok,err=pcall(function()
    task.wait(.45)
    phase("begin")
    walk(-90,-37,2.3)
    task.wait(.5)
    phase("near")
    for i=1,2 do
        local deadline=os.clock()+3
        while not (v and v.ground and v.ground[1] and hud.Vicinity.Visible) and os.clock()<deadline do task.wait(.05) end
        assert(v and v.ground and v.ground[1],"ground")
        key("E")
        task.wait(.17)
        phase("pick"..i)
    end
    walk(-76,-46,2.6)
    walk(-73,-52,1.2)
    task.wait(.43)
    key("F")
    selectRecipe("FAC-14")
    phase("storage")
    press(find(panel,"Make"))
    phase("preview")
    assert(hud.BuildReadout.Visible,"no preview")
    local function aim(x:number,z:number)
        local pt,seen=workspace.CurrentCamera:WorldToViewportPoint(Vector3.new(x,0,z))
        assert(seen)
        input:SendMousePosition(Vector2.new(pt.X,pt.Y))
        task.wait(.44)
        local p=workspace.ClientBuildPreview.Position
        return {p.X,p.Z,hud.BuildReadout.Text}
    end
    out.pos1=aim(-67,-56)
    key("R")
    out.pos2=aim(-78,-56)
    key("E")
    task.wait(.55)
    phase("placed")
    if hud.BuildReadout.Visible then return end
    assert(v and v.storage,"no storage")
    local function snap(k)
        phase(k)
        local val=out.steps[#out.steps]
        val.storage={}
        for _,x in v.storage.items do val.storage[x.contentId]=x.quantity end
    end
    key("E")
    assert(panel.Visible and panel:FindFirstChild("Pocket",true),"E did not open bag")
    snap("storageByE")
    local function choose()
        for _,x in find(panel,"Grid"):GetChildren() do
            if x:GetAttribute("Item")=="MAT-03" then press(x) return end
        end
        error("no scrap")
    end
    choose()
    press(find(panel,"Store"))
    task.wait(.5)
    snap("in")
    press(find(panel,"Withdraw1"))
    task.wait(.5)
    snap("out")
    key("E")
    assert(not panel.Visible)
    snap("closed")
end)
controls:Enable()
a:Disconnect()
b:Disconnect()
out.ok,out.err=ok,tostring(err)
return game.HttpService:JSONEncode(out)
