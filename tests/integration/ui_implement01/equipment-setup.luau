-- Unpublished QA copy only. Append at Main EOF after the existing mobile fixture.
do
	local craftQA = require("./services/CraftingService")
	local busy = false
	local function note(text)
		workspace:SetAttribute("STRUIEquipmentReady", text)
		print("[STR-UI-QA][equipment]", text)
	end
	local function prepare(phase)
		local entry = assert(binding, "player binding missing")
		local w = assert(entry.controller.world(), "world missing")
		local ctx = w.context()
		assert(ctx.phase == "ACTIVE", "start in an active run")
		local function stack(content)
			local bag = assert((Inventory.readContainer(w, "bag")))
			local total = 0
			for _, ref in bag.orderedSlotItemRefs do
				local it = assert(Inventory.readItem(w, ref))
				if it.contentId == content then total += it.quantity end
			end
			return total
		end
		local function commitGrants(ops)
			if #ops == 0 then return end
			local batch, reason = Inventory.plan(w, ops, newId)
			assert(batch, "inventory prep: " .. tostring(reason))
			assert(w.commit(w.context(), batch), "inventory prep commit failed")
		end
		if phase == "armor" then
			if stack("ARMOR-04") == 0 then
				commitGrants({{kind="GRANT",to="bag",contentId="ARMOR-04",quantity=1}})
			end
			note("ARMOR_READY")
		elseif phase == "partial" then
			local current = stack("AMMO-03")
			assert(current <= 68, "repeat in a fresh Play with at most 68 AMMO-03")
			local grants = {}
			if current < 68 then table.insert(grants,{kind="GRANT",to="bag",contentId="AMMO-03",quantity=68-current}) end
			if stack("MEC-11") == 0 then table.insert(grants,{kind="GRANT",to="bag",contentId="MEC-11",quantity=1}) end
			local bench
			for _, id in Building.ids(w) do
				local f = Building.read(w,id)
				if f and f.definitionId == "FAC-03" then bench=f break end
			end
			if not bench and stack("FAC-03") == 0 then
				table.insert(grants,{kind="GRANT",to="bag",contentId="FAC-03",quantity=1,cost={["MAT-03"]=1}})
			end
			commitGrants(grants)
			if bench then
				entry.player.Character:PivotTo(CFrame.new(bench.x,3,bench.z+6.5))
				trackCharacter(entry)
			end
			note(if bench then "BENCH_READY_START_AMMO03" else "PLACE_FAC03_THEN_START_AMMO03")
			local deadline = os.clock()+300
			while os.clock() < deadline do
				assert(entry.controller.world()==w and w.context().runId==ctx.runId and w.context().phase=="ACTIVE","run closed during prep")
				for _,id in Building.ids(w) do
					local job = craftQA.readJob(w,id)
					if job and job.recipeId=="RECIPE-AMMO-03" then
						local _,capacity,used=Inventory.readContainer(w,"bag")
						assert(capacity and used)
						if capacity>used then commitGrants({{kind="GRANT",to="bag",contentId="TOOL-01",quantity=capacity-used}}) end
						local _,afterCap,afterUsed=Inventory.readContainer(w,"bag")
						assert(afterCap==afterUsed and stack("AMMO-03")==68,"partial precondition failed")
						workspace:SetAttribute("STRUIEquipmentJob",job.jobId)
						fixtureClock.rate(1)
						note("FULL_68_OF_70_WAIT_READY_THEN_CLAIM")
						return
					end
				end
				task.wait(.1)
			end
			error("no client-started RECIPE-AMMO-03 in 300s")
		elseif phase == "rights" then
			assert(fixture, "existing LocalReviveMock disabled; use separate unpublished PROTO10 + Proto09StudioFixture Play")
			local saved,reason=entry.controller.beginDeath("StudioEquipmentQA")
			assert(saved, tostring(reason))
			assert(saved.account.userId==entry.id)
			local death=saved.run.slices.runProgress.death
			assert(type(death)=="table" and type(death.deathId)=="string" and type(death.requiredReviveTier)=="number")
			local receipt=assert(LocalReviveMock.purchase(entry.id,death.deathId,death.requiredReviveTier))
			assert(entry.controller.receive(receipt)=="PurchaseGranted","local owner fixture receipt was not granted")
			note("LOCAL_TEST_RECEIPT_GRANTED_CHECK_CONFIRMED_RIGHT")
		end
		publishView(entry)
	end
	local function trigger()
		local phase=workspace:GetAttribute("STRUIEquipmentSetup")
		if phase~="armor" and phase~="partial" and phase~="rights" then return end
		if busy then warn("[STR-UI-QA][equipment] phase still running") return end
		busy=true
		task.spawn(function()
			local ok,reason=pcall(prepare,phase)
			if not ok then note("ERROR "..tostring(reason)) end
			busy=false
		end)
	end
	workspace:GetAttributeChangedSignal("STRUIEquipmentSetup"):Connect(trigger)
	trigger()
end
