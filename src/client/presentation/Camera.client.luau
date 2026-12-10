--!strict
local Players=game:GetService("Players")
local Run=game:GetService("RunService")
local Input=game:GetService("UserInputService")
local Geometry=require("./PresentationMath")

local player=Players.LocalPlayer
local pitch=math.rad(55)
local horizon=Vector3.new(1,0,1).Unit
local side=Vector3.new(horizon.Z,0,-horizon.X)
local eye=horizon*math.cos(pitch)+Vector3.yAxis*math.sin(pitch)
local distance=28
local subject:BasePart?=nil
local focus:Vector3?=nil
local group:Instance?=nil
local floors:{[BasePart]:Model}={}
local scans:{RBXScriptConnection}={}
local inside:Model?=nil
local roof:{BasePart}={}
local wallParts:{BasePart}={}
local trim:{[BasePart]:{BasePart}}={}
local hidden:{[BasePart]:number}={}
local nextScan=0
local dirty=true
local houseListeners:{RBXScriptConnection}={}
local wallNames={FrontPier=true,RearWall=true,SideWall=true,Lintel=true}
local function disconnect(connections)
	for _,c in connections do c:Disconnect() end
	table.clear(connections)
end
local function restore(wanted:{[BasePart]:boolean})
	for p,old in hidden do
		if not wanted[p] then p.LocalTransparencyModifier=old;hidden[p]=nil end
	end
	for p in wanted do
		if hidden[p]==nil then hidden[p]=p.LocalTransparencyModifier;p.LocalTransparencyModifier=1 end
	end
end
local function selected():Instance?
	local name=workspace:GetAttribute("ActiveMapName")
	return (if type(name)=="string" then workspace:FindFirstChild(name) else nil)
		or workspace:FindFirstChild("RuinsDistrict") or workspace:FindFirstChild("DEV-PROTO-07")
end
local function index(folder:Instance?)
	disconnect(scans)
	table.clear(floors)
	group=folder
	if not folder then return end
	local function add(inst:Instance)
		local b=inst.Parent
		if inst.Name=="Floor" and inst:IsA("BasePart") and b and b:IsA("Model") and b.Parent==folder then
			floors[inst]=b
		end
	end
	for _,b in folder:GetChildren() do local floor=b:FindFirstChild("Floor");if floor then add(floor) end end
	table.insert(scans,folder.DescendantAdded:Connect(add))
	table.insert(scans,folder.DescendantRemoving:Connect(function(p)
		if p:IsA("BasePart") then floors[p]=nil end
	end))
end
local function currentBuilding(root:Vector3):Model?
	local map=selected()
	local folder=if map then map:FindFirstChild("Buildings") else nil
	if folder~=group then index(folder) end
	for floor,b in floors do
		local p=floor.CFrame:PointToObjectSpace(root)
		if math.abs(p.X)<floor.Size.X/2-.1 and math.abs(p.Z)<floor.Size.Z/2-.1 and p.Y>=0 and p.Y<12 then return b end
	end
	return nil
end
local function gap(point:Vector3,p:BasePart):number
	local d=p.CFrame:PointToObjectSpace(point):Abs()-p.Size*.5
	return Vector3.new(math.max(d.X,0),math.max(d.Y,0),math.max(d.Z,0)).Magnitude
end
local function classify(model:Model?)
	table.clear(roof);table.clear(wallParts);table.clear(trim)
	if not model then return end
	local accessories={}
	for _,p in model:GetChildren() do
		if p:IsA("BasePart") then
			if string.find(p.Name,"Roof",1,true) then table.insert(roof,p)
			elseif wallNames[p.Name] then table.insert(wallParts,p);trim[p]={}
			elseif p.Name~="Floor" and p.Name~="EntryApron" and not p.CanCollide then table.insert(accessories,p) end
		end
	end
	for _,p in accessories do
		local nearest:BasePart?=nil
		local best=2.25
		for _,wall in wallParts do
			local d=gap(p.Position,wall)
			if d<best then best=d;nearest=wall end
		end
		if nearest then table.insert(trim[nearest],p) end
	end
end
local function obstructs(p:BasePart,from:Vector3,to:Vector3):boolean
	local o=p.CFrame:PointToObjectSpace(from)
	local d=p.CFrame:VectorToObjectSpace(to-from)
	local s=p.Size*.5
	return Geometry.crosses(o.X,o.Y,o.Z,d.X,d.Y,d.Z,s.X,s.Y,s.Z)
end
local function enter(b:Model?)
	disconnect(houseListeners)
	restore({})
	inside=b
	dirty=true
	if b then
		local function invalidate() dirty=true end
		table.insert(houseListeners,b.ChildAdded:Connect(invalidate))
		table.insert(houseListeners,b.ChildRemoved:Connect(invalidate))
	end
end
Input.InputChanged:Connect(function(i,processed)
	if not processed and i.UserInputType==Enum.UserInputType.MouseWheel then distance=math.clamp(distance-2*i.Position.Z,18,40) end
end)
local pinchStart=28
Input.TouchPinch:Connect(function(_,scale,_,state,processed)
	if processed then return end
	if state==Enum.UserInputState.Begin then pinchStart=distance
	elseif state==Enum.UserInputState.Change and scale>0 then distance=math.clamp(pinchStart/scale,18,40) end
end)
Run:BindToRenderStep("STRQuarterView",Enum.RenderPriority.Camera.Value+1,function(dt)
	local camera=workspace.CurrentCamera
	local char=player.Character
	local hum=if char then char:FindFirstChildOfClass("Humanoid") else nil
	local root=if hum then hum.RootPart else nil
	if not camera or not root then
		if inside then enter(nil) end
		subject,focus=nil,nil
		return
	end
	local target=root.Position+Vector3.yAxis
	local at=if subject==root and focus then focus:Lerp(target,1-math.exp(-18*dt)) else target
	subject,focus=root,at
	camera.CameraType=Enum.CameraType.Scriptable
	camera.Focus=CFrame.new(at)
	camera.CFrame=CFrame.lookAt(at+eye*distance,at)
	if os.clock()>=nextScan then
		nextScan=os.clock()+.075
		local b=currentBuilding(root.Position)
		if b~=inside then enter(b) end
	end
	if not inside then return end
	if dirty then classify(inside);dirty=false end
	local wanted={}
	for _,p in roof do wanted[p]=true end
	for _,p in wallParts do
		for _,offset in {-1,0,1} do
			if obstructs(p,camera.CFrame.Position,root.Position+side*offset) then
				wanted[p]=true
				for _,deco in trim[p] do wanted[deco]=true end
				break
			end
		end
		for _,deco in trim[p] do
			if not wanted[deco] and obstructs(deco,camera.CFrame.Position,root.Position) then wanted[deco]=true end
		end
	end
	restore(wanted)
end)
script.Destroying:Connect(function()
	Run:UnbindFromRenderStep("STRQuarterView")
	enter(nil);index(nil)
	if workspace.CurrentCamera then workspace.CurrentCamera.CameraType=Enum.CameraType.Custom end
end)
