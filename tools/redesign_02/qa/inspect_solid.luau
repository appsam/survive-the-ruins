--!strict
-- Local Studio play client. Static sweep probes and visual-cover census, no player changes.
assert(game:GetService("RunService"):IsStudio() and game.PlaceId==0 and game.GameId==0)
local cores=workspace.RD02B_Solids
local count,visible,covered,contacts=0,0,0,0
local check:RaycastParams=RaycastParams.new()
check.FilterType=Enum.RaycastFilterType.Include
check.FilterDescendantsInstances={cores}
check.RespectCanCollide=true
local failed={}
local per={}
for _,p in cores:GetChildren() do
    assert(p:IsA("BasePart"))
    count+=1
    if not p.CanCollide or not p.CanQuery or p.CanTouch or not p.Anchored then table.insert(failed,p.Name) end
    local axis=if p.Size.X<p.Size.Z then p.CFrame.XVector else p.CFrame.ZVector
    local distance=math.min(p.Size.X,p.Size.Z)*.5+.7
    local ray=workspace:Raycast(p.Position-axis*distance,axis*distance*2,check)
    if not ray or ray.Instance~=p then table.insert(failed,p.Name.."/ray") else contacts+=1 end
    local shown=0
    for _,piece in p:GetChildren() do
        if piece.Name=="Alternate" and piece.Transparency<1 then shown+=1 end
    end
    if p.Name:match("^Pier") then
        assert(#p:GetChildren()==0)
    elseif shown>0 then visible+=1
    else covered+=1 end
    per[p.Name]={alt=shown,center={p.Position.X,p.Position.Y,p.Position.Z},shape={p.Size.X,p.Size.Y,p.Size.Z}}
end
local gaps={}
for _,p in {Vector3.new(222,1,-123),Vector3.new(222,1,-122),Vector3.new(-66,2,-36)} do
    local ray=workspace:Raycast(p-Vector3.xAxis*1.8,Vector3.xAxis*3.6,check)
    table.insert(gaps,{point=tostring(p),hit=if ray then ray.Instance.Name else "clear"})
end
local resources,retired,district=0,0,workspace.RuinsDistrict
for _,p in district:GetDescendants() do
    if p:GetAttribute("NodeId") then resources+=1 end
    if p:IsA("BasePart") and p:GetAttribute("LootSiteId") and p.Transparency==1 and not p.CanCollide and not p.CanQuery then retired+=1 end
end
return game.HttpService:JSONEncode({count=count,visible=visible,nativeCovered=covered,contacts=contacts,failed=failed,gaps=gaps,byName=per,nodes=resources,retired=retired})
