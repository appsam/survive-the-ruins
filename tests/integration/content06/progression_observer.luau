-- Local read-only evidence. Only server-side Studio tools can invoke this probe.
local audit=Instance.new("BindableFunction")
audit.Name="ProgressionRead"
audit.OnInvoke=function()
	local w=binding and binding.controller.world()
	if not w then return nil end
	local c=w.context()
	local s=w.snapshot().slices
	return {world=c.worldId,run=c.runId,nonce=c.sessionNonce,day=w.time().day,time=c.activeTimeMs,
		phase=c.phase,inventory=s.inventory,facilities=s.facilities,crafting=s.jobs,
		power=s.power,robots=s.robots,account=s.accountPlayer,player=w.read("player","state")}
end
audit.Parent=script
task.spawn(function()
	local prev={}
	while task.wait(.15) do
		local w=binding and binding.controller.world()
		if not w then continue end
		local present={}
		for _,id in Building.ids(w) do
			local f=Building.read(w,id)
			present[id]={hp=f.hp,kind=f.definitionId}
			if not prev[id] or prev[id].hp~=f.hp then
				print("[BASE-HP]",w.context().activeTimeMs,id,f.definitionId,prev[id] and prev[id].hp or "-",f.hp)
			end
		end
		for id,entry in prev do
			if not present[id] then print("[BASE-HP]",w.context().activeTimeMs,id,entry.kind,entry.hp,"REMOVED") end
		end
		prev=present
	end
end)
