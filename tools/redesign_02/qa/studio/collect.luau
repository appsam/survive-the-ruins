local v=nil
local out={events={},steps={}}
local listen=game.ReplicatedStorage.CoreRemotes.GameplayView.OnClientEvent:Connect(function(x)v=x end)
local replies=game.ReplicatedStorage.CoreRemotes.CommandResult.OnClientEvent:Connect(function(x)table.insert(out.events,x.code)end)
local function note()
    local b=panel:FindFirstChild("Make",true)
    local selected=panel:FindFirstChild("SelectedItem",true)
    local items={}
    for _,it in v.items do items[it.contentId]=it.quantity end
    local slot=nil
    for _,it in v.items do if it.id==v.quickslots[1] then slot=it.contentId end end
    table.insert(out.steps,{btn=b and b.Label.Text,primary=selected and selected.Primary and selected.Primary.Label.Text,
        bag=items,slot=slot,ui=panel.Visible and panel.Title.Text or "HUD",ready=v.station and v.station.ready})
end
local function pick()
    for _,w in find(panel,"Grid"):GetChildren() do
        if w:GetAttribute("Item")=="TOOL-05" then press(w) return end
    end
    error("no hammer")
end
local ok,why=pcall(function()
    task.wait(.65)
    note()
    assert(v.station and v.station.ready,"no job")
    press(find(panel,"Make"))
    task.wait(.56)
    note()
    key("E")
    key("I")
    pick()
    note()
    press(find(find(panel,"SelectedItem"),"Primary"))
    task.wait(.4)
    note()
    key("I")
    pick()
    note()
    press(find(find(panel,"SelectedItem"),"Primary"))
    task.wait(.35)
    note()
    key("I")
    note()
end)
listen:Disconnect()
replies:Disconnect()
out.ok,out.error=ok,tostring(why)
return game.HttpService:JSONEncode(out)
