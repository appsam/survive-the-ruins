-- Content is prepared for the two arenas. Damage, timing and warning models use the live product host.
task.spawn(function()
	local ok, reason = pcall(function()
		repeat task.wait(.1) until binding and binding.live and binding.controller.world().context().phase == "ACTIVE"
		local e = binding
		local w = e.controller.world()
		for _,region in {"A","B"} do
			local rule = Data.rules.expansion[region]
			assert(w.hitBarrier(w.context(),region,rule.barrierHP,rule.requiredGrade))
			local id
			local deadline = os.clock()+6
			repeat
				task.wait(.05)
				for _,key in Enemy.ids(w) do
					local unit = Enemy.read(w,key)
					if unit.population=="BOSS" and unit.regionId==region then id=key break end
				end
			until id or os.clock()>deadline
			assert(id, "missing boss "..region)
			local unit = Enemy.read(w,id)
			local actor = e.player.Character
			actor:PivotTo(CFrame.new(unit.position.x,3,unit.position.z+2.5))
			trackCharacter(e)
			repeat task.wait() unit = Enemy.read(w,id) until unit.slamAt or os.clock()>deadline
			assert(unit.slamAt,"boss did not engage")
			local prepared = table.clone(unit)
			prepared.windup = nil
			prepared.nextAttackAt = w.context().activeTimeMs
			prepared.slamAt = if region=="A" then prepared.nextAttackAt+30000 else prepared.nextAttackAt
			if region=="A" then prepared.dashAt=prepared.slamAt end
			assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={{owner="Enemy",writes={{
				scope="enemies",key="unit:"..id,expected=unit,nextValue=prepared}}}}}))
			local before = w.read("player","state").hp
			local due, first, pattern
			deadline = os.clock()+8
			repeat
				task.wait()
				local cast = Enemy.telegraph(w,id)
				local marker = parts[id] and parts[id]:FindFirstChild("AttackWarning")
				if cast and marker and not due then
					assert(marker:GetAttribute("CastId")==cast.id)
					due,first,pattern=cast.impactAtActiveMs,w.context().activeTimeMs,cast.pattern
					assert(marker:GetAttribute("ImpactAtActiveMs")==due and first<due)
					if region=="A" then
						assert(pattern=="SWEEP" and #marker:GetChildren()==16 and marker.Size.X==cast.rangeStuds*2)
					else
						assert(pattern=="SLAM" and marker.Shape==Enum.PartType.Cylinder and marker.Size.Y==cast.rangeStuds*2)
					end
				end
				local hp=w.read("player","state").hp
				if hp<before then
					local now=w.context().activeTimeMs
					assert(due and now>=due,"damage before announced impact")
					print("[C06-CAST]",region,pattern,"warning",first,"due",due,"damage",now,"hpLoss",before-hp)
					break
				end
			until os.clock()>deadline
			assert(w.read("player","state").hp<before,"no boss impact "..region)
			actor:PivotTo(CFrame.new(0,3,0))
			trackCharacter(e)
		end
	end)
	workspace:SetAttribute("BossWarningFixture",if ok then "PASS" else tostring(reason))
end)
