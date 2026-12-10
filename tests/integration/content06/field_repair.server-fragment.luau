-- Test driver appended only to a disposable copy of the built Place.
task.spawn(function()
	local ok, reason = pcall(function()
		repeat task.wait(.1) until binding and binding.live and binding.controller.world().context().phase == "ACTIVE"
		local entry = binding
		local w = entry.controller.world()
		local seq = 100
		local function command(name, payload)
			local c = w.context()
			seq += 1
			local reply = entry.controller.handle(entry.id, {v=1,runId=c.runId,sessionNonce=c.sessionNonce,seq=seq,command=name,payload=payload})
			assert(reply.ok, name .. " " .. tostring(reply.code))
			return reply.result
		end
		local function apply(batch)
			assert(w.commit(w.context(), assert(batch)))
		end
		local function grant(content,n)
			apply(Inventory.plan(w, {{kind="GRANT",to="bag",contentId=content,quantity=n}},newId))
		end
		grant("TOOL-07",1)
		local wrench=assert(Inventory.readContainer(w,"bag")).orderedSlotItemRefs[1]
		command("Inventory.SetQuickslot",{index=1,itemId=wrench})
		local tested = 0
		for _,row in Data.repair.repairs do
			if string.sub(row.contentId,1,4)~="BOT-" then continue end
			local id = newId()
			local created = assert(Robot.planCreate(w,id,row.contentId))
			local g=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId=row.contentId,quantity=1,robotId=id}},newId))
			table.move(g.plans,1,#g.plans,#created.plans+1,created.plans)
			apply(created)
			local _,item=Inventory.readRobotLocation(w,id)
			local angle=tested*math.pi/3
			command("Robot.Place",{robotItemId=item,position={math.cos(angle)*3,3,math.sin(angle)*3}})
			local bot=Robot.readRobot(w,id)
			if bot.enabled then command("Robot.Stop",{robotId=id}) end
			bot=Robot.readRobot(w,id)
			local damaged=table.clone(bot)
			damaged.hp-=1
			apply({expectedRevision=w.revision(),plans={{owner="Robot",writes={{scope="robots",key="robot:"..id,expected=bot,nextValue=damaged}}}}})
			for mat,n in Building.materials(row.fullLossMaterials,1,row.maxValue) do grant(mat,n) end
			local before=Inventory.readItem(w,wrench).durability
			local action=command("Action.Begin",{intent="REPAIR",targetId=id})
			local deadline=os.clock()+8
			repeat
				task.wait(.16)
				if Robot.readRobot(w,id).hp==row.maxValue then break end
				command("Action.KeepAlive",{actionToken=action.actionToken})
			until os.clock()>=deadline
			assert(Robot.readRobot(w,id).hp==row.maxValue,"repair HP "..row.contentId)
			assert(Inventory.readItem(w,wrench).durability==before-1,"wrench debit "..row.contentId)
			tested+=1
			workspace:SetAttribute("C06FieldRepairs",tested)
			pcall(command,"Action.End",{actionToken=action.actionToken})
		end
		assert(tested==6)
	end)
	workspace:SetAttribute("C06Fixture",if ok then "PASS" else tostring(reason))
end)
