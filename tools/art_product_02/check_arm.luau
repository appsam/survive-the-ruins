local n
for _,m in workspace:GetDescendants() do if m:IsA('Model') and m.Name=="BOT-01" and m:GetAttribute('RegisteredPilot') then n=m;break end end
if not n then return 'no visible worker' end
local arm=n:FindFirstChild("ArmR",true)
local last=arm.Transform
local count=0;local frames={};local poses={};local initial=n:GetPivot().Position
for i=1,55 do
 local dt=game:GetService("RunService").RenderStepped:Wait()
 table.insert(frames,dt*1000)
 poses[n:GetAttribute("Pose") or 'none']=true
 if arm.Transform~=last then count+=1 end
 last=arm.Transform
end
return game.HttpService:JSONEncode({changes=count,poses=poses,distance=(n:GetPivot().Position-initial).Magnitude,framesMs=frames,size=tostring(n:GetExtentsSize())})
