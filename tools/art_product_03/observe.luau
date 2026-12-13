assert(game.GameId==0 and game.PlaceId==0 and game.RunService:IsStudio())
local pl=game.Players.LocalPlayer
local active={}
local start=os.clock()
local rows={}
local function inspect()
 for _,m in workspace:GetDescendants() do
  if not m:IsA("Model") or not m:GetAttribute("RenderPath") and not m:GetAttribute("RegisteredPilot") then continue end
  local key=m.Name
  local row=rows[key] or {id=key,registered=m:GetAttribute("RegisteredPilot")==true,observations=0,poses={},armChanges=0,unsafe=0,parts=0}
  rows[key]=row
  row.poses[m:GetAttribute("Pose") or "-"]=true
  row.observations+=1
  if not active[m] then
   for _,p in m:GetDescendants() do
    if p:IsA("BasePart") and (p.CanCollide or p.CanQuery or p.CanTouch) then row.unsafe+=1 end
    if p:IsA("MeshPart") then row.parts+=1 end
   end
   active[m]={}
  end
  local hand=pl.Character and pl.Character:FindFirstChild("RightHand")
  if hand and (key:match("^TOOL") or key:match("^MELEE")) then
   local reach=(m:GetPivot().Position-hand.Position).Magnitude
   row.maxHand=math.max(row.maxHand or 0,reach)
   row.minHand=math.min(row.minHand or 100,reach)
  end
  local arm=m:FindFirstChild("ArmR",true)
  if arm and arm:IsA("Bone") then
   if active[m].arm and active[m].arm~=arm.Transform then row.armChanges+=1 end
   active[m].arm=arm.Transform
  end
 end
end
task.spawn(function()
 while os.clock()-start<420 and pl.Parent do
  inspect()
  pl.PlayerGui:SetAttribute("Observe03",game.HttpService:JSONEncode(rows))
  task.wait(.45)
 end
end)
return "read-only"
