-- Run from the Client command bar in the unpublished loopback place. No server fixture commands.
local player=game.Players.LocalPlayer
local gui=player.PlayerGui
local generation=(gui:GetAttribute("ProgressDriver") or 0)+1
gui:SetAttribute("ProgressDriver",generation)
local map=workspace.RuinsDistrict
local viewRoot=workspace.WorldView
local remotes=game.ReplicatedStorage.CoreRemotes
local hum=player.Character.Humanoid
local root=hum.RootPart
local view,snapshot
local responses={}
local seq=generation*10000
local controls=require(player.PlayerScripts.PlayerModule):GetControls()
local connections={
	remotes.GameplayView.OnClientEvent:Connect(function(v) view=v end),
	remotes.StateSync.OnClientEvent:Connect(function(m) if m.fullSnapshot then snapshot=m.fullSnapshot end end),
	remotes.CommandResult.OnClientEvent:Connect(function(r) if r.seq==seq then responses[r.seq]=r end end),
}
local function active()
	return gui:GetAttribute("ProgressDriver")==generation and hum.Health>0 and viewRoot:GetAttribute("Phase")=="ACTIVE"
end
local function note(...)
	print("[PROGRESSION]",viewRoot:GetAttribute("ActiveSeconds"),...)
end
local function send(name,payload)
	assert(active(),"session stopped")
	seq+=1
	remotes.Command:FireServer({v=1,seq=seq,runId=view.runId,sessionNonce=view.sessionNonce,command=name,payload=payload})
	local endAt=os.clock()+2
	repeat task.wait(.025) until responses[seq] or os.clock()>endAt or not active()
	local reply=responses[seq]
	responses[seq]=nil
	return if reply then reply.code else "TIMEOUT", if reply then reply.result else nil
end
local function hold(intent,target,item,seconds)
	local code,r=send("Action.Begin",{intent=intent,targetId=target,itemId=item})
	if code~="OK" then return code end
	if r and r.actionToken then
		local untilAt=os.clock()+seconds
		repeat task.wait(.18) until send("Action.KeepAlive",{actionToken=r.actionToken})~="OK" or os.clock()>=untilAt
		send("Action.End",{actionToken=r.actionToken})
	end
	return code
end
local function find(id)
	for _,i in view.items do if i.contentId==id then return i end end
end
local function count(id)
	local n=0
	for _,i in view.items do if i.contentId==id then n+=i.quantity end end
	return n
end
local function equip(i)
	if view.quickslots[1]~=i.id and send("Inventory.SetQuickslot",{index=1,itemId=i.id})~="OK" then return false end
	if not snapshot or snapshot.selectedSlot~=1 then send("Inventory.SelectQuickslot",{index=1}) end
	return true
end
local function actor(kind)
	for _,e in viewRoot.Entities:GetChildren() do if e.Name==kind and (e:GetAttribute("HP") or 0)>0 then return e end end
end
local guarding=false
local recentHit=0
local tracked={}
local observer=game:GetService("RunService").Heartbeat:Connect(function()
	for _,part in viewRoot.Entities:GetChildren() do
		if not part:GetAttribute("FacilityId") then continue end
		local hp=part:GetAttribute("HP")
		if hp and tracked[part] and hp<tracked[part] then recentHit=os.clock() end
		tracked[part]=hp
	end
end)
table.insert(connections,observer)
local lastBlow=0
local function fight(radius)
	if hum.Health<40 and not guarding then return end
	if not active() or os.clock()-lastBlow<.9 then return end
	local best,i=nil,nil
	for _,id in {"MELEE-09","MELEE-06","MELEE-07","MELEE-08","TOOL-02","MELEE-01"} do
		local held=find(id)
		if held and (held.durability or 0)>0 then i=held break end
	end
	if not i then return end
	for _,e in viewRoot.Entities:GetChildren() do
		local distance=(e.Position-root.Position).Magnitude
		if e.Name:match("^ENEMY%-") and (e:GetAttribute("HP") or 0)>0 and distance<radius then best=e;radius=distance end
	end
	if best then
		local delta=best.Position-root.Position
		if delta.X*delta.X+delta.Z*delta.Z>.01 then
			local facing=Vector3.new(best.Position.X,root.Position.Y,best.Position.Z)
			root.CFrame=CFrame.lookAt(root.Position,facing)
		end
		equip(i);task.wait(.18)
		local code,res=send("Action.Begin",{intent="ATTACK"})
		if res and res.actionToken then send("Action.End",{actionToken=res.actionToken}) end
		note("strike",best.Name,code);lastBlow=os.clock()
	end
end
local function walk(pos)
	if not active() or (not guarding and os.clock()-recentHit<3) then return false end
	local function horizontal(p) return Vector3.new(p.X,0,p.Z) end
	local function step(p,tolerance)
		local flat=horizontal(p-root.Position).Magnitude
		if flat<=tolerance then return true end
		hum:MoveTo(p)
		local untilAt=os.clock()+math.min(flat/11+1,4)
		repeat task.wait(.06) until not active() or horizontal(p-root.Position).Magnitude<=tolerance or os.clock()>=untilAt
		return active() and horizontal(p-root.Position).Magnitude<=tolerance
	end
	if horizontal(pos-root.Position).Magnitude<6 then return step(pos,1) end
	local path=game.PathfindingService:CreatePath({AgentCanJump=false,AgentRadius=2})
	local ok=pcall(function() path:ComputeAsync(root.Position,pos) end)
	local nodes=if ok and path.Status==Enum.PathStatus.Success then path:GetWaypoints() else {}
	path:Destroy()
	if #nodes==0 then return false end
	for j=2,#nodes do
		if not guarding and os.clock()-recentHit<3 then return false end
		if not step(nodes[j].Position,1.8) then return false end
		fight(3.5)
	end
	return step(pos,1.5)
end
local function near(at,radius)
	for _,d in {Vector3.zAxis,-Vector3.zAxis,Vector3.xAxis,-Vector3.xAxis} do
		if walk(Vector3.new(at.X,root.Position.Y,at.Z)+d*radius) then task.wait(.26);return true end
	end
	return false
end
local center=Vector3.new(-144,3,-124)
local base=map.Buildings["S01-BL06"]
local door=base:GetAttribute("Entrance")
local order={"FAC-14","FAC-06","FAC-01","FAC-02","FAC-17","FAC-19","FAC-05","FAC-20","BOT-01"}
local offset={["FAC-14"]={-2,2},["FAC-01"]={1,2},["FAC-02"]={-4,-1},["FAC-17"]={2,-2},["FAC-19"]={0,0},["FAC-05"]={-3,0},["FAC-20"]={1,0}}
local wants={["MAT-01"]=45,["MAT-03"]=150,["MEC-01"]=20,["ELE-01"]=12,["ELE-02"]=10,["ELE-03"]=4,
	["FUEL-01"]=3,["MAT-05"]=12,["MAT-08"]=6,["MAT-02"]=4}
local seen,blocked={},{}
local recovered=gui:GetAttribute("ProgressScan")
if recovered then seen=game.HttpService:JSONDecode(recovered) end
local supplies={}
local function recipes(id)
	for _,r in view.recipeBook do if r.outputId==id then return r end end
end
local function tend()
	for _,i in view.items do
		if i.equipSlot then
			local used=false
			for _,j in view.equipped do if j.equipSlot==i.equipSlot then used=true end end
			if not used then note("equip",i.contentId,send("Inventory.Equip",{itemId=i.id,equipSlot=i.equipSlot}));task.wait(.27);break end
		end
	end
	for _,i in view.items do
		if (hum.Health<88 and i.contentId:match("^MED")) or (snapshot and snapshot.hunger<72 and i.contentId:match("^FOOD")) then
			note("consume",i.contentId,hold("USE",nil,i.id,4));break
		end
	end
end
local function cache()
	local box=actor("FAC-14")
	if not box or not near(box.Position,4) or not view.storage then return end
	local id=view.storage.id
	for _,i in table.clone(view.items) do
		if wants[i.contentId] and i.contentId~="FUEL-01" and i.contentId~="MAT-02" then
			local keep=if i.contentId=="MAT-01" then 18 elseif i.contentId=="MAT-03" then 8 else 0
			local amount=math.min(i.quantity,count(i.contentId)-keep)
			if amount>0 then send("Inventory.Move",{fromContainerId="bag",itemId=i.id,toContainerId=id,quantity=amount});task.wait(.28) end
		end
	end
	if view.storage then supplies={} for _,i in view.storage.items do supplies[i.contentId]=(supplies[i.contentId] or 0)+i.quantity end end
end
local function hasSlot(slot)
	for _,i in view.equipped do if i.equipSlot==slot then return true end end
	return false
end
local function freeSlot()
	if #view.items<view.bagCapacity-1 then return end
	for _,i in view.items do
		if i.equipSlot and hasSlot(i.equipSlot) then
			note("leave duplicate equipment",i.contentId,send("Inventory.Drop",{itemId=i.id,quantity=i.quantity}))
			task.wait(.3);return
		end
	end
end
local function collectSite(site,precise)
	freeSlot()
	if not near(site.Position,2) then return end
	local opened=send("Loot.Open",{lootSiteId=site.Name});task.wait(.29)
	if opened~="OK" or not view.loot or view.loot.siteId~=site.Name then return end
	for _,i in table.clone(view.loot.items) do
		local k=i.contentId
		local equipment=(i.equipSlot and not hasSlot(i.equipSlot)) or k:match("^MELEE") or k:match("^TOOL")
		local useful=(wants[k] and count(k)+(supplies[k] or 0)<wants[k]) or
			(equipment and not find(k)) or k:match("^MED") or k:match("^FOOD")
		if useful and (#view.items<view.bagCapacity-1 or find(k) or k==precise or equipment or k:match("^MED")) then
			local c=send("Loot.Take",{sourceContainerId=view.loot.id,itemId=i.id,quantity=i.quantity})
			note("loot",site.Name,k,c);task.wait(.28)
		end
	end
	tend()
end
local function house(needed)
	local list={}
	for _,h in map.Buildings:GetChildren() do
		if h.Name:sub(1,1)=="S" and h:FindFirstChild("LootSites") and (seen[h.Name] or 0)<os.clock() then table.insert(list,h) end
	end
	local function score(h)
		local p=h:GetAttribute("Entrance")
		local bonus=if needed=="HEAL" and (h.Name=="S02-BL06" or h.Name=="S04-BL06") then 360 elseif needed=="TOOL-07" and (h.Name=="S01-BL05" or h.Name=="S03-BL04") then 95 else 0
		return (p-root.Position).Magnitude+.5*(p-center).Magnitude-bonus
	end
	table.sort(list,function(a,b)return score(a)<score(b) end)
	local h=list[1];if not h then return false end
	seen[h.Name]=os.clock()+360
	gui:SetAttribute("ProgressScan",game.HttpService:JSONEncode(seen))
	if walk(h:GetAttribute("Entrance")+Vector3.yAxis*3) then
		for _,s in h.LootSites:GetChildren() do collectSite(s,needed) end
	end
	return true
end
local function harvest(kind,tool)
	local list={}
	for _,n in map.ResourceNodes:GetChildren() do
		if n:GetAttribute("NodeType")==kind and n:GetAttribute("RegionId")=="S" and (blocked[n.Name] or 0)<os.clock() then table.insert(list,n) end
	end
	table.sort(list,function(a,b)
		local x,y=a:GetAttribute("Center"),b:GetAttribute("Center")
		return (x-root.Position).Magnitude+.45*(x-center).Magnitude<(y-root.Position).Magnitude+.45*(y-center).Magnitude end)
	for j=1,math.min(2,#list) do
		local n=list[j];local p=n:GetAttribute("Center")
		blocked[n.Name]=os.clock()+35
		if near(p,1.7) then
			equip(tool);task.wait(.28)
			local code=hold("HARVEST",n.Name,nil,9)
			note("harvest",n.Name,code)
			if code=="OK" then blocked[n.Name]=os.clock()+360;return true end
			if code=="INVALID_STATE" then blocked[n.Name]=os.clock()+240 end
		end
	end
	return false
end
local function make(job,station)
	local bench=actor(station)
	if not bench or not near(bench.Position,4) then return false end
	local id=bench:GetAttribute("EntityId")
	local c=if view.station and view.station.id==id and view.station.jobId then "OK"
		else send("Craft.Start",{stationId=id,recipeId="RECIPE-"..job})
	note("start",job,c)
	if c~="OK" then return false end
	local limit=os.clock()+recipes(job).durationSeconds+25
	repeat task.wait(.35) until not active() or (view.station and view.station.id==id and view.station.ready) or os.clock()>limit
	if not active() or not view.station or not view.station.ready then return false end
	c=send("Craft.Claim",{stationId=id,jobId=view.station.jobId});note("claim",job,c);task.wait(.3)
	return c=="OK"
end
local function place(id)
	local o=offset[id] or {0,0}
	local p=if id=="FAC-06" then Vector3.new(door.X,3,center.Z-18) else center+Vector3.new(4*o[1],0,4*o[2])
	if (root.Position-center).Magnitude>50 and not walk(door+Vector3.yAxis*3) then return false end
	local carried=find(id)
	for _,d in {{0,0},{1,0},{-1,0},{0,1},{0,-1},{2,0},{-2,0},{1,1},{-1,1}} do
		local gx,gz=math.floor(p.X/4)+d[1],math.floor(p.Z/4)+d[2]
		local at=Vector3.new(gx*4+2,3,gz*4+2)
		if near(at,5.5) then
			local code
			if carried then code=send("Build.PlaceItem",{itemId=carried.id,gridX=gx,gridZ=gz,rotation=0})
			else code=send("Build.PlaceDirect",{recipeId="RECIPE-"..id,gridX=gx,gridZ=gz,rotation=0}) end
			if code=="OK" then note("installed",id,gx,gz);return true end
			if code=="INSUFFICIENT_ITEMS" then return false end
		end
	end
	note("no placement",id);return false
end
local function repair()
	local wrench=find("TOOL-07")
	if not wrench then return end
	local f=actor("FAC-06")
	if f and f:GetAttribute("HP")<200 and count("MAT-01")>0 and near(f.Position,2) then
		equip(wrench);task.wait(.3);local hp=f:GetAttribute("HP")
		local wood=count("MAT-01");local wear=wrench.durability
		local code=hold("REPAIR",f:GetAttribute("EntityId"),nil,12)
		task.wait(.3);local after=find("TOOL-07")
		note("repair",code,hp,f:GetAttribute("HP"),wood-count("MAT-01"),wear-(after and after.durability or 0))
	end
end
local function operateRobot()
	local bot=actor("BOT-01")
	local box=actor("FAC-14")
	assert(box and near(box.Position,4) and view.storage,"designated storage unavailable")
	local container=view.storage.id
	if not bot then
		local item=assert(find("BOT-01"))
		local pos=root.Position+root.CFrame.LookVector*3
		local code=send("Robot.Place",{robotItemId=item.id,position={pos.X,pos.Y,pos.Z}})
		assert(code=="OK",code);task.wait(.5);bot=actor("BOT-01")
	end
	assert(bot and near(bot.Position,3),"placed worker unavailable")
	local id=bot:GetAttribute("EntityId")
	local c=send("Robot.Configure",{robotId=id,mode="HARVEST",resourceId="MAT-01",storageId=container})
	assert(c=="OK",c)
	c=send("Robot.Start",{robotId=id});assert(c=="OK",c)
	note("worker configured",id,container)
	return "observe delivery and charging"
end
local function run()
	repeat task.wait(.1) until view and active()
	remotes.StateSync:FireServer();controls:Disable()
	if #view.items==0 then collectSite(map.Candidates["Outdoor-07"],"FOOD-01") end
	local misses=0
	local triage=0
	for iteration=1,150 do
		assert(active(),"ended")
		tend()
		if hum.Health<40 and os.clock()>triage then
			triage=os.clock()+15
			house("HEAL")
			tend()
		end
		if os.clock()-recentHit<6 then
			guarding=true
			local untilAt=os.clock()+30
			repeat
				local threat,anchor
				for f,hp in tracked do
					if f.Parent and hp>0 then for _,enemy in viewRoot.Entities:GetChildren() do
						if enemy.Name:match("^ENEMY") and (enemy.Position-f.Position).Magnitude<12 then threat,anchor=enemy,f;break end
					end end
					if threat then break end
				end
				if not threat then break end
				local away=root.Position-threat.Position
				local dest=threat.Position+(if away.Magnitude>.1 then away.Unit else Vector3.xAxis)*2.2
				walk(dest);fight(4);task.wait(.12)
			until not active() or os.clock()>=untilAt
			guarding=false
		end
		local target
		for _,id in order do if not actor(id) and (id~="BOT-01" or not find(id)) then target=id break end end
		if not target then return operateRobot() end
		if #view.items>=view.bagCapacity-2 and actor("FAC-14") then cache() end
		if viewRoot:GetAttribute("Period")=="NIGHT" and actor("FAC-01") then
			if (root.Position-center).Magnitude>40 then walk(door+Vector3.yAxis*3) end
			local untilAt=os.clock()+3
			repeat fight(4);task.wait(.12) until os.clock()>=untilAt or not active()
		end
		if actor("FAC-06") and (root.Position-center).Magnitude<90 then repair() end
		local recipe=recipes(target)
		local missing
		for _,m in recipe.ingredients do
			local staged=if recipe.stationTypeId then (supplies[m.contentId] or 0) else 0
			if count(m.contentId)+staged<m.required then missing=m.contentId;break end
		end
		local success=false
		if target=="FAC-14" and not actor(target) and not find("TOOL-01") and not find("TOOL-02") and count("MAT-01")>=4 and count("MAT-02")>=4 then
			note("axe",send("Craft.Instant",{recipeId="RECIPE-TOOL-01"}));task.wait(.3)
		end
		if find(target) and target~="BOT-01" then success=place(target)
		elseif missing=="ELE-01" and actor("FAC-02") and count("MAT-05")+(supplies["MAT-05"] or 0)>=2 and count("MAT-08")+(supplies["MAT-08"] or 0)>=1 then
			success=make("ELE-01","FAC-02")
		elseif missing then
			local tool=if missing=="MAT-01" then find("TOOL-02") or find("TOOL-01") elseif missing=="MAT-03" then find("TOOL-05") else nil
			if tool then success=harvest(if missing=="MAT-01" then "WOOD" else "SCRAP",tool) end
			if not success then success=house(if not find("TOOL-07") then "TOOL-07" else missing) end
		elseif recipe.stationTypeId then success=make(target,recipe.stationTypeId)
		else success=place(target) end
		if target=="FAC-17" and actor(target) and count("FUEL-01")>0 and near(actor(target).Position,4) then
			note("fuel",send("Facility.TransferFuel",{facilityId=actor(target):GetAttribute("EntityId"),direction="DEPOSIT",quantity=1}))
		end
		misses=if success then 0 else misses+1
		assert(misses<3,"three attempts without progress: "..target.."/"..tostring(missing))
	end
	return "route budget exhausted"
end
task.spawn(function()
	local ok,reason=pcall(run);note("end",ok,tostring(reason));controls:Enable()
	for _,c in connections do c:Disconnect() end
end)
return "normal route armed"
