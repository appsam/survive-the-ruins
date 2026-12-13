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
local held={items={{contentId="BOT-03",robot=true},{contentId="MELEE-03",durability=0},{contentId="MAT-01",quantity=1}}}
local prompt,recipe=notes.emptyHand(held,facts,ko,true)
assert(recipe and prompt=="[F] 막대기 · 목재 1/2")
held.items[3].quantity=2
assert(notes.emptyHand(held,facts,ko,true)=="[F] 막대기 만들기")
assert(notes.emptyHand(held,facts,en,false)=="Craft · Stick")
held.items[2].durability=1
local equipped,nextRecipe=notes.emptyHand(held,facts,ko,true)
assert(equipped=="[I] 무기 장착" and not nextRecipe)
local origins={}
for _,r in defs.recipes.recipes do
    for _,m in r.materials do
        if facts[m[1]].bench then continue end
        assert(notes.source(m[1],ko,facts[m[1]]) and notes.source(m[1],en,facts[m[1]]))
        origins[m[1]]=true
    end
end
assert(notes.source("MEC-11",ko,facts["MEC-11"])=="경찰서")
for _,group in defs.loot.groups do
    local index=assert(table.find(defs.loot.groupOrder,group.group))
    for _,item in group.entries do
        if not origins[item.contentId] then continue end
        local chosen,best=0,0
        for _,b in defs.loot.buildingWeights do
            best=math.max(best,b.weights[index])
            if b.buildingType==facts[item.contentId].sourceSite then chosen=b.weights[index] end
        end
        assert(chosen==best and chosen>0,item.contentId)
    end
end
local size=0
for _ in origins do size+=1 end
assert(size==20 and facts["MELEE-01"].woodCost==2)
print("PASS wood 1/2 and 2/2, touch label, broken item and combat robot exclusion; KR + EN source hints for 20 uncraftable ingredients.")
