--!strict
-- CPU probe, not an engine benchmark. Seeded rosters, flat open terrain,
-- synchronous straight paths, no rendering, no network and no cloud writes.
local Session:any=require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Vertical:any=require("@game/ServerScriptService/Server/bootstrap/VerticalWorld")
local Inventory:any=require("@game/ServerScriptService/Server/services/InventoryService")
local Buildings:any=require("@game/ServerScriptService/Server/services/BuildingService")
local Robot:any=require("@game/ServerScriptService/Server/services/RobotService")
local Enemy:any=require("@game/ServerScriptService/Server/services/EnemyService")
local Data:any=require("@game/ServerScriptService/Server/config/RuntimeData")
local Fake=require("./FakeDataStore")
local steps=tonumber((...)) or 120
assert(steps>=8 and steps<=1000)
local specs:any={}
for _,row in Data.content.definitions do specs[row.id]=row.stats end

local function execute(index:number,counts:any)
    local function at(x:number,z:number)return {x=x,y=3,z=z} end
    local now,idCounter,paths=0,0,0
    local function clock()return now end
    local function id()
        idCounter+=1
        return "mix-"..(10000+idCounter)
    end
    local map={
        sites={},arenaCenter=at(325,-325),barrier={point=at(375,-375),workPoints={}},
        inside=function(p:any)return math.abs(p.x)<390 and math.abs(p.z)<390 end,
        inArena=function(p:any)return p.x>310 and p.z< -300 end,
        clear=function()return true end,sweep=function()return true end,
        floor=function()return 3 end,trace=function()return nil end,
        terrainVersion=function()return 0 end,barricade=function()return nil end,
        dayOneRoamers=math.min(30,counts.enemies),
    }
    local fake=Fake.new(clock)
    local live:any
    local machine=Session.new({
        userId=812000+index,store=fake.port,unixMs=clock,activeMs=clock,
        newId=id,spawn=at(0,0),
        prepareCharacter=function(_:any,done:any)done(true,nil) end,publish=function()end,
        computePath=function(_:any,goal:any,done:any)
            paths+=1
            done({{point=goal,jump=false}})
            return nil
        end,
        gameplay=function(w:any)live=Vertical.new(w,map,id) return live end,
        resolveProduct=function()return nil end,
    })
    assert(machine.acquire())
    assert(machine.activate())
    machine.watchdog()
    local w=assert(machine.world())
    local function put(batch:any)
        local result,err=w.commit(w.context(),batch)
        assert(result,tostring(err))
    end
    local function save(owner:string,scope:string,values:any)
        local writes={}
        for k,row in values do table.insert(writes,{scope=scope,key=k,expected=w.read(scope,k),nextValue=row}) end
        put({expectedRevision=w.revision(),plans={{owner=owner,writes=writes}}})
    end
    -- Seed stationary power and light consumers together with plain cover.
    local fids,records={},{}
    for i=1,counts.facilities do
        local key="post"..(1000+i)
        local def=({"FAC-18","FAC-19","FAC-20","FAC-21","FAC-06","FAC-06","FAC-06","FAC-06"})[(i-1)%8+1]
        local stat=specs[def]
        local gx,gz=(i-1)%20*3-30,15+math.floor((i-1)/20)*3
        table.insert(fids,key)
        records["facility:"..key]={id=key,definitionId=def,hp=stat.maxHP,gridX=gx,gridZ=gz,rotation=0,
            x=gx*4+stat.gridCells[1]*2,z=gz*4+stat.gridCells[2]*2,y=3,width=stat.gridCells[1],depth=stat.gridCells[2],
            installedAtActiveMs=0,cost={["MAT-01"]=8},lightEnabled=if def=="FAC-21" then true else nil}
    end
    records.ids=fids
    save("Building","facilities",records)
    assert(#Buildings.ids(w)==counts.facilities)
    -- Exercise the real create, ownership and placement planners. Command throttling is outside this probe.
    for i=1,counts.robots do
        local key="guard"..i
        local create=assert(Robot.planCreate(w,key,"BOT-03"))
        local inv=assert(Inventory.plan(w,{{kind="GRANT",to="bag",contentId="BOT-03",quantity=1,robotId=key}},id))
        table.move(inv.plans,1,#inv.plans,#create.plans+1,create.plans)
        put(create)
        local item=Inventory.readContainer(w,"bag").orderedSlotItemRefs[1]
        local z=-150+((i-1)%25)*7
        local x=-63+math.floor((i-1)/25)*6
        machine.trackPosition({x,3,z+3},0)
        local plan=live.planners["Robot.Place"](w.context(),{command="Robot.Place",payload={robotItemId=item,position={x,3,z}}},w)
        assert(plan.kind=="WRITE",tostring(plan.code))
        put(plan.batch)
    end
    machine.trackPosition({0,3,0},0)
    assert(#Robot.ids(w)==counts.robots)
    local units,ids={},{}
    for _,k in Enemy.ids(w) do ids[k]=true end
    for i=#Enemy.ids(w)+1,counts.enemies do
        local key="bench-"..i
        local def=Data.rules.enemies[(i-1)%#Data.rules.enemies+1]
        local p=at(-89-8*math.floor((i-1)/25),-150+((i-1)%25)*7)
        ids[key]=true
        units["unit:"..key]={id=key,definitionId=def.id,population="ROAM",regionId="S",spawnDay=1,slot="S:"..i,
            position=p,origin=p,hp=def.baseHP,maxHp=def.baseHP,damage=def.basePlayerOrRobotDamage,
            facilityDamage=def.day1FacilityDamageRounded,nextAttackAt=0}
    end
    units.units=ids
    save("Enemy","enemies",units)
    assert(#Enemy.ids(w)==counts.enemies)
    local times,ms={},{}
    local start=w.revision()
    local low=counts.enemies
    local max=0
    for i=1,steps do
        now+=50
        local t=os.clock()
        machine.watchdog()
        local elapsed=(os.clock()-t)*1000
        table.insert(times,elapsed)
        table.insert(ms,string.format("%.3f",elapsed))
        if i%20==0 or i==steps then
            local n=#Enemy.ids(w)
            low=math.min(low,n)
            max=math.max(max,n)
            assert(w.context().phase=="ACTIVE")
        end
    end
    table.sort(times)
    print("P"..index,counts.enemies,counts.robots,counts.facilities,low,max,#Robot.ids(w),#Buildings.ids(w),
        w.context().activeTimeMs,w.revision()-start,paths,times[math.ceil(steps*.5)],times[math.ceil(steps*.95)],times[steps],table.concat(ms,","))
end
for i,c in Data.rules.limits.loadTestCases do execute(i,c) end
