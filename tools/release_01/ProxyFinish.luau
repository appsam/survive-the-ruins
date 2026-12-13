--!strict
-- Optional, once per detached v5 Catalog clone. Never call on the character, server marker or template.
local ProxyFinish = {}
local groups: {[string]:boolean} = {Body=true,Head=true,Left=true,Right=true,ArmL=true,ArmR=true}
local enemies: {[string]:boolean} = {
	["ENEMY-WALKER"]=true,["ENEMY-RUNNER"]=true,["ENEMY-BRUTE"]=true,["ENEMY-BREAKER"]=true,
	["ENEMY-SPITTER"]=true,["ENEMY-BOSS-A"]=true,["ENEMY-BOSS-B"]=true,
}
local metal,cloth,matte,grip=Enum.Material.Metal,Enum.Material.Fabric,Enum.Material.SmoothPlastic,Enum.Material.Rubber
local finish: {[string]:Enum.Material} = {
	Boot=grip, Leg=cloth, Coat=cloth, Scarf=cloth, Sleeve=cloth, Forearm=matte, Head=matte, Brow=matte,
	Streamer=cloth,["Runner hood"]=cloth,Mantle=cloth,["Breather sac"]=matte,["Muzzle mask"]=grip,
	["Shoulder pad"]=metal,["Breach block"]=metal,Pauldron=metal,Borer=metal,["Drill tip"]=metal,
	["Mining light"]=matte,["Impact gauntlet"]=metal,["Command crest"]=metal,["Range visor"]=matte,
	Tread=grip,Hub=metal,Chassis=metal,Cab=metal,Faceplate=grip,Optic=matte,Mast=metal,Beacon=matte,
	["Grab arm"]=metal,Gripper=metal,["Lift arm"]=metal,Bucket=metal,["Guard shield"]=metal,Ram=metal,
	["Aim turret"]=metal,Projector=metal,["Spotter gimbal"]=metal,["Spotter lens"]=matte,
	["Bore cradle"]=metal,Auger=metal,["Bore tip"]=metal,["Bastion plate"]=metal,Emitter=metal,["Amber strip"]=matte,
	["Split cape"]=cloth,["Rain hood"]=cloth,["Helmet brim"]=metal,["Survey lamp"]=matte,["Field pack"]=cloth,
	["Cable spool"]=grip,["Welding shield"]=metal,["Visor gasket"]=grip,["Smoked lens"]=matte,
	["Shoulder guard"]=metal,["Compass fin"]=metal,["Coat tail"]=cloth,["Survey cowl"]=cloth,
	Periscope=metal,["Range lens"]=metal,Glass=matte,
}
local rounded: {[string]:Enum.PartType} = {
	Head=Enum.PartType.Ball,["Runner hood"]=Enum.PartType.Ball,Mantle=Enum.PartType.Ball,
	Sleeve=Enum.PartType.Ball,Forearm=Enum.PartType.Ball,Scarf=Enum.PartType.Cylinder,
	Hub=Enum.PartType.Cylinder,Beacon=Enum.PartType.Ball,["Spotter gimbal"]=Enum.PartType.Ball,
	["Mining light"]=Enum.PartType.Ball,["Survey lamp"]=Enum.PartType.Ball,
}
function ProxyFinish.apply(model: Model, key: string): boolean
	if model.Parent or model.Name~=key or model:GetAttribute("RenderPath")~="NATIVE_PROXY"
		or model:GetAttribute("RegisteredPilot")==true or model:GetAttribute("BindCount")~=6 then return false end
	if not enemies[key] and not string.match(key,"^BOT%-0[1-6]$") and not string.match(key,"^BOT%-0[1-6]_THEME%-0[1-3]$") then return false end
	local parts: {Part}={}
	local seen: {[string]:boolean}={}
	local count=0
	for _,group in model:GetChildren() do
		if not group:IsA("Model") or not groups[group.Name] or seen[group.Name]
			or typeof(model:GetAttribute(group.Name.."Bind"))~="Vector3" then return false end
		seen[group.Name]=true
		count+=1
		local children=group:GetChildren()
		if #children==0 then return false end
		for _,p in children do
			if not p:IsA("Part") or not p.Anchored or p.CanCollide or p.CanTouch or p.CanQuery or not finish[p.Name] then return false end
			table.insert(parts,p)
		end
	end
	if count~=6 then return false end
	for _,p in parts do
		p.Material=finish[p.Name]
		local shape=rounded[p.Name]
		if shape and p.Shape==Enum.PartType.Block then
			local size=p.Size
			p.Shape=shape
			if p.Size~=size then p.Shape=Enum.PartType.Block; p.Size=size end
		end
	end
	return true
end
return table.freeze(ProxyFinish)
