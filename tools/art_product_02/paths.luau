-- Geometry query only, no character moves or changes in reachability.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService('RunService'):IsStudio())
local buildings=workspace.RuinsDistrict.Buildings
local stats={}
for _,model in buildings:GetChildren() do
 local at=model:GetAttribute("Entrance")
 local floor=model.Floor
 local target=floor.Position+Vector3.new(0,3,0)
 local path=game.PathfindingService:CreatePath({AgentRadius=1.5,AgentCanJump=false,AgentHeight=5})
 local start=Vector3.new(at.X,3,at.Z)
 local ok=pcall(function() path:ComputeAsync(start,target) end)
 local way=path:GetWaypoints()
 stats[model.Name]={status=if ok then path.Status.Name else "Error",steps=#way,loot=#model.LootSites:GetChildren()}
 path:Destroy()
end
return game.HttpService:JSONEncode(stats)
