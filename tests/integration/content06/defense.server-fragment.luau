-- Prepare two powered turrets and one wounded ordinary enemy in the live formal district.
task.spawn(function()
	repeat task.wait(.2) until workspace:GetAttribute("C06BossResult") ~= nil
	local ok, reason = pcall(function()
		assert(workspace:GetAttribute("C06BossResult") == "PASS")
		local entry = binding
		local world = entry.controller.world()
		local seq = 8000
		local turrets = {}
		for _, x in {7,10} do
			entry.player.Character:PivotTo(CFrame.new(x*4-1,3,47))
			trackCharacter(entry)
			local grant = assert(Inventory.plan(world, {{kind="GRANT",to="bag",contentId="FAC-09",quantity=1,cost={["MAT-03"]=1}}},newId))
			assert(world.commit(world.context(),grant))
			local item
			for _,id in Inventory.readContainer(world,"bag").orderedSlotItemRefs do
				if Inventory.readItem(world,id).contentId=="FAC-09" then item=id end
			end
			local ctx=world.context()
			seq+=1
			local reply=entry.controller.handle(entry.id,{v=1,seq=seq,runId=ctx.runId,sessionNonce=ctx.sessionNonce,
				command="Build.PlaceItem",payload={itemId=assert(item),gridX=x,gridZ=12,rotation=0}})
			assert(reply.ok,reply.code)
			for _,id in Building.ids(world) do
				local f=Building.read(world,id)
				if f.gridX==x and f.gridZ==12 then table.insert(turrets,id) end
			end
		end
		assert(#turrets==2)
		local unit
		for _,id in Enemy.ids(world) do
			local candidate=Enemy.read(world,id)
			if candidate.population=="ROAM" and candidate.regionId=="S" and not candidate.summoner then unit=candidate break end
		end
		assert(unit)
		local target=table.clone(unit)
		target.position={x=34,y=3,z=57}
		target.hp=19
		local before=world.read("accountPlayer","lifetimeEnemyKills") or 0
		assert(world.commit(world.context(),{expectedRevision=world.revision(),plans={{owner="Enemy",
			writes={{scope="enemies",key="unit:"..unit.id,expected=unit,nextValue=target}}}}}))
		local powered={}
		local deadline=os.clock()+8
		repeat
			task.wait(.05)
			local supply=entry.live.power()
			for _,id in turrets do
				local flow=supply and supply.consumption[id]
				if flow and flow.poweredMs>0 then powered[id]=true end
			end
		until not Enemy.read(world,unit.id) or os.clock()>deadline
		assert(not Enemy.read(world,unit.id),"no turret kill")
		assert(world.read("accountPlayer","lifetimeEnemyKills")==before+1,"kill tally")
		assert(powered[turrets[1]] and powered[turrets[2]],"missing attack power")
		-- Renew the session for manual UI input with a fresh client sequence.
		local robot
		for _,id in Robot.ids(world) do
			local r=Robot.readRobot(world,id)
			if r.definitionId=="BOT-02" then robot=r break end
		end
		entry.player.Character:PivotTo(CFrame.new(robot.position.x,3,robot.position.z))
		trackCharacter(entry)
		close(entry)
		start(entry.player)
	end)
	workspace:SetAttribute("C06DefenseResult",if ok then "PASS" else tostring(reason))
end)
