--!strict
-- Validate the same catalog, action selection and harvest display as the assembled UI.
local actions=require("./FieldActions")
local notes=require("./FieldNotes")
local facts:any=require("./FieldFacts")
local defs:any=require("./RuntimeData")
local function ko(x:string,_:string)return x end
local function en(_:string,y:string)return y end
local function name(id:string)return id end
local n=0
for _,row in defs.content.definitions do
    local f=facts[row.id]
    assert(f)
    local label=notes.get(row.id,f,ko,name)
    assert(not label:find("상호작용") and not label:find("미확정") and not label:find("적격"))
    if row.stats.useMs then
        local verb=notes.verb(row.id,f,ko)
        assert(verb==(if row.id=="FOOD-13" then "마시기" elseif f.hpRestore then "치료" else "먹기"))
        assert(notes.verb(row.id,f,en)~="Use" and not verb:find("·"))
    end
    if row.stats.harvest and not row.stats.harvest.nodeTypesStatus then
        for _,area in row.stats.harvest.nodeTypes do
            local source=defs.mapNodes.nodeDefinitions[area]
            assert(f.nodeHealth[area]==source.maxHP and f.rewards[area]==source.rewardId)
            local node="S01-"..area.."-04"
            local hp=source.maxHP
            while hp>0 do
                local caption,fraction=notes.harvest(node,f,hp,ko)
                if hp==source.maxHP then assert(fraction==nil and #caption>0)
                else
                    local count=math.ceil(hp/row.stats.harvest.damage)
                    assert(caption==count.."회 남음" and fraction==1-hp/source.maxHP)
                end
                hp-=f.harvestAmount
                n+=1
            end
        end
    end
end
local station={id="bench",definitionId="FAC-01"}
local box={facilityId="box",definitionId="FAC-14"}
local both={station=station,storage=box,facility={id="box"},robot={id="r",definitionId="BOT-01"}}
assert(actions.destination({station=station},nil,nil)=="Station")
assert(actions.destination({storage=box},nil,nil)=="Storage")
assert(actions.destination(both,nil,nil)=="Storage")
assert(actions.destination(both,{kind="REPAIR",id="bench"},nil)=="Station")
assert(actions.destination(both,{kind="REPAIR",id="box"},nil)=="Storage")
assert(actions.destination(both,{kind="REPAIR",id="r"},nil)=="Robot")
assert(actions.destination(both,{kind="REPAIR",id="r"},"TOOL-07")==nil)
for _,k in {"LOOT","DROP","EXPLORE","HARVEST"} do
    assert(actions.destination(both,{kind=k,id="other"},nil)==nil)
end
assert(actions.destination({},nil,nil)==nil and actions.destination(nil,nil,nil)==nil)
print("PASS action wording, verified resource states",n,"and station, storage, robot and near-item priorities")
