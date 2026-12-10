-- The two final blows use the production command route. Only setup damage and positioning are synthetic.
task.spawn(function()
	repeat task.wait(.2) until workspace:GetAttribute("C06Economy") ~= nil
	local ok, reason = pcall(function()
		assert(workspace:GetAttribute("C06Economy") == "PASS")
		local entry = binding
		local world = entry.controller.world()
		local seq = 5000
		local function send(commandName, payload)
			local ctx = world.context()
			seq += 1
			local request = {v=1, runId=ctx.runId, sessionNonce=ctx.sessionNonce, seq=seq, command=commandName, payload=payload}
			local reply = entry.controller.handle(entry.id, request)
			assert(reply.ok, commandName .. " " .. tostring(reply.code))
			return reply, request
		end
		local grant = assert(Inventory.plan(world, {{kind="GRANT",to="bag",contentId="MELEE-10",quantity=1}}, newId))
		assert(world.commit(world.context(), grant))
		local weapon
		for _,id in Inventory.readContainer(world, "bag").orderedSlotItemRefs do
			if Inventory.readItem(world, id).contentId == "MELEE-10" then weapon = id end
		end
		send("Inventory.SetQuickslot", {index=1,itemId=assert(weapon)})
		for _,region in {"A","B"} do
			local boss
			for _,id in Enemy.ids(world) do
				local unit = Enemy.read(world,id)
				if unit.population=="BOSS" and unit.regionId==region then boss=unit break end
			end
			assert(boss, "boss missing " .. region)
			local aim = Vector3.new(boss.position.x,boss.position.y,boss.position.z)
			entry.player.Character:PivotTo(CFrame.lookAt(aim+Vector3.new(0,0,3),aim))
			trackCharacter(entry)
			local weakened=table.clone(boss)
			weakened.hp=1
			local batch={expectedRevision=world.revision(),plans={{owner="Enemy",writes={{
				scope="enemies",key="unit:"..boss.id,expected=boss,nextValue=weakened}}}}}
			assert(world.commit(world.context(),batch))
			local reply,request=send("Action.Begin",{intent="ATTACK"})
			local replay=entry.controller.handle(entry.id,request)
			assert(replay.stateRevision==reply.stateRevision and not Enemy.read(world,boss.id),"boss still alive "..region)
			local reward=assert(Resource.readDrop(world,"defeat:"..boss.id))
			assert(reward.kind=="BOSS" and reward.expiresAtMs==nil)
			if reply.result and reply.result.actionToken then send("Action.End",{actionToken=reply.result.actionToken}) end
			workspace:SetAttribute("C06Boss"..region,true)
			task.wait(1)
		end
	end)
	workspace:SetAttribute("C06BossResult",if ok then "PASS" else tostring(reason))
end)
