--!strict
-- Route 08 / coastal interchange. Presentation only, on the existing v7 controls.
local run=game:GetService("RunService")
if game.GameId~=0 or game.PlaceId~=0 or not run:IsStudio() or run:IsRunMode() or not run:IsClient() then return end
local pg=game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
local hud=pg:WaitForChild("SurvivalHUD",60)
if not hud or not hud:IsA("ScreenGui") then return end
-- ContextPin is assembled after the belt and nav controls. Do not block their creation.
local pin=hud:WaitForChild("ContextPin",60)
if not pin or not pin:IsA("Frame") or not pin:WaitForChild("ContextName",10) then return end
if hud:GetAttribute("RDFinish") then return end
local rgb=Color3.fromRGB
local tar,ink,deep=rgb(10,19,21),rgb(22,36,38),rgb(26,61,63)
local patina,sea,moss=rgb(69,125,123),rgb(126,226,205),rgb(108,127,90)
local bone,sand,ochre=rgb(255,244,211),rgb(216,199,157),rgb(255,195,96)
local coral,rust=rgb(255,119,82),rgb(158,62,40)
local off,dim=UDim2.fromOffset,UDim2.new
local center=Vector2.new(.5,.5)
local links:{RBXScriptConnection}={}
local function listen(event:RBXScriptSignal,fn:()->())
	table.insert(links,event:Connect(fn))
end
local function cut(o:GuiObject,r:number)
	local c=o:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	c.CornerRadius=UDim.new(0,r)
	c.Parent=o
end
local function rim(o:GuiObject,color:Color3,width:number,alpha:number):UIStroke
	local s=o:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	s.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
	s.Color,s.Thickness,s.Transparency,s.Parent=color,width,alpha,o
	return s
end
local function part(parent:GuiObject,name:string,pos:UDim2,size:UDim2,color:Color3,z:number,angle:number?):Frame
	local f=Instance.new("Frame")
	f.Name="RD"..name
	f.Active,f.Interactable,f.Selectable=false,false,false
	f.AnchorPoint=center
	f.Size,f.Position,f.Rotation=size,pos,angle or 0
	f.BorderSizePixel,f.BackgroundColor3,f.ZIndex=0,color,z
	f.Parent=parent
	return f
end
local function finish(o:GuiObject,light:Color3,mid:Color3,shadow:Color3,angle:number)
	local g=Instance.new("UIGradient")
	g.Name="RDOxide"
	g.Color=ColorSequence.new({
		ColorSequenceKeypoint.new(0,light),ColorSequenceKeypoint.new(.22,mid),
		ColorSequenceKeypoint.new(.82,shadow),ColorSequenceKeypoint.new(1,mid)})
	g.Rotation,g.Parent=angle,o
end
local function metal(o:GuiObject)
	o.BackgroundColor3=rgb(255,255,255)
	o.BackgroundTransparency=.015
	finish(o,rgb(69,98,95),rgb(34,57,58),ink,87)
end
local function stripe(o:GuiObject,x:number,y:number,color:Color3)
	for i=0,2 do part(o,"Slash",dim(0,x+4*i,0,y),off(2,5),color,2,24) end
end
local function dye(glyph:Instance?,c:Color3)
	if not glyph then return end
	for _,line in glyph:GetChildren() do
		if line:IsA("Frame") and line.Name=="Line" then line.BackgroundColor3=c end
	end
end
local function scaleGlyph(glyph:Instance?,ratio:number)
	if not glyph or not glyph:IsA("Frame") then return end
	local s=Instance.new("UIScale")
	s.Scale,s.Parent=ratio,glyph
end

-- Twin enamel gauges. Black mullions divide the real fill, never a duplicate value.
local vitals=hud:FindFirstChild("Vitals") :: Frame
local chassis=part(vitals,"GaugeBridge",dim(.5,0,.5,0),dim(1,6,1,5),tar,0)
cut(chassis,5)
rim(chassis,patina,1,.27)
for _,name in {"HP","Hunger"} do
	local hp=name=="HP"
	local face=vitals:FindFirstChild(name.."Instrument") :: Frame
	local track=face:FindFirstChild("Track") :: Frame
	local fill=track:FindFirstChild("Fill") :: Frame
	local value=face:FindFirstChild(name) :: TextLabel
	local signal=if hp then coral else ochre
	cut(face,3)
	metal(face)
	local seal=part(face,"Seal",dim(0,13,.5,0),off(18,18),if hp then rust else deep,0,45)
	cut(seal,4)
	rim(seal,signal,1,.28)
	dye(face:FindFirstChild("Glyph"),bone)
	value.Font,value.TextSize,value.TextColor3=Enum.Font.GothamBold,15,bone
	value.Position,value.Size=off(25,0),off(35,23)
	value.TextXAlignment=Enum.TextXAlignment.Center
	track.Size,track.Position=dim(1,-67,0,9),dim(0,60,.5,-4)
	track.BackgroundColor3=tar
	rim(track,tar,1,0)
	if hp then fill.BackgroundColor3=coral end
	finish(fill,rgb(255,255,255),rgb(255,248,235),rgb(199,194,183),90)
	for i=1,4 do part(track,"Division",dim(i/5,0,.5,0),off(2,9),ink,2,12) end
	part(face,"Edge",dim(1,-3,.5,0),off(1,12),patina,2)
end

-- Marine clock. Retain Bootstrap's live sun/moon switch and its full-width failure message.
local clock=hud:FindFirstChild("Clock") :: Frame
local day=clock:FindFirstChild("Day") :: TextLabel
local time=clock:FindFirstChild("Phase") :: TextLabel
cut(clock,5)
metal(clock)
rim(clock,sand,1,.26)
local dial=part(clock,"Dial",dim(0,16,.5,0),off(23,23),tar,0)
cut(dial,12)
rim(dial,patina,1,.08)
local strip=part(clock,"TimeWindow",dim(.78,-1,.5,0),dim(.44,-4,1,-6),tar,0)
cut(strip,3)
local jamb=part(clock,"Jamb",dim(.56,-1,.5,0),dim(0,2,1,-9),patina,1)
day.Font,day.TextColor3=Enum.Font.GothamBold,bone
time.TextColor3=sea
local function clockState()
	dial.Visible,strip.Visible,jamb.Visible=day.Visible,day.Visible,day.Visible
end
listen(day:GetPropertyChangedSignal("Visible"),clockState)
clockState()
for _,x in {0,1} do
	part(clock,"Flange",dim(x,if x==0 then -2 else 2,.5,0),dim(0,4,1,-12),patina,0)
end

-- Tool keys use recessed enamel and a mechanical press tab. Original GuiButtons own input.
local tools=hud:FindFirstChild("Tools") :: Frame
for i,key in {"Bag","Facilities","Menu","Reload"} do
	local b=(if key=="Reload" then hud else tools):FindFirstChild(key) :: TextButton
	local tint=({sea,ochre,sand,ochre})[i]
	cut(b,7)
	metal(b)
	local edge=rim(b,patina,1,.08)
	local bed=part(b,"Die",dim(.5,0,.5,-1),dim(1,-8,1,-9),if i==1 then deep else ink,0)
	cut(bed,5)
	rim(bed,tar,1,0)
	local catch=part(b,"Catch",dim(.5,0,1,-3),off(15,3),tint,2)
	local glyph=b:FindFirstChild("Glyph")
	dye(glyph,if i==1 then sea else bone)
	scaleGlyph(glyph,1.12)
	for _,x in {0,1} do
		part(b,"Screw",dim(x,if x==0 then 5 else -5,0,5),off(3,2),sand,2,-30)
	end
	local function press()
		local down=b.GuiState==Enum.GuiState.Press
		bed.BackgroundColor3=if down then patina elseif i==1 then deep else ink
		edge.Color=if down or b.GuiState==Enum.GuiState.Hover then tint else patina
		catch.Size=off(if down then 24 else 15,3)
	end
	listen(b:GetPropertyChangedSignal("GuiState"),press)
end

-- The belt has a continuous backing, five recessed wells and one moving brass lock.
local belt=hud:FindFirstChild("Quickslots") :: Frame
local rail=part(belt,"Belt",dim(.5,0,.5,0),dim(1,9,1,8),tar,0)
cut(rail,6)
rim(rail,patina,1,.15)
local readout=belt:FindFirstChild("WeaponReadout") :: TextLabel
cut(readout,4)
readout.BackgroundColor3=ink
rim(readout,patina,1,.14)
for i=1,5 do
	local slot=belt:FindFirstChild("Slot"..i) :: TextButton
	local selector=slot:FindFirstChild("Selector") :: Frame
	local digit=slot:FindFirstChild("Index") :: TextLabel
	local fallback=slot:FindFirstChild("FallbackName") :: TextLabel
	local lip=slot:FindFirstChild("Lip") :: Frame
	cut(slot,3)
	local well=part(slot,"Well",dim(.5,0,.5,0),dim(1,-3,1,-4),ink,0)
	cut(well,3)
	well.BackgroundTransparency=.08
	finish(well,rgb(162,190,197),rgb(180,202,209),rgb(248,250,240),90)
	local crest=part(slot,"Bracket",dim(1,-8,0,5),off(9,2),patina,1)
	local notch=part(slot,"Fold",dim(1,-5,0,8),off(2,8),patina,1)
	local empty=part(slot,"EmptySocket",dim(.5,0,.56,0),off(9,9),ink,1,45)
	empty.BackgroundTransparency=1
	rim(empty,moss,1,.18)
	part(empty,"Pin",dim(.5,0,.5,0),off(3,3),patina,1)
	digit.Font,digit.TextSize=Enum.Font.GothamBold,12
	digit.BackgroundTransparency,digit.BackgroundColor3=.05,tar
	digit.Position,digit.Size=off(1,1),off(15,15)
	cut(digit,2)
	selector.Size,selector.Position=off(17,4),dim(.5,-8,0,-2)
	local function assigned()
		empty.Visible=slot:FindFirstChild("Art")==nil and fallback.Text==""
	end
	local function selectCell()
		local chosen=selector.Visible
		local down=slot.GuiState==Enum.GuiState.Press
		well.BackgroundColor3=if down then patina elseif chosen then rgb(57,82,78) else ink
		crest.BackgroundColor3,notch.BackgroundColor3=if chosen then ochre else patina,if chosen then ochre else patina
		lip.BackgroundColor3,lip.BackgroundTransparency=if chosen then ochre else patina,if chosen then .08 else .6
	end
	listen(selector:GetPropertyChangedSignal("Visible"),selectCell)
	listen(slot:GetPropertyChangedSignal("GuiState"),selectCell)
	listen(slot.ChildAdded,assigned)
	listen(slot.ChildRemoved,assigned)
	listen(fallback:GetPropertyChangedSignal("Text"),assigned)
	assigned()
	selectCell()
end

-- Serrated attack dial and square oxidized interaction key have different silhouettes.
for _,key in {"Action","Interact"} do
	local b=hud:FindFirstChild(key) :: TextButton
	local face=b:FindFirstChild("ThumbPlate") :: Frame
	local primary=key=="Action"
	local tint=if primary then coral else sea
	local radius=if primary then 40 else 8
	cut(b,radius)
	cut(face,if primary then 40 else 5)
	b.BackgroundColor3,b.BackgroundTransparency=if primary then rust else deep,.03
	rim(b,tar,2,0)
	rim(face,tint,1.5,.04)
	local bed=part(b,"Inlay",dim(.5,0,.5,0),dim(1,-10,1,-10),ink,0)
	cut(bed,if primary then 40 else 4)
	finish(bed,rgb(255,255,255),rgb(219,225,222),rgb(151,172,180),70)
	if primary then
		for i=0,11 do
			local a=math.rad(i*30)
			local r=.44
			part(b,"Knurl",dim(.5+math.sin(a)*r,0,.5-math.cos(a)*r,0),off(if i%3==0 then 4 else 2,4),if i%3==0 then bone else coral,2,i*30)
		end
	else stripe(b,9,4,sea) end
	local function stamp()
		dye(face:FindFirstChild("Glyph"),if primary then bone else sea)
	end
	local function push()
		bed.BackgroundColor3=if b.GuiState==Enum.GuiState.Press then tint else ink
	end
	listen(face.ChildAdded,stamp)
	listen(b:GetPropertyChangedSignal("GuiState"),push)
	stamp()
end

-- Split the actual localized prompt only when Bootstrap supplied the keyboard prefix.
local caption=pin:FindFirstChild("ContextName") :: TextLabel
cut(pin,1)
pin.Rotation=0
pin.BackgroundColor3=sea
rim(pin,tar,2,0)
local leader=pin:FindFirstChild("Leader") :: Frame
leader.BackgroundColor3=sea
leader.Size=off(15,2)
cut(caption,4)
caption.BackgroundColor3,caption.BackgroundTransparency=ink,0
rim(caption,sea,1,.08)
local keycap=part(caption,"Key",dim(0,16,.5,0),off(23,23),sea,2)
cut(keycap,3)
local function copy(parent:Frame|TextLabel,name:string,pos:UDim2,size:UDim2,color:Color3):TextLabel
	local text=Instance.new("TextLabel")
	text.Name=name
	text.Active,text.Interactable,text.Selectable=false,false,false
	text.BackgroundTransparency=1
	text.Position,text.Size=pos,size
	text.Font,text.TextColor3=Enum.Font.GothamBold,color
	text.TextScaled,text.TextWrapped=true,true
	text.ZIndex,text.Parent=3,parent
	local limit=Instance.new("UITextSizeConstraint")
	limit.MinTextSize,limit.MaxTextSize,limit.Parent=11,15,text
	return text
end
local letter=copy(keycap,"RDKeyLegend",off(2,1),dim(1,-4,1,-2),tar)
local prompt=copy(caption,"RDContext",off(31,1),dim(1,-35,1,-2),bone)
local function context()
	local action=caption.Text:match("^%[E%]%s+(.+)$")
	local split=action~=nil and #action<=18
	keycap.Visible,prompt.Visible=split,split
	caption.TextTransparency=if split then 1 else 0
	letter.Text=if split then "E" else ""
	prompt.Text=if split then action or "" else ""
end
listen(caption:GetPropertyChangedSignal("Text"),context)
context()
hud:SetAttribute("RDFinish","08")
local function disconnect()
	for _,link in links do link:Disconnect() end
	table.clear(links)
end
script.Destroying:Once(disconnect)
hud.Destroying:Once(disconnect)
