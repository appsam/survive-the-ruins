--!strict
-- Compare the actual client model and the world-aligned collider with the placement command.
assert(game.PlaceId==0 and game.GameId==0 and game.RunService:IsStudio() and game.RunService:IsClient())
local hs=game:GetService("HttpService")
local result=hs:JSONDecode(assert(workspace:GetAttribute("TurnsData")))
local art=workspace.Content05LocalArt
local function yaw(cf)
    return math.round(math.deg(math.atan2(-cf.RightVector.Z,cf.RightVector.X)))%360
end
local function dimensions(frame,size)
    return math.abs(frame.XVector.X)*size.X+math.abs(frame.ZVector.X)*size.Z,
           math.abs(frame.XVector.Z)*size.X+math.abs(frame.ZVector.Z)*size.Z
end
result.okSize=0
result.okTurn=0
for _,rec in result.events do
    for _,p in workspace.WorldView.Entities:GetChildren() do
        if p:GetAttribute("FacilityId")==rec.key and p:IsA("BasePart") then
            rec.hitYaw=yaw(p.CFrame)
            local w,d=dimensions(p.CFrame,p.Size)
            rec.width,rec.depth=w,d
            rec.collidable=p.CanCollide and p.CanQuery and not p.CanTouch
            rec.aligned=math.abs(w-rec.w)<.0001 and math.abs(d-rec.d)<.0001 and
                (p.Position-Vector3.new(rec.cx,p.Position.Y,rec.cz)).Magnitude<.0001
            if rec.collidable and rec.aligned then result.okSize+=1 end
        end
    end
    for _,m in art:GetChildren() do
        if m:IsA("Model") and m:GetAttribute("EntityId")==rec.key then
            local cf,size=m:GetBoundingBox()
            rec.modelYaw=yaw(m:GetPivot())
            rec.render=m:GetAttribute("RenderPath")
            rec.artWidth,rec.artDepth=dimensions(cf,size)
            rec.scale=m:GetScale()
            rec.centerGap=(m:GetPivot().Position*Vector3.new(1,0,1)-Vector3.new(rec.cx,0,rec.cz)).Magnitude
            if rec.saved==rec.requested and rec.saved==rec.modelYaw and rec.centerGap<.005 then result.okTurn+=1 end
        end
    end
end
return hs:JSONEncode(result)
