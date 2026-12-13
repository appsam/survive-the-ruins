-- In-memory QA only. No selection, entitlement, inventory or other game command.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService('RunService'):IsStudio())
local user=game.Players.LocalPlayer
local art=user.PlayerScripts.Client.art
local gui=user.PlayerGui
local renderer=require(art.DetailPortrait)
local ids={"BOT-02","BOT-03","BOT-04","BOT-05","BOT-06","ELE-01","ELE-02","ELE-03","ELE-04","ELE-05","ELE-06","ELE-09","FAC-02","FAC-03","FAC-04","FAC-05","FAC-07","FAC-08","FAC-15","FAC-16","FAC-18","FUEL-01","MAT-02","MAT-04","MAT-05","MAT-06","MAT-08","MAT-12","MEC-01","MEC-03","MEC-05","MEC-06","MEC-07","MEC-08","MEC-09","MELEE-01","MELEE-02","PRC-01","PRC-02","PRC-04","PRC-05","PRC-06","PRC-08","TOOL-01","TOOL-02","TOOL-03","TOOL-04","TOOL-05","TOOL-06","TOOL-08"}
local screen=Instance.new("ScreenGui")
screen.Name="ImageAudit02"
screen.DisplayOrder=9000
screen.Parent=gui
local frame=Instance.new("Frame")
frame.BackgroundColor3=Color3.fromRGB(38,47,48)
frame.BorderSizePixel=0
frame.Size=UDim2.fromOffset(730,276)
frame.Position=UDim2.new(.5,-365,.5,-138)
frame.Parent=screen
task.delay(90,function() if screen.Parent then screen:Destroy() end end)
task.spawn(function()
 local records={}
 for i,id in ids do
  local original=assert(art.FieldPlates:FindFirstChild(id,true))
  local page=original.Parent
  page:SetAttribute("Wanted",true)
  local limit=os.clock()+5
  repeat task.wait(.05) until page:GetAttribute("Ready") or os.clock()>limit
  local icon=original:Clone()
  icon.Parent=frame
  icon.Visible=true
  icon.AnchorPoint=Vector2.zero
  icon.Position=UDim2.fromOffset(9+49*((i-1)%10),12+50*math.floor((i-1)/10))
  icon.Size=UDim2.fromOffset(45,45)
  local old=frame:FindFirstChild("DetailSurface")
  if old then old:Destroy() end
  renderer.bind(frame,id,UDim2.fromOffset(206,206),UDim2.fromOffset(509,28),nil)
  local holder=frame:WaitForChild("DetailSurface",2)
  limit=os.clock()+2
  repeat task.wait(.05) until (holder and holder:GetAttribute("SourcePixels")) or os.clock()>limit
  table.insert(records,{id=id,page=page.Name,slot=page:GetAttribute("TilePixels"),mode=page:GetAttribute("DisplayMode"),
   source=holder and holder:GetAttribute("SourcePixels"),visible=holder and holder.SelectedPortrait.Visible})
  gui:SetAttribute("AP02Images",game.HttpService:JSONEncode(records))
 end
end)
return #ids
