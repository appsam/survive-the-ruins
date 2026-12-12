local user=game.Players.LocalPlayer
assert(game:GetService("RunService"):IsStudio() and game.PlaceId==134180887388155 and game.GameId==10785089729 and user.UserId==11384580889)
local rs=game:GetService("ReplicatedStorage")
local f=rs.ArtPilot04
local select= require(f.Selection)
local lazy=require(f.LazyImage)
local fetch=require(f.ImageFetch)
local binding=require(f.PilotBindings)
local registry=require(f.Registry)
local old=workspace.Art04Probe["BOT-01"]
local mesh=old:FindFirstChildOfClass("MeshPart")
local cam=workspace.CurrentCamera
local start=cam.CFrame
local target=user.Character.HumanoidRootPart.Position
local stats=game:GetService("Stats")
local results={frames={},events={},prior=old.Parent~=nil}
local function pose(distance,desired,received,ready)
 cam.CFrame=CFrame.lookAt(target+Vector3.new(0,6,distance),target)
 local accept=select.replace(true,true,if ready then "GLB_MESHPART" else "NATIVE_PROXY",ready,desired,received)
 task.wait(0.4)
 local n=0
 for _,p in workspace.Art04Probe:GetDescendants() do if p:IsA("MeshPart") then n+=1 end end
 table.insert(results.frames,{studs=distance,desired=desired,received=received,accepted=accept,retained=old.Parent~=nil and mesh.Transparency<1,meshCount=n,mb=stats:GetTotalMemoryUsageMb()})
end
pose(19,"LOD0","LOD0",true)
pose(54,"LOD1","LOD0",false)
pose(19,"LOD0","LOD0",true)
cam.CFrame=start
local targetGui=user.PlayerGui.Art04HUD
local oldImage=targetGui.Detail.Image
local trial=lazy.new({
 resolve=function(id)
  local x=binding[id]
  return x and x.detail and "rbxassetid://"..registry.rows[x.detail].assetId or nil
 end,
 after=fetch.after,
 fetch=function(uri,done)
  if uri==oldImage then
    task.delay(0.46,function() table.insert(results.events,"injected-late");done(true) end)
    return function() end
  end
  return fetch.fetch(uri,done)
 end,
 showSlot=function(id)
   if id then targetGui.Detail.Visible=false;table.insert(results.events,"slot-"..id) end
 end,
 showDetail=function(id,uri)
   table.insert(results.events,"ready-"..id)
   targetGui.Detail.Image=uri
   targetGui.Detail.Visible=true
 end
},0.19)
trial.selectItem("FAC-01")
task.wait(0.29)
results.atTimeout={detail=targetGui.Detail.Visible,slot=targetGui.Atlas.Visible and targetGui.Atlas.IsLoaded}
trial.selectItem("BOT-01")
task.wait(0.65)
results.after={shown=targetGui.Detail.Visible,latest=targetGui.Detail.Image,loaded=targetGui.Detail.IsLoaded}
trial.close()
targetGui.Choose:Fire("BOT-01")
return results
