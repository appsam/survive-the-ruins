--!strict
-- Build-only export. No server configuration is made available at runtime.
local data:any=require("./RuntimeData")
local byId:{[string]:any}={}
local uses:{[string]:{string}}={}
local fields={"hungerRestore","hpRestore","useMs","damageReduction","speedBonus","inventorySlots",
    "cargoUnits","maxEnergyE","maxHP","slots","radiusStuds","workEPerMin","fuelWorkMs","outputEPerMin",
    "dayOutputEPerMin","capacityE","chargeEPerMin","repairRateOfMaxHpPerSecond"}
for _,row in data.content.definitions do
    local entry:any={kind=row.category}
    local s=row.stats
    for _,key in fields do
        if type(s[key])=="number" then entry[key]=s[key] end
    end
    if s.combat then
        entry.combat=true
        entry.power=s.combat.damage or s.combat.damagePerProjectile
        entry.ammo=s.combat.ammoId
        if entry.ammo then
            uses[entry.ammo]=uses[entry.ammo] or {}
            table.insert(uses[entry.ammo],row.id)
        end
    end
    if s.harvest and not s.harvest.nodeTypesStatus then
        entry.nodes=s.harvest.nodeTypes
        entry.harvestAmount=s.harvest.damage
        entry.harvestMs=s.harvest.intervalMs
        entry.nodeHealth={}
        entry.rewards={}
        for _,node in entry.nodes do
            local def=data.mapNodes.nodeDefinitions[node]
            entry.nodeHealth[node]=def.maxHP
            entry.rewards[node]=def.rewardId
        end
    end
    byId[row.id]=entry
end
for _,row in data.recipes.recipes do
    local entry=byId[row.outputId]
    if entry then entry.bench=if type(row.stationTypeId)=="string" then row.stationTypeId else "-" end
    for _,pair in row.materials do
        local id=pair[1]
        if row.outputId=="MELEE-01" and id=="MAT-01" then entry.woodCost=pair[2] end
        uses[id]=uses[id] or {}
        if not table.find(uses[id],row.outputId) then table.insert(uses[id],row.outputId) end
    end
end
for id,outs in uses do if byId[id] then byId[id].uses=outs end end
-- The loot group can differ from the item's category. Export only the best
-- location per required raw material, never the weights or the random seed.
for index,groupId in data.loot.groupOrder do
    local site,best=nil,0
    for _,row in data.loot.buildingWeights do
        if row.weights[index]>best then
            site,best=row.buildingType,row.weights[index]
        end
    end
    for _,group in data.loot.groups do
        if group.group~=groupId then continue end
        for _,item in group.entries do
            local f=byId[item.contentId]
            if f and f.uses and not f.bench and item.weight>0 then f.sourceSite=site end
        end
    end
end
local function write(value:any):string
    if type(value)=="number" or type(value)=="boolean" then return tostring(value) end
    if type(value)=="string" then return string.format("%q",value) end
    local t={}
    local keys={}
    for k in value do table.insert(keys,k) end
    table.sort(keys)
    for _,k in keys do table.insert(t,"["..write(k).."]="..write(value[k])) end
    return "{"..table.concat(t,if value==byId then ",\n" else ",").."}"
end
print("--!strict\n-- Generated display facts only.\nreturn table.freeze("..write(byId)..")")
