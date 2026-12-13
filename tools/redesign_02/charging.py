"""Optimize automatic return checks without changing the route or energy contracts."""
def apply(src,sub):
    code=src["RobotService"]
    # Unsubmitted or zero-length paths have no outstanding ticket to release.
    code=sub(code,'local request: Request = { id = ports.newId(), goal = captured','local request: Request = { id = "", goal = captured')
    code=sub(code,'request.submitted = requestPath(context, request.id,','if request.id=="" then request.id=ports.newId() end\n\t\t\t\trequest.submitted = requestPath(context, request.id,')
    code=sub(code, 'resolvedAt: number? }','resolvedAt: number?, expanded: boolean? }')
    code=sub(code,'local function sameGoals(','''type ReserveCheck = { first: number, confirmed: boolean, sufficient: (Path, Path) -> boolean }
local function sameGoals(''')
    code=sub(code,'purpose: string, goals: { Goal }): { [number]: Path }?',
             'purpose: string, goals: { Goal }, check: ReserveCheck?): { [number]: Path }?')
    # Reuse the exact existing path request, owner, expiry, collision and endpoint checks.
    start=code.index('for i, request in search.requests do',code.index('local pending = false',code.index('local function paths(')))
    stop=code.index('if pending then return nil end',start)
    loop=code[start:stop]
    loop=sub(loop,'for i, request in search.requests do','local function poll(i: number): boolean\n\t\t\tlocal request=search.requests[i]')
    loop=sub(loop,'cancelSearch(context, channel, search)\n\t\t\t\t\treturn nil',
             'cancelSearch(context, channel, search)\n\t\t\t\t\treturn false')
    loop=sub(loop,'ready[i] = request.path','ready[i] = request.path\n\t\t\treturn true')
    code=code[:start]+loop+'''-- A single validated journey can prove the battery is sufficient.
        -- Never pick a charger from a partial result. Use the full existing search
        -- whenever a return, switch, tie or unreachable path is possible.
        local first=0
        if check and not search.expanded then
            first=check.first
            if not poll(first) or not poll(first+1) then return nil end
            local travel,dock=ready[first],ready[first+1]
            if travel and dock and check.sufficient(travel,dock) then
                search.resolvedAt=search.resolvedAt or context.activeTimeMs
                check.confirmed=true
                return nil
            end
            -- Delayed requests keep the original timeout and ticket. Expand at
            -- most one power slice later, without resubmitting the first leg.
            if pending and context.activeTimeMs-search.context.activeTimeMs<sliceMs then return nil end
        end
        search.expanded=true
        for i in search.requests do
            if first>0 and (i==first or i==first+1) then continue end
            if not poll(i) then return nil end
        end
        '''+code[stop:]
    code=sub(code,'local ready = paths(context, robot.id, "charge", goals)','''local check:ReserveCheck?=nil
        if automatic and not existing and #stations>1 and energy>threshold then
            local pick=1
            for i,option in stations do
                local best=stations[pick]
                if option.powered and not best.powered or
                    (option.powered==best.powered and pointDistance(point,option.waitPoint)<pointDistance(point,best.waitPoint)) then
                    pick=i
                end
            end
            -- Direct distance only orders queries. Decisions use measured paths to
            -- both the wait point AND dock. In the preferred power class the winner
            -- is never longer. Two rounded-up legs add at most one extra ms.
            check={first=2*pick-1,confirmed=false,sufficient=function(travel:Path,dock:Path):boolean
                local ms=math.ceil(travel.distance*1000/definition.moveStudsPerSec)
                    +math.ceil(dock.distance*1000/definition.moveStudsPerSec)
                return energy>(ms+1)*definition.moveEPerMin+rules.returnSafetyE*Power.unitsPerE
            end}
        end
        local ready = paths(context, robot.id, "charge", goals, check)
        if check and check.confirmed then return false, nil, nil end''')
    # Native navigation may return a path across the corner of a newly built object.
    # Screen the empty worker's outbound and return legs with the same body sweep as
    # a loaded worker before reserving a tree. Replans obey the identical rule.
    code=sub(code,'purpose == "additionalPickup" or request.goal.chargingRoute',
             'purpose == "additionalPickup" or purpose == "nodes" or request.goal.workRoute or request.goal.chargingRoute')
    code=sub(code,'dynamic: boolean?, chargingRoute: boolean?,','dynamic: boolean?, workRoute: boolean?, chargingRoute: boolean?,')
    code=sub(code,'chargingRoute = kind == "CHARGE"','workRoute = kind == "NODE", chargingRoute = kind == "CHARGE"')
    # Storage transfer already allows the last stretch to end within 4 studs.
    # The last edge may brush the box. Keep only a swept, visible prefix there.
    code=sub(code,'workRoute: boolean?, chargingRoute:', 'workRoute: boolean?, storageLeg: boolean?, chargingRoute:')
    code=sub(code,'workRoute = kind == "NODE",','workRoute = kind == "NODE" or kind == "STORAGE", storageLeg = kind == "STORAGE",')
    code=sub(code,'goal: Goal, result: PathQueue.Result, traversable: ((Point, Point, boolean) -> boolean)?',
             'goal: Goal, result: PathQueue.Result, traversable: ((Point, Point, boolean) -> boolean)?, canHandOff: ((Point, Point) -> boolean)?')
    code=sub(code,'if checkCollision then traversable else nil)', '''if checkCollision then traversable else nil,
                        if request.goal.storageLeg then function(a:Point,b:Point):boolean
                            return ports.visible(world,a,b)
                        end else nil)''')
    code=sub(code,'for i, waypoint in result.waypoints do','''local function lastReachable(): Path?
        local sweep,clear=traversable,canHandOff
        if not sweep or not clear then return nil end
        for _,ratio in {0,0.5,0.25,0.125,0.75,0.875} do
            local stop:Point={x=last.x+(goal.to.x-last.x)*ratio,
                y=last.y+(goal.to.y-last.y)*ratio,z=last.z+(goal.to.z-last.z)*ratio}
            if pointDistance(stop,goal.to)<=WORK_REACH_STUDS and sweep(last,stop,false) and clear(stop,goal.to) then
                append(stop,false)
                return {list=list,distance=distance}
            end
        end
        return nil
    end
    for i, waypoint in result.waypoints do''')
    code=sub(code,'-- Native navmesh corners can clip', '''if canHandOff and i==#result.waypoints then
                local prefix=lastReachable()
                if prefix then return prefix end
            end
            -- Native navmesh corners can clip''')
    code=sub(code,'if traversable and not traversable(last, goal.to, false) then return nil end',
             'if traversable and not traversable(last, goal.to, false) then return lastReachable() end')
    src['RobotService']=code
