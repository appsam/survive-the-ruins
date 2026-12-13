-- Isolated Studio. Inspect the replicated, anchored physics; do not add any instances.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local map=workspace.RuinsDistrict
local r={houses=0,door=0,walls=0,boxes=0,floor=0,issues={}}
local ray=RaycastParams.new()
ray.RespectCanCollide=true;ray.FilterType=Enum.RaycastFilterType.Include
for _,house in map.Buildings:GetChildren() do
 local jambs={}
 r.houses+=1
 ray.FilterDescendantsInstances={house}
 for _,v in house:GetDescendants() do
  if not v:IsA("BasePart") then continue end
  local solid=v.Name=="SideWall" or v.Name=="RearWall" or v.Name=="FrontPier"
  if v.Name=="FrontPier" then table.insert(jambs,v) end
  if solid then
   local offset=(if v.Size.X<v.Size.Z then v.CFrame.RightVector else v.CFrame.LookVector)*1.75
   local p=Vector3.new(v.Position.X,3,v.Position.Z)
   local a,b=workspace:Raycast(p+offset,-offset*2,ray),workspace:Raycast(p-offset,offset*2,ray)
   if a and b and a.Instance==v and b.Instance==v then r.walls+=1 else table.insert(r.issues,house.Name.."/"..v.Name) end
  elseif v.Name:find("-CONTAINER-",1,true) then
   local a=workspace:Raycast(v.Position+2*Vector3.yAxis,-Vector3.yAxis*2,ray)
   if a and a.Instance==v and v.CanCollide and v.Anchored then r.boxes+=1 else table.insert(r.issues,v.Name) end
  elseif v.Name:find("-FLOOR-",1,true) then
   if v.CanCollide then table.insert(r.issues,v.Name) else r.floor+=1 end
  end
 end
 if #jambs==2 then
  local p=(jambs[1].Position+jambs[2].Position)/2
  local z=(jambs[1].Position-jambs[2].Position).Unit:Cross(Vector3.yAxis)
  local c=Vector3.new(p.X,3,p.Z)
  local hit=workspace:Blockcast(CFrame.new(c-z*3),Vector3.new(2,4,.25),z*6,ray)
  if hit then table.insert(r.issues,house.Name.."/door/"..hit.Instance.Name) else r.door+=1 end
 end
end
return game.HttpService:JSONEncode(r)
