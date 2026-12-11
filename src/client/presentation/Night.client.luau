--!strict
local Players=game:GetService("Players")
local Lighting=game:GetService("Lighting")
local Run=game:GetService("RunService")
local curve=require("./PresentationMath")
local player=Players.LocalPlayer
local world=workspace:WaitForChild("WorldView")
local original={brightness=Lighting.Brightness,ambient=Lighting.Ambient,outdoor=Lighting.OutdoorAmbient,
	diffuse=Lighting.EnvironmentDiffuseScale,specular=Lighting.EnvironmentSpecularScale,clock=Lighting.ClockTime,
	shadows=Lighting.GlobalShadows,softness=Lighting.ShadowSoftness,latitude=Lighting.GeographicLatitude,
	sun=Lighting.ColorShift_Top}
Lighting.GlobalShadows = true
Lighting.GeographicLatitude = 48
local grade = Instance.new("ColorCorrectionEffect")
grade.Name = "DistrictFilm"
grade.Parent = Lighting
local sunTint = Color3.fromRGB(255, 251, 239)
local moonTint = Color3.fromRGB(196, 221, 251)
local duskTint = Color3.fromRGB(255, 210, 167)
local dawnTint = Color3.fromRGB(245, 228, 208)
local daylight = Color3.fromRGB(18, 13, 5)
local lowSun = Color3.fromRGB(81, 33, 8)
local lampAnchor=Instance.new("Part")
lampAnchor.Name="LocalNightVision"
lampAnchor.Size=Vector3.one*.1
lampAnchor.Transparency=1
lampAnchor.Anchored=true
lampAnchor.CastShadow=false
lampAnchor.CanCollide=false
lampAnchor.CanTouch=false
lampAnchor.CanQuery=false
local lamp=Instance.new("PointLight")
lamp.Name="PlayerSight"
lamp.Color=Color3.fromRGB(198,220,242)
lamp.Range=24
lamp.Shadows=true
lamp.Enabled=false
lamp.Parent=lampAnchor
lampAnchor.Parent=workspace

-- The replicated PointLight.Enabled already represents the conjunction of switch and power.
-- HP can arrive before removal. Suppress illumination locally during that interval.
local listeners:{[PointLight]:{conn:RBXScriptConnection,brightness:number,shadows:boolean,color:Color3}}={}
local function track(p:Instance)
	if not p:IsA("PointLight") or listeners[p] then return end
	local owner=p:FindFirstAncestorWhichIsA("BasePart")
	if not owner or owner.Name~="FAC-21" or type(owner:GetAttribute("FacilityId"))~="string" then return end
	local initial=p.Brightness
	local shadows=p.Shadows
	local color = p.Color
	p.Color = Color3.fromRGB(255, 218, 153)
	local function update()
		local hp=owner:GetAttribute("HP")
		p.Brightness=if type(hp)=="number" and hp>0 then initial else 0
	end
	p.Shadows=true
	listeners[p]={conn=owner:GetAttributeChangedSignal("HP"):Connect(update),brightness=initial,shadows=shadows,color=color}
	update()
end
local function forget(p:Instance)
	if not p:IsA("PointLight") then return end
	local record=listeners[p]
	if record then
		record.conn:Disconnect()
		p.Brightness=record.brightness;p.Shadows=record.shadows
		p.Color = record.color
		listeners[p]=nil
	end
end
local added=world.DescendantAdded:Connect(track)
local removed=world.DescendantRemoving:Connect(forget)
for _,p in world:GetDescendants() do track(p) end
local seconds=world:GetAttribute("ActiveSeconds")
local received=os.clock()
local function sample()
	seconds=world:GetAttribute("ActiveSeconds")
	received=os.clock()
end
local sync=world:GetAttributeChangedSignal("ActiveSeconds"):Connect(sample)
local phaseChanged=world:GetAttributeChangedSignal("Phase"):Connect(sample)
local dayAmbient=Color3.fromRGB(77,88,99)
local dayOutdoor=Color3.fromRGB(139,147,151)
local duskOutdoor=Color3.fromRGB(91,81,91)
local nightAmbient=Color3.fromRGB(12,16,24)
local nightOutdoor=Color3.fromRGB(18,26,39)
local elapsed=1
local render=Run.RenderStepped:Connect(function(dt)
	local c=player.Character
	local root=if c then c:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") or type(seconds)~="number" then lamp.Enabled=false;return end
	lampAnchor.CFrame=CFrame.new(root.Position-Vector3.yAxis*1.05)
	elapsed+=dt
	if elapsed<1/20 then return end
	elapsed=0
	local t=seconds+(if world:GetAttribute("Phase")=="ACTIVE" then math.min(os.clock()-received,1) else 0)
	local n=curve.night(t)
	Lighting.ClockTime=curve.clockHours(t)
	local twilight = 1 - math.abs(2*n - 1)
	local horizon = if t%720 < 270 then dawnTint else duskTint
	grade.TintColor = sunTint:Lerp(moonTint, n):Lerp(horizon, twilight * .78)
	grade.Saturation = -.045 - .065*n
	grade.Contrast = .095 - .05*n
	Lighting.ShadowSoftness = .23 + .26*twilight + .12*n
	Lighting.ColorShift_Top = daylight:Lerp(Color3.new(),n):Lerp(lowSun,twilight)
	Lighting.Brightness=2.48*(1-n)+.12*n
	Lighting.Ambient=dayAmbient:Lerp(nightAmbient,n)
	Lighting.OutdoorAmbient=dayOutdoor:Lerp(nightOutdoor,n):Lerp(duskOutdoor,twilight*.65)
	Lighting.EnvironmentDiffuseScale=.45*(1-n)+.035*n
	Lighting.EnvironmentSpecularScale=.40*(1-n)+.04*n
	lamp.Enabled=n>.001
	lamp.Brightness=2.4*n
end)
script.Destroying:Connect(function()
	render:Disconnect();sync:Disconnect();phaseChanged:Disconnect();added:Disconnect();removed:Disconnect()
	for p in listeners do forget(p) end
	lampAnchor:Destroy()
	grade:Destroy()
	Lighting.Brightness=original.brightness;Lighting.Ambient=original.ambient
	Lighting.OutdoorAmbient=original.outdoor;Lighting.EnvironmentDiffuseScale=original.diffuse
	Lighting.EnvironmentSpecularScale=original.specular;Lighting.ClockTime=original.clock
	Lighting.GlobalShadows=original.shadows;Lighting.ShadowSoftness=original.softness
	Lighting.GeographicLatitude=original.latitude;Lighting.ColorShift_Top=original.sun
end)
