-- Local-only preparation. Inputs and all gameplay decisions stay in the live client and server.
workspace:GetAttributeChangedSignal("STRUITime"):Connect(function()
	local entry = assert(binding)
	local world = assert(entry.controller.world())
	local t = world.context().activeTimeMs % 720000
	if workspace:GetAttribute("STRUITime") == "night" then
		fixtureClock.step((568000 - t) % 720000)
	elseif workspace:GetAttribute("STRUITime") == "death" then
		entry.controller.damage("StudioCombat", 100)
	else
		return
	end
	publishView(entry)
end)
