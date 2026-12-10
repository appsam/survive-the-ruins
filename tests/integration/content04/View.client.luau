--!strict
local run=game:GetService("RunService")
assert(run:IsStudio() and game.PlaceId==0)
local player=game.Players.LocalPlayer
local pitch=math.rad(55)
local eye=Vector3.new(math.cos(pitch)/math.sqrt(2),math.sin(pitch),math.cos(pitch)/math.sqrt(2))
local hidden: Model?=nil
local function visibility(model: Model?,alpha: number)
	if model then
		for _,p in model:GetChildren() do
			if p:IsA("BasePart") and (p.Name:find("Roof") or p.Name=="FrontPier" or p.Name=="Lintel") then
				p.LocalTransparencyModifier=alpha
			end
		end
	end
end
run:BindToRenderStep("Content04QA",Enum.RenderPriority.Camera.Value+1,function()
	local c=workspace.CurrentCamera
	if not c then return end
	local mode=workspace:GetAttribute("CameraShot")
	local at,d=Vector3.new(2304,2,-12),88
	if mode=="Props" then at,d=Vector3.new(2300,2,9),21 end
	if mode=="Block" then at,d=Vector3.new(-200,0,-200),270 end
	if mode=="Map" then at,d=Vector3.new(0,0,0),2600 end
	if mode=="Walk" then
		local root=player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then return end
		at,d=root.Position,28
		local map=workspace:FindFirstChild("RuinsDistrict")
		local building=map and map.Buildings:FindFirstChild("S01-BL01")
		local floor=building and building:FindFirstChild("Floor")
		local inside=nil
		if floor and floor:IsA("BasePart") then
			local p=floor.CFrame:PointToObjectSpace(at)
			if math.abs(p.X)<floor.Size.X/2 and math.abs(p.Z)<floor.Size.Z/2 then inside=building end
		end
		if inside~=hidden then visibility(hidden,0); visibility(inside,1); hidden=inside end
	elseif hidden then visibility(hidden,0);hidden=nil end
	c.CameraType=Enum.CameraType.Scriptable
	c.FieldOfView=48
	c.Focus=CFrame.new(at)
	c.CFrame=CFrame.lookAt(at+eye*d,at)
end)
