-- Runs only when appended to an unpublished fixture copy of Main.
task.spawn(function()
	local ok, detail = pcall(function()
		repeat task.wait(.1) until binding and binding.live and binding.controller.world().context().phase == "ACTIVE"
		local entry = binding
		local w = entry.controller.world()
		local wood, stone
		for _, site in geometry.sites do
			if site.id:match("^S%d+%-WOOD%-") and not wood then wood = site end
			if site.id:match("^S%d+%-STONE%-") and not stone then stone = site end
		end
		assert(wood and stone)
		local seq = 100
		local function send(name, payload, expected)
			seq += 1
			local c = w.context()
			local reply = entry.controller.handle(entry.id, {v=1,seq=seq,runId=c.runId,sessionNonce=c.sessionNonce,command=name,payload=payload})
			assert(reply.code == expected, name .. ": " .. reply.code .. " expected " .. expected)
			return reply
		end
		local function hit(site, code)
			return send("Action.Begin", {intent="HARVEST",targetId=site.id}, code)
		end
		local plan = assert(Inventory.plan(w, {{kind="GRANT",to="bag",contentId="TOOL-01",quantity=1}}, newId))
		assert(w.commit(w.context(),plan))
		local axe = Inventory.readContainer(w,"bag").orderedSlotItemRefs[1]
		local before = Inventory.readItem(w,axe).durability
		hit(wood,"EMPTY_QUICKSLOT")
		send("Inventory.SetQuickslot",{index=1,itemId=axe},"OK")
		hit(stone,"WRONG_EQUIPMENT")
		hit(wood,"OUT_OF_RANGE")
		local at = Vector3.new(wood.point.x,wood.point.y,wood.point.z)
		local approach = at + Vector3.new(0,0,3)
		entry.player.Character:PivotTo(CFrame.lookAt(approach,at))
		trackCharacter(entry)
		local wall = Instance.new("Part")
		wall.Size = Vector3.new(4,6,.4)
		wall.Anchored = true
		wall.Position = (approach+at)/2
		wall.Parent = workspace
		hit(wood,"BLOCKED")
		wall:Destroy()
		assert(Inventory.readItem(w,axe).durability == before)
		local hp = Resource.readSite(w,wood.id).hp
		local swing = hit(wood,"OK")
		assert(Resource.readSite(w,wood.id).hp < hp and Inventory.readItem(w,axe).durability == before-1)
		send("Action.End",{actionToken=swing.result.actionToken},"OK")
		send("Inventory.SetQuickslot",{index=1,clear=true},"OK")
		close(entry)
		start(entry.player)
	end)
	print("[C06-FIX][harvest]",ok,detail)
	workspace:SetAttribute("HarvestFixture",if ok then "PASS" else tostring(detail))
end)
