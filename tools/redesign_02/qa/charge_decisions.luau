--!strict
-- Suffix for the repository's real robot_spec fixture. Compare decisions, not opaque request IDs.
local function trial(name:string, used:number, first:number, second:number, mask:number, mode:string)
    local f=fixture()
    f.create("BOT-01","worker",point(0))
    configureHarvest(f,"worker")
    f.commit(f.change("resources","remaining",2))
    if used>0 then f.useEnergy("worker",0,used) end
    local function add(id:string,x:number,enabled:boolean)
        table.insert(f.stations,{id=id,waitPoint=point(x),dockPoint=point(x+1),powered=enabled})
    end
    add("a",first,mask%2==1)
    add("b",second,mask>=2)
    if mode=="many" then for i=1,6 do add("c"..i,40+i,true) end end
    if mode=="manual" then f.send("RequestCharge",{robotId="worker"}) end
    if mode=="jump" then f.controls.jumpPaths=true end
    if mode=="wall" then f.controls.wall=true end
    if mode=="failed" then f.controls.failPaths=true end
    local delay=mode=="delay" or mode=="stale" or mode=="power" or mode=="remove" or mode=="never"
    f.controls.deferPaths=delay
    f.tick("worker")
    if delay then
        if mode=="stale" then f.controls.terrainVersion+=1 end
        if mode=="power" then f.stations[1].powered=false f.stations[2].powered=true end
        if mode=="remove" then table.remove(f.stations,1) end
        f.tick("worker")
        if mode=="never" then f.timeBy(5001) f.step("worker") end
        f.controls.deferPaths=false
        for i=#f.held,1,-1 do f.held[i]() end
        for _=1,5 do f.tick("worker") end
    end
    local r=f.read("worker")
    local station=r.charge and r.charge.stationId or "-"
    print(name,r.activity,station,f.energy("worker"),assert(r.position).x,f.pathCount(),f.cancelled())
end
for _,used in {0,200,480000,947999,948000,959999,960000,1080000} do
    for _,distance in {0,11,400,2878.9,2879,2879.1,3000,4100} do
        for mask=0,3 do
            trial("matrix-"..used.."-"..distance.."-"..mask,used,distance,3001,mask,"direct")
        end
    end
end
for _,mode in {"manual","many","wall","jump","failed","delay","stale","power","remove","never"} do
    for _,used in {200,948000,960000} do
        trial(mode.."-"..used,used,12,18,3,mode)
    end
end
trial("forced-powered-far",948000,5,3000,2,"direct")
trial("tie",960000,8,8,3,"direct")
trial("unreachable-far",948000,5,10000,2,"direct")
trial("first-dock-delay",959999,2,3200,1,"delay")
trial("long-dock",948000,2879.02,4000,3,"direct")
