-- Prepared geometry test on the formal district with the production placement planner.
task.spawn(function()
	local events={}
	local function log(...) table.insert(events,table.concat({...}," ")) end
	local ok,err=pcall(function()
		local untilAt=os.clock()+30
		repeat task.wait(.1) until (binding and binding.live and binding.controller.world().context().phase=="ACTIVE") or os.clock()>untilAt
		local e=assert(binding);local w=e.controller.world();local seq=300
		local origin=Vector3.new(-144,3,-155)
		local goal=Vector3.new(-144,3,-119)
		local h=workspace.RuinsDistrict.Buildings["S01-BL06"]
		local entrance=h:GetAttribute("Entrance")
		assert((entrance-Vector3.new(-144,0,-149)).Magnitude<2)
		local function probe()
			local mask={}
			for x=-11,11 do
				local d=Vector3.xAxis*x
				mask[#mask+1]=if geometry.sweep(point(origin+d),point(goal+d),false) then "1" else "0"
			end
			local path=game.PathfindingService:CreatePath({AgentRadius=2,AgentCanJump=false})
			path:ComputeAsync(origin,goal)
			log("path",path.Status.Name,#path:GetWaypoints(),"sweep",table.concat(mask))
			path:Destroy()
		end
		probe()
		assert(w.commit(w.context(),assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId="MAT-01",quantity=40}},newId))))
		for gx=-38,-35 do
			local gz=-36
			e.player.Character:PivotTo(CFrame.new(gx*4+2,3,gz*4+7))
			trackCharacter(e);seq+=1
			local c=w.context()
			local reply=e.controller.handle(e.id,{v=1,seq=seq,sessionNonce=c.sessionNonce,runId=c.runId,
				command="Build.PlaceDirect",payload={gridX=gx,gridZ=gz,rotation=0,recipeId="RECIPE-FAC-06"}})
			log("grid",gx,gz,reply.code)
		end
		e.player.Character:PivotTo(CFrame.new(-144,3,-115));trackCharacter(e)
		task.wait(1)
		probe()
	end)
	if not ok then log("ERROR",tostring(err)) end
	workspace:SetAttribute("FormalDoorProof",table.concat(events,"\n"))
end)
