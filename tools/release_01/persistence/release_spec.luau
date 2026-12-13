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
local Boundary=require("./OfflineBoundary")

local now,active,serial=0,0,0
local function clock():number return now end
local function wait100() now+=100 end
local function id():string serial+=1; return "fixture-"..(10000+serial) end
local function accessGuard()
    for _,mode in {"", "DEV","PROD","CLOUD","dev","MEMORY "} do
        assert(not Boundary.open(mode,clock))
    end
    local a=assert((Boundary.open("MEMORY",clock)))
    local b=assert((Boundary.open("MEMORY",clock)))
    assert(not a.cloud and not a.checkout and a.store~=b.store)
    assert(not a.resolveProduct(1001) and a.requestPurchase()=="PRICE_UNAVAILABLE")
    assert(a.processReceipt({PlayerId=99,ProductId=1001,PurchaseId="offline"})=="NotProcessedYet")
    print("GATE denied unknown/DEV/PROD, separate memory stores, no product resolver or grant")
end
accessGuard()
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
local function connect(user:number)
    return Session.new({
        userId=user,store=fake.port,unixMs=clock,activeMs=function()return active end,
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
    -- The first two update attempts fail before committing, the third wins at 6 seconds.
    control.failWrites=2
    local status,attempts=Boundary.drain(server,clock,wait100)()
    assert(status=="LEASE_RELEASED",status)
    assert(attempts==61 and row(101).meta.lease.expiresAtUnixMs==0)
    assert(server.receive({PlayerId=101,ProductId=1,PurchaseId="late"})=="NotProcessedYet")
    now+=3600000
    local nextServer,nextWorld=live(101)
    local ctx=nextWorld.context()
    assert(ctx.worldId==original.worldId and ctx.runId==original.runId and ctx.sessionNonce~=original.sessionNonce)
    assert(ctx.leaseEpoch>original.leaseEpoch and nextWorld.time().activeTimeMs==runtime)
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
    print("RESTORE isolated accounts, blocked second session, 4 facilities + tool/pack, carried robot, battery units",batteryUnits,"remainingMs",job.remainingActiveMs,"claim once; shutdown polls",attempts)
end
combinedRestore()

local Rights=require("@game/ServerScriptService/Server/services/MonetizationService")
local Codec=require("@game/ServerScriptService/Server/persistence/Codec")
local function paidReplay()
    local uid=103
    local s,w=live(uid)
    local observed:{[string]:boolean}={}
    for _,pass in Data.products.passes do observed[pass.key]=true end
    local gold=assert((Rights.planPasses(w,observed,id)))
    assert(w.commit(w.context(),gold))
    local wanted=assert((Rights.selectSkin(w,"PLAYER","THEME-01")))
    assert(w.commit(w.context(),wanted))
    local unknown,err=Rights.planPasses(w,{},id)
    assert(not unknown and not err)
    assert(Rights.cosmetics(w).equipped.PLAYER=="THEME-01")
    local function receipt(product:number,owner:number?,label:string?)
        return {PlayerId=owner or uid,ProductId=product,PurchaseId=label or ("order-"..product)}
    end
    local before=control.writes
    assert(s.receive(receipt(99))=="NotProcessedYet")
    assert(s.receive(receipt(98))=="NotProcessedYet")
    assert(s.receive(receipt(1,101))=="NotProcessedYet")
    assert(before==control.writes)
    control.retryTransform=true
    control.loseResponses=1
    control.failReads=1
    assert(s.receive(receipt(1))=="NotProcessedYet")
    assert(s.rightsStatus().state=="UNAVAILABLE")
    assert(row(uid).payment.rights["right:order-1"].status=="UNUSED")
    assert(s.receive(receipt(1))=="NotProcessedYet")
    now+=2000
    assert(s.receive(receipt(1))=="PurchaseGranted")
    assert(s.rightsStatus().state=="CONFIRMED")
    assert(control.writes==before+1)
    assert(s.receive(receipt(2,nil,"order-1"))=="NotProcessedYet")
    assert(control.writes==before+1)
    for i=2,18 do assert(s.receive(receipt(i))=="PurchaseGranted") end
    assert(control.writes==before+18)
    assert(s.close())
    local newServer,newWorld=live(uid)
    assert(Rights.cosmetics(newWorld).equipped.PLAYER=="THEME-01")
    for _,pass in Data.products.passes do assert(newWorld.read("accountEntitlements",pass.key)==true) end
    local writes=control.writes
    for i,spec in Data.products.developerProducts do
        assert(newServer.receive(receipt(i))=="PurchaseGranted")
        local rec=row(uid)
        local order=rec.payment.receipts["order-"..i]
        assert(order.productKey==spec.key and order.tier==spec.baseTier and rec.payment.rights[order.rightId].status=="UNUSED")
    end
    local persisted=row(uid)
    local n,m=0,0
    for _ in persisted.payment.rights do n+=1 end
    for _ in persisted.payment.receipts do m+=1 end
    assert(n==18 and m==18 and writes==control.writes)
    assert(newServer.close())
    print("RECEIPT synthetic 18 tiers, 5 verified passes, lost ACK, unknown owner/product, changed SKU denied, replay across close 18 grants and 0 duplicate writes")
end
paidReplay()

local function failedClose()
    local uid=104
    local s,w=live(uid)
    local first=row(uid)
    local unopened=give(w,"MAT-01",1)
    control.failWrites=3
    local rev=control.writes
    local mark=clock()
    local status,count=Boundary.drain(s,clock,wait100)()
    assert(status=="SAVE_UNCONFIRMED" and count==80 and clock()-mark==8000)
    assert(rev==control.writes and control.failWrites==0)
    assert(row(uid).meta.storageRevision==first.meta.storageRevision)
    local denied,reason=connect(uid).acquire()
    assert(not denied and reason=="LOCKED")
    now=first.meta.lease.expiresAtUnixMs+1
    local nextSession,current=live(uid)
    assert(current.context().worldId==first.account.worldId and current.context().runId==first.run.runId)
    assert(not Inventory.readItem(current,unopened))
    assert(nextSession.close())
    print("RISK three injected pre-write failures at 0/2/6s exhaust 8s close budget; an unsaved wood grant is absent after lease expiry while last commit survives")
end
failedClose()

local function extraRetry()
    local uid=107
    local s,w=live(uid)
    local item=give(w,"MAT-01",1)
    local start=clock()
    control.failWrites=3
    local rev=control.writes
    local status,count=Boundary.drain(s,clock,wait100,"EXTRA_RETRY")()
    assert(status=="LEASE_RELEASED" and count==141 and clock()-start==14000)
    assert(rev+1==control.writes and row(uid).meta.lease.expiresAtUnixMs==0)
    local successor,restored=live(uid)
    assert(assert(Inventory.readItem(restored,item)).quantity==1)
    assert(successor.close())
    print("TRIAL identical three failures, 16s candidate confirms exactly one commit at 14s and recovers the item")
end
extraRetry()

local function delayedInFlight()
    local uid=108
    local s=live(uid)
    local waitForClose=Boundary.drain(s,clock,wait100,"EXTRA_RETRY")
    control.pauseAfterUpdate=true
    local status:string?=nil
    local thread=coroutine.create(function()
        status=waitForClose()
    end)
    assert(coroutine.resume(thread) and coroutine.status(thread)=="suspended")
    now+=16001
    assert(coroutine.resume(thread) and coroutine.status(thread)=="dead")
    assert(status=="LATE_RELEASE_ACK" and row(uid).meta.lease.expiresAtUnixMs==0)
    print("LATE suspended update resumes at 16001ms and remains distinct from an in-budget release")
end
delayedInFlight()

local function delayedClose()
    local uid=105
    local s,w=live(uid)
    local material=give(w,"MAT-03",4)
    control.pauseAfterUpdate=true
    local initial=row(uid).meta.lease.epoch
    local recorded:string?=nil
    local thread=coroutine.create(function()
        local _,failure=s.close()
        recorded=failure
    end)
    assert(coroutine.resume(thread) and coroutine.status(thread)=="suspended")
    assert(row(uid).meta.lease.expiresAtUnixMs==0)
    assert(s.receive({PlayerId=uid,ProductId=2,PurchaseId="late"})=="NotProcessedYet")
    local successor,restored=live(uid)
    assert(restored.context().leaseEpoch==initial+1)
    assert(assert(Inventory.readItem(restored,material)).quantity==4)
    local owned=row(uid)
    local writes=control.writes
    assert(coroutine.resume(thread) and coroutine.status(thread)=="dead")
    assert(control.writes==writes and row(uid).meta.lease.leaseId==owned.meta.lease.leaseId)
    assert(successor.close())
    print("SESSION closed server callback after takeover cannot overwrite, successor owns complete inventory",recorded or "old ACK")
end
delayedClose()

local function incompatible()
    local uid=106
    local s=live(uid)
    assert(s.close())
    local old=row(uid)
    local invalid=table.clone(old)
    invalid.meta=table.clone(old.meta)
    invalid.meta.runtime={accountRecordVersion=999}
    local wire=assert(Codec.pack(invalid))
    fake.seed("user:"..uid,wire)
    local before=control.writes
    local ok,reason=connect(uid).acquire()
    assert(not ok and reason=="UNSUPPORTED_VERSION" and control.writes==before)
    assert(fake.raw("user:"..uid)==wire)
    local prior=table.clone(old)
    prior.meta=table.clone(old.meta)
    prior.meta.runtime=nil
    fake.seed("user:"..uid,assert(Codec.pack(prior)))
    local resumed=live(uid)
    assert(assert(row(uid).meta.runtime).accountRecordVersion==1)
    assert(row(uid).run.runId==old.run.runId and row(uid).account.worldId==old.account.worldId)
    assert(resumed.close())
    print("MIGRATION unsupported revision preserved with 0 writes, valid legacy account migrated with same world and run")
end
incompatible()
