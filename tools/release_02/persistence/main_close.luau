local function close(entry: Binding, serverDeadlineMs: number?)
	local drain = entry.drain
	if not drain then
		entry.closing = true
		drain = ShutdownDrain.new(entry.controller, closeClock,
			function(ms) task.wait(ms / 1000) end, function(work) task.spawn(work) end)
		entry.drain = drain
		if entry.characterRemoving then entry.characterRemoving:Disconnect(); entry.characterRemoving = nil end
		if entry.deathConnection then entry.deathConnection:Disconnect(); entry.deathConnection = nil end
		if entry.spawnWorker then pcall(task.cancel, entry.spawnWorker); entry.spawnWorker = nil end
	end
	local result = assert(drain).run(serverDeadlineMs)
	-- A joining BindToClose may resume first. The first waiter records the result
	-- and retires this binding before another callback can touch it.
	if binding ~= entry then return end
	-- Retain a bounded server-only diagnostic. Never include a save payload, receipt or account ID.
	local audit = HttpService:JSONEncode(result)
	script:SetAttribute("LastClose", audit)
	if result.status == "SAVE_UNCONFIRMED" then
		script:SetAttribute("LastUnconfirmedSave", audit)
		warn("[STR02][MEMORY] close SAVE_UNCONFIRMED", audit)
	else
		print("[STR02][MEMORY] close LEASE_RELEASED", audit)
	end
	if binding == entry then
		actors:ClearAllChildren()
		table.clear(parts)
		projected, entry.live, binding = nil, nil, nil
	end
end
