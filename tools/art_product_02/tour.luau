-- Client camera only, no relocation or simulated success.
local run=game:GetService("RunService")
assert(run:IsStudio() and game.PlaceId==0 and game.GameId==0)
local gui=game.Players.LocalPlayer.PlayerGui
local env=game.Players.LocalPlayer.PlayerScripts.Art02Environment
local cam=workspace.CurrentCamera
local prev={cam.CameraType,cam.CFrame,cam.Focus}
local key="Review02View"
local point=Vector3.zero
local range=1
local index=game.HttpService:JSONDecode(env.Art02Geometry.DistrictPool.Index.Value)
local stages={
 {"S01",-144,-168},{"S02",144,-259},{"S03",-256,179},{"S04",144,179},
 {"A01",-144,-660},{"A02",-594,-200},{"A03",-594,-650},
 {"B01",144,-660},{"B02",706,-200},{"B03",706,-650}}
local log={}
local function observe(zone,mode)
 local since=os.clock()
 local model
 local peak=0
 repeat
  task.wait(.2)
  model=workspace:FindFirstChild("Art02"..zone)
  peak=math.max(peak,game.Stats:GetTotalMemoryUsageMb())
 until (model and model:GetAttribute("Mode")==mode) or os.clock()-since>10
 local v={block=zone,requested=mode,elapsed=os.clock()-since,placeMB=peak,
    camera=tostring(cam.CFrame.Position),viewport=tostring(cam.ViewportSize),details=env:GetAttributes(),
    surfaces=0,unsafe=0,parts=0,frameMs={},draws={},triangles={}}
 if model then
  v.actual=model:GetAttribute("Mode")
  v.faces=model:GetAttribute("Triangles")
  for _,p in model:GetDescendants() do
   if p:IsA("BasePart") then
    v.parts+=1
    if p.CanCollide or p.CanQuery or p.CanTouch then v.unsafe+=1 end
   elseif p:IsA("SurfaceAppearance") then v.surfaces+=1 end
  end
 end
 for _=1,18 do
  table.insert(v.frameMs,run.RenderStepped:Wait()*1000)
  table.insert(v.draws,game.Stats.SceneDrawcallCount)
  table.insert(v.triangles,game.Stats.SceneTriangleCount)
 end
 table.insert(log,v)
 gui:SetAttribute("DistrictAudit",game.HttpService:JSONEncode(log))
end
run:UnbindFromRenderStep(key)
run:BindToRenderStep(key,Enum.RenderPriority.Last.Value+12,function()
 cam.CameraType=Enum.CameraType.Scriptable
 cam.Focus=CFrame.new(point)
 cam.CFrame=CFrame.lookAt(point+Vector3.new(11.356,22.936,11.356)*range,point)
end)
task.spawn(function()
 local ok,err=pcall(function()
  for _,row in stages do
   local id=row[1]
   point=Vector3.new(row[2],2,row[3])
   observe(id,"Optimized")
   local b=index.blocks[id].bounds
   -- Sample the approach to the opposite edge, while the original is still resident.
   local x=if row[2]<0 then b[1][1]-128 else b[1][2]+128
   point=Vector3.new(x-11.356,2,row[3])
   observe(id,"Distant")
  end
 end)
 run:UnbindFromRenderStep(key)
 cam.CameraType=prev[1];cam.CFrame=prev[2];cam.Focus=prev[3]
 gui:SetAttribute("DistrictAuditDone",if ok then "done" else tostring(err))
end)
return "camera inspection started"
