-- Match Main.markedPosition and the access ports. A marker is a candidate, not proof of loot.
function Guide.clear(origin:Vector3,at:Vector3,target:Instance):boolean
	if (at-origin).Magnitude<.01 then return true end
	local ray=RaycastParams.new()
	ray.RespectCanCollide=true
	local ignore:{Instance}={target}
	if player.Character then table.insert(ignore,player.Character) end
	ray.FilterDescendantsInstances=ignore
	return Workspace:Raycast(origin,at-origin,ray)==nil
end
function Guide.matches(data:View?,id:string):boolean
	local source=if data then data.loot else nil
	return source~=nil and (source.siteId or source.id)==id
end
local function nearby(root: BasePart): Interaction?
	local map = selectedMap()
	local entities = world:FindFirstChild("Entities")
	if map ~= indexedMap or entities ~= indexedEntities then indexMap(map, entities) end
	Guide.destination=nil
	if not map then return nil end
	local now=os.clock()
	local best: Interaction? = nil
	local distance=math.huge
	local nearest=math.huge
	local origin=root.Position
	local function consider(part: Anchor)
		local loot,node=part:GetAttribute("LootSiteId"),part:GetAttribute("NodeId")
		if part:GetAttribute("CandidateKind")=="Recovery" or part:GetAttribute("RecoverySiteId") then return end
		local barrier=part:GetAttribute("BarrierId") or (if part.Parent and part.Parent.Name=="Gates" then part.Name else nil)
		local region=part:GetAttribute("RegionId") or "A"
		if barrier and (world:GetAttribute("Region"..region)=="OPEN" or map:GetAttribute("Region"..region.."Open")==true) then return end
		local drop,facility=part:GetAttribute("DropId"),part:GetAttribute("FacilityId")
		local robotId=if part.Name:match("^BOT%-") then part:GetAttribute("EntityId") else nil
		local id=loot or node or barrier or drop or facility or robotId
		if type(id)~="string" or id=="" then return end
		local at=part:GetPivot().Position
		if loot or node then
			if part:IsA("Model") then
				local center=part:GetBoundingBox().Position
				at=Vector3.new(center.X,3,center.Z)
			else
				at+=Vector3.yAxis
			end
		elseif drop then at+=Vector3.yAxis*2 end
		local delta=at-origin
		local range=delta.Magnitude
		local matched=Guide.matches(projection,id)
		if drop and not matched then return end
		local collect=matched and (drop or node)
		local limit=if loot or collect or drop then 10 elseif node then 4 else 4.5
		local wrongTool=node and not collect and Guide.need(id)
		local available=not Guide.blocked[id] or now>=Guide.blocked[id] or matched
		local title=if node then "status.HARVEST" elseif drop then "ui.common.take" elseif part:GetAttribute("CandidateKind")=="Outdoor" then "ui.guide.outside" else "ui.guide.inside"
		if (loot or node or drop) and available then
			local score=range+(if wrongTool then 160 else 0)
			if score<nearest then
				nearest=score
				Guide.destination={id=id,at=at,distance=range,limit=limit,title=title,tool=wrongTool}
			end
		end
		local cost=range
		if loot or node or drop then
			if (if node and not collect then range>limit else range>=limit) or not Guide.clear(origin,at,part) then return end
			if not available then cost+=30 elseif wrongTool then cost+=12 end
		else
			cost=Vector2.new(delta.X,delta.Z).Magnitude
			if cost>=limit or (not barrier and math.abs(delta.Y)>=5) then return end
		end
		if cost>=distance then return end
		distance=cost
		best={kind=if loot then "LOOT" elseif collect or drop then "DROP" elseif node then "HARVEST"
			elseif facility or robotId then "REPAIR" else "EXPLORE",id=id,at=at}
	end
	local cx,cz=math.floor(origin.X/32),math.floor(origin.Z/32)
	for x=cx-1,cx+1 do
		for z=cz-1,cz+1 do
			local near=bins[binKey(x,z)]
			if near then for part in near do consider(part) end end
		end
	end
	-- Reuse the existing spatial index for occasional longer-range guidance.
	if (not best or distance>=12) and (not Guide.done.find or now<Guide.seek) then
		if not Guide.farAt or now>=Guide.farAt or Guide.map~=map then
			Guide.farAt,Guide.map=now+.65,map
			for x=cx-5,cx+5 do for z=cz-5,cz+5 do
				if math.abs(x-cx)<=1 and math.abs(z-cz)<=1 then continue end
				local bucket=bins[binKey(x,z)]
				if bucket then for part in bucket do
					if part:GetAttribute("LootSiteId") then consider(part) end
				end end
			end end
			Guide.far=Guide.destination
		elseif Guide.far and (Guide.far.at-origin).Magnitude+1<nearest then
			Guide.destination=Guide.far
		end
	end
	return best
end
