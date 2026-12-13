--!strict
-- Replay the nine paths supplied by Studio against a 2-D configuration space.
-- This checks the sweep/energy math separately from the recording of the real server.
local R:any=require("./RobotService")
local data:any=require("./measured")
local function pos(p:any)return {x=p[1],y=p[2],z=p[3]}end
local function touches(a:any,b:any,c:any,sz:any)
    local lo,hi=0,1
    local function axis(p:number,q:number,o:number,r:number)
        if p==q then return math.abs(p-o)<=r end
        local v,w=(o-r-p)/(q-p),(o+r-p)/(q-p)
        lo=math.max(lo,math.min(v,w))
        hi=math.min(hi,math.max(v,w))
        return lo<=hi
    end
    return axis(a.x,b.x,c[1],sz[1]/2+.6) and axis(a.z,b.z,c[3],sz[3]/2+.6)
end
local function sweep(a:any,b:any,jump:boolean)
    if jump then return false end
    for _,f in data[1] do
        if f[1]:sub(1,4)=="FAC-" and touches(a,b,f[2],f[3]) then return false end
    end
    return true
end
local blocked,checked,paths,adapted,skipped=0,0,0,0,0
for _,row in data[2] do
    local goal={from=pos(row[3]),to=pos(row[4])}
    local input={status="FOUND",waypoints={}}
    local p=goal.from
    local obstruction=false
    for _,e in row[5] do
        local q=pos(e[1])
        local actual=not sweep(p,q,false)
        assert(actual==e[2],row[1].."/"..row[2].." inconsistent sweep")
        if actual then blocked+=1 obstruction=true end
        table.insert(input.waypoints,{point=q,jump=false})
        checked+=1
        p=q
    end
    paths+=1
    local result=R.inspectPath(goal,input,sweep,nil)
    if not result then
        assert(obstruction)
        skipped+=1
        continue
    end
    if obstruction then adapted+=1 end
    local length=0
    p=goal.from
    for _,e in result.list do
        local q=e.point
        assert(not e.jump and sweep(p,q,false))
        length+=math.sqrt((q.x-p.x)^2+(q.z-p.z)^2+(q.y-p.y)^2)
        p=q
    end
    assert(p.x==goal.to.x and p.z==goal.to.z and math.abs(result.distance-length)<.00001)
end
assert(paths==9 and blocked==3 and adapted+skipped==3)
print("PASS two-charger replay. Reported routes",paths,"steps",checked,"FAC-20 contacts",blocked,"adjusted",adapted,"rejected",skipped)
