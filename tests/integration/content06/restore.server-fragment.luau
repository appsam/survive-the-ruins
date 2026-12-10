task.spawn(function()
 repeat task.wait(.1) until workspace:GetAttribute("C06Fixture") ~= nil
 local ok,msg=pcall(function()
 assert(workspace:GetAttribute("C06Fixture")=="PASS")
 local e=binding
 local w=e.controller.world()
 local ctx=w.context()
 local wallets=require(script.Parent.services.MonetizationService)
 local rights=assert(wallets.planPasses(w,{PASS_SKIN_01=true},newId))
 assert(w.commit(ctx,rights))
 local r=e.controller.handle(e.id,{v=1,runId=ctx.runId,sessionNonce=ctx.sessionNonce,seq=999,command="Skin.Select",payload={targetKind="PLAYER",themeId="THEME-01"}})
 assert(r.ok,tostring(r.code))
 for _,region in {"A","B"} do
  assert(w.region(region).status~="OPEN")
  local rule=Data.rules.expansion[region]
  assert(w.hitBarrier(w.context(),region,rule.barrierHP,rule.requiredGrade))
  task.wait(.6)
  assert(not map.Gates[region].CanCollide and map:GetAttribute("Region"..region.."Open"))
  if region=="A" then assert(map.Gates.B.CanCollide) end
 end
 assert(w.region("C").status=="LOCKED" and w.region("D").status=="LOCKED")
 local untilAt=os.clock()+8
 local bosses={}
 repeat
  for _,id in Enemy.ids(w) do local unit=Enemy.read(w,id) if unit.population=="BOSS" then bosses[unit.regionId]=id end end
  task.wait(.2)
 until (bosses.A and bosses.B) or os.clock()>untilAt
 assert(bosses.A and bosses.B,"missing one or both bosses")
 local prior=Robot.ids(w)
 local elapsed=w.time().activeTimeMs
 close(e)
 assert(binding==nil,"failed to release")
 start(e.player)
 local deadline=os.clock()+10
 repeat task.wait(.2) until (binding and binding.controller.world() and binding.controller.world().context().phase=="ACTIVE") or os.clock()>deadline
 local nextW=assert(binding.controller.world())
 local current=nextW.context()
 assert(current.runId==ctx.runId and current.worldId==ctx.worldId and current.sessionNonce~=ctx.sessionNonce)
 assert(nextW.time().activeTimeMs>=elapsed and nextW.time().activeTimeMs-elapsed<10000)
 assert(nextW.region("A").status=="OPEN" and nextW.region("B").status=="OPEN")
 assert(Enemy.read(nextW,bosses.A) and Enemy.read(nextW,bosses.B))
 for _,id in prior do assert(Robot.readRobot(nextW,id).hp==Robot.readRobot(w,id).hp) end
 assert(wallets.cosmetics(nextW).equipped.PLAYER=="THEME-01")
 workspace:SetAttribute("C06RestoredBots",#prior)
 end)
 workspace:SetAttribute("C06RestoreResult",if ok then "PASS" else tostring(msg))
end)
