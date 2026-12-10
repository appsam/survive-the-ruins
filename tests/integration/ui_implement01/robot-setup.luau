
-- Private, unpublished Studio QA only. Set STRUIRobotSetup on the server to opt in.
task.spawn(function()
	repeat task.wait(.2) until workspace:GetAttribute("STRUIRobotSetup") == true
	local ok, why = pcall(function()
		assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0)
		local e = assert(binding, "no player binding")
		local w, live = assert(e.controller.world()), assert(e.live)
		assert(w.context().phase == "ACTIVE", "world not active")
		local power = require("./services/PowerService")
		local schema = require("./security/CommandSchema")
		local seq = 0
		local function commit(batch)
			local applied, reason = w.commit(w.context(),assert(batch))
			assert(applied,tostring(reason))
		end
		-- Use the product planners for setup without advancing the client's CommandRouter sequence.
		local function setupCommand(name,payload)
			seq += 1
			live.beforeCommand()
			local c=w.context()
			local parsed, issue = schema.parse({v=1,sessionNonce=c.sessionNonce,runId=c.runId,seq=seq,command=name,payload=payload})
			assert(parsed,name.." "..tostring(issue))
			local decision=live.planners[name](c,parsed.command,w)
			assert(decision.kind=="WRITE",name.." "..tostring(decision.code))
			commit(decision.batch)
		end
		local function at(x,y,z)
			assert(e.player.Character):PivotTo(CFrame.new(x,y,z))
			trackCharacter(e)
		end
		local function grant(kind,count,cost)
			local batch,err=Inventory.plan(w,{{kind="GRANT",contentId=kind,quantity=count,to="bag",cost=cost}},newId)
			assert(batch,kind.." "..tostring(err))
			commit(batch)
			for _,id in assert(Inventory.readContainer(w,"bag")).orderedSlotItemRefs do
				if assert(Inventory.readItem(w,id)).contentId==kind then return id end
			end
			error("granted item absent: "..kind)
		end
		local slots={{"FAC-20",0,0,2},{"FAC-17",-4,0,2},{"FAC-19",-1,-2,1},{"FAC-12",4,3,2},{"FAC-14",-4,4,1}}
		local gx,gz
		for _,ox in {8,14,-8,24,-18,30,-30} do
			for _,oz in {8,16,-8,25,-18,30,-30} do
				local valid=true
				for _,spec in slots do
					local side=spec[4]*4
					local q={x=(ox+spec[2])*4+side/2,y=3,z=(oz+spec[3])*4+side/2}
					if not geometry.floor(q,side,side) or geometry.inArena(q) then valid=false break end
				end
				if valid and geometry.floor({x=ox*4+4,y=3,z=oz*4+14},8,9) and geometry.floor({x=ox*4+8,y=3,z=oz*4+17},3,3) then
					gx,gz=ox,oz break
				end
			end
			if gx then break end
		end
		assert(gx and gz,"no empty installation site")
		local built={}
		for _,spec in slots do
			local kind,x,z=spec[1],gx+spec[2],gz+spec[3]
			at(x*4-1,3,z*4-1)
			if kind=="FAC-14" then
				grant("MAT-01",12,nil)
				setupCommand("Build.PlaceDirect",{recipeId="RECIPE-FAC-14",gridX=x,gridZ=z,rotation=0})
			else
				setupCommand("Build.PlaceItem",{itemId=grant(kind,1,{["MAT-03"]=1}),gridX=x,gridZ=z,rotation=0})
			end
			for _,id in Building.ids(w) do
				local f=assert(Building.read(w,id))
				if f.gridX==x and f.gridZ==z then built[kind]=f break end
			end
			assert(built[kind],"missing "..kind)
		end
		local gen,battery,station,producer,storage=built["FAC-17"],built["FAC-19"],built["FAC-20"],built["FAC-12"],built["FAC-14"]
		at(gen.x-2,gen.y,gen.z)
		grant("FUEL-01",4,nil)
		setupCommand("Facility.TransferFuel",{facilityId=gen.id,direction="DEPOSIT",quantity=4})
		at(producer.x-2,producer.y,producer.z)
		setupCommand("Facility.SetProduction",{facilityId=producer.id,resourceContentId="MAT-03"})
		local id=newId()
		local created=assert(Robot.planCreate(w,id,"BOT-01"))
		local fresh=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId="BOT-01",robotId=id,quantity=1}},newId))
		table.move(fresh.plans,1,#fresh.plans,#created.plans+1,created.plans)
		commit(created)
		local _,portable=Inventory.readRobotLocation(w,id)
		local dock={x=station.x,y=station.y,z=station.z+station.depth*2+2}
		local waitAt={x=dock.x,y=dock.y,z=dock.z+4}
		local from={x=waitAt.x+4,y=waitAt.y,z=waitAt.z+3}
		local observer={x=waitAt.x+2,y=waitAt.y,z=waitAt.z-1}
		at(observer.x,observer.y,observer.z)
		setupCommand("Robot.Place",{robotItemId=assert(portable),position={from.x,from.y,from.z}})
		local spent=assert(power.planConsumeRobot(w,id,"BOT-01",450000,0))
		commit({expectedRevision=w.revision(),plans={spent}})
		projectWorld(w,live)
		assert(geometry.sweep(from,waitAt,false) and geometry.sweep(waitAt,dock,false),"charge corridor blocked")
		workspace:SetAttribute("STRUIRobotId",id)
		workspace:SetAttribute("STRUIChargerId",station.id)
		workspace:SetAttribute("STRUIBatteryId",battery.id)
		workspace:SetAttribute("STRUIStorageId",storage.storageContainerId)
		workspace:SetAttribute("STRUIProducerId",producer.id)
		workspace:SetAttribute("STRUIRobotObserver",Vector3.new(observer.x,observer.y,observer.z))
		workspace:SetAttribute("STRUIRobotReady","AWAITING_POWER")
		local deadline=os.clock()+35
		repeat task.wait(.1) until power.readBattery(w,battery.id)>0 or os.clock()>deadline
		assert(power.readBattery(w,battery.id)>0,"battery not accumulating: unpause fixture clock")
		workspace:SetAttribute("STRUIRobotInitialE",power.readRobotEnergy(w,id,"BOT-01")/power.unitsPerE)
		workspace:SetAttribute("STRUIBatteryInitialE",power.readBattery(w,battery.id)/power.unitsPerE)
		publishView(e)
	end)
	workspace:SetAttribute("STRUIRobotReady",if ok then "READY" else tostring(why))
	print("[D UI studio fixture] Robot setup",workspace:GetAttribute("STRUIRobotReady"))
end)
