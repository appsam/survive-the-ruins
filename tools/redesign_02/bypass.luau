--!strict
-- Inserted into EnemyService. This is a last-mile fallback if navigation could
-- not resolve the route through the local grid. Check the same body as movement.
local function walkPoint(p: Point): PathQueue.Waypoint
    return {point=p,jump=false}
end

-- A row of panels or a U-shaped base can hide an entrance on the opposite side.
-- Search only after a failed scoped path AND the cheap corner test. Start inside a
-- nearby enclosure so a sealed base requires no further world queries.
local gridCell = data.building.gridStuds
local ringCells = 5
local axes = {{1,0},{-1,0},{0,1},{0,-1}}
type Cell = {x:number, z:number, point:Point, prev:number}
local function localPassage(opts:Options, from:Point, to:Point, center:Point): {PathQueue.Waypoint}?
    local span=ringCells*gridCell
    local reverse=math.max(math.abs(center.x-to.x),math.abs(center.z-to.z))<=span
    local seed=if reverse then to else from
    local finish=if reverse then from else to
    -- Keep the full five-cell search on every side of a nearby player, including the back.
    local ox=center.x+math.round((seed.x-center.x)/gridCell)*gridCell
    local oz=center.z+math.round((seed.z-center.z)/gridCell)*gridCell
    local function cellId(cx:number,cz:number):number
        return (cx+ringCells)*(2*ringCells+1)+cz+ringCells+1
    end
    local sweep=opts.map.stepClear
    local tx=math.round((finish.x-ox)/gridCell)
    local tz=math.round((finish.z-oz)/gridCell)
    local insideGrid=math.max(math.abs(tx),math.abs(tz))<=ringCells
    local function find(swept:boolean): {PathQueue.Waypoint}?
        local marked: {[number]:boolean}={[cellId(0,0)]=true}
        if not swept then
            -- Try known one-cell barricades first. This flood uses the building index
            -- instead of a world query for each edge. Geometry checks remain mandatory.
            for _,f in opts.buildings.nearby(opts.world,seed,(span+gridCell)*1.42) do
                if not f.barricade or f.hp<=0 or f.halfWidth~=gridCell/2 or f.halfDepth~=gridCell/2 then continue end
                local x=math.round((f.position.x-ox)/gridCell)
                local z=math.round((f.position.z-oz)/gridCell)
                if math.abs(x)<=ringCells and math.abs(z)<=ringCells then marked[cellId(x,z)]=true end
            end
        end
        local cells: {Cell}={{x=0,z=0,point=seed,prev=0}}
        local head=1
        while head<=#cells do
            local node=cells[head]
            for _,step in axes do
                local cx,cz=node.x+step[1],node.z+step[2]
                if math.abs(cx)>ringCells or math.abs(cz)>ringCells then continue end
                local id=cellId(cx,cz)
                if marked[id] then continue end
                local p:Point={x=ox+cx*gridCell,y=from.y,z=oz+cz*gridCell}
                if swept and not sweep(opts.world,node.point,p,false) then continue end
                marked[id]=true
                local connected=if swept then sweep(opts.world,p,finish,false) else (cx==tx and cz==tz)
                if connected then
                    local path:{PathQueue.Waypoint}={walkPoint(p)}
                    local back=head
                    while back>1 do
                        local prev=cells[back]
                        if reverse then table.insert(path,walkPoint(prev.point))
                        else table.insert(path,1,walkPoint(prev.point)) end
                        back=prev.prev
                    end
                    table.insert(path,walkPoint(to))
                    return path
                end
                table.insert(cells,{x=cx,z=cz,point=p,prev=head})
            end
            head+=1
        end
        return nil
    end
    if insideGrid then
        local candidate=find(false)
        if not candidate then return nil end
        local last=from
        for _,wp in candidate do
            if not sweep(opts.world,last,wp.point,false) then
                -- Fixed map furniture, offset positions and non-wall buildings are not
                -- in the first flood. Recompute with real body checks for these cases.
                return find(true)
            end
            last=wp.point
        end
        return candidate
    end
    return find(true)
end

local function aroundBarricade(options: Options, from: Point, goal: Point, wall: Target): { PathQueue.Waypoint }?
    local w,d = wall.halfWidth,wall.halfDepth
    if not w or not d then return nil end
    local map,world = options.map,options.world
    local x,z = wall.position.x,wall.position.z
    -- A 1.2-stud body needs .6 studs. Respect ground, doors and adjacent structures.
    local hw,hd = w+1,d+1
    local corners: {Point} = {
        {x=x-hw,y=from.y,z=z-hd},{x=x+hw,y=from.y,z=z-hd},
        {x=x+hw,y=from.y,z=z+hd},{x=x-hw,y=from.y,z=z+hd},
    }
    local to:Point = {x=goal.x,y=from.y,z=goal.z}
    if math.abs(goal.y-from.y)>1.8 then return nil end
    local entry,exit = {},{}
    local best: {PathQueue.Waypoint}? = nil
    local shortest = math.huge
    for i,p in corners do
        entry[i] = map.stepClear(world,from,p,false)
        exit[i] = map.stepClear(world,p,to,false)
        if entry[i] and exit[i] then
            local n = distance(from,p)+distance(p,to)
            if n<shortest then
                shortest=n
                best={walkPoint(p),walkPoint(to)}
            end
        end
    end
    if best then return best end
    -- Only adjacent corners. A diagonal would cut through the obstacle.
    for i,p in corners do
        if not entry[i] then continue end
        for _,j in {i%4+1,(i+2)%4+1} do
            if not exit[j] then continue end
            local q=corners[j]
            local n=distance(from,p)+distance(p,q)+distance(q,to)
            if n<shortest and map.stepClear(world,p,q,false) then
                shortest=n
                best={walkPoint(p),walkPoint(q),walkPoint(to)}
            end
        end
    end
    if best then return best end
    return localPassage(options,from,to,wall.position)
end
