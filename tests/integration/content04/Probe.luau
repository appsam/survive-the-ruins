--!strict
local Pathfinding=game:GetService("PathfindingService")
local Http=game:GetService("HttpService")
local v=Vector3.new

local function route(a:Vector3,b:Vector3,radius:number):boolean
	local nav=Pathfinding:CreatePath({AgentRadius=radius,AgentHeight=5,AgentCanJump=false,WaypointSpacing=5})
	nav:ComputeAsync(v(a.X,3,a.Z),v(b.X,3,b.Z))
	local points=nav:GetWaypoints()
	local dest=points[#points]
	local ok=nav.Status==Enum.PathStatus.Success and dest~=nil
		and (v(dest.Position.X,0,dest.Position.Z)-v(b.X,0,b.Z)).Magnitude<4
	nav:Destroy()
	return ok
end

return function(map,district)
	local report={cases={},failures={}}
	local function check(group:string,id:string,result:boolean)
		report.cases[group]=(report.cases[group] or 0)+1
		if not result then table.insert(report.failures,group.."/"..id) end
	end
	local queue={}
	local function entry(region:string):Vector3
		if region=="S" then return Vector3.zero end
		local gate=map.Gates[region]
		return gate.Position+v(0,0,-18)
	end
	for _,house in map.Buildings:GetChildren() do
		local outside,center=house:GetAttribute("Entrance"),house:GetAttribute("Center")
		table.insert(queue,{id=house.Name,kind="street",a=entry(house:GetAttribute("RegionId")),b=outside})
		table.insert(queue,{id=house.Name,kind="entry",a=outside,b=center})
		for _,site in house.LootSites:GetChildren() do
			table.insert(queue,{id=site.Name,kind="loot",a=outside,b=site.Position})
		end
	end
	for _,node in map.ResourceNodes:GetChildren() do
		local pos=node:GetAttribute("Center")
		table.insert(queue,{id=node.Name,kind="node",a=entry(node:GetAttribute("RegionId")),b=pos+v(0,0,4),center=pos})
	end
	for _,candidate in map.Candidates:GetChildren() do
		table.insert(queue,{id=candidate.Name,kind="candidate",a=Vector3.zero,b=candidate.Position})
	end
	local index,finished=0,0
	for _=1,6 do
		task.spawn(function()
			while index<#queue do
				index+=1
				local test=queue[index]
				for _,radius in {2,3} do
					local success,reached=pcall(route,test.a,test.b,radius)
					if test.center and not (success and reached) then
						for _,side in {v(1,0,0),v(-1,0,0),v(0,0,-1)} do
							success,reached=pcall(route,test.a,test.center+side*4,radius)
							if success and reached then break end
						end
					end
					check(test.kind..radius,test.id,success and reached)
				end
				finished+=1
				if finished%50==0 then workspace:SetAttribute("RoutesDone",finished) end
			end
		end)
	end
	repeat task.wait(.3) until finished==#queue
	for _,id in {"A","B","C","D"} do
		local gate=map.Gates[id]
		local step=if gate.Position.Z<0 then v(0,0,-15) else v(0,0,15)
		local near,far=gate.Position-step,gate.Position+step
		for _,radius in {2,3} do check("closed"..radius,id,not route(near,far,radius)) end
		if id=="A" or id=="B" then
			district.setRegionOpen(map,id,true)
			for _,radius in {2,3} do
				check("open"..radius,id,route(near,far,radius))
				check("arena"..radius,id,route(far,map.Arenas[id].Position,radius))
			end
			district.setRegionOpen(map,id,false)
		end
	end
	workspace:SetAttribute("Content04Report",Http:JSONEncode(report))
	print("[CONTENT04]",Http:JSONEncode(report))
end
