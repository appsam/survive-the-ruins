-- Unpublished Studio only. Synthetic visual sequence, real client renderer, no commands or server writes.
local run=game:GetService("RunService")
assert(run:IsStudio() and game.PlaceId==0 and game.GameId==0 and run:IsClient())
local http=game:GetService('HttpService')
local localPlayer=game:GetService("Players").LocalPlayer
local here=localPlayer.Character.HumanoidRootPart.Position
local world=workspace.WorldView.Entities
local folder=workspace:WaitForChild("Content05LocalArt")
assert(not workspace:FindFirstChild("MotionSequence"))
local out=Instance.new("StringValue");out.Name="MotionSequence";out.Parent=workspace
local cam=workspace.CurrentCamera
local base=Vector3.new(here.X-4,3,here.Z-4)
local side=Vector3.new(1,0,-1).Unit
local front=Vector3.new(1,0,1).Unit
local markers={}
for i,k in {"BOT-01","ENEMY-WALKER","ENEMY-RUNNER","ENEMY-BRUTE"} do
 local p=Instance.new('Part')
 p.Name=k;p.Anchored=true;p.CanTouch=false;p.CanCollide=false;p.CanQuery=false;p.Transparency=1
 p.Position=base+side*((i-2.5)*3.75)-front*6
 p:SetAttribute('HP',60);if i>1 then p:SetAttribute("VisualAction","ATTACK") end;p:SetAttribute("ActionSequence",0)
 p:SetAttribute("EntityId","qa:"..i);p:SetAttribute("VisualAt",0)
 p.Parent=world;markers[i]=p
end
local report={fixture=true,source="Studio localhost synthetic markers and real client renderer",frames={},models={},sound={},cues={}}
local function capture()
 run:BindToRenderStep("QA_Dolly",Enum.RenderPriority.Camera.Value+8,function()
  cam.CFrame=CFrame.lookAt(base+front*17+Vector3.yAxis*4.8,base-Vector3.yAxis*.25)
 end)
 task.wait(2)
 local start=os.clock()
 local updated=-1
 local last=0
 repeat
  run.Heartbeat:Wait()
  local t=os.clock()-start
  local at=math.floor(t*5)/5
  if at~=updated then
   updated=at
   for i,p in markers do
    local approach=math.clamp((at-1.8)/2,0,1)
    local lateral=math.clamp((at-3.8)/1.2,0,1)
    local turn=math.clamp((at-5)/1,0,1)
    local offset=if i==3 then 2.4 else 0
    p.Position=base+side*((i-2.5)*3.75+lateral*2-1)+front*(-6+approach*(8+offset)+turn*1)
    p:SetAttribute("VisualAt",at)
    if i==1 then
     p:SetAttribute("Activity",if at>=9 then "CHARGING" elseif at>=7 then "DELIVERING" elseif at>=5 then "WORKING" else "MOVING")
     continue
    end
    if at>=7 then p:SetAttribute("ActionSequence",1) end
    if at>=8.4 then p:SetAttribute('HP',42) end
    if at>=9.4 then p:SetAttribute("ActionSequence",2) end
    if at>=10.6 then p:SetAttribute('HP',0) end
   end
  end
  if t-last>.024 then
   last=t
   local f={math.round(t*1000)}
   local hud=localPlayer.PlayerGui:FindFirstChild("RDSense",true)
   if hud then
    for _,v in hud:GetChildren() do
     if v:IsA("GuiObject") and v.Visible then table.insert(report.cues,{f[1],v.Name}) end
    end
   end
   for i,p in markers do
    local s=p:FindFirstChild("RDApproach")
    if s then table.insert(report.sound,{f[1],i,s.IsLoaded,s.Playing,math.round(s.PlaybackLoudness*100)/100}) end
   end
   for _,m in folder:GetChildren() do
    local id=m:GetAttribute("EntityId")
    if typeof(id)~='string' or not id:match("^qa:") then continue end
    local bone=m:FindFirstChild("ArmR",true)
    local head=m:FindFirstChild("Head",true)
    local left=m:FindFirstChild("Left",true)
    local function angle(b)
      return if b and b:IsA('Bone') then math.round(math.deg(b.Transform:ToOrientation())*100)/100 else -999
    end
    local mesh=m:FindFirstChildWhichIsA("MeshPart",true)
    local cf=m:GetPivot()
    if not report.models[id] then
     report.models[id]={m.Name,m:GetAttribute("RenderPath"),m:GetAttribute("AssetMeshId"),m:GetAttribute("BindCount"),mesh and tostring(cf:ToObjectSpace(mesh.CFrame)) or ""}
    end
    table.insert(f,{id,m:GetAttribute("Pose"),angle(bone),angle(head),angle(left),math.round(cf.X*100),math.round(cf.Z*100),math.round(cf.LookVector.X*100)})
   end
   table.insert(report.frames,f)
  end
 until t>11.24
end
task.spawn(function()
 local ok,msg=pcall(capture)
 run:UnbindFromRenderStep("QA_Dolly")
 for _,p in markers do p:Destroy() end
 report.ok=ok;report.message=tostring(msg)
 out.Value=http:JSONEncode(report)
end)
return 'started'
