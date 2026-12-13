--!strict
-- Actual candidate functions with synthetic read ports and geometry. No Studio clocks changed.
local ai:any=require("./EnemyService")
local rules:any=require("./RuntimeData").rules
local pos={x=0,y=3,z=0}
local user={position={0,3,0},hp=100,userId=1}
local opened=true
local visible=true
local step=true
local read:any={
    read=function(s:string,k:string)
        if s=="regions" and k=="S" then return {status=if opened then "OPEN" else "LOCKED"}
        elseif s=="player" and k=="state" then return user end
        return nil
    end,
    revision=function()return 5 end,
    navigationVersion=function()return 1 end,
}
local blank={nearby=function()return {}end,get=function()return nil end}
local options:any={world=read,map={lineClear=function()return visible end,regionAt=function()return "S" end,
    pathTerrainVersion=function()return 1 end, stepClear=function()return step end,
    blockingBarricade=function()return nil end},robots=blank,buildings=blank}
local function enemy(id:string)
    return {id="e",definitionId=id,hp=60,maxHp=60,position=pos,origin=pos,population="ROAM",regionId="S",nextAttackAt=0}
end
local function fresh()
    return {nextThink=0,retryAt=0,roamOrdinal=0}
end
local function detect(gap:number,night:boolean,brain:any):boolean
    user.position[1]=gap
    return ai.acquire(options,enemy("ENEMY-WALKER"),brain,if night then 630000 else 100,night,false)~=nil
end
for _,n in {false,true} do
    local gate=if n then 112 else 36
    local extra=if n then 8 else 4
    local b=fresh()
    assert(not detect(gate+.01,n,b))
    assert(detect(gate,n,b) and detect(gate+extra,n,b))
    assert(not detect(gate+extra+.01,n,b) and not detect(gate+.01,n,b))
    visible=false
    local a=fresh()
    assert(detect(7,n,a))
    user.position[1]=2
    local response=ai.think(options,{activeTimeMs=if n then 540100 else 3000},enemy("ENEMY-WALKER"),a)
    assert(response.request and not response.batch,"wall must require a path, not contact")
    visible=true
    opened=false
    assert(not detect(2,n,fresh()))
    opened=true
    user.hp=0
    assert(not detect(2,n,fresh()))
    user.hp=100
end
assert(not detect(36.5,false,fresh()))
-- The time samples include both sides of dusk, full night, dawn and the following night.
local schedule={
    {1000,0},{539999,0},{540000,0},{555000,2/27},{570000,7/27},
    {585000,.5},{600000,20/27},{615000,25/27},{630000,1},{719999,1},
    {720000,0},{1259999,0},{1260000,1},{1439999,1},{1440000,0}
}
for _,case in schedule do
    local clock,k=case[1],case[2]
    local function test(gap:number,b:any)
        user.position[1]=gap
        return ai.acquire(options,enemy("ENEMY-WALKER"),b,clock,clock%720000>=540000,false)~=nil
    end
    local gate=36+76*k
    local hold=40+80*k
    local b=fresh()
    assert(not test(gate+.001,b))
    assert(test(gate-.001,b) and test(hold-.001,b))
    assert(not test(hold+.001,b) and not test(gate+.001,b))
end
-- Fixed distance samples from the Route 08 outdoor stop at 539 s. Replay sensing
-- separately from movement, terrain and first injury. No grace timer at close range.
local probes={{51.748,26400},{67.713,40200},{72.920,44200},{77.471,47800},
    {80.265,50000},{99.698,67200},{113.215,-1},{119.563,-1},{35,0}}
for _,test in probes do
    user.position[1]=test[1]
    local first=-1
    local b=fresh()
    for elapsed=0,90000,200 do
        if ai.acquire(options,enemy("ENEMY-WALKER"),b,540000+elapsed,true,false) then
            first=elapsed
            break
        end
    end
    assert(first==test[2])
end
print("PASS 9 stationary-distance checks. Six alerts spread from 26.4 to 67.2s. Close alert remains immediate.")
user.position[1]=32
for _,def in rules.enemies do
    for _,case in schedule do
        local clock,k=case[1],case[2]
        local b:any=fresh()
        local atSpawn=ai.think(options,{activeTimeMs=clock-200},enemy(def.id),b)
        assert(not atSpawn.batch,"cannot spend movement time before spawn")
        local plan=ai.think(options,{activeTimeMs=clock},enemy(def.id),b)
        assert(plan.batch,def.id)
        local p=plan.batch.plans[1].writes[1].nextValue.position
        local speed=def.speedStudsPerSec*(.75+.25*k)
        assert(math.abs(p.x-speed*.2)<1e-6,def.id)
        assert(p.y==3 and p.z==0)
        step=false
        local wall=ai.think(options,{activeTimeMs=clock},enemy(def.id),{nextThink=0,retryAt=0,roamOrdinal=0,lastStep=clock-200})
        assert(not wall.batch and wall.request,"blocked shortcut")
        step=true
    end
end
print("PASS 5 ordinary profiles x 15 day/night ticks x clear and blocked. 36/40 day, first dusk 90s to 112/120, full second night. Closed region, dead avatar and obstruction.")

-- An adjacent fence must not retain a roaming group past the daylight home limit.
for _,def in rules.enemies do
    local e=enemy(def.id)
    e.position={x=76,y=3,z=0}
    local b:any=fresh()
    user.position[1]=80
    assert(ai.acquire(options,e,b,2000,false,false))
    user.position[1]=80.01
    assert(not ai.acquire(options,e,b,2200,false,false))
    assert(not b.focus)
    assert(ai.acquire(options,e,b,630000,true,false))
    assert(not ai.acquire(options,e,b,720000,false,false))
    local back=ai.think(options,{activeTimeMs=720200},e,b)
    assert(back.request and back.request.goal.x==0 and not back.request.target)
end
print("PASS all 5 roamers: day home 80, break at 80.01, nearby night chase, dawn release and return route")
