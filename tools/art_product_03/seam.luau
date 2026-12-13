-- Camera sweep across district seam, in a separate QA Play. No changes to the Run.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local gui=game.Players.LocalPlayer.PlayerGui
local env=game.Players.LocalPlayer.PlayerScripts.Art02Environment
local cam=workspace.CurrentCamera
local old=cam.CameraType
local rs=game:GetService("RunService")
local key="DistrictSweep02"
local begin=os.clock()
local t=0
local log={}
local last=-1
rs:BindToRenderStep(key,Enum.RenderPriority.Last.Value+59,function()
 t=os.clock()-begin
 local f=math.clamp((t-3)/16,0,1)
 local focus=Vector3.new(-143+287*f,2,-182)
 cam.CameraType=Enum.CameraType.Scriptable
 cam.CFrame=CFrame.lookAt(focus+Vector3.new(11.356,22.936,11.356)*2.6,focus)
 cam.Focus=CFrame.new(focus)
 if t-last>.24 then
  local resident={}
  local count=0
  for _,v in workspace:GetChildren() do
   if v.Name:sub(1,5)=="Art02" then resident[v.Name]=v:GetAttribute("Mode");count+=1 end
  end
  table.insert(log,{time=t,p=focus.X,draw=game.Stats.SceneDrawcallCount,tris=game.Stats.SceneTriangleCount,mb=game.Stats:GetTotalMemoryUsageMb(),count=count,visible=resident,prep=env:GetAttribute("Preparing"),visibleParts=env:GetAttribute("Visible"),templates=env:GetAttribute("Templates"),images=env:GetAttribute("Images"),hidden=env:GetAttribute("Masked"),rgba=env:GetAttribute("RGBABytes"),peak=env:GetAttribute("PeakParts")})
  last=t
 end
 if t>24 then
  rs:UnbindFromRenderStep(key)
  cam.CameraType=old
  gui:SetAttribute("SeamResult",game.HttpService:JSONEncode(log))
 end
end)
return "sweep"
