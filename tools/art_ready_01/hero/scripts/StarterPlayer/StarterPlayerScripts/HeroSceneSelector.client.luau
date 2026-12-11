-- Manual navigation in the unpublished, prepared review copy.
if not game:GetService("RunService"):IsStudio() or game.PlaceId~=0 or game.GameId~=0 then return end
local p=game.Players.LocalPlayer
local input=game:GetService("UserInputService")
local selector=Instance.new("ScreenGui")
selector.Name="HeroSceneSelector"
selector.ResetOnSpawn=false
selector.DisplayOrder=80
selector.Enabled=false
selector.Parent=p:WaitForChild("PlayerGui")
local panel=Instance.new("Frame")
panel.Position=UDim2.fromScale(.5,.5)
panel.AnchorPoint=Vector2.new(.5,.5)
panel.Size=UDim2.fromOffset(240,232)
panel.BackgroundColor3=Color3.fromRGB(32,37,37)
panel.Parent=selector
local rows=Instance.new("UIListLayout")
rows.Padding=UDim.new(0,4)
rows.Parent=panel
local function button(label,callback)
 local node=Instance.new("TextButton")
 node.Size=UDim2.new(1,0,0,42)
 node.Font=Enum.Font.GothamMedium
 node.TextSize=16
 node.TextColor3=Color3.fromRGB(244,243,236)
 node.BackgroundColor3=Color3.fromRGB(56,66,64)
 node.Text=label;node.Parent=panel
 node.Activated:Connect(function()callback(node)end)
end
local remote=game.ReplicatedStorage:WaitForChild("HeroReviewStage")
for i,label in {"01  도시 거리","02  식료품점","03  생존 기지","04  야간 전투"} do
 button(label,function(b)
  local state=remote:InvokeServer(i)
  if state.ready then selector.Enabled=false else
   b.Text=if state.reason=="SESSION_ENDED" then "Play를 다시 시작하세요" else "준비 중";task.delay(1,function() b.Text=label end)
  end
 end)
end
button("닫기",function() selector.Enabled=false end)
input.InputBegan:Connect(function(key,used)
 if not used and key.KeyCode==Enum.KeyCode.P then selector.Enabled=not selector.Enabled end
end)
