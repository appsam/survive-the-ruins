--!strict
-- A collidable object stays legible even with missing streamed art. Two station piers
-- already have permanent visible geometry. The other cores receive a fallback finish.
do
    local folder=workspace:FindFirstChild("RD02B_Solids")
    if folder then
        local metal=Color3.fromRGB(58,87,85)
        local rust=Color3.fromRGB(132,79,52)
        local pale=Color3.fromRGB(163,169,135)
        local timber=Color3.fromRGB(126,93,61)
        local grey=Color3.fromRGB(115,113,100)
        local ink=Color3.fromRGB(40,54,57)
        local colors:{[string]:Color3}={
            Sedan=rust,Cab=ink,Wire=metal,Rail=timber,WasteSkip=metal,Utility=timber,Seat=timber,Back=timber,
            ShelterPost=metal,Directory=metal,DirectoryPost=metal,Masonry=grey,
            Counter=timber,Cooler=metal,Workstation=metal,Rack=timber,Cabinet=pale,Cot=pale,
        }
        for _,p in folder:GetChildren() do
            if not p:IsA("BasePart") or p.Name:find("^Pier_") then continue end
            local kind=assert(p.Name:match("^(%a+)_"))
            local color=assert(colors[kind])
            local w,h,d=p.Size.X,p.Size.Y,p.Size.Z
            local function trim(wh:Vector3,offset:CFrame,tint:Color3)
                local piece=Instance.new("Part")
                piece.Name="Alternate"
                piece.Anchored=true
                piece.CanCollide=false
                piece.CanTouch=false
                piece.CanQuery=false
                piece.CastShadow=false
                piece.Color=tint
                piece.Material=if kind=="Masonry" then Enum.Material.Concrete elseif tint==timber then Enum.Material.Wood else Enum.Material.Metal
                piece.Size=wh
                piece.CFrame=p.CFrame*offset
                piece.Parent=p
            end
            if kind=="Rack" or kind=="Wire" or kind=="Rail" then
                local across=kind=="Rack"
                local count=if across then 4 else 3
                for i=1,count do
                    trim(Vector3.new(w,.15,d),CFrame.new(0,-h*.5+.38+(h-.47)*(i-1)/(count-1),0),if i==count then pale else color)
                end
                for _,side in {-1,1} do
                    trim(Vector3.new(.16,h,.16),CFrame.new(if across then side*(w*.5-.08) else 0,0,if across then 0 else side*(d*.5-.08)),metal)
                end
            else
                trim(p.Size,CFrame.identity,color)
                if w>1.5 and d>1 then
                    trim(Vector3.new(w+.04,.1,d+.04),CFrame.new(0,h*.5-.17,0),if kind=="Sedan" then rust elseif kind=="Cab" then metal else pale)
                end
            end
        end
    end
end
