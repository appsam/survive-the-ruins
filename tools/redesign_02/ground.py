"""Make existing server rolls visible on approach. Transfer still uses the normal Loot.Take transaction."""
def apply(src,sub):
    src["ResourceService"]=sub(src["ResourceService"],"readLootSource = readLootSource, readSite = readSite,","readLootSource = readLootSource, readSite = readSite, planOpen = planOpen,")
    s=src["VerticalWorld"]
    s=sub(s,"local nextRefill = 0", """local nextRefill = 0
    local nextReveal = 0
    local revealRevision = 0
    local function reveal(now:number)
        -- The original training map has explicit open requests for its fixed recovery supply.
        if map.recoverySupply or now < nextReveal then return end
        nextReveal=now+120
        local positionNow=player(world)
        if not positionNow then return end
        local count=0
        for _,site in map.sites do
            if not site.loot or math.abs(site.point.x-positionNow.x)>Data.rules.craft.accessStuds
                or distance(positionNow,site.point)>Data.rules.craft.accessStuds then continue end
            local state=resource.readSite(world,site.id)
            if not state or state.readyAtMs or resource.readLootSource(world,site.id) then continue end
            -- No grants, rerolls or transfers on entry. Reuse the server's LOS and generation gate.
            local current=world.context()
            local batch=resource.planOpen(world,current,site.id)
            if batch then
                local _,denied=world.commit(current,batch)
                if not denied then revealRevision+=1 end
                count+=1
                if count>=2 then break end
            end
        end
    end""")
    s=sub(s,"if now >= nextRefill then","reveal(now)\n\t\tif now >= nextRefill then")
    src["VerticalWorld"]=sub(s,"readLootSource = resource.readLootSource,","readLootSource = resource.readLootSource, readSite = resource.readSite, revealRevision = function():number return revealRevision end,")
    src["GameplayView"]=sub(src["GameplayView"],"export type View = {","""export type GroundStack = { id:string, kind:string, name:string, siteId:string?, at:{number}, items:{Item} }
export type View = {
    ground: {GroundStack}?, spent: {[string]:boolean}?, """)
    s=src["VerticalView"]
    a=s.index("local lootRange = Data.rules.craft.accessStuds")
    b=s.index("local stationRange = Data.rules.craft.accessStuds",a)
    src["VerticalView"]=s[:a]+"""local lootRange = Data.rules.craft.accessStuds
    local piles: {Public.GroundStack} = {}
    local spent: {[string]:boolean} = {}
    local remaining: {[string]:number} = {}
    local ranges: {[string]:number} = {}
    for _,site in map.sites do
        if math.abs(site.point.x-at.x)>42 then continue end
        local gap=dist(at,site.point)
        if gap>42 then continue end
        local state=live.readSite(world,site.id)
        if not site.loot and gap<=8 and state and state.hp and state.hp>0
            and world.region(map.regionAt and map.regionAt(site.point) or "S").status=="OPEN"
            and map.clear(at,site.point,site.id) then
            remaining[site.id]=state.hp
        end
        if state and state.readyAtMs then
            spent[site.id]=true
        elseif gap<=lootRange and world.region(map.regionAt and map.regionAt(site.point) or "S").status=="OPEN" then
            local handle,container=live.readLootSource(world,site.id)
            if handle and map.clear(at,site.point,site.id) then
                ranges[handle]=gap
                table.insert(piles,{id=handle,siteId=site.id,kind="SITE",name=site.id,
                    at={site.point.x,site.point.y,site.point.z},items=items(world,container)})
            end
        end
    end
    for _,id in Resource.dropIds(world.snapshot().slices.resources) do
        local drop=assert(Resource.readDrop(world,id))
        local p={x=drop.position[1],y=drop.position[2],z=drop.position[3]}
        local gap=dist(at,p)
        if gap<=lootRange and map.clear(at,p,id) then
            local stack=items(world,Inventory.readContainer(world,id))
            if #stack>0 then
                ranges[id]=gap
                table.insert(piles,{id=id,kind=drop.kind or "DROP",name=if drop.kind=="BOSS" then "보스 보상" else "떨어진 물품",
                    at={p.x,p.y,p.z},items=stack})
            end
        end
    end
    table.sort(piles,function(a,b)
        if ranges[a.id]==ranges[b.id] then return a.id<b.id end
        return ranges[a.id]<ranges[b.id]
    end)
    result.ground=piles
    result.spent=spent
    result.gatherHealth=remaining
    local first=piles[1]
    if first then
        result.loot={id=first.id,kind=first.kind,name=first.name,items=first.items,siteId=first.siteId}
    end
    """+s[b:]
    src['ViewChanges']=sub(src['ViewChanges'],'elseif page == "Bag" then\n\t\treturn fieldsChanged(prior.storage','elseif page == "Bag" then\n\t\tif fieldsChanged(prior,nextView,{"ground"}) then return true end\n\t\treturn fieldsChanged(prior.storage')
    s=src["Main"]
    # Expedite the owner view on a new server roll, not on incoming client input.
    # Give a whole burst one early packet, never more often than 100 ms.
    s=sub(s,'viewSeq: number, nextPublic: number,','viewSeq: number, nextPublic: number, lastReveal: number?,')
    s=sub(s,'if live and (phase == "ACTIVE" or phase == "DEAD_PENDING") and now >= entry.nextPublic',
          '''local reveal=if live and phase=="ACTIVE" then live.revealRevision() else nil
    local early=if reveal and reveal~=entry.lastReveal then .15 else 0
    if live and (phase == "ACTIVE" or phase == "DEAD_PENDING") and now >= entry.nextPublic-early''')
    s=sub(s,'entry.nextPublic = now + 0.25','entry.nextPublic = now + 0.25\n        entry.lastReveal=reveal')
    s=sub(s,'local center = markedPosition(instance)','''local center = markedPosition(instance)
        if loot then
            local function retireBox(p:Instance)
                if p:IsA("BasePart") then
                    p.Transparency=1
                    p.CanCollide=false
                    p.CanTouch=false
                    p.CanQuery=false
                    p.CastShadow=false
                end
            end
            retireBox(instance)
            for _,piece in instance:GetDescendants() do retireBox(piece) end
        end''')
    s=sub(s,'part:SetAttribute("DropId", id)','part:SetAttribute("DropId", id)\n        part.Transparency=1\n        part.CastShadow=false')
    src["Main"]=s
    src["WorldNative"]=sub(src["WorldNative"],'local house=string.match(r.owner,"^%u%d%d%-BL%d%d")','''if r.layer=="loot" then continue end
        local house=string.match(r.owner,"^%u%d%d%-BL%d%d")''')
    src["Departure"]="""--!strict
-- Loose items now live in FloorItems. Static cases would cover the items.
return
"""
    # Distant preview and actual pickup use the same deterministic roll. Never
    # publish a transferable handle or write an inventory for a distant site.
    s=src["ResourceService"]
    i=s.index('local function materializeLoot(')
    a=s.index('local pick = options.randomForGeneration(context.runId, id, generation)',i)
    b=s.index('local batch, err = Inventory.plan(read, operations, newId)',a)
    s=s[:i]+"""local function rollContents(context: Context,id:string,generation:number):{Inventory.Grant}
        local destination=sourceId(id)
        local operations:{Inventory.Grant}={}
        """+s[a:b]+"""return operations
    end

    local function previewSite(read: ReadPort,context:Context,id:string):{string}?
        if active(context) or not sites[id] then return nil end
        local site=readSite(read,id)
        if not site or site.readyAtMs then return nil end
        local target=siteTarget(read,id)
        if not target or checkAccess(read,player(context),target,31) then return nil end
        local result:{string}={}
        local _,existing=readLootSource(read,id)
        if existing then
            local ids={}
            for slot in existing.orderedSlotItemRefs do table.insert(ids,slot) end
            table.sort(ids)
            for _,index in ids do
                local it=Inventory.readItem(read,existing.orderedSlotItemRefs[index])
                if it then table.insert(result,it.contentId) end
            end
        else
            for _,entry in rollContents(context,id,site.generation) do table.insert(result,entry.contentId) end
        end
        return result
    end

    """+s[i:a]+"""for _,op in rollContents(context,id,generation) do table.insert(operations,op) end
        """+s[b:]
    src['ResourceService']=sub(s,'planOpen = planOpen,','planOpen = planOpen, previewSite = previewSite,')
    src['VerticalWorld']=sub(src['VerticalWorld'],'readSite = resource.readSite,','readSite = resource.readSite, previewSite=resource.previewSite,')
    src['GameplayView']=sub(src['GameplayView'],'ground: {GroundStack}?, spent: {[string]:boolean}?, ','ground: {GroundStack}?, spent: {[string]:boolean}?,\n    scattered: {{siteId:string,at:{number},ids:{string}}}?, gatherHealth:{[string]:number}?,')
    s=src['VerticalView']
    s=sub(s,'local piles: {Public.GroundStack} = {}','local piles: {Public.GroundStack} = {}\n    local scattered: {{siteId:string,at:{number},ids:{string}}}={}')
    s=sub(s,'spent[site.id]=true\n        elseif gap<=lootRange','''spent[site.id]=true
        elseif site.loot and gap>lootRange and gap<=31 and #scattered<8 then
            local ids=live.previewSite(world,context,site.id)
            if ids and #ids>0 then
                table.insert(scattered,{siteId=site.id,at={site.point.x,site.point.y,site.point.z},ids=ids})
            end
        elseif gap<=lootRange''')
    src['VerticalView']=sub(s,'result.ground=piles','result.ground=piles\n    result.scattered=scattered')
