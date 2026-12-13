--!strict
-- Read-only cues. The server alone decides what the player hits or receives.
local Field = {}
local players = game:GetService("Players")
local ranges = __RANGE_ROWS__
local radius = __RADIUS__

-- Horizontal projections retain the height error, just like CombatService.contact.
function Field.intersects(x:number,y:number,z:number,fx:number,fz:number,range:number,sweep:boolean):boolean
    local along=x*fx+z*fz
    if along<=0 then return false end
    local d2=x*x+y*y+z*z
    if sweep then return math.sqrt(d2)-radius<=range end
    local inside=radius*radius-(d2-along*along)
    return inside>=0 and along-math.sqrt(inside)<=range
end

function Field.bind(gui:ScreenGui,art:any,inspect:any)
    local player=players.LocalPlayer
    local function signal(k:string,v:any)
        if player:GetAttribute(k)~=v then player:SetAttribute(k,v) end
    end
    signal("RDPickup",0)
    -- A three-tick facing indicator, never a HUD hit confirmation.
    local ticks={}
    for i=1,3 do
        local f=Instance.new("Frame")
        f.Name="Facing"..i
        f.AnchorPoint=Vector2.new(.5,.5)
        f.BorderSizePixel=0
        f.Visible=false
        f.Size=UDim2.fromOffset(if i==3 then 7 else 3,if i==3 then 7 else 3)
        f.Rotation=45
        f.ZIndex=2
        local stroke=Instance.new("UIStroke")
        stroke.Color=Color3.fromRGB(25,35,29)
        stroke.Parent=f
        f.Parent=gui
        table.insert(ticks,f)
    end
    local small=Instance.new("TextButton")
    small.Text=""
    small.Name="FieldChoice"
    small.BackgroundColor3=Color3.fromRGB(23,33,29)
    small.BackgroundTransparency=.09
    small.Visible=false
    small.Size=UDim2.fromOffset(100,43)
    small.AnchorPoint=Vector2.new(.5,0)
    small.Parent=gui
    local corner=Instance.new("UICorner")
    corner.CornerRadius=UDim.new(0,9)
    corner.Parent=small
    local tag=Instance.new("TextLabel")
    tag.Position=UDim2.fromOffset(46,0)
    tag.Size=UDim2.new(1,-50,1,0)
    tag.TextSize=15
    tag.TextColor3=Color3.fromRGB(241,213,157)
    tag.BackgroundTransparency=1
    tag.Font=Enum.Font.GothamBold
    tag.Parent=small
    local image=Instance.new("Frame")
    image.BackgroundTransparency=1
    image.Size=UDim2.fromOffset(40,40)
    image.Position=UDim2.fromOffset(3,1)
    image.Parent=small
    local lastId=""
    local bag=false
    small.Activated:Connect(function()
        if small.Visible and lastId~="" then inspect(lastId,bag) end
    end)
    local function present(id:string,badge:string,y:number,mobile:boolean)
        bag=badge=="[I]"
        if lastId~=id then
            lastId=id
            image:ClearAllChildren()
            art(image,id,UDim2.fromScale(1,1),UDim2.fromOffset(0,0))
        end
        tag.Text=if mobile then "+" else badge
        small.Position=UDim2.new(.5,0,0,y)
        small.Visible=true
    end
    local function tick(root:BasePart?,guide:any,blocked:boolean,ready:boolean)
        signal("RDBusy",blocked)
        local site=nil
        if not blocked and not guide.done.find and #guide.items==0 and root then
            local first=(root.Position-Vector3.new(-96,3,-40)).Magnitude
            if first<58 and not guide.blocked["Outdoor-06"] then site="Outdoor-06"
            elseif guide.destination and guide.destination.loot then site=guide.destination.id end
        end
        signal("RDGuideId",site)
        small.Visible=false
        local cam=workspace.CurrentCamera
        local hand=guide.hand
        local r=hand and ranges[hand.contentId]
        local enemy=guide.foe and guide.lastEnemy
        if blocked or not root or not ready or not cam or not r or not enemy or not enemy.Parent or
           (enemy:GetAttribute("HP") or 0)<=0 then
            for _,f in ticks do f.Visible=false end
            return
        end
        local v=root.CFrame.LookVector*Vector3.new(1,0,1)
        if v.Magnitude<.001 then
            for _,f in ticks do f.Visible=false end
            return
        end
        v=v.Unit
        local d=enemy.Position-root.Position
        local plausible=Field.intersects(d.X,d.Y,d.Z,v.X,v.Z,r[1],r[2])
        for i,f in ticks do
            local p,on=cam:WorldToScreenPoint(root.Position-Vector3.yAxis*2.4+v*(1.1+(math.min(5,r[1])-1.1)*i/3))
            f.Position=UDim2.fromOffset(p.X,p.Y)
            f.BackgroundColor3=if plausible then Color3.fromRGB(148,249,197) else Color3.fromRGB(254,190,103)
            f.Visible=on
        end
    end
    return {tick=tick, present=present}
end
return Field
