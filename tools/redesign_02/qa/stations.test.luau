--!strict
-- The world, its scoped read-only navigation bridge, and drafts have distinct visibility.
local factory:any=require("./VerticalWorld").stationList
local data:any=require("./RuntimeData")
local def:any={}
for _,o in data.content.definitions do def[o.id]=o.stats end
local radius=def["FAC-19"].connectionRangeStuds
local function build()
    local rev,scans=0,0
    local fixtures:any={
        ids={"a","b","c","d"},
        ["facility:a"]={id="a",x=0,y=3,z=0,depth=1,definitionId="FAC-20"},
        ["facility:b"]={id="b",x=radius,y=3,z=4,definitionId="FAC-19"},
        ["facility:c"]={id="c",x=500,y=3,z=0,depth=1,definitionId="FAC-20"},
        ["facility:d"]={id="d",x=250,y=3,z=0,depth=1,definitionId="FAC-06"},
    }
    table.freeze(fixtures.ids)
    local power:any={}
    local function lookup(scope:string,key:string)
        if scope=="power" then return power[key] end
        assert(scope=="facilities")
        if key=="ids" then scans+=1 end
        return fixtures[key]
    end
    local world={read=lookup,revision=function()return rev end}
    local bridge=table.freeze({read=world.read,revision=world.revision})
    local index=factory(world)
    local rows=index(world,"botA")
    assert(#rows==2 and rows[1].dockPoint.z==4 and rows[1].waitPoint.z==8)
    assert(not rows[1].powered and not rows[2].powered)
    for _=1,200 do assert(index(bridge,"botB")==rows) end
    assert(scans==1 and table.isfrozen(rows) and table.isfrozen(rows[1]) and table.isfrozen(rows[1].dockPoint))
    power["battery:b"]=1
    rev+=1
    assert(index(bridge,"botA")[1].powered and scans==2,"power at boundary")
    local once=index(world,"botA")
    rev+=1
    assert(once==index(bridge,"botZ"),"unrelated commit rebuilt unchanged rows")
    fixtures.ids=table.freeze(table.clone(fixtures.ids))
    fixtures["facility:b"].x=radius+.001
    rev+=1
    assert(not index(world,"botA")[1].powered)
    power["dock:c"]="botA"
    rev+=1
    assert(index(world,"botA")[2].powered)
    local draft={revision=world.revision,read=function(scope:string,key:string)
        if scope=="power" and key=="dock:c" then return nil end
        return lookup(scope,key)
    end}
    assert(not index(draft,"botA")[2].powered)
    assert(index(world,"botA")[2].powered,"draft cannot replace live result")
    power["dock:c"]=nil
    fixtures.ids=table.freeze({"b","c"})
    rev+=1
    local after=index(bridge,"botB")
    assert(#after==1 and after[1].id=="c" and not after[1].powered)
    return after
end
assert(build()~=build())
print("PASS charger reads: 200 path validations / 1 scan, battery radius, dock, uncommitted draft, station removal, new world.")
