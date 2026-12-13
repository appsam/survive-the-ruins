--!strict
-- RD-D01. Client-only cues for the unpublished vertical slice.
local Run = game:GetService("RunService")
if game.GameId ~= 0 or game.PlaceId ~= 0 or not Run:IsStudio() or not Run:IsClient() or Run:IsRunMode() then return end

local player = game:GetService("Players").LocalPlayer
local pg = player:WaitForChild("PlayerGui") :: PlayerGui
local hud = pg:WaitForChild("SurvivalHUD",30)
if not hud or not hud:IsA("ScreenGui") then return end
local world = workspace:WaitForChild("WorldView",30)
if not world then return end
local actors = world:WaitForChild("Entities",30)
if not actors then return end

local ink = Color3.fromRGB(24,36,32)
local mint = Color3.fromRGB(158,226,189)
local bright = Color3.fromRGB(176,255,211)
local brass = Color3.fromRGB(246,187,97)
local ember = Color3.fromRGB(255,106,79)
local paper = Color3.fromRGB(251,238,208)
local function plate(parent:Instance,name:string,x:number,y:number,w:number,h:number,color:Color3,angle:number):Frame
	local f=Instance.new("Frame")
	f.Name=name
	f.AnchorPoint=Vector2.new(.5,.5)
	f.Position=UDim2.new(.5,x,.5,y)
	f.Size=UDim2.fromOffset(w,h)
	f.BorderSizePixel=0
	f.BackgroundColor3=color
	f.Rotation=angle
	f.Active,f.Interactable,f.Selectable=false,false,false
	f.Parent=parent
	return f
end
local layer=plate(hud,"RDSense",0,0,0,0,ink,0)
layer.Size=UDim2.fromScale(1,1)
layer.BackgroundTransparency=1
layer.Visible=false
local function marker(name:string):Frame
	local f=plate(layer,name,0,0,28,28,ink,0)
	f.BackgroundTransparency=1
	f.Visible=false
	return f
end
local function arrow(parent:Frame,y:number,color:Color3)
	local bars:{Frame}={}
	for _,side in {-1,1} do
		plate(parent,"Shadow",side*4,y,13,6,ink,side*34)
		table.insert(bars,plate(parent,"Stroke",side*4,y,11,3,color,side*34))
	end
	return bars
end
-- A brass bearing carries the same small supply case as its mint in-world pin.
local supply=marker("Supply")
local needle=plate(supply,"Bearing",0,0,1,1,ink,0)
needle.BackgroundTransparency=1
local pointer=arrow(needle,-18,brass)
local case=plate(supply,"Case",0,0,26,20,ink,0)
local lid=plate(case,"Lid",0,-5,21,4,brass,0)
local body=plate(case,"Box",0,3,21,8,brass,0)
plate(case,"StrapLeft",-7,3,2,8,ink,0)
plate(case,"StrapRight",7,3,2,8,ink,0)
plate(case,"Latch",0,-1,6,6,ink,0)
plate(case,"Clasp",0,-1,3,3,paper,0)
-- Anchor-relative options. Keep the case upright and turn only its pointer.
local pinOffsets={
	Vector2.new(0,-36),Vector2.new(-29,-22),Vector2.new(29,-22),
	Vector2.new(-37,0),Vector2.new(37,0),Vector2.new(-28,25),Vector2.new(28,25),
	Vector2.new(0,38),Vector2.new(-45,35),Vector2.new(45,35),Vector2.new(0,58),
}
local pinChoice=1
local pinSite:Instance?=nil
local receipt=marker("Received")
for _,side in {-1,1} do
	plate(receipt,"Back",0,0,17,6,ink,if side==1 then 0 else 90)
	plate(receipt,"Glint",0,0,14,3,mint,if side==1 then 0 else 90)
end
local function threatMark()
	local ring=marker("Threat")
	local tip=arrow(ring,-3,ember)
	local echo=plate(ring,"Closing",0,6,1,1,ink,0)
	echo.BackgroundTransparency=1
	arrow(echo,0,paper)
	return {ring=ring,tip=tip,echo=echo}
end
local marks={threatMark(),threatMark()}
local links:{RBXScriptConnection}={}
local function count():number
	local n=player:GetAttribute("RDPickup")
	return if type(n)=="number" and n>=0 and n%1==0 then n else 0
end
local last=count()
local receivedAt=-math.huge
table.insert(links,player:GetAttributeChangedSignal("RDPickup"):Connect(function()
	local n=count()
	if n>last and world:GetAttribute("Phase")=="ACTIVE" then receivedAt=os.clock() end
	last=n
end))

type Anchor=BasePart | Model
local target:Anchor?=nil
local indexed:Instance?=nil
local key:string?=nil
local retryAt,misses=0,0
local function validSite(part:Instance,id:string):boolean
	return part:GetAttribute("LootSiteId")==id and part:GetAttribute("CandidateKind")~="Recovery"
		and not part:GetAttribute("RecoverySiteId")
end
local function findSite(now:number):Anchor?
	local id=player:GetAttribute("RDGuideId")
	local name=workspace:GetAttribute("ActiveMapName")
	local map=if type(name)=="string" then workspace:FindFirstChild(name) else nil
	if not map or type(id)~="string" or id=="" then target,key=nil,nil;return nil end
	if map~=indexed or key~=id then indexed,key,target,retryAt,misses=map,id,nil,0,0 end
	local prior=target
	if prior and prior:IsDescendantOf(map) and validSite(prior,id) then return prior end
	target=nil
	if now<retryAt or misses>=3 then return nil end
	retryAt=now+1
	misses+=1
	-- Only resolve an explicitly selected site. Outdoor IDs are also the instance name.
	local exact=map:FindFirstChild(id,true)
	if exact and (exact:IsA("Model") or exact:IsA("BasePart")) and validSite(exact,id) then
		target=exact
	else
		for _,part in map:GetDescendants() do
			if (part:IsA("Model") or part:IsA("BasePart")) and validSite(part,id) then target=part;break end
		end
	end
	if target then misses=0 end
	return target
end

local ray=RaycastParams.new()
ray.RespectCanCollide=true
local function clear(character:Model,origin:Vector3,at:Vector3,part:Instance):boolean
	ray.FilterDescendantsInstances={character,part}
	return (at-origin).Magnitude<.01 or workspace:Raycast(origin,at-origin,ray)==nil
end
type Track={part:BasePart,at:Vector3,range:number,closingUntil:number}
local closest:{Track}={}
local tracks:{[BasePart]:Track}={}
local candidates:{Track}={}
local siteAt:Vector3?=nil
local siteClear=false
local nextSound=0
local voice:Sound?=nil
local function gain(key:string):number
	local v=pg:GetAttribute(key)
	return if type(v)=="number" then math.clamp(v,0,1)^2 else 1
end
local function hush()
	if voice then voice:Destroy();voice=nil end
end
local function scan(character:Model,origin:Vector3,now:number)
	local site=findSite(now)
	siteAt=nil
	if site then
		local at:Vector3
		if site:IsA("Model") then
			local center=site:GetBoundingBox().Position
			at=Vector3.new(center.X,3,center.Z)
		else at=site.Position+Vector3.yAxis end
		siteAt=at
		siteClear=clear(character,origin,at,site)
	end
	table.clear(candidates)
	table.clear(closest)
	for _,part in actors:GetChildren() do
		if not part:IsA("BasePart") or not (part.Name:match("^ENEMY%-") or part.Name:match("^BOSS%-")) then continue end
		local hp=part:GetAttribute("HP")
		if type(hp)~="number" or hp<=0 then continue end
		local at=part.Position
		local delta=origin-at
		local range=delta.Magnitude
		if range>22 or range<.1 then continue end
		local t=tracks[part]
		if not t then
			t={part=part,at=at,range=range,closingUntil=0}
		else
			-- Require motion by the actor as well as a closing gap. Never infer a hit.
			if (at-t.at):Dot(delta.Unit)>.12 and range<t.range-.08 and (at-t.at).Magnitude<5 then
				t.closingUntil=now+.42
			elseif range>t.range+.2 then t.closingUntil=0 end
			t.at,t.range=at,range
		end
		table.insert(candidates,t)
	end
	table.clear(tracks)
	table.sort(candidates,function(a,b) return a.range<b.range end)
	for index,t in candidates do
		if index>6 then break end
		tracks[t.part]=t
		if clear(character,origin,t.at,t.part) then
			table.insert(closest,t)
			if #closest==2 then break end
		end
	end
	local first=closest[1]
	local volume=.28*gain("Content05MasterVolume")*gain("Content05AmbientVolume")
	if voice and (now>=nextSound-3.65 or not first or voice.Parent~=first.part or volume==0) then hush() end
	if first and now<first.closingUntil and first.range<14 and now>=nextSound and volume>0 then
		nextSound=now+4
		local s=Instance.new("Sound")
		s.Name="RDApproach"
		s.SoundId="rbxasset://sounds/action_footsteps_plastic.mp3"
		s.PlaybackSpeed=.78
		s.RollOffMinDistance,s.RollOffMaxDistance=28,58
		s.Volume=volume
		s.Parent=first.part
		voice=s
		s:Play()
	end
end

-- All points are local to the existing safe-inset HUD. Never move action controls.
local occupied:{Vector2}={}
local controls:{Instance}={}
local function free(p:Vector2):boolean
	local size=layer.AbsoluteSize
	if p.X<26 or p.X>size.X-26 or p.Y<30 or p.Y>size.Y-32 then return false end
	if p.Y>size.Y-132 and (p.X<146 or p.X>size.X-155) then return false end
	for _,q in occupied do if (p-q).Magnitude<44 then return false end end
	for _,obj in controls do
		if obj==layer or not obj:IsA("GuiObject") or not obj.Visible then continue end
		if obj:IsA("TextLabel") and obj.Text=="" then continue end
		local d=p-(obj.AbsolutePosition-layer.AbsolutePosition)
		local pad=if obj.Name=="Quickslots" or obj.Name=="Tools" then 52 else 24
		if math.abs(d.X-obj.AbsoluteSize.X*.5)<obj.AbsoluteSize.X*.5+pad and math.abs(d.Y-obj.AbsoluteSize.Y*.5)<obj.AbsoluteSize.Y*.5+pad then return false end
		if obj.Name=="ContextPin" and math.abs(d.X)<164 and math.abs(d.Y)<43 then return false end
	end
	return true
end
local function place(f:Frame,p:Vector2)
	f.Position=UDim2.fromOffset(math.round(p.X),math.round(p.Y))
	f.Visible=true
	table.insert(occupied,p)
end
local function bearing(camera:Camera,delta:Vector3):Vector2
	local v=camera.CFrame:VectorToObjectSpace(Vector3.new(delta.X,0,delta.Z))
	local d=Vector2.new(v.X,-v.Y)
	return if d.Magnitude>.001 then d.Unit else Vector2.new(0,-1)
end
local function angle(d:Vector2):number return math.deg(math.atan2(d.X,-d.Y)) end
local function paint(camera:Camera,origin:Vector3,now:number)
	local function project(at:Vector3):(Vector2,boolean)
		local pt,on=camera:WorldToScreenPoint(at)
		return Vector2.new(pt.X,pt.Y)-layer.AbsolutePosition,on and pt.Z>0
	end
	local center=project(origin)
	local radius=math.clamp(layer.AbsoluteSize.Y*.21,56,115)
	table.clear(occupied)
	local age=now-receivedAt
	if not siteAt and #closest==0 and age>=.52 then return end
	controls=hud:GetChildren()
	if age<.52 then
		local at=center+Vector2.new(21,-27-32*age)
		if free(at) then place(receipt,at) end
	end
	for i,t in closest do
		local hp=t.part:GetAttribute("HP")
		if t.part.Parent~=actors or type(hp)~="number" or hp<=0 then continue end
		local m=marks[i]
		local d=bearing(camera,t.at-origin)
		local _,on=project(t.at)
		local near=t.range<8
		local closing=t.closingUntil>now
		for _,bar in m.tip do bar.BackgroundColor3=if near then ember else brass end
		m.echo.Visible=closing
		m.ring.Rotation=angle(d)
		local base=if on then radius*(.56+.39*t.range/22) else radius*1.27
		if closing then base-=3*math.sin(now*10) end
		for _,r in {base,base+46,base-46} do
			local at=center+d*r
			if r>=39 and free(at) then place(m.ring,at);break end
		end
	end
	local site=target
	local at=siteAt
	if not at or not site or not site.Parent or not key or player:GetAttribute("RDGuideId")~=key or not validSite(site,key) then return end
	local distance=(at-origin).Magnitude
	if distance<10 and siteClear then return end -- Bootstrap owns the near interaction.
	local anchor,on=project(at)
	if on then
		if not siteClear then return end
		if site~=pinSite then pinChoice,pinSite=1,site end
		-- Prefer the last valid position, so a few pixels of camera lag do not flip the pin.
		for i=0,#pinOffsets do
			local choice=if i==0 then pinChoice else i
			if i>0 and choice==pinChoice then continue end
			local offset=pinOffsets[choice]
			local spot=anchor+offset
			if (spot-center).Magnitude<40 or not free(spot) then continue end
			pinChoice=choice
			needle.Rotation=if choice==1 then 180 else angle(Vector2.new(-offset.X,-offset.Y))
			lid.BackgroundColor3,body.BackgroundColor3=paper,bright
			for _,bar in pointer do bar.BackgroundColor3=bright end
			place(supply,spot)
			break
		end
	else
		local d=bearing(camera,at-origin)
		needle.Rotation=angle(d)
		lid.BackgroundColor3,body.BackgroundColor3=brass,brass
		for _,bar in pointer do bar.BackgroundColor3=brass end
		for _,r in {radius*1.42,radius*.98,radius*1.85} do
			local pos=center+d*r
			if free(pos) then place(supply,pos);break end
		end
	end
end

local sampleAt,paintAt=0,0
local subject:BasePart?=nil
local function stop()
	layer.Visible=false
	table.clear(controls)
	subject=nil
	pinSite=nil
	target,siteAt=nil,nil
	table.clear(closest)
	table.clear(tracks)
	table.clear(candidates)
	hush()
end
table.insert(links,Run.Heartbeat:Connect(function()
	local now=os.clock()
	if now<paintAt then return end
	paintAt=now+1/24
	local character=player.Character
	local root=if character then character:FindFirstChild("HumanoidRootPart") else nil
	local camera=workspace.CurrentCamera
	local panel=hud:FindFirstChild("Panel")
	if not character or not root or not root:IsA("BasePart") or not camera or not hud.Enabled
		or world:GetAttribute("Phase")~="ACTIVE" or player:GetAttribute("RDBusy")==true
		or (panel and panel:IsA("GuiObject") and panel.Visible) then
		if subject then stop() end
		paintAt=now+.12
		return
	end
	if root~=subject then stop();subject=root;sampleAt=0;retryAt,misses=0,0 end
	if now>=sampleAt then
		sampleAt=now+.125
		scan(character,root.Position,now)
	end
	for _,m in marks do m.ring.Visible=false end
	supply.Visible,receipt.Visible=false,false
	paint(camera,root.Position,now)
	layer.Visible=#occupied>0
end))
local function cleanup()
	for _,link in links do link:Disconnect() end
	stop()
	layer:Destroy()
end
table.insert(links,hud.Destroying:Once(cleanup))
table.insert(links,script.Destroying:Once(cleanup))
