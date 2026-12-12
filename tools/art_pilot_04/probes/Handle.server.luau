local Players=game:GetService("Players")
local owner=Players:GetPlayerByUserId(11384580889)
assert(game:GetService("RunService"):IsStudio() and game.GameId==10785089729 and game.PlaceId==134180887388155 and owner and #Players:GetPlayers()==1)
assert(not workspace:FindFirstChild("Art04Probe") and not owner.Character:FindFirstChildOfClass("Tool"))
local hum=owner.Character.Humanoid
local tool=Instance.new("Tool")
tool.Name="PilotHandleCheck"
tool.CanBeDropped=false
local handle=Instance.new("Part")
handle.Name="Handle"
handle.Size=Vector3.new(0.48,0.78,0.24)
handle.Color=Color3.fromRGB(56,156,176)
handle.Massless=true;handle.CanCollide=false;handle.CanTouch=false;handle.CanQuery=false
handle.Parent=tool
tool.Parent=owner.Backpack;hum:EquipTool(tool)
task.wait(0.3)
return {serverSawVisual=workspace:FindFirstChild("Art04Probe")~=nil,tool=tool.Parent==owner.Character,grip=owner.Character.RightHand:FindFirstChild("RightGrip")~=nil,hp=hum.Health,speed=hum.WalkSpeed}
