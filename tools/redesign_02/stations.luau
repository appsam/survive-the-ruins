--!strict
-- One layout per active world. Building.ids is a frozen array replaced on
-- placement or demolition. An installation's dimensions and location never
-- change in place. Only cache authorized live reads, never a PlanDraft.
type Bay = {id: string, waitPoint: Point, dockPoint: Point, supplies: {string}}
local function chargerLayout(read: Read, ids: {string}): {Bay}
    local sources:{Building.Facility}={}
    local bays:{Bay}={}
    for _,id in ids do
        local f=assert(Building.read(read,id))
        local role=definitions[f.definitionId].role
        if role=="CHARGER" then
            local dock:Point={x=f.x,y=f.y,z=f.z+f.depth*gridStuds/2+2}
            local waitPoint:Point={x=dock.x,y=dock.y,z=dock.z+4}
            table.freeze(dock)
            table.freeze(waitPoint)
            local bay:Bay={id=id,dockPoint=dock,waitPoint=waitPoint,supplies={}}
            table.insert(bays,bay)
        elseif role=="BATTERY" then
            table.insert(sources,f)
        end
    end
    for _,bay in bays do
        for _,source in sources do
            if distance(facilityPoint(source),bay.dockPoint)<=(definitions[source.definitionId].connectionRangeStuds or 0) then
                table.insert(bay.supplies,source.id)
            end
        end
    end
    return bays
end

local function stationList(world: Read): (Read,string)->{Robot.Station}
    local cachedRevision=-1
    local memberIds:{string}?=nil
    local bays:{Bay}={}
    local cached:{Robot.Station}={}
    return function(read: Read, _robotId:string): {Robot.Station}
        local live=read.read==world.read and read.revision==world.revision
        local revision=read.revision()
        if live and revision==cachedRevision then return cached end
        local ids=Building.ids(read)
        local sameLayout=live and ids==memberIds and table.isfrozen(ids)
        local plan=if sameLayout then bays else chargerLayout(read,ids)
        -- Every new state revision rechecks dock reservations and battery levels.
        local result:{Robot.Station}={}
        local changed=not sameLayout
        for i,bay in plan do
            local powered=Power.readDock(read,bay.id)~=nil
            if not powered then
                for _,source in bay.supplies do
                    if Power.readBattery(read,source)>0 then
                        powered=true
                        break
                    end
                end
            end
            local prior=if sameLayout then cached[i] else nil
            if prior and prior.powered==powered then
                table.insert(result,prior)
            else
                changed=true
                local row:Robot.Station={id=bay.id,dockPoint=bay.dockPoint,waitPoint=bay.waitPoint,powered=powered}
                table.freeze(row)
                table.insert(result,row)
            end
        end
        if live then
            memberIds,bays,cachedRevision=ids,plan,revision
            if not changed then return cached end
        end
        table.freeze(result)
        if live then cached=result end
        return result
    end
end
