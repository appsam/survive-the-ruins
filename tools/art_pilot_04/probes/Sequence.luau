local rs=game:GetService("RunService")
local me=game.Players.LocalPlayer
assert(rs:IsStudio() and me.UserId==11384580889 and game.GameId==10785089729 and game.PlaceId==134180887388155)
local hud=me.PlayerGui.Art04HUD
local origin=me.Character.HumanoidRootPart.Position
local cam=workspace.CurrentCamera
local samples={}
local angles={}
local out={startMB=game:GetService("Stats"):GetTotalMemoryUsageMb(),selections={},frameBatches={},size=tostring(cam.ViewportSize)}
local arm=workspace.Art04Probe["BOT-01"]:FindFirstChild("ArmR",true)
local function phase(label,id,at,focus,length)
 if id then hud.Choose:Fire(id) end
 local begin=os.clock()
 local from=cam.CFrame
 local to=CFrame.lookAt(origin+at,origin+focus)
 local frame={}
 repeat
  local dt=rs.RenderStepped:Wait()
  local t=math.min(1,(os.clock()-begin)/length)
  cam.CFrame=from:Lerp(to,t*t*(3-2*t))
  table.insert(frame,dt*1000);table.insert(samples,dt*1000)
  table.insert(angles,math.deg((arm.Transform:ToOrientation())))
 until os.clock()-begin>=length
 table.sort(frame)
 local d=hud.Detail
 table.insert(out.selections,{label=label,detail=d.Image,loaded=d.IsLoaded,slot=hud.Atlas.Image,
  rect=tostring(hud.Atlas.ImageRectOffset),loadMs=if d.Image~="" then d:GetAttribute("LoadedMs") else nil,
  mb=game:GetService("Stats"):GetTotalMemoryUsageMb()})
 table.insert(out.frameBatches,{label=label,frames=#frame,p95=frame[math.ceil(#frame*0.95)]})
end
phase("overview",nil,Vector3.new(0,3,21),Vector3.new(0,0,-1),1)
phase("rover","BOT-01",Vector3.new(6,1,9),Vector3.new(5,-0.4,0),1.65)
phase("unknown","NOT_REGISTERED",Vector3.new(2,2,12),Vector3.new(1,0,0),0.52)
phase("generator","FAC-01",Vector3.new(-6,1,9),Vector3.new(-5,-0.6,0),1.65)
phase("wall",nil,Vector3.new(-8,7,32),Vector3.new(0,1,-8),1.5)
hud.Choose:Fire("BOT-01")
phase("latest-wins","FAC-01",Vector3.new(-3,3,17),Vector3.new(0,0,-1),1.6)
table.sort(samples);table.sort(angles)
out.frames=#samples;out.p50=samples[math.ceil(#samples*0.5)];out.p95=samples[math.ceil(#samples*0.95)]
out.arm={angles[1],angles[#angles]}
out.tool=me.Character:FindFirstChild("PilotHandleCheck")~=nil
out.accessory=me.Character:FindFirstChildOfClass("Accessory")~=nil
out.grip=me.Character.RightHand:FindFirstChild("RightGrip")~=nil
out.hp=me.Character.Humanoid.Health;out.speed=me.Character.Humanoid.WalkSpeed
return out
