--!strict
local kit = script.Parent.Kit
local layout = require("./Layout")

local function folder(parent: Instance, name: string): Folder
	local group = Instance.new("Folder")
	group.Name, group.Parent = name, parent
	return group
end

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, solid: boolean): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame, p.Color = name, size, cf, color
	p.Anchored, p.CanCollide, p.CanTouch = true, solid, false
	p.CanQuery = solid
	p.Material = Enum.Material.Concrete
	p.Parent = parent
	return p
end

local v = Vector3.new
local cf = CFrame.new
local asphalt = Color3.fromRGB(68, 76, 76)
local concrete = Color3.fromRGB(137, 133, 116)
local rust = Color3.fromRGB(154, 93, 68)
local paint = Color3.fromRGB(201, 175, 113)

local function place(parent: Instance, template: string, name: string, origin: CFrame): Model
	local original = assert(kit:FindFirstChild(template))
	assert(original:IsA("Model"))
	local m = original:Clone()
	m.Name = name
	m:PivotTo(origin * original:GetPivot())
	if template=="LAMP" then
		m:SetAttribute("DefinitionId","FAC-21")
	end
	m.Parent = parent
	return m
end

local function build()
	local map = Instance.new("Model")
	map.Name = "RuinsDistrict"
	map:SetAttribute("MapVersion", layout.mapVersion)
	local ground = folder(map, "Terrain")
	local buildings, nodes, candidates = folder(map, "Buildings"), folder(map, "ResourceNodes"), folder(map, "Candidates")
	local gates, arenas = folder(map, "Gates"), folder(map, "Arenas")
	part(ground, "Ground", v(2000, 2, 2000), cf(0,-1,0), Color3.fromRGB(121,125,109), true)
	local function strip(x: number,z: number,w: number,d: number)
		part(ground, "Road", v(w,.08,d),cf(x,.03,z),asphalt,false)
	end
	strip(0,0,18,2000)
	strip(0,0,2000,18)
	local origins: {[string]: CFrame} = {}
	local blocks: {[string]: {number}} = {}
	for index, b in layout.buildings do
		local origin = cf(b.x,.06,b.z) * CFrame.Angles(0, if index % 3 == 0 then math.pi else 0, 0)
		local house = place(buildings, b.type, b.id, origin)
		house:SetAttribute("BuildingType", b.type)
		house:SetAttribute("RegionId", b.regionId)
		house:SetAttribute("Entrance", origin:PointToWorldSpace(v(0,0,b.sizeZ/2+5)))
		house:SetAttribute("Center",origin.Position)
		local sites = folder(house, "LootSites")
		sites:SetAttribute("LocalPositionsCandidate", true)
		origins[b.id] = origin
		place(house,"FURNITURE","Bench",origin*cf((if index%2==0 then -1 else 1)*(b.sizeX/2-4),0,-1)
			*CFrame.Angles(0,math.pi/2,0))
		local street = blocks[b.blockId]
		if street then
			street[1],street[2] = math.min(street[1],b.x),math.max(street[2],b.x)
			street[3],street[4] = math.min(street[3],b.z),math.max(street[4],b.z)
		else
			blocks[b.blockId]={b.x,b.x,b.z,b.z}
		end
	end
	for _, bounds in blocks do
		local x,z=(bounds[1]+bounds[2])/2,(bounds[3]+bounds[4])/2
		strip(x,z,14,bounds[4]-bounds[3]+72)
		for _, edge in {bounds[3]-28,bounds[4]+28} do strip(x,edge,bounds[2]-bounds[1]+70,10) end
		for pos=bounds[3]-24,bounds[4]+24,16 do
			part(ground,"WornLine",v(.45,.05,5),cf(x,.1,pos),paint,false)
		end
	end
	local slotOffsets = {["FLOOR-01"]=v(-3,0,2),["FLOOR-02"]=v(4,0,4),
		["CONTAINER-01"]=v(-6,0,-5),["CONTAINER-02"]=v(6,0,-5),["CONTAINER-03"]=v(11,0,0),
		["CONTAINER-04"]=v(-13,0,6),["CONTAINER-05"]=v(13,0,7)}
	for _, site in layout.sites do
		local point = origins[site.buildingId] * cf(assert(slotOffsets[site.templateSlot]))
		local p = part(buildings[site.buildingId].LootSites,site.id,
			if site.kind=="FLOOR" then v(1.7,.28,1.3) else v(2.8,1.8,1.9),
			point*cf(0,if site.kind=="FLOOR" then .18 else .9,0),if site.kind=="FLOOR" then concrete else rust,false)
		p:SetAttribute("LootSiteId",site.id)
		p:SetAttribute("Kind",site.kind)
		p.CanQuery=true
	end
	for index,n in layout.nodes do
		local m=place(nodes,n.type,n.id,cf(n.x,0,n.z)*CFrame.Angles(0,math.rad(index*47%360),0))
		m:SetAttribute("NodeId",n.id)
		m:SetAttribute("NodeType",n.type)
		m:SetAttribute("RegionId",n.regionId)
		m:SetAttribute("Center",v(n.x,0,n.z))
	end
	for i,x in {-304,-96,96,304} do
		for j,z in {-360,-40,40,360} do
			local p=part(candidates,string.format("Outdoor-%02d",(i-1)*4+j),v(2,.32,1.6),cf(x,.16,z),rust,false)
			p:SetAttribute("CandidateKind","Outdoor")
		end
	end
	for i, pos in {v(-32,.1,-32),v(32,.1,-32),v(-32,.1,32),v(32,.1,32)} do
		part(candidates,"Recovery-"..i,v(2,.18,2),cf(pos),paint,false):SetAttribute("CandidateKind","Recovery")
	end
	local function boundary(x:number,z:number,w:number,d:number)
		part(ground,"RetainingWall",v(w,30,d),cf(x,15,z),concrete,true)
	end
	-- The central square opens north only through the two independent, 20-stud breaches.
	for _,z in {-400,400} do
		boundary(-305,z,190,3)
		boundary(0,z,380,3)
		boundary(305,z,190,3)
	end
	for _,x in {-400,400} do boundary(x,0,3,800) end
	for _,x in {-700,700} do boundary(x,0,600,3) end
	boundary(0,-700,3,600)
	boundary(0,700,3,600)
	for _,x in {-999,999} do boundary(x,0,2,2000) end
	for _,z in {-999,999} do boundary(0,z,2000,2) end
	for id, pos in layout.regionEntrances do
		local gate=part(gates,id,v(20,30,3),cf(pos[1],15,pos[2]),rust,true)
		gate:SetAttribute("RegionId",id)
		gate:SetAttribute("PermanentlyLocked",id=="C" or id=="D")
	end
	for id,a in layout.bossArenas do
		local ring=part(arenas,id,v(a.size[1],.16,a.size[2]),cf(a.centerXZ[1],.06,a.centerXZ[2]),asphalt,false)
		ring:SetAttribute("NoBuild",true)
		for _,side in {-1,1} do
			for _,other in {-1,1} do
				part(arenas,"BrokenPylon",v(4,8,4),ring.CFrame*cf(side*64,4,other*64),rust,true)
			end
		end
	end
	return map
end

local function setRegionOpen(map: Model, id: string, open: boolean)
	assert(id=="A" or id=="B","only expansion gates accept authority updates")
	local gate=map.Gates[id] :: BasePart
	gate.CanCollide,gate.CanQuery,gate.Transparency=not open,not open,if open then 1 else 0
end
return table.freeze({build=build, place=place, setRegionOpen=setRegionOpen})
