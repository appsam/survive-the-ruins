-- Run in Client only in this unpublished review copy.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local p=game.Players.LocalPlayer
local scr=p.PlayerScripts
local root=workspace:FindFirstChild("WorldView")
local a=workspace:FindFirstChild("Art02S01")
local e=scr:FindFirstChild("Entry",true)
local z={phase=root and root:GetAttribute("Phase"),active=root and root:GetAttribute("ActiveSeconds"),humanoidHP=p.Character and p.Character.Humanoid.Health,HUD=p.PlayerGui:FindFirstChild("SurvivalHUD")~=nil,owner=p.UserId==11384580889,entry=e and e:GetAttribute("Status"),native={},S01=a and #a:GetChildren(),marker=0,facilities={}}
if a then for _,s in a:GetChildren() do if s:GetAttribute("RegisteredFrontSource") then z.marker+=1;z.alpha=s.Transparency end end end
for _,m in workspace:GetDescendants() do if m:IsA("Model") and m:GetAttribute("RegisteredPilot") then local n,b,bad=0,0,0 for _,p in m:GetDescendants() do if p:IsA("MeshPart") then n+=1; if p.CanTouch or p.CanCollide or p.CanQuery then bad+=1 end elseif p:IsA("Bone") then b+=1 end end z.native[m.Name]={meshes=n,bones=b,unsafe=bad} end end
if root and root:FindFirstChild("Entities") then for _,f in root.Entities:GetChildren() do if f:GetAttribute("FacilityId") then table.insert(z.facilities,{f.Name,f:GetAttribute("HP")}) end end end
return game.HttpService:JSONEncode(z)
