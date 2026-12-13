--!strict
-- Isolated, seeded power and worker integration. Craft wire, battery and robot through product commands.
task.spawn(function()
	local events={}
    local clockStart=os.clock()
    local trace={kind="Studio Play, prepared inventory and positions, real production timers and server commands",events={},samples={}}
    workspace:SetAttribute("WorkerReady",true)
    local untilTime=os.clock()+120
    repeat task.wait(.12) until workspace:GetAttribute("WorkerBegin") or os.clock()>=untilTime
    assert(workspace:GetAttribute("WorkerBegin"),"not armed")
    local complete=false
	local function log(...)
        table.insert(events,table.concat({...}," "))
        table.insert(trace.events,{math.round((os.clock()-clockStart)*10)/10,...})
        workspace:SetAttribute("WorkerChain",table.concat(events,"\n"))
    end
	local ok,why=pcall(function()
		local limit=os.clock()+30
		repeat task.wait(.1) until (binding and binding.live and binding.controller.world().context().phase=="ACTIVE") or os.clock()>limit
		local e=assert(binding);local w=e.controller.world();local seq=80
		local function at(x,z)
            e.player.Character:PivotTo(CFrame.new(x,3.1,z))
            task.wait(.22)
            trackCharacter(e)
        end
        local powerModule=require(script.Parent.services.PowerService)
        task.spawn(function()
            while not complete and e.live and binding==e do
                local id=Robot.ids(w)[1]
                if id then
                    local r=Robot.readRobot(w,id)
                    local energy=powerModule.readRobotEnergy(w,id,"BOT-01")/powerModule.unitsPerE
                    if r and r.position then
                        table.insert(trace.samples,{w.context().activeTimeMs,r.activity,r.position.x,r.position.z,energy,r.charge~=nil,r.mode,r.enabled})
                        if trace.last~=r.activity then
                            trace.last=r.activity
                            log("activity",r.activity,math.floor(energy*10)/10)
                        end
                    end
                end
                task.wait(.25)
            end
        end)
		local function cmd(name,payload)
			seq+=1;local c=w.context()
			local r=e.controller.handle(e.id,{v=1,seq=seq,sessionNonce=c.sessionNonce,runId=c.runId,command=name,payload=payload})
			return r.code
		end
		local function grant(k,n)
			local cost
			if k:match("^FAC%-") then
				for _,recipe in Data.recipes.recipes do
					if recipe.outputId==k then cost=Building.materials(recipe.materials,1,1);break end
				end
				assert(cost)
			end
			assert(w.commit(w.context(),assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId=k,quantity=n,cost=cost}},newId))))
		end
		local function item(k)
			for _,id in Inventory.readContainer(w,"bag").orderedSlotItemRefs do if Inventory.readItem(w,id).contentId==k then return id end end
		end
		local function put(k,gx,gz,direct)
        gx-=11
			for _,off in {{0,0},{2,0},{-2,0},{0,2},{0,-2},{3,2},{2,3}} do
				local x,z=gx+off[1],gz+off[2];at(x*4+2,z*4-1)
				local p={gridX=x,gridZ=z,rotation=0}
				if direct then p.recipeId="RECIPE-"..k else p.itemId=assert(item(k)) end
				local code=cmd(if direct then "Build.PlaceDirect" else "Build.PlaceItem",p)
				if code=="OK" then
                    log("placed",k,x,z)
					for _,id in Building.ids(w)do local f=Building.read(w,id);if f.gridX==x and f.gridZ==z then return f end end
				end
			end
			error("placement "..k)
		end
		local function craft(station,k)
			at(station.x-2,station.z)
			log("start",k)
            local code=cmd("Craft.Start",{stationId=station.id,recipeId="RECIPE-"..k});assert(code=="OK",k.." start "..code)
			local deadline=os.clock()+90
			local craftService=require(script.Parent.services.CraftingService)
			local job
			repeat task.wait(.2);job=craftService.readJob(w,station.id) until not job or job.status=="READY" or os.clock()>=deadline
			assert(job and job.status=="READY","stalled "..k)
			code=cmd("Craft.Claim",{stationId=station.id,jobId=job.jobId});assert(code=="OK",k.." claim "..code)
			log("crafted",k)
		end
		for _,k in {"FAC-02","FAC-05","FAC-18","FAC-20"} do grant(k,1) end
		grant("FAC-20",1)
		grant("MAT-01",12)
		local machine=put("FAC-02",-42,-14)
		local station=put("FAC-05",-40,-12)
		put("FAC-18",-40,-16);put("FAC-20",-44,-17)
		put("FAC-20",-48,-15)
		local box=put("FAC-14",-43,-12,true)
		for k,n in {["MAT-03"]=48,["ELE-03"]=3,["MEC-01"]=4,["ELE-02"]=2,["MAT-05"]=4,["MAT-08"]=2} do grant(k,n) end
		craft(machine,"ELE-01");craft(machine,"ELE-01")
		craft(machine,"FAC-19");local battery=put("FAC-19",-42,-17)
		craft(station,"BOT-01")
		at(box.x-2,box.z)
		local pos={box.x-5,3,box.z}
		local code=cmd("Robot.Place",{robotItemId=assert(item("BOT-01")),position=pos})
		assert(code=="OK","place worker "..code)
		local id=assert(Robot.ids(w)[1]);at(pos[1],pos[3]+2)
		assert(cmd("Robot.Configure",{robotId=id,mode="HARVEST",resourceId="MAT-01",storageId=box.storageContainerId})=="OK")
		assert(cmd("Robot.Start",{robotId=id})=="OK");log("configured","HARVEST","MAT-01")
		local deadline=os.clock()+125; local qty=0
		repeat
			task.wait(.3);qty=0
			for _,ref in Inventory.readContainer(w,box.storageContainerId).orderedSlotItemRefs do local i=Inventory.readItem(w,ref);if i.contentId=="MAT-01" then qty+=i.quantity end end
		until qty>0 or os.clock()>deadline
		assert(qty>0,"no delivery");log("delivered",qty)
		local r=Robot.readRobot(w,id);at(r.position.x,r.position.z+1)
		code=cmd("Robot.RequestCharge",{robotId=id});assert(code=="OK","charge "..code)
		local powerService=require(script.Parent.services.PowerService)
		local startE=powerService.readRobotEnergy(w,id,"BOT-01")/powerService.unitsPerE
		log("requested",startE)
        local sawSupply=false
		deadline=os.clock()+160
		repeat
			task.wait(.25)
			r=Robot.readRobot(w,id)
			local energy=powerService.readRobotEnergy(w,id,"BOT-01")/powerService.unitsPerE
			if r.charge and energy>startE and not sawSupply then sawSupply=true log("charged",energy) end
			if sawSupply and not r.charge and r.mode=="HARVEST" and r.enabled and
				(r.activity=="MOVING" or r.activity=="WORKING" or r.activity=="DELIVERING") then
				log("resumed",r.activity,"E",energy,"battery",powerService.readBattery(w,battery.id)/powerService.unitsPerE)
				return
			end
		until os.clock()>=deadline
		error("charge and productive return unverified")
	end)
	complete=true
    log(if ok then "PASS" else "FAIL",tostring(why))
    trace.ok=ok
    trace.reason=tostring(why)
    workspace:SetAttribute("WorkerTrace",HttpService:JSONEncode(trace))
    workspace:SetAttribute("WorkerDone",true)
end)
