--!strict
-- Actual acquisition, movement and damage planning from the playable XML.
-- The read port, the resolver and an explicit corridor are deterministic test doubles.
local ai:any=require("./EnemyService")
local rules:any=require("./RuntimeData").rules
local nav:any=require("./NavigationGeometry")
local ctx:any={activeTimeMs=2000,phase="ACTIVE"}
local function p(x:number,z:number?)return {x=x,y=3,z=z or 0}end
local avatar={position={20,3,0},hp=100,userId=1,reviveImmunityUntilActiveMs=0}
local fence={id="gate",position=p(5),hp=200,destructible=true,barricade=true,halfWidth=2,halfDepth=2}
local closed,post,revision,damage=true,true,1,0
local world:any={
    read=function(scope:string,key:string)
        if scope=="regions" and key=="S" then return {status="OPEN"} end
        if scope=="player" and key=="state" then return avatar end
        return nil
    end,
    navigationVersion=function()return revision end,
    checkAuthority=function()return nil end,context=function()return ctx end,
    revision=function()return 8 end,
    invalidatePath=function()end,
}
local function clear(a:any,b:any,pad:number)
    if not post then return true end
    for t=0,100 do
        local x=a.x+(b.x-a.x)*t/100
        local z=a.z+(b.z-a.z)*t/100
        if math.abs(x-fence.position.x)<=2+pad and (closed or math.abs(z-fence.position.z)<=2+pad) then return false end
    end
    return true
end
local map:any={regionAt=function()return "S" end,
    pathTerrainVersion=function()return 1 end,
    lineClear=function(_:any,a:any,b:any,id:string)return id==fence.id or clear(a,b,0)end,
    stepClear=function(_:any,a:any,b:any)return clear(a,b,.6)end,
    blockingBarricade=function(_:any,a:any,b:any)return if clear(a,b,.6) then nil else fence.id end}
local ports:any={world=world,map=map,robots={get=function()return nil end,nearby=function()return {}end},
    buildings={nearby=function()return {fence}end,get=function(_:any,id:string)return if id==fence.id then fence else nil end,
        planDamage=function(_:any,_t:any,id:string,n:number)
            assert(id==fence.id)
            damage+=n
            return {plans={},expectedRevision=8}
        end}}
local function brain(rejected:boolean):any
    local b:any={retryAt=0,nextThink=0,roamOrdinal=0,lastStep=ctx.activeTimeMs-200}
    if rejected then
        b.noPathGoal=p(avatar.position[1])
        b.rejectedTarget={role="PLAYER",id="player:1"}
        b.rejectedGeometry=nav.capture(world,map.pathTerrainVersion,revision)
    end
    return b
end
local function hpChange(output:any):boolean
    if output.batch then
        for _,part in output.batch.plans do
            if part.owner=="Player" then return part.writes[1].nextValue.hp<100 end
        end
    end
    return false
end
for _,def in rules.enemies do
    local unit:any={id="e",definitionId=def.id,hp=60,maxHp=60,position=p(0),origin=p(0),population="ROAM",regionId="S",nextAttackAt=0,damage=10,facilityDamage=8}
    for _,clock in {2000,585000,630000,1260000} do
        ctx.activeTimeMs=clock
        damage=0
        closed=false
        fence.hp=200
        post=true
        avatar.position={2,3,0}
        for _,center in {p(1,3.5),p(-4),p(6)} do
            fence.position=center
            local stale=brain(true)
            stale.focus={ref={role="FACILITY",id="gate"},seenAt=clock}
            local direct=ai.think(ports,ctx,unit,stale)
            assert(hpChange(direct) and damage==0 and stale.focus.ref.role=="PLAYER","free lane "..def.id)
        end
        avatar.position={180,3,0}
        assert(not ai.acquire(ports,unit,brain(false),clock,true,false) and damage==0,"no idle aggro")
        avatar.position={20,3,0}
        fence.position=p(5)
        local wait=ai.think(ports,ctx,unit,brain(false))
        assert(wait.request and damage==0,"navigation first")
        local waiting=brain(true)
        waiting.pending={goal=p(20),target=waiting.rejectedTarget}
        assert(ai.think(ports,ctx,unit,waiting).request and damage==0,"pending")
        local b=brain(true)
        local turn=ai.think(ports,ctx,unit,b)
        assert(turn.batch and b.route and not hpChange(turn) and damage==0,"side path bypass")
        assert(math.abs(turn.batch.plans[1].writes[1].nextValue.position.z)>0)
        closed=true
        local changed=brain(true)
        revision+=1
        assert(ai.think(ports,ctx,unit,changed).request and damage==0,"stale geometry")
        local moved=brain(true)
        moved.noPathGoal=p(12,8)
        assert(ai.think(ports,ctx,unit,moved).request and damage==0,"stale goal")
        local far=def.rangeStuds+2.1
        fence.position=p(far)
        avatar.position={far+8,3,0}
        local approach=ai.think(ports,ctx,unit,brain(true))
        assert(approach.batch and damage==0 and not hpChange(approach),"walk to near face")
        fence.position=p(def.rangeStuds+2)
        unit.nextAttackAt=clock+1
        ai.think(ports,ctx,unit,brain(true))
        assert(damage==0,"attack cadence")
        unit.nextAttackAt=0
        local hit=ai.think(ports,ctx,unit,brain(true))
        assert(hit.batch and damage==8 and not hpChange(hit),"only sealed first wall in reach")
        local v=hit.batch.plans[1].writes[1].nextValue
        assert(v.nextAttackAt==clock+def.attackIntervalMs)
        local previous=brain(true)
        post=false
        avatar.position={1.5,3,0}
        local unblocked=ai.think(ports,ctx,unit,previous)
        assert(hpChange(unblocked) and damage==8,"switch back")
    end
end
print("PASS barricade arbitration: 5 profiles x 4 clocks. Free lane, flank, rear, stale target, detour, pending path, closed gate, face distance, cooldown and reopening.")
