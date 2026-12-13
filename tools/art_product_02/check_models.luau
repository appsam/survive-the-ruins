-- Same endpoint the product Scene invokes. Do not parent to the game or award inventory.
assert(game:GetService("RunService"):IsStudio() and game.PlaceId==0 and game.GameId==0)
local ps=game.Players.LocalPlayer.PlayerScripts
local lib=ps:FindFirstChild("MeshLibrary",true)
local acquire=lib.Parent.AcquireVisual
local list=lib.Parent.ProductMeshes:GetChildren()
local gui=game.Players.LocalPlayer.PlayerGui
table.sort(list,function(a,b)return a.Name<b.Name end)
task.spawn(function()
 local rows={}
 for _,def in list do
  for _,level in {"LOD0","LOD1"} do
   local k=def.Name
   local t=os.clock()
   local e={id=k,level=level,bones=0,visuals=0,surfaces=0,unsafe=0}
   local ok,m=pcall(function()return acquire:Invoke(k,if string.sub(k,1,4)=="BOT-" then .65 else 1,level) end)
   if ok and m then
    e.path=m:GetAttribute("RenderPath")
    e.lod=m:GetAttribute("ProductMeshLOD")
    e.native=m:GetAttribute("RegisteredPilot")==true
    e.source=m:GetAttribute("ProductSourceSHA")
    for _,p in m:GetDescendants() do
     if p:IsA("BasePart") and (p.CanQuery or p.CanTouch or p.CanCollide) then e.unsafe+=1 end
     if p:IsA("MeshPart") then e.visuals+=1 end
     if p:IsA("SurfaceAppearance") then e.surfaces+=1 end
     if p:IsA("Bone") then e.bones+=1 end
    end
    m:Destroy()
   else e.error=tostring(m) end
   e.ms=(os.clock()-t)*1000
   table.insert(rows,e)
   if #rows%20==0 or #rows==#list*2 then gui:SetAttribute("ModelAudit",game.HttpService:JSONEncode(rows)) end
   task.wait(.04)
  end
 end
end)
return #list
