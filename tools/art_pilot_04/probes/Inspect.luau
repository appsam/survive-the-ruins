assert(game.GameId==10785089729 and game.PlaceId==134180887388155 and game:GetService('RunService'):IsStudio())
local me=game.Players.LocalPlayer
assert(me.UserId==11384580889)
local probe=workspace.Art04Probe
local out={surface={},size={},tools=0,accessories=0,colliders=0,arm={},bones=0}
local cp=game:GetService('ContentProvider')
local function state(uri)
 return {uri=uri,fetch=cp:GetAssetFetchStatus(uri).Name}
end
for _,m in probe:GetChildren() do
 local _,sz=m:GetBoundingBox()
 out.size[m.Name]=tostring(sz)
 for _,p in m:GetDescendants() do
  if p:IsA("MeshPart") then
   if p.CanCollide or p.CanQuery or p.CanTouch or not p.Anchored then out.colliders+=1 end
   local surface=p:FindFirstChildWhichIsA("SurfaceAppearance")
   local snapshot={mesh=state(p.MeshId)}
   for _,k in {"ColorMap","NormalMap","RoughnessMap","MetalnessMap","EmissiveMask"} do
    local o=surface[k.."Content"]
    if o~=Content.none then snapshot[k]=state(o.Uri) end
   end
   out.surface[p.Name]=snapshot
  elseif p:IsA("Bone") then out.bones+=1 end
 end
end
local h=me.PlayerGui.Art04HUD
for _,i in {h.Atlas,h.Detail} do
 out[i.Name]={loaded=i.IsLoaded,id=i.Image,shown=i:GetAttribute("Shown"),rect=tostring(i.ImageRectOffset),elapsed=i:GetAttribute("LoadedMs")}
end
for _,p in me.Character:GetChildren() do
 if p:IsA("Tool") then out.tools+=1 end
 if p:IsA("Accessory") then out.accessories+=1 end
end
local arm=probe["BOT-01"]:FindFirstChild("ArmR",true)
for i=1,4 do table.insert(out.arm,math.deg((arm.Transform:ToOrientation()))) task.wait(0.165) end
out.hp=me.Character.Humanoid.Health;out.speed=me.Character.Humanoid.WalkSpeed
return out
