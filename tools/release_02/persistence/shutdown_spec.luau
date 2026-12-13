--!strict
-- This executable is a CLI fixture. No live service calls, IDs, offers or Studio commands.
local Session=require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Vertical=require("@game/ServerScriptService/Server/bootstrap/VerticalWorld")
local Inventory=require("@game/ServerScriptService/Server/services/InventoryService")
local Power=require("@game/ServerScriptService/Server/services/PowerService")
local Buildings=require("@game/ServerScriptService/Server/services/BuildingService")
local Craft=require("@game/ServerScriptService/Server/services/CraftingService")
local Robot=require("@game/ServerScriptService/Server/services/RobotService")
local Schema=require("@game/ServerScriptService/Server/persistence/SaveSchema")
local World=require("@game/ServerScriptService/Server/services/WorldService")
local Data=require("@game/ServerScriptService/Server/config/RuntimeData")
local Value=require("@game/ReplicatedStorage/Shared/utils/Value")
local Fake=require("./FakeDataStore")
local Drain=require("@game/ServerScriptService/Server/persistence/ShutdownDrain")
local Rights=require("@game/ServerScriptService/Server/services/MonetizationService")
local function immediate(work: () -> ()) work() end

local now,active,serial=0,0,0
local function clock():number return now end
local function advance(ms:number) now+=ms end
local function id():string serial+=1; return "fixture-"..(10000+serial) end
local map: Vertical.Geometry={
    sites={},arenaCenter={x=84,y=3,z=-72},
    barrier={point={x=84,y=3,z=-24},workPoints={}},
    inside=function(p) return math.abs(p.x)<123 and math.abs(p.z)<123 end,
    inArena=function(p) return p.x>54 and p.x<114 and p.z< -26 end,
    clear=function() return true end,sweep=function() return true end,
    floor=function() return 3 end,trace=function() return nil end,
    terrainVersion=function() return 0 end,barricade=function() return nil end,
}
local fake=Fake.new(clock)
local control=fake.controls
local Port=require("@game/ServerScriptService/Server/persistence/DataStorePort")
local Memory=require("@game/ServerScriptService/Server/persistence/MemoryDataStore")
local function connect(user:number,store:Port.Store?)
    return Session.new({
        userId=user,store=store or fake.port,unixMs=clock,activeMs=function()return active end,
        newId=id,spawn={x=0,y=3,z=100},
        prepareCharacter=function(_,done)done(true,nil) end, publish=function()end,
        computePath=function(_,goal,done)done({{point=goal,jump=false}});return nil end,
        gameplay=function(w) return Vertical.new(w,map,id) end,
        resolveProduct=function(product)
            if product==99 then error("provider unavailable") end
            local spec=Data.products.developerProducts[product]
            return if spec then {key=spec.key,tier=spec.baseTier} else nil
        end,
    })
end
local function live(user:number)
    local s=connect(user)
    local ok,issue=s.acquire()
    assert(ok,tostring(issue))
    assert(s.activate())
    s.watchdog()
    local w=assert(s.world())
    assert(w.context().phase=="ACTIVE")
    return s,w
end
local function row(uid:number)
    return assert((Schema.decode(fake.raw("user:"..uid),uid)))
end
local function give(w:World.World,name:string,q:number,install:boolean?):string
    local op:Inventory.Grant={kind="GRANT",to="bag",contentId=name,quantity=q,
        cost=if install then {["MAT-03"]=1} else nil}
    assert(w.commit(w.context(),assert((Inventory.plan(w,{op},id)))))
    for _,item in assert((Inventory.readContainer(w,"bag"))).orderedSlotItemRefs do
        if assert(Inventory.readItem(w,item)).contentId==name then return item end
    end
    error(name)
end
local seq=0
local function input(s:Session.Controller,cmd:string,payload:Value.Dictionary)
    local ctx=assert(s.world()).context()
    seq+=1
    return s.handle(101,{v=1,seq=seq,runId=ctx.runId,sessionNonce=ctx.sessionNonce,command=cmd,payload=payload})
end
local function combinedRestore()
    local server,w=live(101)
    local original=w.context()
    local observed:{[string]:boolean}={}
    for _,pass in Data.products.passes do observed[pass.key]=true end
    assert(w.commit(w.context(),assert((Rights.planPasses(w,observed,id)))))
    assert(server.receive({PlayerId=101, ProductId=1, PurchaseId="retain"})=="PurchaseGranted")
    local other,otherWorld=live(102)
    assert(otherWorld.context().worldId~=original.worldId)
    assert(otherWorld.context().runId~=original.runId)
    local locked,why=connect(101).acquire()
    assert(not locked and why=="LOCKED")
    give(w,"MAT-01",36); give(w,"MAT-03",15)
    local pack=give(w,"BAG-01",1)
    local tool=give(w,"TOOL-02",1)
    local changes:{Inventory.Operation}={
        {kind=("EQUIP"::"EQUIP"),slot="BAG",itemId=pack},
        {kind=("QUICKSLOT"::"QUICKSLOT"),index=2,itemId=tool},
        {kind="WEAR",itemId=tool,by=3},
    }
    assert(w.commit(w.context(),assert((Inventory.plan(w,changes,id)))))
    local function place(what:string,x:number,z:number,install:boolean?):string
        local result=if install then input(server,"Build.PlaceItem",{itemId=give(w,what,1,true),gridX=x,gridZ=z,rotation=0})
            else input(server,"Build.PlaceDirect",{recipeId="RECIPE-"..what,gridX=x,gridZ=z,rotation=0})
        assert(result.ok,what.." "..result.code)
        for _,ref in Buildings.ids(w) do
            if assert(Buildings.read(w,ref)).definitionId==what then return ref end
        end
        error("not placed")
    end
    local bench=place("FAC-01",-2,24)
    place("FAC-14",1,24)
    place("FAC-18",-2,25,true)
    local battery=place("FAC-19",0,25,true)
    local create=assert((Robot.planCreate(w,"worker","BOT-01")))
    local robot:Inventory.Grant={kind="GRANT",to="bag",contentId="BOT-01",quantity=1,robotId="worker"}
    local inv=assert((Inventory.plan(w,{robot},id)))
    table.move(inv.plans,1,#inv.plans,#create.plans+1,create.plans)
    assert(w.commit(w.context(),create))
    local spend=assert((Power.planConsumeRobot(w,"worker","BOT-01",60000,0)))
    assert(w.commit(w.context(),{expectedRevision=w.revision(),plans={spend}}))
    assert(input(server,"Craft.Start",{stationId=bench,recipeId="RECIPE-PRC-01"}).ok)
    now+=1200;active+=1200;server.watchdog()
    local job=assert(Craft.readJob(w,bench))
    local batteryUnits=Power.readBattery(w,battery)
    assert(job.remainingActiveMs>0 and job.remainingActiveMs<5000)
    assert(batteryUnits>0)
    local runtime=w.time().activeTimeMs
    assert(#Buildings.ids(otherWorld)==0 and not Inventory.readQuickslot(otherWorld,2))
    assert(other.close())
    control.failWrites=3
    local result=Drain.new(server,clock,advance,immediate).run()
    assert(result.status=="LEASE_RELEASED" and result.updates==4)
    assert(row(101).meta.lease.expiresAtUnixMs==0)
    assert(server.receive({PlayerId=101,ProductId=1,PurchaseId="late"})=="NotProcessedYet")
    now+=3600000
    local nextServer,nextWorld=live(101)
    local ctx=nextWorld.context()
    assert(ctx.worldId==original.worldId and ctx.runId==original.runId and ctx.sessionNonce~=original.sessionNonce)
    assert(ctx.leaseEpoch>original.leaseEpoch and nextWorld.time().activeTimeMs==runtime)
    assert(row(101).payment.rights["right:retain"].status=="UNUSED")
    for _,pass in Data.products.passes do assert(nextWorld.read("accountEntitlements",pass.key)==true) end
    assert(#Buildings.ids(nextWorld)==4)
    assert(Inventory.readEquipment(nextWorld,"BAG")==pack and Inventory.readQuickslot(nextWorld,2)==tool)
    assert(assert(Inventory.readItem(nextWorld,tool)).durability==assert(Inventory.readItem(w,tool)).durability)
    assert(Power.readBattery(nextWorld,battery)==batteryUnits)
    assert(Robot.readRobot(nextWorld,"worker") and Inventory.readRobotLocation(nextWorld,"worker")=="CARRIED")
    assert(Power.readRobotEnergy(nextWorld,"worker","BOT-01")==Power.readRobotEnergy(w,"worker","BOT-01"))
    local restored=assert(Craft.readJob(nextWorld,bench))
    assert(restored.jobId==job.jobId and restored.remainingActiveMs==job.remainingActiveMs)
    now+=restored.remainingActiveMs;active+=restored.remainingActiveMs;nextServer.watchdog()
    assert(assert(Craft.readJob(nextWorld,bench)).status=="READY")
    local claim={stationId=bench,jobId=job.jobId}
    assert(input(nextServer,"Craft.Claim",claim).ok)
    assert(not input(nextServer,"Craft.Claim",claim).ok)
    assert(nextServer.close())
    print("RESTORE isolated accounts, blocked second session, 4 facilities + tool/pack, carried robot, battery units",batteryUnits,"remainingMs",job.remainingActiveMs,"claim once; 5 passes and unused right; shutdown ms",result.elapsedMs)
end
combinedRestore()

-- Same one-item, three-write loss case as R01, same 8 s cutoff.
local function transient()
    local uid=104
    local s,w=live(uid)
    local uidItem=give(w,"MAT-01",1)
    local prior,started=control.writes,clock()
    local writes:{number}={}
    local function waitFor(ms:number)
        advance(ms)
        if control.failWrites==2-#writes and #writes<3 then table.insert(writes,now-started-ms) end
    end
    control.failWrites=3
    local result,owner=Drain.new(s,clock,waitFor,immediate).run()
    assert(owner and result.status=="LEASE_RELEASED" and result.elapsedMs<8000)
    assert(result.updates==4 and control.writes==prior+1 and control.failWrites==0)
    assert(Drain.BUDGET_MS==8000 and result.elapsedMs==5350)
    assert(writes[1]==0 and writes[2]==2000 and writes[3]==4000)
    now+=120001
    local successor,restored=live(uid)
    assert(assert(Inventory.readItem(restored,uidItem)).quantity==1)
    assert(successor.close())
    print("R02_REPRO failures=3 writes=1 restored=1 budget=8000ms events(ms)",writes[1],writes[2],writes[3],result.elapsedMs)
end
transient()

local function responseLost()
    for index=0,1 do
        local uid=150+index
        local s,w=live(uid)
        local item=give(w,"MAT-01",1)
        local previous,reads=control.writes,control.reads
        control.loseResponses=1; control.failReads=index; control.retryTransform=true
        local r=Drain.new(s,clock,advance,immediate).run()
        assert(r.status=="LEASE_RELEASED" and r.updates==1+index and control.writes==previous+1)
        assert(control.reads==reads+1+index)
        local t,world=live(uid)
        assert(assert(Inventory.readItem(world,item)).quantity==1)
        assert(t.close())
        print("LOST_ACK fresh read failures",index,"updates",r.updates,"writes",1)
    end
end
responseLost()

local function outage()
    local uid=160
    local s,w=live(uid)
    local retained=give(w,"MAT-01",4)
    now+=31000; assert(s.save())
    local snapshot=fake.raw("user:"..uid)
    local last=row(uid)
    local pending=give(w,"MAT-03",2)
    control.failWrites=100
    local result=Drain.new(s,clock,advance,immediate).run()
    assert(result.status=="SAVE_UNCONFIRMED" and result.elapsedMs==8000 and result.dirty)
    assert(result.operation=="CLOSE" and result.revision==last.meta.storageRevision)
    assert(result.updates<=10 and fake.raw("user:"..uid)==snapshot)
    local ok,denied=connect(uid).acquire()
    assert(not ok and denied=="LOCKED")
    control.failWrites=0
    now=last.meta.lease.expiresAtUnixMs+1
    control.failReads=1
    local writes=control.writes
    local reload=connect(uid)
    local success,failure=reload.acquire()
    assert(not success and failure=="UNAVAILABLE" and reload.world()==nil and writes==control.writes)
    assert(fake.raw("user:"..uid)==snapshot)
    now+=2000
    assert(reload.acquire() and reload.activate());reload.watchdog()
    local restored=assert(reload.world())
    assert(restored.context().worldId==last.account.worldId and restored.context().runId==last.run.runId)
    assert(assert(Inventory.readItem(restored,retained)).quantity==4)
    assert(not Inventory.readItem(restored,pending))
    assert(reload.close())
    print("OUTAGE",result.status,result.cause,"updates",result.updates,"prior commit intact, latest pending lost, failed load creates 0 writes, previous world/run restored")
end
outage()

local function spawnSuspended(body:()->()):thread
    local co=coroutine.create(body)
    local ok,err=coroutine.resume(co)
    assert(ok,tostring(err));assert(coroutine.status(co)=="suspended")
    return co
end
local function finish(co:thread)
    local ok,err=coroutine.resume(co)
    assert(ok,tostring(err));assert(coroutine.status(co)=="dead")
end

local function stalled()
    for k=1,2 do
        local uid=180+k
        local s,w=live(uid)
        local item=give(w,"MAT-01",4)
        local writes=control.writes
        control.pauseBeforeUpdate=k==1; control.pauseAfterUpdate=k==2
        local threadRef:thread?=nil
        local d=Drain.new(s,clock,advance,function(work)threadRef=spawnSuspended(work) end)
        local status=d.run()
        assert(status.status=="SAVE_UNCONFIRMED" and status.inFlight and status.elapsedMs==8000)
        assert(status.cause=="TIMEOUT_IN_FLIGHT" and control.writes==writes+k-1)
        -- The old update either missed the commit entirely, or committed but its ACK was lost.
        finish(assert(threadRef))
        assert(control.writes==writes+k-1 and d.run()==status)
        now+=120001
        local newer,world=live(uid)
        assert((Inventory.readItem(world,item)~=nil)==(k==2))
        assert(newer.close())
        print("STALLED",if k==1 then "before" else "after","commit, report immutable",status.elapsedMs,status.cause)
    end
end
stalled()

local function takeover()
    local uid=171
    local s,w=live(uid)
    local item=give(w,"MAT-01",3)
    local old=row(uid)
    local successor:Session.Controller?=nil
    local worker:thread?=nil
    local function pause(ms:number)
        advance(ms)
        local t,restored=live(uid)
        successor=t
        assert(restored.context().leaseEpoch==old.meta.lease.epoch+1)
        assert(assert(Inventory.readItem(restored,item)).quantity==3)
        local prev=fake.raw("user:"..uid)
        finish(assert(worker))
        assert(prev==fake.raw("user:"..uid))
    end
    control.pauseAfterUpdate=true
    local result=Drain.new(s,clock,pause,function(body)worker=spawnSuspended(body) end).run()
    assert(result.status=="SAVE_UNCONFIRMED" and result.cause=="SESSION_LOST")
    assert(assert(successor).close())
    print("STALE_ACK takeover before return",result.status,result.cause,"successor data preserved")
end
takeover()

local function previousSave()
    local uid=174
    local s,w=live(uid)
    give(w,"MAT-01",2)
    now+=31000
    control.pauseBeforeUpdate=true
    local autosave=spawnSuspended(function()
        local saved,err=s.save()
        assert(not saved and err=="CLOSED")
    end)
    local latest=give(w,"MAT-03",3)
    local writes=control.writes
    local resumed=false
    local function step(ms:number)
        if not resumed then
            resumed=true
            assert(not s.save())
            assert(not s.handle(uid,{}).ok)
            assert(s.receive({PlayerId=uid,ProductId=1,PurchaseId="late"})=="NotProcessedYet")
            assert(control.writes==writes)
            finish(autosave)
        end
        advance(ms)
    end
    local result=Drain.new(s,clock,step,immediate).run()
    assert(result.status=="LEASE_RELEASED" and result.updates==1 and control.writes==writes+2)
    local successor,restored=live(uid)
    assert(assert(Inventory.readItem(restored,latest)).quantity==3)
    assert(successor.close())
    print("AUTOSAVE queued before close, newest staged generation preserved, concurrent command/save/receipt gated")
end
previousSave()

local function pendingBackoff()
    local uid=185
    local s,w=live(uid)
    local item=give(w,"MAT-01",1)
    now+=31000
    control.failWrites=4
    for _,ms in {0,2000,4000,8000} do
        now+=ms
        local saved,denied=s.save()
        assert(not saved and denied=="UNAVAILABLE")
    end
    assert(control.failWrites==0)
    local r=Drain.new(s,clock,advance,immediate).run()
    assert(r.elapsedMs==0 and r.status=="LEASE_RELEASED" and r.updates==2)
    local restored,world=live(uid)
    assert(Inventory.readItem(world,item));assert(restored.close())
    print("BACKOFF previous 15s autosave delay bypassed at shutdown, same pending SAVE then CLOSE")
end
pendingBackoff()

local function joined()
    local s,w=live(192)
    local item=give(w,"MAT-01",8)
    local started=now
    local queued:thread?=nil
    local invoked=0
    local function dispatch(cb:()->())
        invoked+=1
        queued=spawnSuspended(cb)
    end
    local function wait(ms:number)
        if coroutine.isyieldable() then coroutine.yield() else advance(ms) end
    end
    -- Advance deterministic threads manually so both callbacks start before either is done.
    local d=Drain.new(s,clock,wait,dispatch)
    control.failWrites=2
    local results:{[string]:Drain.Report}={}
    local owner=spawnSuspended(function()
        local r,first=d.run()
        assert(first);results.owner=r
    end)
    now+=100
    local joiner=spawnSuspended(function()
        local r,first=d.run(started+1000)
        assert(not first);results.joiner=r
    end)
    local limit=0
    while coroutine.status(owner)~="dead" do
        limit+=1; assert(limit<27)
        advance(50)
        for _,co in {assert(queued),joiner,owner} do
            if coroutine.status(co)~="dead" then
                local ok,err=coroutine.resume(co)
                assert(ok,tostring(err))
            end
        end
    end
    local r=assert(results.owner)
    assert(r==results.joiner and invoked==1 and r.status=="LEASE_RELEASED" and r.elapsedMs<1000)
    local repeated,first=d.run()
    assert(not first and r==repeated and invoked==1)
    local t,restored=live(192)
    assert(assert(Inventory.readItem(restored,item)).quantity==8);assert(t.close())
    print("JOIN one worker, two concurrent callers, budget shortened to 1000 ms, elapsedMs",r.elapsedMs)
end
joined()

local function dying()
    local uid=197
    local s,w=live(uid)
    local item=give(w,"MAT-03",3)
    local old=row(uid)
    control.failWrites=3
    assert(s.damage("LETHAL",200)==nil)
    assert(w.context().phase=="SAVING_TRANSITION")
    local report=Drain.new(s,clock,advance,immediate).run()
    assert(report.status=="LEASE_RELEASED" and row(uid).run.status=="DEAD_PENDING")
    local nextServer=connect(uid)
    assert(nextServer.acquire() and nextServer.activate())
    local world=assert(nextServer.world())
    assert(world.context().phase=="DEAD_PENDING" and world.context().runId==old.run.runId)
    assert(world.context().worldId==old.account.worldId and Inventory.readItem(world,item))
    assert(nextServer.close())
    print("DEATH pending transition flushed before CLOSE, same world, same run, inventory retained, no implicit restart")
end
dying()

local function receipt()
    local uid=198
    local s,w=live(uid)
    local ref={PlayerId=uid,ProductId=2,PurchaseId="delayed"}
    control.loseResponses=1;control.failReads=1
    assert(s.receive(ref)=="NotProcessedYet")
    local item=give(w,"MAT-01",2)
    local result=Drain.new(s,clock,advance,immediate).run()
    assert(result.status=="LEASE_RELEASED")
    assert(row(uid).payment.rights["right:delayed"].status=="UNUSED")
    local t,restored=live(uid)
    local writes=control.writes
    assert(t.receive(ref)=="PurchaseGranted" and writes==control.writes)
    assert(assert(Inventory.readItem(restored,item)).quantity==2)
    assert(t.close())
    print("RECEIPT pending lost ACK and lost read, rights preserved after restart, duplicate grants 0")
end
receipt()

-- Use Main's exact per-process MemoryDataStore, wrapping only the faulting calls.
local function memoryHost()
    local uid=205
    local port=Memory(clock)
    local failures,writes=0,0
    local adapter:Port.Store={
        measure=port.measure,getFresh=port.getFresh,
        update=function(key,transform)
            if failures>0 then failures-=1;error("temporary failure") end
            local result=port.update(key,transform)
            if result then writes+=1 end
            return result
        end,
    }
    local s=connect(uid,adapter)
    assert(s.acquire() and s.activate());s.watchdog()
    local previous=assert(s.world())
    local item=give(previous,"MAT-01",1)
    local worldId,runId=previous.context().worldId,previous.context().runId
    failures=3
    local result=Drain.new(s,clock,advance,immediate).run()
    assert(result.status=="LEASE_RELEASED" and result.elapsedMs==5350 and writes==2 and failures==0)
    local successor=connect(uid,port)
    assert(successor.acquire() and successor.activate());successor.watchdog()
    local loaded=assert(successor.world())
    assert(loaded.context().worldId==worldId and loaded.context().runId==runId)
    assert(assert(Inventory.readItem(loaded,item)).quantity==1)
    assert(successor.close())
    assert(port.getFresh("user:"..uid)~=nil and Memory(clock).getFresh("user:"..uid)==nil)
    print("HOST_STORE real MemoryDataStore + injected failures=3, item recovered on same store, separate process store is empty")
end
memoryHost()
