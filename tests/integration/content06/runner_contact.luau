-- Unpublished contact fixture. Set up two existing enemies, then observe real targeting and damage.
task.spawn(function()
	local events = {}
	local function log(...) table.insert(events,table.concat({...}," ")) end
	local ok,err = pcall(function()
		local deadline=os.clock()+30
		repeat task.wait(.1) until (binding and binding.live and binding.controller.world().context().phase=="ACTIVE") or os.clock()>deadline
		assert(binding and binding.live and binding.controller.world().context().phase=="ACTIVE","fixture world not active")
		local e = binding
		local w = e.controller.world()
		local ids = {}
		deadline=os.clock()+8
		repeat
			task.wait(.1)
			for _,id in Enemy.ids(w) do ids[Enemy.read(w,id).definitionId]=id end
		until (ids["ENEMY-WALKER"] and ids["ENEMY-RUNNER"]) or os.clock()>deadline
		assert(ids["ENEMY-WALKER"] and ids["ENEMY-RUNNER"],"required existing enemies not found")
		local origin = e.player.Character:GetPivot().Position
		local writes = {}
		local chosen = {ids["ENEMY-WALKER"],ids["ENEMY-RUNNER"]}
		for index,id in chosen do
			local old=Enemy.read(w,id)
			local unit=table.clone(old)
			unit.position=point(origin+Vector3.new(index*2-3,0,-10))
			unit.origin=unit.position
			unit.route=nil
			table.insert(writes,{scope="enemies",key="unit:"..id,expected=old,nextValue=unit})
		end
		assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={{owner="Enemy",writes=writes}}}))
		local grants={}
		for _,key in {"MELEE-01","MED-01","FOOD-01"} do table.insert(grants,{kind="GRANT",to="bag",contentId=key,quantity=1}) end
		assert(w.commit(w.context(),assert(Inventory.plan(w,grants,newId))))
		local bag=Inventory.readContainer(w,"bag")
		local items={}
		for _,id in bag.orderedSlotItemRefs do items[Inventory.readItem(w,id).contentId]=id end
		local seq=100
		local function send(name,payload)
			seq+=1
			local c=w.context()
			if payload.intent=="ATTACK" then
				local pose=e.player.Character:GetPivot()
				local runner=Enemy.read(w,chosen[2])
				local offset=vector(runner.position)-pose.Position
				log(c.activeTimeMs,"attack-observation","range",offset.Magnitude,"forwardDot",pose.LookVector:Dot(offset.Unit))
			end
			local r=e.controller.handle(e.id,{v=1,seq=seq,sessionNonce=c.sessionNonce,runId=c.runId,command=name,payload=payload})
			log(c.activeTimeMs,name,payload.intent or "",r.code)
			return r.result and r.result.actionToken, r.code
		end
		send("Inventory.SetQuickslot",{index=1,itemId=items["MELEE-01"]})
		local start=w.context().activeTimeMs
		local steps,token={},nil
		local lastHp=w.read("player","state").hp
		local previous={}
		for _,id in chosen do previous[id]=Enemy.read(w,id).nextAttackAt end
		deadline=os.clock()+20
		while os.clock()<deadline and w.context().phase=="ACTIVE" and w.context().activeTimeMs-start<9000 do
			task.wait(.05)
			local t=w.context().activeTimeMs-start
			local pos=e.player.Character:GetPivot()
			for index,id in chosen do
				local unit=Enemy.read(w,id)
				if unit and unit.nextAttackAt~=previous[id] then
					previous[id]=unit.nextAttackAt
					local delta=vector(unit.position)-pos.Position
					log(t,unit.definitionId,"hit-distance",math.round(delta.Magnitude*10)/10)
				end
			end
			local hp=w.read("player","state").hp
			if hp~=lastHp then log(t,"hp",hp) lastHp=hp end
			if not steps.attack and t>150 then
				steps.attack=true
				local a=send("Action.Begin",{intent="ATTACK"})
				if a then send("Action.End",{actionToken=a}) end
			elseif not steps.swing and lastHp<100 then
				steps.swing=true
				local a=send("Action.Begin",{intent="ATTACK"})
				if a then send("Action.End",{actionToken=a}) end
			elseif not steps.med and steps.swing and lastHp<100 then
				steps.med=true
				token=send("Action.Begin",{intent="USE",itemId=items["MED-01"]})
			elseif not steps.run and t>4500 then
				steps.run=true
				e.player:SetAttribute("TrialRetreat",true)
			elseif not steps.food and t>6200 then
				steps.food=true
				token=send("Action.Begin",{intent="USE",itemId=items["FOOD-01"]})
			end
			if token and t> (steps.keep or 0) then
				steps.keep=t+250
				local _,code=send("Action.KeepAlive",{actionToken=token})
				if code~="OK" then token=nil end
			end
		end
		log("end",w.context().phase,"travel",math.round((e.player.Character:GetPivot().Position-origin).Magnitude),
			"medRemaining",if Inventory.readItem(w,items["MED-01"]) then 1 else 0,"foodRemaining",if Inventory.readItem(w,items["FOOD-01"]) then 1 else 0)
	end)
	if not ok then log("ERROR",tostring(err)) end
	workspace:SetAttribute("RunnerContact",table.concat(events,"\n"))
end)
