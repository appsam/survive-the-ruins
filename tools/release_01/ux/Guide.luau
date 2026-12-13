--!strict
-- Session-only observations. No remotes, persistent identifiers or generated progress.
local function newGuide()
	local g:any={done={},seen={},blocked={},seq={},alertUntil=0,seek=0}
	local tools={WOOD={"TOOL-01","TOOL-02"},STONE={"TOOL-03","TOOL-04"},ORE={"TOOL-03","TOOL-04"},SCRAP={"TOOL-05","TOOL-06"}}
	local weapons:{[string]:boolean}={["BOSS-04"]=true,["MELEE-01"]=true,["MELEE-02"]=true,["MELEE-03"]=true,["MELEE-04"]=true,["MELEE-05"]=true,["MELEE-06"]=true,["MELEE-07"]=true,["MELEE-08"]=true,["MELEE-09"]=true,["MELEE-10"]=true,["RANGED-01"]=true,["RANGED-02"]=true,["RANGED-03"]=true,["RANGED-04"]=true,["RANGED-05"]=true,["RANGED-06"]=true,["RANGED-07"]=true,["RANGED-08"]=true,["RANGED-09"]=true,["TOOL-02"]=true}
	function g.reset()
		g.far,g.farAt,g.map,g.checkAt,g.awaitId,g.destination=nil,nil,nil,nil,nil,nil
		g.done,g.seen,g.blocked,g.seq={},{},{},{}
		g.origin,g.alert,g.hint,g.foe,g.lastEnemy,g.enemyHP=nil,nil,nil,nil,nil,nil
		g.hitUntil,g.open=0,0
		g.seek,g.alertUntil,g.incoming,g.untilTime=0,0,0,0
	end
	g.reset()
	function g.observe(data:any,slot:number)
		g.items=if data then data.items else {}
		g.hand,g.ref,g.hasWeapon,g.hasTool,g.usable,g.worn=nil,nil,false,false,false,false
		if not data then return end
		g.ref=data.quickslots[slot]
		for _,ref in data.quickslots do if ref~="" then g.done.slot=true end end
		for _,item in data.items do
			if item.id==g.ref then g.hand=item end
			local id=item.contentId or ""
			if weapons[id] then g.hasWeapon=true end
			if id:match("^TOOL%-0[1-6]$") then g.hasTool=true;g.done.tool=true end
			if item.robot then g.done.robot=true end
			if item.usable then g.usable=true end
			if item.durability and item.durability==0 then g.worn=true end
		end
		if data.robot then g.done.robot=true end
		if data.storage then g.done.store=true end
		if data.station or data.jobProgress then g.done.build=true end
		if data.journal and data.journal.records then
			local history=data.journal.records
			if (history.lifetimeHarvestUnits or 0)>0 then g.done.find=true end
			if (history.lifetimeCrafts or 0)>0 then g.done.craft=true end
			if (history.lifetimeRobotsClaimed or 0)>0 then g.done.robot=true end
		end
	end
	function g.attackReason(data:any):string?
		if not data or not g.ref then return "error.NOT_READY" end
		if g.ref=="" then return "error.EMPTY_QUICKSLOT" end
		local item=g.hand
		if not item then return "error.NOT_READY" end
		if item.usable then return "ui.guide.use" end
		if not weapons[item.contentId] then return "error.WRONG_EQUIPMENT" end
		if item.durability==0 then return "error.DURABILITY_ZERO" end
		if data.weapon and data.weapon.id==item.id then
			if data.weaponDetail and data.weaponDetail.reloading then return "ui.common.reloading" end
			if data.weapon.loaded==0 then return "error.AMMO_EMPTY" end
		end
		return nil
	end
	function g.need(id:string):string?
		local material=id:match("%-([A-Z]+)%-%d+$")
		local choices=if material then (tools :: any)[material] else nil
		if choices and (not g.hand or not table.find(choices,g.hand.contentId)) then
			for _,it in g.items do
				if table.find(choices,it.contentId) and (it.durability or 0)>0 then return it.contentId end
			end
			return choices[1]
		end
		return nil
	end
	function g.event(name:string,p:any,r:any,now:number)
		local family=if name:match("^Loot%.") then "loot" elseif name=="Action.Begin" then tostring(p.intent) else name
		if not r.seq or r.seq<=(g.seq[family] or 0) then return end
		g.seq[family]=r.seq
		if not r.ok then
			if name=="Loot.Open" and r.code=="COOLDOWN" and p.lootSiteId then
				-- Back off navigation only. This is not a respawn time.
				g.blocked[p.lootSiteId]=now+12
				g.alert,g.alertUntil="ui.guide.wait",now+3
			g.farAt=nil
			elseif r.code=="INVENTORY_FULL" then
				g.alert,g.alertUntil="error.INVENTORY_FULL",now+3
			end
			return
		end
		if name=="Loot.Open" then g.blocked[p.lootSiteId]=nil;g.alertUntil=0 end
		local result=r.result
		if (name=="Loot.Take" or name=="Loot.TakeAll") and result and type(result.acceptedQuantity)=="number" and result.acceptedQuantity>0 then
			g.done.find=true;g.seek=0
		elseif name=="Inventory.SetQuickslot" then g.done.slot=true
		elseif name=="Action.Begin" and p.intent=="ATTACK" then g.done.attack=true
		elseif name=="Craft.Instant" or name=="Craft.Claim" then g.done.craft=true
		elseif name=="Craft.StartRepair" then g.done.repair=true
		elseif name=="Robot.Place" or name=="Robot.Start" then g.done.robot=true end
	end
	function g.goal(now:number,mobile:boolean,day:number?,active:number?,hungry:boolean,ready:boolean):string?
		local d=g.done
		if not d.move and not d.find and now>=g.seek then return if mobile then "stick" else "move" end
		if day==1 and active and active>=420 and active<540 and not g.seen.night then return "night" end
		if hungry and g.usable and not g.seen.use then return "use" end
		if g.seek>now then return "find" end
		if not d.find and not g.hasTool and not g.hasWeapon then return "find" end
		if not d.bag and not g.seen.bag then return "bag" end
		if not d.slot and not g.seen.slot and (g.hasTool or g.hasWeapon) then return "slot" end
		if not d.attack and ready and not g.seen.attack then return "attack" end
		if g.worn and not d.repair and not g.seen.repair then return "repair" end
		if not d.tool and not g.seen.tool then return "tool" end
		if not d.craft and not g.seen.craft then return "craft" end
		if d.craft and not d.build and not g.seen.build then return "build" end
		if d.build and not d.store and not g.seen.store then return "store" end
		if d.build and d.store and not d.robot and not g.seen.robot then return "robot" end
		return nil
	end
	return g
end
