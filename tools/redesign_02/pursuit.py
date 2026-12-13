"""Local-only tuning. Keep health, attack, wave schedule, contents and rewards intact."""
def apply(src,sub):
    s=src['EnemyService']
    s=sub(s,'--!strict\n-- Clip only','-- Clip only')
    s=sub(s,'local function stopAtContact(a,b,p,radius:number)','local function stopAtContact(a: Point, b: Point, p: Point, radius: number): Point?')
    s=sub(s,'if entry and options.map.lineClear(options.world,entry,route.goal,route.target.id)','if entry and route.target and options.map.lineClear(options.world,entry,route.goal,route.target.id)')
    s=sub(s,'\n\t\t\tor not options.map.stepClear(options.world, current, nextPoint, waypoint.jump)','\n            or not options.map.stepClear(options.world, current, nextPoint, waypoint.jump)')
    s=sub(s,'local leash = 80','''local leash = 80
-- Local study only. The start district is 800 by 800 studs.
local daylightHearing, nightHearing = 36, 112
-- Only the first dusk eases in. Both movement and acquisition use the run's server clock.
local firstDuskMs = 90000
local function nightBlend(now: number): number
    if now % data.world.dayDurationMs < data.world.daylightMs then return 0 end
    if now >= data.world.dayDurationMs then return 1 end
    local t=math.clamp((now-data.world.daylightMs)/firstDuskMs,0,1)
    return t*t*(3-2*t)
end
local function hearing(now: number, tracking: boolean): number
    local k=nightBlend(now)
    local radius=daylightHearing+(nightHearing-daylightHearing)*k
    return radius+(if tracking then 4+4*k else 0)
end''')
    s=sub(s,'then dayOneRoamers else roamingTarget(day)','then dayOneRoamers elseif dayOneRoamers==44 then math.max(44,roamingTarget(day)) else roamingTarget(day)')
    s=sub(s,'else math.round(status.roamingTarget * difficulty.outerRoamingRatio)','else math.round(roamingTarget(day) * difficulty.outerRoamingRatio)')
    s=sub(s,'focus: Focus?, route: Route?, pending: Pending?,','focus: Focus?, lastStep: number?, bypassAt: number?, blockedBy: string?, route: Route?, pending: Pending?,')
    s=sub(s,'local function acquire(','''-- The day-patrol limit is measured from home, not from the latest path waypoint.
-- At night pursuit is instead bounded by current distance. A player who leaves
-- the patrol area cannot tow a street group across the whole city in daylight.
local function patrolAllows(unit: Unit, actor: Target, now: number): boolean
    return unit.population~="ROAM" or now%data.world.dayDurationMs>=data.world.daylightMs
        or distance(unit.origin,actor.position)<=leash
end

local function acquire(''')
    s=sub(s,'if unit.attackedByPlayer and actor and actorRef', '''local ordinaryHunter=unit.population~="BOSS" and not unit.summoner
    -- Hearing selects the player. A barricade can only block a route, never attract an enemy.
    if actor and actorRef and ordinaryHunter and patrolAllows(unit,actor,now) and open(read,map.regionAt(read,actor.position)) then
        local already=brain.focus and brain.focus.ref.role=="PLAYER"
        if distance(unit.position,actor.position)<=hearing(now,already==true) then
            brain.focus={ref=actorRef,seenAt=now}
            return actorRef,actor
        end
    end
    if not ordinaryHunter and unit.attackedByPlayer and actor and actorRef''')
    s=sub(s,'if previous and distance(unit.position, previous.position)','if previous and not previous.barricade and distance(unit.position, previous.position)')
    s=sub(s,'if not target or not inside(options, unit, target.position, invasion)','if not target or target.barricade or not inside(options, unit, target.position, invasion)')
    s=sub(s,'or not options.map.lineClear(options.world, unit.position, impact, target.id) then return false, nil end',
        '''or not options.map.lineClear(options.world, unit.position, impact, target.id) then return false, nil end
    -- The eye ray can graze a three-stud wall even though it stops the torso.
    if ref.role=="PLAYER" and not options.map.stepClear(options.world,unit.position,impact,false)
        and options.map.blockingBarricade(options.world,unit.position,impact) then return false,nil end''')
    from pathlib import Path
    detour=Path(__file__).with_name("bypass.luau").read_text().split('\n',1)[1]
    s=sub(s,'local function think(options: Options,',detour+'\nlocal function think(options: Options,')
    s=sub(s,'local ref, target = acquire(options, unit, brain, now, night, invasion)', '''local ref, target = acquire(options, unit, brain, now, night, invasion)
    local chasing=target and ref and ref.role=="PLAYER" and unit.population~="BOSS" and not unit.summoner
    if chasing or (not target and unit.population=="ROAM" and distance(unit.origin,unit.position)>leash) then invasion=true end -- waive only origin leash, never closed regions
    local lastStep=math.max(now-data.ai.priorityActiveIntervalMs,brain.lastStep or now)
    brain.lastStep=now''')
    s=sub(s,'local route = brain.route\n\tif route and sameGoal(route, goal, ref)', '''local route = brain.route
    if chasing and target and ref then
        -- Refresh straight pursuit from current player coordinates. A new path on every
        -- moving target sample used to invalidate the pending path before it could move.
        local aim={x=goal.x,y=unit.position.y,z=goal.z}
        if math.abs(goal.y-unit.position.y)<1.8 and options.map.lineClear(options.world,unit.position,aim,target.id)
            and (not (route or brain.pending or brain.rejectedGeometry) or options.map.stepClear(options.world,unit.position,aim,false)) then
            local straight:Route={goal=aim,target=ref,index=1,movedAt=lastStep,
                geometry=NavigationGeometry.capture(options.world,options.map.pathTerrainVersion,options.world.navigationVersion()),
                nodes={{point=aim,jump=false}}}
            local batch,valid=moveAlong(options,context,unit,straight,true)
            if valid then
                if brain.pending then options.world.invalidatePath(context,unit.id);brain.pending=nil end
                brain.route,brain.noPathGoal,brain.rejectedGeometry,brain.rejectedTarget=nil,nil,nil,nil
                return {batch=batch}
            end
        end
    end
    local follow=route and chasing and sameTarget(route.target,ref) and distance(route.goal,goal)<=10
	if route and (follow or sameGoal(route, goal, ref))''')
    start=s.index('local rejectedGoal = brain.noPathGoal')
    end=s.index('return { request = { unit = unit, goal = goal, target = ref } }',start)
    s=s[:start]+'''local rejectedGoal = brain.noPathGoal
    -- An expired path, a queued job or a different goal is not permission to break cover.
    if chasing and target and ref and rejectedGoal and not brain.pending and brain.rejectedGeometry
        and sameTarget(ref,brain.rejectedTarget) and distance(goal,rejectedGoal)<=2 then
        local id=options.map.blockingBarricade(options.world,unit.position,goal)
        if id and (samePoint(goal,rejectedGoal) or options.map.blockingBarricade(options.world,unit.position,rejectedGoal)==id) then
            local blocker: TargetRef={role="FACILITY",id=id}
            local row=get(options,blocker,options.world)
            if row and row.barricade then
                local surface=attackPoint(unit.position,row)
                local gap=distance(surface,unit.position)
                local reach=ordinary[unit.definitionId].rangeStuds
                local mayHit=gap<=reach and unit.nextAttackAt<=now
                if gap<=math.max(9,reach) and (mayHit or brain.blockedBy~=id or now>=(brain.bypassAt or 0)) then
                    brain.bypassAt=now+data.ai.pathMinReplanMs
                    brain.blockedBy=id
                    local bypass=aroundBarricade(options,unit.position,goal,row)
                    if bypass then
                        local way:Route={goal=goal,target=ref,nodes=bypass,index=1,movedAt=lastStep,geometry=brain.rejectedGeometry}
                        local batch,valid=moveAlong(options,context,unit,way,true)
                        if valid then
                            brain.route=way
                            brain.noPathGoal,brain.rejectedTarget,brain.rejectedGeometry=nil,nil,nil
                            brain.blockedBy=nil
                            return {batch=batch}
                        end
                        return {}
                    end
                end
                if gap<=reach then
                    local inRange,hit=considerAttack(options,context,unit,blocker,row)
                    if inRange then return hit or {} end
                elseif gap>0 then
                    -- Walk up to the near face. Never assign the obstacle as a persistent target.
                    local remaining=math.min(2,reach*.8)/gap
                    local aim={x=surface.x+(unit.position.x-surface.x)*remaining,y=unit.position.y,
                        z=surface.z+(unit.position.z-surface.z)*remaining}
                    local approachRoute:Route={goal=aim,target=blocker,index=1,movedAt=lastStep,geometry=brain.rejectedGeometry,
                        nodes={{point=aim,jump=false}}}
                    local batch,valid=moveAlong(options,context,unit,approachRoute,true)
                    if valid and batch then return {batch=batch} end
                end
            end
        end
    end
    '''+s[end:]
    s=sub(s,'if samePoint(pending.goal, goal) and sameTarget(pending.target, targetRef) then return end','''if sameTarget(pending.target,targetRef) and (samePoint(pending.goal,goal)
                or (targetRef and targetRef.role=="PLAYER" and unit.population~="BOSS" and not unit.summoner and distance(pending.goal,goal)<=10)) then return end''')
    s=sub(s,'return target ~= nil and samePoint(approach(unit.position, target), goal)','''if not target then return false end
                local aim=approach(unit.position,target)
                return samePoint(aim,goal) or (targetRef.role=="PLAYER" and unit.population~="BOSS"
                    and not unit.summoner and distance(aim,goal)<=10)''')
    s=sub(s,'if context.activeTimeMs >= brain.nextThink then','''-- Wake a distant sleeper when the detection radius reaches it without increasing idle tick rates.
            if actor and (not brain.focus or brain.focus.ref.role~="PLAYER") and unit.population~="BOSS" and not unit.summoner
                and context.activeTimeMs>=(brain.lastStep or 0)+data.ai.priorityActiveIntervalMs
                and distance(unit.position,actor.position)<=hearing(context.activeTimeMs,false) and patrolAllows(unit,actor,context.activeTimeMs) then
                brain.nextThink=math.min(brain.nextThink,(brain.lastStep or 0)+data.ai.priorityActiveIntervalMs)
            end
            if context.activeTimeMs >= brain.nextThink then''')
    src['EnemyService']=s
    v=src['VerticalWorld']
    v=sub(v,'local resource = Resource.new({','''-- Persistent slots, not an endless spawn around the player. Seed roads and outer yards.
    local streets={{-91,-117},{-34,-91},{-157,-35},{-98,-156},{-156,-208},{-44,-174},
        {74,-47},{106,-88},{156,-144},{50,-158},{69,55},{-103,62},{124,115},{-48,124}}
    local resource = Resource.new({''')
    v=sub(v,'at = { x = sample(-span, span), y = 3, z = sample(-span, span) }','''at = { x = sample(-span, span), y = 3, z = sample(-span, span) }
                        local road=streets[spec.ordinal-30]
                        if road and spec.population=="ROAM" and spec.regionId=="S" and trial<18 then
                            local jitter=if trial==0 then 0 else 12
                            at={x=road[1]+sample(-jitter,jitter),y=3,z=road[2]+sample(-jitter,jitter)}
                        end''')
    # Only this map opts into the street population. Leave the test arena's active cap alone.
    src['VerticalWorld']=sub(v,'dayOneRoamers = map.dayOneRoamers,','dayOneRoamers = map.dayOneRoamers or 44,')
    src['Main']=sub(src['Main'],'dayOneRoamers or rules.difficulty.roamingTargets[1][2]','dayOneRoamers or math.max(44,rules.difficulty.roamingTargets[1][2])')
    s=src["EnemyService"]
    # Keep the legacy aggro logic for devices, summons and special encounters only.
    s=sub(s,'if focus then\n\t\tlocal previous = get(options, focus.ref, read)','if focus and not (ordinaryHunter and focus.ref.role=="PLAYER") then\n\t\tlocal previous = get(options, focus.ref, read)')
    s=sub(s,'if actor then consider("PLAYER", actor.id) end','if actor and not ordinaryHunter then consider("PLAYER", actor.id) end')
    s=sub(s,'local budget = movement.speedStudsPerSec * math.clamp','''-- Pace is shared by direct pursuit and paths. Leave damage and attack timing intact.
    local factor=if unit.population~="BOSS" and not unit.summoner then .75+.25*nightBlend(context.activeTimeMs) else 1
    local budget = movement.speedStudsPerSec * factor * math.clamp''')
    src["EnemyService"]=s
    s=src["Main"]
    s=sub(s,"current.nextPositionSample = now + 0.25","current.nextPositionSample = now + 0.12")
    s=sub(s,"workspace:Blockcast(CFrame.new(a), Vector3.new(1.2, 1.5, 1.2), travel, parameters(nil))",
          "workspace:Blockcast(CFrame.new(a-Vector3.yAxis*.64), Vector3.new(1.2, 3.20, 1.2), travel, parameters(nil))")
    s=sub(s,'local hit = line(from, to, nil)\n\t\tlocal id = if hit then hit.Instance:GetAttribute("BarricadeId")',
        '''local a,b=vector(from)-Vector3.yAxis*1.25,vector(to)-Vector3.yAxis*1.25
        local delta=b-a
        if delta.Magnitude<.001 then return nil end
        local hit=workspace:Blockcast(CFrame.new(a),Vector3.new(1.2,1.5,1.2),delta,parameters(nil))
        if not hit then hit=workspace:Raycast(a,delta,parameters(nil)) end
        local id = if hit then hit.Instance:GetAttribute("BarricadeId")''')
    src['Main']=s
