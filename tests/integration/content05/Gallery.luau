--!strict
-- Run in an unpublished Play client to photograph the actual runtime meshes at 55 degrees.
return function(group: {string})
    assert(game.PlaceId==0 and game.GameId==0 and game.RunService:IsStudio() and game.RunService:IsClient())
    local plr=game.Players.LocalPlayer
    local acquire=plr.PlayerScripts.Client.art.AcquireVisual
    local old=workspace:FindFirstChild("D05Lookbook")
    if old then old:Destroy() end
    local folder=Instance.new("Folder")
    folder.Name="D05Lookbook"
    folder.Parent=workspace
    local anchor=plr.Character:GetPivot().Position+Vector3.yAxis*35
    local right=Vector3.new(1,0,-1).Unit
    local forward=Vector3.new(1,0,1).Unit
    local span=0
    local objects={}
    local paths={}
    for _,id in group do
        local m=assert(acquire:Invoke(id,1))
        local _,size=m:GetBoundingBox()
        local width=math.max(size.X,size.Z)+1
        table.insert(objects,{m=m,x=span+width*.5})
        span+=width
        paths[id]=m:GetAttribute("RenderPath")
    end
    local floor=Instance.new("Part")
    floor.Anchored=true
    floor.CanCollide=false
    floor.CanTouch=false
    floor.CanQuery=false
    floor.Size=Vector3.new(200,1,200)
    floor.Color=Color3.fromRGB(86,100,97)
    floor.Material=Enum.Material.Concrete
    floor.Position=anchor-Vector3.yAxis*.6
    floor.Parent=folder
    for _,entry in objects do
        local p=anchor+right*(entry.x-span/2)
        entry.m:PivotTo(CFrame.lookAt(p,p-forward))
        entry.m.Parent=folder
    end
    local cam=workspace.CurrentCamera
    local pitch=math.rad(55)
    local at=anchor+Vector3.yAxis*2
    local d=math.max(11,span*.62)
    game.RunService:BindToRenderStep("D05Photo",2020,function()
        cam.Focus=CFrame.new(at)
        cam.CFrame=CFrame.lookAt(at+(forward*math.cos(pitch)+Vector3.yAxis*math.sin(pitch))*d,at)
        cam.FieldOfView=48
    end)
    return paths
end
