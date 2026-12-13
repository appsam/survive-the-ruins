--!strict
-- RD-C01 / unpublished Studio Play. Install beside Bootstrap in Client.
-- Local textile trim only. Never parent a part to the character or alter a rig.
local run = game:GetService("RunService")
if game.GameId ~= 0 or game.PlaceId ~= 0 or not run:IsStudio() or not run:IsClient() or run:IsRunMode() then return end

local player = game:GetService("Players").LocalPlayer
local storage = game:GetService("ReplicatedStorage")
local state = require("./ClientState")
local projection = require("./Projection")
local remotes = storage:WaitForChild("CoreRemotes",30)
local event = if remotes then remotes:WaitForChild("GameplayView",30) else nil
if not event or not event:IsA("RemoteEvent") then return end

local view: projection.View? = nil
local function current(): projection.View?
	local snapshot, v = state.read(), view
	if not snapshot or not v or snapshot.runId~=v.runId or snapshot.sessionNonce~=v.sessionNonce then return nil end
	return v
end
local receive = event.OnClientEvent:Connect(function(nextView: projection.View)
	if projection.accepts(state.read(),current(),nextView) then view=nextView end
end)

local rgb, vec, rad = Color3.fromRGB, Vector3.new, math.rad
local tar, deep, sea, edge = rgb(27,42,46), rgb(18,74,78), rgb(27,118,119), rgb(81,158,149)
local rust, gold, sand = rgb(168,99,31), rgb(239,174,55), rgb(255,219,134)
local cloth, paint = Enum.Material.Fabric, Enum.Material.SmoothPlastic
local roll, taper = Enum.PartType.Cylinder, Enum.PartType.Wedge
type Piece = {part:Part, offset:CFrame}
type Cut = {torso:BasePart, sleeve:BasePart, bodySize:Vector3, armSize:Vector3, model:Model,
	body:{Piece}, arm:{Piece}, tail:Piece?, seam:Piece?, fringe:Piece?, mask:number}
local worn: Cut? = nil

local function remove()
	if worn then worn.model:Destroy(); worn=nil end
end

-- Pattern in the same R15 bind dimensions as the existing fifteen-piece outfit.
-- The two surfaces have their own anchors. Nothing spans a rotating shoulder joint.
local function cut(torso:BasePart, sleeve:BasePart, mask:number): Cut
	local model=Instance.new("Model")
	model.Name="RD_TravelerTrim"
	local suit:Cut={model=model,torso=torso,sleeve=sleeve,bodySize=torso.Size,armSize=sleeve.Size,
		body={},arm={},tail=nil,seam=nil,fringe=nil,mask=mask}
	local scale=torso.Size/vec(2,1.568,1)
	local function stitch(list:{Piece},name:string,color:Color3,material:Enum.Material,shape:Enum.PartType?,
			size:Vector3,x:number,y:number,z:number,pitch:number,yaw:number,bank:number):Piece
		local p=Instance.new("Part")
		p.Name=name
		p.Anchored=true
		p.CanCollide=false
		p.CanTouch=false
		p.CanQuery=false
		p.CastShadow=false
		p.Massless=true
		p.Material=material
		p.Color=color
		if shape then p.Shape=shape end
		p.Size=size*scale
		p.Parent=model
		local part={part=p,offset=CFrame.new(vec(x,y,z)*scale)*CFrame.Angles(rad(pitch),rad(yaw),rad(bank))}
		table.insert(list,part)
		return part
	end

	-- Rolled oilcloth collar, dark lining and a narrow sun-bleached upper welt.
	local body=suit.body
	stitch(body,"StormFold",deep,cloth,roll,vec(1.70,.46,.52),0,.757,.59,0,0,0)
	stitch(body,"FoldCrown",sea,cloth,roll,vec(1.57,.27,.35),0,.898,.64,0,0,0)
	stitch(body,"BackWelt",edge,cloth,roll,vec(1.35,.058,.064),.06,.973,.784,0,0,0)
	for _,side in {-1,1} do
		stitch(body,"Gusset",deep,cloth,nil,vec(.30,.30,1.04),.747*side,.757,.088,-8,-8*side,7*side)
		stitch(body,"CollarEdge",sea,cloth,roll,vec(.96,.15,.25),.774*side,.883,.12,-9,90-8*side,0)
	end
	stitch(body,"LapLeft",sea,cloth,roll,vec(.98,.252,.246),-.39,.703,-.50,0,10,15)
	stitch(body,"LapRight",deep,cloth,roll,vec(.91,.24,.24),.40,.701,-.50,0,-10,-15)
	stitch(body,"Pull",gold,paint,nil,vec(.17,.27,.07),-.065,.55,-.633,8,-5,12)

	-- The short pennant folds over the back, never a pack, antenna or loot prop.
	if bit32.band(mask,1)==0 then
		stitch(body,"KnotShadow",rust,cloth,roll,vec(.57,.255,.27),-.398,.899,.812,0,-14,-9)
		stitch(body,"Knot",gold,cloth,roll,vec(.49,.245,.275),-.42,.938,.849,0,-18,-12)
		stitch(body,"BiasFold",gold,cloth,nil,vec(.46,.102,.56),-.476,.86,1.038,23,-15,-7)
		stitch(body,"FoldSeam",sand,cloth,nil,vec(.066,.028,.45),-.645,.908,1.004,23,-15,-7)
		suit.tail=stitch(body,"ScarfEnd",gold,cloth,nil,vec(.43,.80,.082),0,0,0,0,0,0)
		suit.seam=stitch(body,"DyeBand",deep,cloth,nil,vec(.432,.116,.025),0,0,0,0,0,0)
		suit.fringe=stitch(body,"SplitHem",rust,cloth,taper,vec(.26,.142,.078),0,0,0,0,0,0)
	end

	-- One painted sleeve with a worn stripe. Leave the tool arm free.
	if bit32.band(mask,2)==0 then
		scale=sleeve.Size/vec(1,1.1453,1)
		local arm=suit.arm
		stitch(arm,"Yoke",tar,cloth,roll,vec(.83,.334,.924),-.145,.529,.026,0,0,7)
		stitch(arm,"WaxPanel",sea,cloth,roll,vec(.772,.293,.889),-.167,.602,.026,0,0,7)
		stitch(arm,"SignalBand",gold,paint,roll,vec(.268,.312,.909),-.278,.591,.026,0,0,7)
		stitch(arm,"WornEdge",sand,paint,roll,vec(.056,.307,.901),-.074,.616,.026,0,0,7)
		stitch(arm,"Abrasion",deep,paint,nil,vec(.099,.031,.142),-.352,.741,-.06,4,12,7)
	end
	return suit
end

local function place(pieces:{Piece},anchor:CFrame)
	for _,p in pieces do p.part.CFrame=anchor*p.offset end
end

-- Mask bit 1 suppresses trailing cloth, bit 2 suppresses the sleeve.
-- Only equipped items matter. Owning an item in the inventory is irrelevant.
local function fit(avatar:Model,v:projection.View):number
	if v.wardrobe and (v.wardrobe.equipped.PLAYER or "")~="" then return -1 end
	local mask=0
	for _,item in v.equipped do
		if item.equipSlot=="ARMOR" then return -1 end
		if item.equipSlot=="BAG" then mask=1 end
	end
	for _,child in avatar:GetChildren() do
		if child:IsA("Accessory") then
			local kind=child.AccessoryType
			if kind==Enum.AccessoryType.Neck or kind==Enum.AccessoryType.Front or kind==Enum.AccessoryType.Jacket
				or kind==Enum.AccessoryType.Sweater then return -1 end
			if kind==Enum.AccessoryType.Back then mask=bit32.bor(mask,1) end
			if kind==Enum.AccessoryType.Shoulder then mask=bit32.bor(mask,2) end
		elseif child:IsA("Tool") then mask=bit32.bor(mask,2) end
	end
	return mask
end

local age,mask=1,-1
local seen:Model?=nil
local last:projection.View?=nil
local travel=0
local draw=run.PreRender:Connect(function(dt:number)
	local avatar,v=player.Character,current()
	local hum=avatar and avatar:FindFirstChildOfClass("Humanoid")
	if not avatar or not v or not avatar.Parent or not hum or hum.Health<=0 or hum.RigType~=Enum.HumanoidRigType.R15 then
		remove();seen=nil;travel=0;return
	end
	age+=dt
	if avatar~=seen or v~=last or age>=.18 then
		age=0;seen=avatar;last=v;mask=fit(avatar,v)
	end
	if mask<0 then remove();return end
	local torso,arm=avatar:FindFirstChild("UpperTorso"),avatar:FindFirstChild("LeftUpperArm")
	if not torso or not torso:IsA("BasePart") or not arm or not arm:IsA("BasePart") then remove();return end
	local s=worn
	if not s or s.torso~=torso or s.sleeve~=arm or s.bodySize~=torso.Size or s.armSize~=arm.Size or s.mask~=mask then
		remove()
		s=cut(torso,arm,mask)
		worn=s
	end
	local root=torso.CFrame
	local a=s.tail
	local b=s.seam
	local c=s.fringe
	if a and b and c then
		local vel=torso.AssemblyLinearVelocity
		local speed=math.clamp(Vector3.new(vel.X,0,vel.Z).Magnitude/15,0,1)
		travel+=(speed-travel)*(1-math.exp(-dt*10))
		local clock=os.clock()
		local fold=CFrame.new(vec(-.54,.754,1.267)*s.bodySize/vec(2,1.568,1))
			*CFrame.Angles(rad(-12-23*travel-3*math.sin(clock*5)*travel),rad(-9),rad(-10+4*math.sin(clock*6)*travel))
		local y=s.bodySize.Y/1.568
		a.offset=fold*CFrame.new(0,-.39*y,0)
		b.offset=a.offset*CFrame.new(0,-.233*y,.048*s.bodySize.Z)
		c.offset=fold*CFrame.new(-.035*s.bodySize.X,-.85*y,0)
	end
	place(s.body,root)
	place(s.arm,arm.CFrame)
	if not s.model.Parent then s.model.Parent=workspace end
end)
script.Destroying:Connect(function()
	draw:Disconnect()
	receive:Disconnect()
	remove()
end)
