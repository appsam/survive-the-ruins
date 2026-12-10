task.spawn(function()
repeat task.wait(.2) until workspace:GetAttribute("C06RestoreResult")~=nil
local ok,why=pcall(function()
 assert(workspace:GetAttribute("C06RestoreResult")=="PASS")
 local e=binding local w=e.controller.world() local seq=2000
 local function send(name,payload)
  local c=w.context() seq+=1
  local reply=e.controller.handle(e.id,{v=1,sessionNonce=c.sessionNonce,runId=c.runId,seq=seq,command=name,payload=payload})
  assert(reply.ok,name.." "..tostring(reply.code))
 end
 local function at(x,z)
  e.player.Character:PivotTo(CFrame.new(x,3,z)) trackCharacter(e)
 end
 local function grant(kind,amount,cost)
  local b=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId=kind,quantity=amount,cost=cost}},newId))
  assert(w.commit(w.context(),b))
  for _,i in Inventory.readContainer(w,"bag").orderedSlotItemRefs do if Inventory.readItem(w,i).contentId==kind then return i end end
 end
 local function install(kind,gx,gz)
  at(gx*4-1,gz*4-1)
  local item=grant(kind,1,{["MAT-03"]=1})
  send("Build.PlaceItem",{itemId=item,gridX=gx,gridZ=gz,rotation=0})
  for _,i in Building.ids(w) do local f=Building.read(w,i) if f.gridX==gx and f.gridZ==gz then return f end end
  error("installed facility absent")
 end
 local generator=install("FAC-17",4,4)
 at(generator.x-2,generator.z)
 grant("FUEL-01",2,nil)
 send("Facility.TransferFuel",{facilityId=generator.id,direction="DEPOSIT",quantity=2})
 local battery=install("FAC-19",7,4)
 local light=install("FAC-21",9,4)
 at(light.x-2,light.z)
 send("Facility.SetLight",{facilityId=light.id,enabled=true})
 local producer=install("FAC-12",5,8)
 at(31,31) grant("MAT-01",12,nil)
 send("Build.PlaceDirect",{recipeId="RECIPE-FAC-14",gridX=8,gridZ=8,rotation=0})
 local box
 for _,id in Building.ids(w) do local f=Building.read(w,id) if f.definitionId=="FAC-14" then box=f end end
 assert(box,"storage missing")
 local worker
 for _,id in Robot.ids(w) do if Robot.readRobot(w,id).definitionId=="BOT-01" then worker=id end end
 at(0,0)
 send("Robot.Configure",{robotId=worker,mode="COLLECT",targetId="FAC-12",resourceId="MAT-03",storageId=box.storageContainerId})
 send("Robot.Start",{robotId=worker})
 local elapsed=w.context().activeTimeMs
 local deadline=os.clock()+195
 repeat
 task.wait(.5)
 local lamp=parts[light.id] and parts[light.id]:FindFirstChildOfClass("PointLight")
 if lamp and lamp.Enabled and lamp.Range==24 then workspace:SetAttribute("C06Light",true) end
 local output=Inventory.readContainer(w,"production:"..producer.id)
 if output and next(output.orderedSlotItemRefs) then workspace:SetAttribute("C06Production",true) end
 local c=Inventory.readContainer(w,box.storageContainerId)
 for _,id in c.orderedSlotItemRefs do if Inventory.readItem(w,id).contentId=="MAT-03" then workspace:SetAttribute("C06Delivery",Inventory.readItem(w,id).quantity) break end end
 until workspace:GetAttribute("C06Delivery") or os.clock()>deadline or w.context().phase~="ACTIVE"
 assert(workspace:GetAttribute("C06Light"),"authoritative lamp")
 assert(workspace:GetAttribute("C06Delivery"),"no delivery within observation; phase "..w.context().phase)
end)
workspace:SetAttribute("C06Economy",if ok then "PASS" else tostring(why))
end)
