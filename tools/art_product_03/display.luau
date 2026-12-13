-- Temporary client display check. Models never enter a server slice or inventory.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService('RunService'):IsStudio())
local ps=game.Players.LocalPlayer.PlayerScripts
local lib=ps:FindFirstChild("MeshLibrary",true)
local acquire=lib.Parent.AcquireVisual
game.RunService:UnbindFromRenderStep("Review02View")
local o=game.Players.LocalPlayer.PlayerGui:FindFirstChild("ImageProbe02");if o then o:Destroy() end
local group=Instance.new("Folder");group.Name="LocalDisplayAudit"
local pivot=Vector3.new(200,0.2,-192)
local x,z=Vector3.new(.7071,0,-.7071),Vector3.new(.7071,0,.7071)
local report={}
local keys={"FAC-17","BOT-01","BOT-05_THEME-03","ENEMY-WALKER","ENEMY-RUNNER","ENEMY-SPITTER","ENEMY-BRUTE","ENEMY-BREAKER"}
local cam=workspace.CurrentCamera
local old=cam.CameraType
local run=game:GetService("RunService")
local function dispose()
 run:UnbindFromRenderStep("LocalDisplayAudit")
 group:Destroy()
 cam.CameraType=old
end
task.delay(24,dispose)
for i,key in keys do
 local size=if i>3 then .72 elseif i>1 then .65 else 1
 local visual=acquire:Invoke(key,size,"LOD0")
 if i<3 then task.wait(1);visual:Destroy();visual=acquire:Invoke(key,size,"LOD0") end
 local t=0
 for _,p in visual:GetDescendants() do
  if p:IsA("BasePart") then assert(not p.CanCollide and not p.CanQuery and not p.CanTouch) end
  if p:IsA("Bone") then t+=1 end
 end
 table.insert(report,{id=key,source=visual:GetAttribute("ProductSourceSHA"),lod=visual:GetAttribute("ProductMeshLOD"),native=visual:GetAttribute('RegisteredPilot')==true,bones=t})
 local at=if i<=3 then pivot+x*((i-2)*7)-z*3 else pivot+x*((i-6)*4)+z*2
 visual:PivotTo(CFrame.new(at)*CFrame.Angles(0,math.rad(-130),0))
 visual.Parent=group
end
group.Parent=workspace
run:BindToRenderStep("LocalDisplayAudit",Enum.RenderPriority.Last.Value+12,function()
 cam.CameraType=Enum.CameraType.Scriptable
 cam.CFrame=CFrame.lookAt(pivot+Vector3.new(11.356,22.936,11.356)*.8,pivot)
 cam.Focus=CFrame.new(pivot)
end)
return game.HttpService:JSONEncode(report)
