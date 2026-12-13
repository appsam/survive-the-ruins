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
    return ai.acquire(options,enemy("ENEMY-WALKER"),brain,100,night,false)~=nil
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
user.position[1]=32
for _,def in rules.enemies do
    for _,clock in {1000,539999,540000,719999,720000} do
        local b=fresh()
        local plan=ai.think(options,{activeTimeMs=clock},enemy(def.id),b)
        assert(plan.batch,def.id)
        local p=plan.batch.plans[1].writes[1].nextValue.position
        local speed=def.speedStudsPerSec*(if clock%720000<540000 then .75 else 1)
        assert(math.abs(p.x-speed*.2)<1e-6,def.id)
        assert(p.y==3 and p.z==0)
        step=false
        local wall=ai.think(options,{activeTimeMs=clock},enemy(def.id),fresh())
        assert(not wall.batch and wall.request,"blocked shortcut")
        step=true
    end
end
print("PASS 5 ordinary profiles x 5 day/night boundary ticks x clear and blocked. 36/40 day, 112/120 night. Closed region, dead avatar and obstruction.")
