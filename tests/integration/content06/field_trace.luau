-- Append to Main only in a disposable LOCAL Studio copy. No remotes or state writes.
task.spawn(function()
	local priorHP, priorPhase, priorRun
	local sampled = false
	while task.wait(.1) do
		local w = binding and binding.controller.world()
		if not w then continue end
		local c = w.context()
		if priorRun ~= c.runId then
			priorRun, sampled, priorHP, priorPhase = c.runId, false, nil, nil
		end
		local p = w.read("player","state")
		if not p then continue end
		local roster = Enemy.ids(w)
		if not sampled and #roster > 0 then
			local positions = {}
			for _, id in roster do
				local unit = Enemy.read(w,id)
				table.insert(positions, string.format("%s/%s@%.1f,%.1f",id,unit.definitionId,unit.position.x,unit.position.z))
			end
			print("[C06-FIELD] population",#roster,table.concat(positions," "))
			sampled = true
		end
		if priorHP == p.hp and priorPhase == c.phase then continue end
		local close = {}
		for _, id in roster do
			local enemy = Enemy.read(w,id)
			local dx, dz = p.position[1]-enemy.position.x,p.position[3]-enemy.position.z
			local distance = math.sqrt(dx*dx+dz*dz)
			if distance < 30 then table.insert(close,string.format("%s/%s@%.1f",id,enemy.definitionId,distance)) end
		end
		local death = w.read("runProgress","death")
		local hand = Inventory.activeHand(w)
		print(string.format("[C06-FIELD] %s t=%d pos=%.1f,%.1f hp=%.1f delta=%.1f hunger=%.1f slot=%d hand=%s cause=%s nearby=%s",
			c.phase,c.activeTimeMs,p.position[1],p.position[3],p.hp,p.hp-(priorHP or p.hp),p.hunger,p.selectedSlot,
			if hand then hand.contentId else "empty",if death then death.cause else "-",table.concat(close,",")))
		priorHP,priorPhase = p.hp,c.phase
	end
end)
