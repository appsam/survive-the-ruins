--!strict
-- Separate the action shown on the button from the item's effect.
local notes={}
local hints={
    ["FAC-01"]={"망치와 곡괭이를 만들 수 있다.","Craft hammers and pickaxes."},
    ["FAC-02"]={"기계 부품을 조립하고 공구를 만든다.","Make mechanical parts and tools."},
    ["FAC-03"]={"방어구와 신발, 가방을 만든다.","Make armor, boots and packs."},
    ["FAC-04"]={"전자 부품 제작","Electronics"},
    ["FAC-05"]={"작업 로봇과 전투 로봇 조립","Worker and combat robots"},
    ["FAC-09"]={"사거리 안의 적을 자동으로 공격한다.","Attacks nearby enemies automatically."},
    ["FAC-10"]={"가까이 붙은 적에게 전기 피해를 준다.","Shocks enemies up close."},
    ["FAC-11"]={"목재 생산","Timber production"},
    ["FAC-12"]={"고철 회수","Scrap recovery"},
    ["FAC-13"]={"돌과 철광석 채굴","Stone and iron mining"},
    ["FAC-21"]={"해가 지면 기지를 밝힌다.","Lights the base after dark."},
    ["BOSS-03"]={"장벽을 뚫는 개척 도구.","Breaks through barriers."},
    ["MAT-01"]={"막대기와 돌도끼, 기본 제작대에 쓰인다.","For sticks, stone axes and workbenches."},
    ["MAT-02"]={"돌도끼를 만들 때 쓰는 날카로운 돌.","Sharp stone for a stone axe."},
    ["MAT-03"]={"폐품에서 얻는다. 기본 제작대의 재료.","Salvage scrap for a workbench."},
    ["MAT-04"]={"광맥에서 캔다. 강철판의 재료.","Mine from ore veins for steel plates."},
    ["MAT-05"]={"전선을 만들 때 쓰는 구리.","Used to make wire."},
    ["MAT-06"]={"찢어서 붕대로 쓰거나 꼬아서 밧줄을 만든다.","For bandages or rope."},
    ["MAT-10"]={"센서와 태양광 발전기에 쓰인다.","For sensors and solar panels."},
}
function notes.verb(id:string,s:any,w:any):string
    if id=="FOOD-13" then return w("마시기","Drink") end
    if s and s.hungerRestore then return w("먹기","Eat") end
    if s and s.hpRestore then return w("치료","Heal") end
    return w("사용","Use")
end
function notes.harvest(nodeId:string,tool:any,hp:number?,w:any):(string,number?)
    local node=nodeId:match("%-([A-Z]+)%-%d+$")
    local text=if node=="SCRAP" then w("폐품 해체","Salvage")
        elseif node=="WOOD" then w("나무 베기","Chop")
        elseif node=="STONE" then w("돌 캐기","Mine stone")
        elseif node=="ORE" then w("광석 캐기","Mine ore") else w("채집","Gather")
    local limit=tool and tool.nodeHealth and node and tool.nodeHealth[node]
    if hp and limit and hp>0 and hp<limit and tool.harvestAmount then
        local n=math.ceil(hp/tool.harvestAmount)
        return w(n.."회 남음",n.." left"),1-hp/limit
    end
    return text,nil
end
function notes.get(id:string,s:any,w:any,name:any):string
    if not s then return name(id) end
    local preset=hints[id]
    if preset then
        local line=w(preset[1],preset[2])
        if (s.workEPerMin or 0)>0 then
            line..="  ·  "..w("전력 ","Power ")..s.workEPerMin..w(" E/분"," E/min")
        end
        return line
    end
    if s.useMs then
        local time=tostring(s.useMs/1000)..w("초","s")
        return (if s.hungerRestore then w("포만감 +","Hunger +")..s.hungerRestore else w("체력 +","HP +")..s.hpRestore).."  ·  "..time
    elseif s.nodes then
        local kind=if table.find(s.nodes,"WOOD") then w("벌목","Chop wood")
            elseif table.find(s.nodes,"STONE") then w("돌 · 철광석 채굴","Mine stone and ore")
            else w("폐품 해체","Salvage scrap")
        return kind.."  ·  "..w("채집력 ","Gathering ")..s.harvestAmount
    elseif s.repairRateOfMaxHpPerSecond then
        return w("시설 수리  ·  초당 내구도 ","Repairs buildings · HP ").."+"..math.round(s.repairRateOfMaxHpPerSecond*100)..w("%","%/s")
    elseif s.damageReduction then return w("받는 피해 ","Damage taken ").."−"..math.round(s.damageReduction*100).."%"
    elseif s.speedBonus then return w("이동 속도 +","Move speed +")..math.round(s.speedBonus*100).."%"
    elseif s.inventorySlots then return w("가방 ","Capacity ")..s.inventorySlots..w("칸"," slots")
    elseif s.slots then return w("보관 ","Storage ")..s.slots..w("칸  ·  근처 제작대와 공유"," slots · shared with nearby benches")
    elseif s.kind=="FUEL" then return w("기름 발전기 ","Generator fuel · ")..(s.fuelWorkMs/60000)..w("분 가동"," min")
    elseif s.outputEPerMin then return w("기름 1개로 ","1 fuel · ")..(s.fuelWorkMs/60000)..w("분  ·  "," min · ")..s.outputEPerMin..w(" E/분"," E/min")
    elseif s.dayOutputEPerMin then return w("낮에만 발전  ·  ","Daylight only · ")..s.dayOutputEPerMin..w(" E/분"," E/min")
    elseif s.capacityE then return w("남는 전력 저장  ·  ","Stores excess power · ")..s.capacityE.." E"
    elseif s.chargeEPerMin then return w("한 번에 한 대  ·  ","One robot at a time · ")..s.chargeEPerMin..w(" E/분"," E/min")
    elseif s.kind=="FACILITY" then return w("길목을 막는다. 내구도 ","Blocks a passage · HP ")..s.maxHP
    elseif id:find("^BOT%-") then
        if s.cargoUnits then return w("자원 운반  ·  적재량 ","Gather and haul · cargo ")..s.cargoUnits end
        return w("기지 방어  ·  배터리 ","Base defense · battery ")..s.maxEnergyE.." E"
    elseif s.combat then
        local hit=if s.power then w("공격력 ","Damage ")..s.power else w("원거리","Ranged")
        return if s.ammo then hit.."  ·  "..name(s.ammo) else w("근접  ·  ","Melee · ")..hit
    elseif s.uses and #s.uses>0 then
        local list={name(s.uses[1])}
        if #s.uses>1 then table.insert(list,name(s.uses[2])) end
        return (if s.kind=="AMMO" then w("사용처  ","Fits  ") else w("용도  ","Used for  "))..table.concat(list," · ")
    end
    return w("제작 재료","Crafting material")
end
-- These are sources, not promises about a specific loot roll. Keep the route off the main HUD.
local places={
    WAREHOUSE={"창고","Warehouse"},REPAIR_SHOP={"정비소","Repair shop"},
    POLICE={"경찰서","Police station"},HOUSE={"주택","House"},
    GROCERY={"식료품점","Grocery"},MEDICAL={"의료소","Clinic"},OUTDOOR={"거리","Street"},
}
local gather={
    ["MAT-01"]={"도끼로 벌목","chop trees"},["MAT-02"]={"곡괭이로 채석","mine rocks"},
    ["MAT-03"]={"망치로 폐품 해체","salvage scrap"},["MAT-04"]={"곡괭이로 채광","mine ore"},
}
function notes.source(id:string,w:any,f:any):string?
    if id=="BOSS-01" then return w("A구역 · 채굴 파괴자","Sector A · Excavator") end
    if id=="BOSS-02" then return w("B구역 · 전투 지휘관","Sector B · Commander") end
    local p=f and f.sourceSite and places[f.sourceSite]
    local g=gather[id]
    if not p then return if g then w(g[1],g[2]) else nil end
    return w(p[1],p[2])..(if g then " · "..w(g[1],g[2]) else "")
end
function notes.emptyHand(data:any,facts:any,w:any,keyboard:boolean):(string,boolean)
    local n=0
    for _,it in data and data.items or {} do
        local f=facts[it.contentId]
        if f and f.combat and not it.robot and not it.contentId:match("^BOT%-") and it.durability~=0 then
            return if keyboard then w("[I] 무기 장착","[I] Equip a weapon") else w("가방에서 장착","Equip from bag"),false
        end
        if it.contentId=="MAT-01" then n+=it.quantity end
    end
    local price=facts["MELEE-01"].woodCost
    if n<price then
        return (if keyboard then "[F] " else "")..w("막대기 · 목재 ","Stick · Wood ")..n.."/"..price,true
    end
    return if keyboard then w("[F] 막대기 만들기","[F] Craft a stick") else w("제작 · 막대기","Craft · Stick"),true
end
return table.freeze(notes)
