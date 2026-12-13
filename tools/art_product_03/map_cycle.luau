-- Disposable Client VM only. No server command; restore the original visual parent in all cases.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local env=game.Players.LocalPlayer.PlayerScripts.Art02Environment
local map=workspace.RuinsDistrict
local data={}
local function read(what)
 local a=env:GetAttributes()
 table.insert(data,{event=what,shapes=a.Templates,images=a.Images,masked=a.Masked,parts=a.Parts,preparing=a.Preparing,blocks=a.Resident,studioMB=game.Stats:GetTotalMemoryUsageMb(),peak=a.AtPeakParts,peakMB=a.AtPeakStudioMB})
end
local function awaitPhase(ready)
 local deadline=os.clock()+11
 repeat task.wait(.2) until (env:GetAttribute("Ready")==ready and (ready or env:GetAttribute("Parts")==0)) or os.clock()>deadline
end
local ok,why=pcall(function()
 read("prior")
 for i=1,3 do
  map.Parent=nil
  awaitPhase(false)
  read("release")
  map.Parent=workspace
  awaitPhase(true)
  read("restore")
 end
end)
if not map.Parent then map.Parent=workspace end
assert(ok,why)
return game.HttpService:JSONEncode(data)
