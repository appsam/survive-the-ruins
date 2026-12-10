--!strict
-- Dedicated in-memory world, with placement and loot coordinates read from the live district.
local server=game.ServerScriptService.Server
local D=require(server.config.RuntimeData)
local World=require(server.services.WorldService)
local Inventory=require(server.services.InventoryService)
local Resource=require(server.services.ResourceService)
local Building=require(server.services.BuildingService)
local Router=require(server.network.CommandRouter)
local Http=game:GetService("HttpService")

return function(map:Model)
	local owner=18
	local world=World.new({
		binding={worldId="district-qa",runId="district-qa",worldOwnerUserId=owner,sessionNonce="district-nonce",leaseId="local",leaseEpoch=1},
		rules=D.rules.world,expansion=D.rules.expansion,spawn={x=0,y=0,z=0},
		nowMs=function() return 0 end,computePath=function() return nil end,
	})
	assert(world.transition(world.context(),"ACTIVE"))
	local function newId() return Http:GenerateGUID(false) end
	local bag=assert((Inventory.plan(world,{Inventory.openBag(owner)},newId)))
	assert(world.commit(world.context(),bag))
	local supplies=assert((Inventory.plan(world,{
		{kind="GRANT",contentId="MAT-01",quantity=20,to="bag"},
		{kind="GRANT",contentId="MAT-03",quantity=6,to="bag"}},newId)))
	assert(world.commit(world.context(),supplies))
	assert(world.commit(world.context(),{expectedRevision=world.revision(),plans={{owner="Power",writes={
		{scope="power",key="lastActiveMs",expected=nil,nextValue=world.context().activeTimeMs}}}}}))
	local site=map.Buildings["S01-BL01"].LootSites["S01-BL01-FLOOR-01"]
	local point=site.Position
	local function pos() return {point.X,point.Y,point.Z} end
	local resource=Resource.new({
		newId=newId,interactionRangeStuds=D.rules.craft.accessStuds,
		randomForGeneration=function() return function(lo) return lo end end,
		sitePosition=function(_,id) if id==site.Name then return {site.Position.X,site.Position.Y,site.Position.Z} end return nil end,
		actorPosition=pos,access=function() return nil end,
	})
	local overlap=OverlapParams.new()
	overlap.FilterType=Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances={map.Buildings,map.ResourceNodes,map.Gates}
	local ray=RaycastParams.new()
	ray.FilterType=Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances={map.Terrain.Ground}
	local function floor(_,f)
		for _,arena in map.Arenas:GetChildren() do
			if arena:GetAttribute("NoBuild") and math.abs(arena.Position.X-f.x)<arena.Size.X/2
				and math.abs(arena.Position.Z-f.z)<arena.Size.Z/2 then return nil,"BLOCKED" end
		end
		local width,depth=f.width*D.rules.building.gridStuds,f.depth*D.rules.building.gridStuds
		local parts=workspace:GetPartBoundsInBox(CFrame.new(f.x,2,f.z),Vector3.new(width,4,depth),overlap)
		if #parts>0 then return nil,"BLOCKED" end
		local hit=workspace:Raycast(Vector3.new(f.x,8,f.z),Vector3.new(0,-12,0),ray)
		if not hit then return nil,"BLOCKED" end
		return hit.Position.Y,nil
	end
	local building=Building.new({newId=newId,playerPosition=pos,resource=resource,
		access=function() return nil end,placement=floor})
	local router=Router.new(world,{planners={["Build.PlaceDirect"]=building.planCommand,["Loot.Open"]=resource.planCommand}},16)
	local seq=0
	local function send(name,payload)
		seq+=1
		return router.handle(owner,{v=1,runId="district-qa",sessionNonce="district-nonce",seq=seq,command=name,payload=payload})
	end
	local loot=send("Loot.Open",{lootSiteId=site.Name})
	assert(loot.ok,loot.code)
	point=Vector3.new(14,2,18)
	local payload={gridX=3,gridZ=4,rotation=90,recipeId="RECIPE-FAC-01"}
	local result=send("Build.PlaceDirect",payload)
	assert(result.ok,result.code)
	local id=assert(Building.ids(world)[1])
	local station=assert(Building.read(world,id))
	local occupied=send("Build.PlaceDirect",payload)
	local arena=send("Build.PlaceDirect",{gridX=-212,gridZ=-212,rotation=0,recipeId="RECIPE-FAC-01"})
	assert(occupied.code=="BLOCKED" and arena.code=="BLOCKED")
	return {loot=loot.code,site=site.Name,build=result.code,facility=station.definitionId,
		x=station.x,z=station.z,rotation=station.rotation,overlap=occupied.code,arena=arena.code}
end
