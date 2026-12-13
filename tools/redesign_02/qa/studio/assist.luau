-- Reproduce the failed empty-hand prompt, then try the exact keyboard shortcut it advertises.
local result={states={},fixture=false,flags={}}
local function stamp(label)
    local s=read()
    s.action=label
    s.mouse=find(hud,"LeftMouse").Visible
    table.insert(result.states,s)
end
local function content(id)
    local d=find(panel,"RecipeDetail")
    local info=find(d,"Source1")
    local item=find(d,"Product")
    local n=find(d,"Ingredient0").Owned
    local prompt=find(panel,"Make").Label
    local second=d:FindFirstChild("Source2")
    if second then
        result.second={text=second.Text,fits=second.TextFits,onScreen=second.AbsolutePosition.Y+second.AbsoluteSize.Y<=d.AbsolutePosition.Y+d.AbsoluteSize.Y+1}
        assert(second.TextFits)
    end
    result[id]={source=info.Text,item=item.Text,qty=n.Text,action=prompt.Text,
        fits=info.TextFits and item.TextFits and n.TextFits and prompt.TextFits,
        sourceOnScreen=info.AbsolutePosition.Y+info.AbsoluteSize.Y<=d.AbsolutePosition.Y+d.AbsoluteSize.Y+1}
end
local ok,msg=pcall(function()
    task.wait(.68)
    stamp("empty bag")
    local p=Vector2.new(hud.AbsoluteSize.X*.61,hud.AbsoluteSize.Y*.58)
    input:SendMouseButton(p,Enum.UserInputType.MouseButton1,true,0)
    task.wait(.25)
    input:SendMouseButton(p,Enum.UserInputType.MouseButton1,false,0)
    task.wait(.48)
    stamp("empty hand")
    key("F")
    task.wait(.65)
    stamp("F")
    content("stick")
    task.wait(.8)
    assert(result.stick.qty=="0/2")
    assert(result.states[2].notice:find("0/2"),result.states[2].notice)
    assert(result.stick.fits)
    for _,x in find(panel,"Recipes"):GetChildren() do
        if x:GetAttribute("Output")=="FAC-01" and x.AbsolutePosition.Y>=panel.AbsolutePosition.Y+46 and x.AbsolutePosition.Y+ x.AbsoluteSize.Y<=panel.AbsolutePosition.Y+panel.AbsoluteSize.Y then
            press(x)
            task.wait(.38)
            content("bench")
            stamp("bench")
            task.wait(.9)
            break
        end
    end
end)
result.ok,result.error=ok,tostring(msg)
if panel.Visible then key("F") end
stamp("back")
return game.HttpService:JSONEncode(result)
