--!strict
-- Distribution only. RNG and loot functions come from the exact local place in this CLI mirror.
local d:any=require("@game/ServerScriptService/Server/config/RuntimeData")
local v:any=require("@game/ServerScriptService/Server/bootstrap/VerticalWorld")
local r:any=require("@game/ServerScriptService/Server/services/ResourceService")
local keys:any=require("./seeds")
local costs:any={}
local stats:any={}
for _,row in d.recipes.recipes do costs[row.outputId]=row.materials end
for _,row in d.content.definitions do stats[row.id]=row.stats end
local function can(bag:any,k:string)
    for _,row in costs[k] do if (bag[row[1]] or 0)<row[2] then return false end end
    return true
end
local points:any={["Outdoor-06"]={{id="Outdoor-06",type="OUTDOOR",kind="FLOOR"}},
    ["Outdoor-10"]={{id="Outdoor-10",type="OUTDOOR",kind="FLOOR"}}}
local typ:any={}
for _,b in d.mapBuildings.buildings do
    points[b.id]={}
    typ[b.id]=b.type
end
for _,site in d.mapLootSiteRefs.sites do
    table.insert(points[site.buildingId],{id=site.id,type=typ[site.buildingId],kind=site.kind})
end
local stages={"Outdoor-06","S01-BL06","S01-BL04","S01-BL05","Outdoor-10","S02-BL05","S02-BL03","S02-BL06","S02-BL04"}
local samples:any={}
for i,_ in stages do samples[i]=table.create(13,0) end
for _,run in keys do
    local bag:any={}
    local food,melee,aid,axe,heal,materials,targets=0,0,0,0,0,0,0
    for idx,name in stages do
        for _,site in points[name] do
            targets+=1
            local pick=v.probeStream(run..":"..site.id..":1")
            for _,it in r.probeLoot({kind=site.kind,buildingType=site.type},"probe",pick) do
                local k=it.contentId
                bag[k]=(bag[k] or 0)+it.quantity
                local s=stats[k]
                if k:match("^FOOD") then food+=it.quantity end
                if k:match("^MED") then aid+=it.quantity heal+=(s.hpRestore or 0)*it.quantity end
                if k:match("^MELEE") or k=="TOOL-02" then melee+=1 end
                if k=="TOOL-01" or k=="TOOL-02" then axe+=1 end
                if k=="MAT-01" then materials+=it.quantity end
            end
        end
        local armed=melee>0 or can(bag,"MELEE-01")
        local wood=axe>0 or can(bag,"TOOL-01")
        local row=samples[idx]
        row[1]=targets
        for j,pass in {food>0,melee>0,armed,armed and food>0,wood,can(bag,"FAC-14"),can(bag,"FAC-01"),
            can(bag,"FAC-06"),aid>0,bag["TOOL-07"]~=nil} do
            if pass then row[j+1]+=1 end
        end
        row[12]+=materials
        row[13]+=heal
    end
end
print("stage,visits,draws,food,melee,meleeOrStick,armedFood,axeOrCanMake,box,bench,barrier,heal,wrench,totalWood,totalHealing")
for i,row in samples do
    print(stages[i]..","..row[1]..","..#keys..","..table.concat(row,",",2))
end
