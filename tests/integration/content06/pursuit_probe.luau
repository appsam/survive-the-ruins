-- Stationary contact trial. Player positioning is fixture setup, not a free-growth run.
task.spawn(function()
	local ok, err = pcall(function()
		repeat task.wait(.1) until binding and binding.live and binding.controller.world().context().phase == "ACTIVE"
		local entry = binding
		local w = entry.controller.world()
		local target, spot
		local deadline = os.clock()+8
		repeat
			task.wait(.1)
			for _,id in Enemy.ids(w) do
				local e = Enemy.read(w,id)
				if e.definitionId ~= "ENEMY-RUNNER" then continue end
				for _,offset in {Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis} do
					local from = vector(e.position)
					local at = from+offset*20
					if not geometry.floor(point(at),2,2) or not geometry.sweep(e.position,point(at),false) then continue end
					local isolated = true
					for _, other in Enemy.ids(w) do
						if other~=id and (vector(Enemy.read(w,other).position)-at).Magnitude<42 then isolated=false break end
					end
					if isolated then target,spot=id,at break end
				end
				if target then break end
			end
		until target or os.clock()>deadline
		assert(target and spot,"no isolated clear pursuit")
		entry.player.Character:PivotTo(CFrame.new(spot))
		trackCharacter(entry)
		local last=vector(Enemy.read(w,target).position)
		local travel,hits,first,lastHit=0,0,0,0
		local hp=w.read("player","state").hp
		deadline=os.clock()+16
		repeat
			task.wait(.05)
			local enemy=assert(Enemy.read(w,target))
			local p=vector(enemy.position)
			travel+=(p-last).Magnitude
			last=p
			local now=w.context().activeTimeMs
			local current=w.read("player","state").hp
			if current<hp then
				assert(hp-current==enemy.damage,"unexpected damage")
				hits+=1
				if hits==1 then first=now end
				lastHit=now
				print("[C06-PURSUIT]", target,"hit",hits,"time",now,"damage",hp-current,"distance",(p-spot).Magnitude)
				hp=current
			end
		until hits==5 or os.clock()>deadline or w.context().phase~="ACTIVE"
		assert(hits==5,"fewer than five hits")
		print("[C06-PURSUIT] summary",hits,lastHit-first,travel)
	end)
	workspace:SetAttribute("PursuitResult",if ok then "PASS" else tostring(err))
end)
