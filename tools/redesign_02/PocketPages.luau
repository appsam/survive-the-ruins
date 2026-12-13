--!strict
local S=require("./FieldStyle")
local Facts:any=require("./FieldFacts")
local Notes=require("./FieldNotes")
local Panels={}
local off,dim=UDim2.fromOffset,UDim2.new
local function header(parent:any,name:string,x:number,width:number)
    local l=S.text(parent,"Heading",name,off(x+6,0),off(width-9,24),12,S.sea)
    l.Font=Enum.Font.GothamBold
end
local function card(list:any,key:string,inset:number)
    local w=math.max(254,math.floor(list.AbsoluteSize.X)-10)
    local h=math.max(190,math.floor(list.AbsoluteSize.Y)-inset-7)
    local root=S.box(list,key,off(0,0),off(w,h),S.ink,9)
    root.LayoutOrder=#list:GetChildren()-1
    return root,w,h
end
local function count(item:any)
    return if item.quantity>1 then "  ×"..tostring(item.quantity) else ""
end
local function getRows(data:any)
    local entries={}
    for _,pool in data.ground or {} do
        for _,it in pool.items do table.insert(entries,{pool=pool,item=it}) end
    end
    return entries
end
local function remember(sc:any,st:any,key:string)
    sc.CanvasPosition=Vector2.new(0,st[key] or 0)
    sc:GetPropertyChangedSignal("CanvasPosition"):Connect(function() if sc.Parent then st[key]=sc.CanvasPosition.Y end end)
end
local function smallCard(api:any,parent:any,key:string,id:string,x:number,y:number,wide:number,high:number,selected:boolean,tap:any)
    local b=S.button(parent,key,"",off(x,y),off(wide,high),if selected then S.steel else S.raised,nil,tap)
    if selected then S.line(b,S.amber,.06) end
    local n=math.min(high-6,wide-6)
    S.art(api,b,id,math.floor((wide-n)/2),3,n)
    return b
end
local function findBuild(data:any,item:any)
    for _,b in data.builds or {} do if b.itemId==item.id then return b end end
    return nil
end
local function actionsFor(api:any,act:any,data:any,item:any,worn:boolean)
    local t,w=api.tx,api.word
    local id=item.id
    local cid=item.contentId
    local info=Facts[cid] or {}
    local build=findBuild(data,item)
    if worn then
        return t("ui.gear.unequip"),function()api.send("Inventory.Unequip",{equipSlot=item.equipSlot})end
    elseif item.usable then
        local msg=Notes.verb(cid,info,w)
        return msg,function()act.use(item)end
    elseif item.equipSlot then
        return t("ui.bag.equip"),function()api.send("Inventory.Equip",{itemId=id,equipSlot=item.equipSlot})end
    elseif item.robot then
        return t("ui.gear.deploy"),function()api.deploy(id)end
    elseif build then
        return t("ui.common.place"),function()api.preview(build)end
    elseif item.durability==0 then
        return w("수리","Repair"),function()api.workshop(nil)end
    elseif info.combat or info.nodes or info.repairRateOfMaxHpPerSecond or cid=="BOSS-03" then
        if data.quickslots[api.slot()]==id then
            return w("장착 해제","Put away"),function()api.send("Inventory.SetQuickslot",{index=api.slot(),clear=true})end
        end
        return w("장착","Equip in hand"),function()act.equip(item,nil,true)end
    elseif info.uses and info.kind~="AMMO" then
        return w("제작법 보기","See recipes"),function()api.workshop(info.uses[1])end
    elseif info.kind=="FUEL" then
        return w("발전 시설","Generators"),function()api.power()end
    end
    return w("퀵슬롯 지정","Assign slot"),function()act.equip(item,nil,false)end
end
local function infoCard(api:any,act:any,data:any,root:any,x:number,width:number,h:number,item:any,worn:boolean)
    local t,w=api.tx,api.word
    local slab=S.box(root,"SelectedItem",off(x,4),off(width,h-8),S.panel,7)
    if not item then
        S.text(slab,"Empty",w("빈 가방","Tap an item nearby to pick it up."),off(12,6),dim(1,-24,1,-12),14,S.sand,true,true)
        return
    end
    local compact=h<262
    local btnH=if compact then 31 else 39
    local quickH=if compact then 25 else 31
    local id=item.contentId
    local hasSlots=not worn
    local y=h-8-btnH-6
    local slotsY=y-quickH-6
    local primaryY=if hasSlots then slotsY-btnH-6 else y
    local scroll=S.scroll(slab,"Description",off(5,4),off(width-10,primaryY-8))
    local face=if compact then 32 else math.min(88,math.floor(width*.26))
    S.art(api,scroll,id,4,1,face)
    local name=S.text(scroll,"Name",api.name(id)..count(item),off(face+9,0),dim(1,-face-16,0,face),if compact then 14 else 17,S.paper,false,true)
    name.Font=Enum.Font.GothamBold
    local posY=face+3
    local desc=Notes.get(id,Facts[id],w,api.name)
    local height=if width<205 then 55 else 38
    local detail=S.text(scroll,"Notes",desc,off(6,posY),dim(1,-14,0,height),13,S.sand,false,true)
    detail.TextYAlignment=Enum.TextYAlignment.Top
    posY+=height
    if item.durability~=nil then
        local cap=(data.durabilityCaps or {})[item.id]
        S.text(scroll,"Wear",w("내구도  ","Durability  ")..item.durability..(if cap then " / "..cap else ""),off(6,posY),dim(1,-13,0,17),12,if item.durability==0 then S.red else S.amber)
        posY+=18
    end
    scroll.CanvasSize=off(0,posY+1)
    local label,primary=actionsFor(api,act,data,item,worn)
    local b=S.button(slab,"Primary",label,off(6,primaryY),dim(1,-12,0,btnH),S.sea,S.ink,primary)
    b:SetAttribute("Item",id)
    if not hasSlots then return end
    local n=math.floor((width-12-16)/5)
    for i=1,5 do
        local on=data.quickslots[i]==item.id
        local used=data.quickslots[i] and data.quickslots[i]~=""
        local key=S.button(slab,"Slot"..i,tostring(i),off(6+(n+4)*(i-1),slotsY),off(n,quickH),if on then S.amber else S.muted,
            if on then S.ink else S.paper,function()act.equip(item,i,false)end)
        if used and not on then S.box(key,"Occupied",dim(.5,-4,1,-4),off(8,2),S.sand,1) end
    end
    local storage=data.storage
    if storage then
        S.button(slab,"Store",t("ui.loot.store"),off(6,y),dim(.5,-8,0,btnH),S.muted,S.paper,function()
            api.send("Inventory.Move",{fromContainerId="bag",toContainerId=storage.id,itemId=item.id,quantity=item.quantity})
        end)
    end
    S.button(slab,"DropItem",t("ui.gear.drop").." ×1",if storage then dim(.5,2,0,y) else off(6,y),
        dim(if storage then .5 else 1,if storage then -8 else -12,0,btnH),S.muted,S.red,function()
            api.send("Inventory.Drop",{itemId=item.id,quantity=1})
        end)
end

function Panels.bag(api:any,st:any,act:any,list:any,data:any,redraw:any)
    local t,w=api.tx,api.word
    local root,width,h=card(list,"Pocket",0)
    local short=width<565
    local nearby=getRows(data)
    local side=if short then 0 else math.floor(width*.275)
    local right=if short then math.floor(width*.53) else math.floor(width*.37)
    local mid=width-side-right-15
    local selected=nil
    local equipped=false
    local grid={}
    for _,row in {data.items,data.equipped} do
        for _,item in row or {} do
            local worn=row==data.equipped
            table.insert(grid,{item=item,worn=worn})
            if item.id==st.item or not selected then
                selected=item
                equipped=worn
            end
        end
    end
    if selected then st.item=selected.id end
    local buttonHeight=if h<236 then 40 else 46
    if not short or st.near then
        local nearWidth=if short then mid else side
        local top=if short then 39 else 27
        if not short then header(root,w("주변","Nearby").."   "..#nearby,5,side) end
        local sc=S.scroll(root,"Nearby",off(5,top),off(nearWidth-4,h-top-6))
        if #nearby==0 and not data.storage then
            S.text(sc,"Empty",w("주변에 물건 없음","Nothing nearby."),off(6,2),dim(1,-12,0,38),13,S.sand,false,true)
        end
        for i,row in nearby do
            local it=row.item
            local b=S.button(sc,"Pick"..i,"",off(1,(i-1)*(buttonHeight+4)),dim(1,-6,0,buttonHeight),S.panel,nil,function()act.take(row.pool,it)end)
            local n=math.min(31,math.floor(nearWidth/4.3))
            S.art(api,b,it.contentId,4,math.floor((buttonHeight-n)/2),n)
            S.text(b,"Name",api.name(it.contentId)..count(it),off(n+9,1),dim(1,-n-12,0,buttonHeight-18),13,S.paper)
            S.text(b,"Take",t("ui.common.take"),off(n+9,buttonHeight-19),dim(1,-n-13,0,16),11,S.sea)
        end
        local base=#nearby*(buttonHeight+4)
        local store=data.storage
        if store then
            local label=w("보관함","Storage").."  "..#store.items
            S.text(sc,"StorageName",label,off(5,base),dim(1,-10,0,22),12,S.amber)
            base+=24
            for i,it in store.items do
                local b=S.button(sc,"Withdraw"..i,"",off(1,base),dim(1,-6,0,buttonHeight),S.panel,nil,function()
                    local live=api.view()
                    if api.live() and live and live.storage and live.storage.id==store.id then
                        api.send("Inventory.Move",{fromContainerId=store.id,toContainerId="bag",itemId=it.id,quantity=it.quantity})
                    end
                end)
                local n=math.min(31,math.floor(nearWidth/4.3))
                S.art(api,b,it.contentId,4,math.floor((buttonHeight-n)/2),n)
                S.text(b,"Name",api.name(it.contentId)..count(it),off(n+9,1),dim(1,-n-12,0,buttonHeight-18),13,S.paper)
                S.text(b,"Take",w("꺼내기","Take out"),off(n+9,buttonHeight-19),dim(1,-n-13,0,16),11,S.amber)
                base+=buttonHeight+4
            end
        end
        sc.CanvasSize=off(0,base)
        remember(sc,st,"nearY")
    end
    local gx=side+6
    if short then
        local function tab(key:string,label:string,start:number,active:boolean)
            S.button(root,key,label,off(gx+start,4),off(math.floor(mid*.5)-2,30),if active then S.steel else S.panel,if active then S.sea else S.sand,function()
                st.near=key=="Vicinity"
                redraw()
            end)
        end
        tab("Vicinity",if data.storage then w("주변·보관함","Nearby") else w("주변 ","Near ")..#nearby,0,st.near==true)
        tab("Inventory",t("ui.common.bag"),math.floor(mid*.5)+1,not st.near)
    else
        header(root,t("ui.common.bag").."   "..#data.items.." / "..data.bagCapacity,gx,mid)
    end
    if not short or not st.near then
        local top=if short then 39 else 27
        local sc=S.scroll(root,"Grid",off(gx,top),off(mid,h-top-6))
        local columns=math.clamp(math.floor((mid-3)/50),2,6)
        local pitch=math.floor((mid-5)/columns)
        local rows=math.ceil(math.max(#grid,math.min(data.bagCapacity,columns*3))/columns)
        for i=1,rows*columns do
            local entry=grid[i]
            local x=2+((i-1)%columns)*pitch
            local y=2+math.floor((i-1)/columns)*pitch
            if entry then
                local it=entry.item
                local b=smallCard(api,sc,"Cell"..i,it.contentId,x,y,pitch-5,pitch-5,st.item==it.id,function()
                    st.item=it.id
                    redraw()
                end)
                b:SetAttribute("Item",it.contentId)
                local slot=table.find(data.quickslots,it.id)
                if slot or entry.worn then
                    local v=S.key(b,if slot then tostring(slot) else "✓",1,1,16,16,if slot then S.amber else S.sea)
                    v.ZIndex=3
                end
                if it.quantity>1 then
                    local l=S.text(b,"Count",tostring(it.quantity),dim(1,-36,1,-19),off(33,18),13,S.paper)
                    l.Font,l.TextXAlignment,l.TextStrokeTransparency=Enum.Font.GothamBold,Enum.TextXAlignment.Right,.13
                    l.ZIndex=3
                end
            else
                local blank=S.box(sc,"Empty",off(x,y),off(pitch-5,pitch-5),S.panel,6)
                blank.BackgroundTransparency=.45
            end
        end
        sc.CanvasSize=off(0,pitch*rows+3)
        remember(sc,st,"bagY")
    end
    infoCard(api,act,data,root,width-right-4,right,h,selected,equipped)
end

local first={"MELEE-01","TOOL-01","FAC-01","FAC-14","FAC-06","TOOL-05","TOOL-03","TOOL-07","FAC-02","BOT-01"}
local function owned(c:any,instant:boolean)
    return (c.bag or 0)+(if instant then 0 else c.storage or 0)
end
local function missing(r:any,instant:boolean)
    local short=0
    for _,cost in r.ingredients or {} do
        local n=cost.required-owned(cost,instant)
        if n>0 then
            short+=1
        end
    end
    return short
end
local function group(id:string)
    local p=id:match("^([A-Z]+)")
    if p=="FAC" then return 4 end
    if p=="TOOL" or p=="MELEE" or p=="RANGED" or p=="AMMO" or p=="BOSS" then return 3 end
    if p=="BAG" or p=="ARMOR" or p=="SHOE" or p=="BOT" then return 5 end
    return 6
end
function Panels.recipes(api:any,st:any,list:any,data:any,redraw:any,inset:number,rows:any,actions:any,placements:any,instant:any)
    local t,w,name=api.tx,api.word,api.name
    local root,width,h=card(list,"RecipesIndex",inset)
    local compact=width<560
    local left=math.floor(width*(if compact then .42 else .43))
    local right=width-left-14
    local keyRows,byOutput={},{}
    for _,r in rows do
        byOutput[r.outputId]=r
        local gap=missing(r,instant[r.id])
        local rank=(if actions[r.id] and gap==0 then 0 elseif table.find(first,r.outputId) then 100 elseif actions[r.id] then 200 else 300)
        table.insert(keyRows,{row=r,rank=rank+(table.find(first,r.outputId) or 70),gap=gap})
    end
    table.sort(keyRows,function(a,b)
        if a.rank~=b.rank then return a.rank<b.rank end
        return a.row.id<b.row.id
    end)
    local tab=st.tab or 1
    local target=api.takeFocus()
    local function navigate(id:string,back:boolean?)
        if not byOutput[id] then return end
        if not back and st.recipe and st.recipe~=id then
            table.insert(st.trail,st.recipe)
            if #st.trail>8 then table.remove(st.trail,1) end
        end
        st.recipe,st.tab,st.snap=id,1,true
        redraw()
    end
    if target and byOutput[target] then
        st.recipe,st.tab,st.snap=target,1,true
        st.trail={}
        tab=1
    end
    local selected=nil
    local visible={}
    for _,record in keyRows do
        if tab==1 or (tab==2 and record.gap==0 and actions[record.row.id]) or group(record.row.outputId)==tab then
            table.insert(visible,record)
            if record.row.outputId==st.recipe then selected=record end
        end
    end
    selected=selected or visible[1]
    local tabs={w("전체","All"),w("제작 가능","Ready"),w("도구·전투","Tools"),w("건설","Build"),w("장비·로봇","Gear"),w("재료","Parts")}
    local tabW=math.floor((width-9)/#tabs)
    for i,title in tabs do
        S.button(root,"Filter"..i,title,off(5+(i-1)*tabW,4),off(tabW-3,29),if i==tab then S.sea else S.raised,if i==tab then S.ink else S.sand,function()
            st.tab,st.recipe,st.recY=i,nil,0
            st.trail={}
            redraw()
        end)
    end
    local sc=S.scroll(root,"Recipes",off(5,39),off(left-2,h-44))
    sc.ScrollBarThickness=5
    local rowH=if h<279 then 41 else 51
    if #visible==0 then
        S.text(root,"Empty",w("제작 가능한 물건 없음","Nothing ready yet. Check All for materials."),off(16,40),dim(1,-32,1,-55),14,S.sand,true,true)
        return
    end
    -- Two columns on PC. Virtualize the long list: no page flipping and no 85-icon burst.
    local selectedIndex=table.find(visible,selected) or 1
    local cols=if left>=342 then 2 else 1
    local pitch=math.floor((left-7)/cols)
    local paneH=h-45
    local canvasH=math.ceil(#visible/cols)*rowH+3
    local desired=if st.snap or not st.recipe then math.floor((selectedIndex-1)/cols)*rowH else st.recY or 0
    st.snap=false
    st.recipe=selected.row.outputId
    local mounted:{[number]:any}={}
    sc.CanvasSize=off(0,canvasH)
    sc.CanvasPosition=Vector2.new(0,math.clamp(desired,0,math.max(0,canvasH-paneH)))
    local function paint()
        if not sc.Parent then return end
        st.recY=sc.CanvasPosition.Y
        local line=math.floor(st.recY/rowH)
        local start=math.max(1,(line-1)*cols+1)
        local last=math.min(#visible,(line+math.ceil(paneH/rowH)+2)*cols)
        for i,node in mounted do
            if i<start or i>last then node:Destroy() mounted[i]=nil end
        end
        for i=start,last do
            if mounted[i] then continue end
            local rec=visible[i]
            local r=rec.row
            local chosen=selected==rec
            local pos=off(2+((i-1)%cols)*pitch,math.floor((i-1)/cols)*rowH+1)
            local b=S.button(sc,"Recipe"..i,"",pos,off(pitch-4,rowH-5),
                if chosen then S.steel else S.raised,nil,function()
                    st.recipe=r.outputId
                    st.trail={}
                    redraw()
                end)
            mounted[i]=b
            if chosen then S.line(b,S.amber,.08) end
            b:SetAttribute("Output",r.outputId)
            local icon=if compact then 26 else rowH-10
            S.art(api,b,r.outputId,3,math.floor((rowH-5-icon)/2),icon)
            local label=S.text(b,"Name",name(r.outputId),off(icon+9,1),dim(1,-icon-12,0,math.floor(rowH*.49)),if compact then 12 else 14,S.paper)
            label.TextScaled=true
            label.TextTruncate=Enum.TextTruncate.None
            local cap=Instance.new("UITextSizeConstraint")
            cap.MinTextSize=10
            cap.MaxTextSize=14
            cap.Parent=label
            local flag=if not actions[r.id] and r.stationTypeId then name(r.stationTypeId)
                elseif rec.gap>0 then w("재료 부족","Missing materials")
                elseif placements[r.id] then w("설치 가능","Ready to build") else w("제작 가능","Ready")
            S.text(b,"State",flag,dim(0,icon+9,1,-math.floor(rowH*.41)),dim(1,-icon-13,0,math.floor(rowH*.38)),11,
                if rec.gap==0 and actions[r.id] then S.sea else S.sand)
        end
    end
    sc:GetPropertyChangedSignal("CanvasPosition"):Connect(paint)
    paint()
    local r=selected.row
    local station,bench=data.station,r.stationTypeId
    local job=station and station.jobId
    local wrong=bench and (not station or station.definitionId~=bench)
    local x=left+7
    local footer=S.box(root,"WorkbenchControl",off(x,h-43),off(right,37),nil)
    local info=S.scroll(root,"RecipeDetail",off(x,38),off(right,h-86))
    local y=0
    if #st.trail>0 then
        local previous=st.trail[#st.trail]
        S.button(info,"Breadcrumb","‹  "..name(previous),off(1,1),dim(1,-6,0,27),S.muted,S.sea,function()
            table.remove(st.trail)
            navigate(previous,true)
        end)
        y+=31
    end
    local face=if h<265 then 31 else 48
    S.art(api,info,r.outputId,2,y,face)
    local label=S.text(info,"Product",name(r.outputId),off(face+7,y),dim(1,-face-13,0,face),if compact then 14 else 17,S.paper,false,true)
    label.Font=Enum.Font.GothamBold
    y+=face+2
    local benchText=if bench then name(bench) else w("손으로 제작","By hand")
    if wrong then benchText=benchText..w(" 필요"," required")
    elseif r.durationSeconds and r.durationSeconds>0 then benchText=benchText.."   ·   "..r.durationSeconds..w("초","s") end
    if wrong and byOutput[bench] then
        S.button(info,"RequiredBench",benchText.."  ›",off(1,y),dim(1,-6,0,28),S.muted,S.amber,function()navigate(bench)end)
        y+=32
    else
        S.text(info,"Bench",benchText,off(5,y),dim(1,-10,0,20),13,if wrong then S.amber else S.sea)
        y+=22
    end
    local columns=if right>=310 then 2 else 1
    local cellW=math.floor((right-4)/columns)
    local m=0
    local firstMissing=nil
    local shortages={}
    local sources={}
    for _,c in r.ingredients or {} do
        local id=c.contentId
        local total=owned(c,instant[r.id])
        local short=total<c.required
        local canJump=byOutput[id] and id~=r.outputId
        if short then
            table.insert(shortages,name(id).." "..(c.required-total)..w("개",""))
            local hint=if not canJump then Notes.source(id,w,Facts[id]) else nil
            if hint then table.insert(sources,{id,hint}) end
        end
        if short and canJump and not firstMissing then firstMissing=id end
        local b=S.button(info,"Ingredient"..m,"",off((m%columns)*cellW,y+math.floor(m/columns)*33),off(cellW-4,30),S.panel,nil,if canJump then function()navigate(id)end else nil)
        S.art(api,b,id,2,3,24)
        S.text(b,"Name",name(id)..(if canJump then " ›" else ""),off(29,0),dim(1,-83,1,0),12,S.paper)
        local qty=S.text(b,"Owned",total.."/"..c.required,dim(1,-54,0,0),off(50,30),12,if short then S.red else S.sea)
        qty.TextXAlignment=Enum.TextXAlignment.Right
        m+=1
    end
    y+=math.ceil(m/columns)*33
    local paired=right>=396 and #sources==2 and m==2
    local noteHeight=if compact or paired then 34 else 27
    for index,row in sources do
        local slotX=if paired then (index-1)*cellW else 0
        local labelText=if paired then row[2] else name(row[1]).."  ·  "..row[2]
        local hint=S.text(info,"Source"..index,labelText,off(slotX+4,y),off((if paired then cellW else right)-12,noteHeight),12,S.sea,false,true)
        hint.TextXAlignment=Enum.TextXAlignment.Left
        if not paired or index==2 then y+=noteHeight end
    end
    S.text(info,"Description",Notes.get(r.outputId,Facts[r.outputId],w,name),off(4,y),dim(1,-12,0,48),12,S.sand,false,true)
    info.CanvasSize=off(0,y+50)
    local labelText,callback,tint=w("재료 부족","Need materials"),nil,S.muted
    if job and not instant[r.id] and not placements[r.id] and not wrong then
        if station.ready then
            labelText=w("완성품 받기","Collect")
            callback=function()api.send("Craft.Claim",{stationId=station.id,jobId=job})end
            tint=S.amber
        else
            local progress=data.jobProgress
            labelText=if progress and progress.status=="PAUSED" then w("전력 부족","No power") else w("제작 중","In progress")..(if progress then "  "..S.time(math.ceil(progress.remainingSeconds)) else "")
        end
    elseif wrong then
        labelText=name(bench)..w(" 짓기"," blueprint").."  ›"
        if byOutput[bench] then callback=function()navigate(bench)end tint=S.amber end
    elseif selected.gap>0 then
        if firstMissing then
            labelText=name(firstMissing)..w(" 제작법"," recipe").."  ›"
            callback=function()navigate(firstMissing)end
            tint=S.amber
        elseif #shortages>0 then
            local line=table.concat(shortages," · ")
            labelText=if (utf8.len(line) or 0)*14<=right-55 then w(line.." 부족","Missing "..line)
                else w("재료 "..#shortages.."종 부족","Missing "..#shortages.." materials")
        end
    elseif actions[r.id] then
        labelText=if placements[r.id] then w("설치하기","Place") elseif instant[r.id] then w("만들기","Make now") else w("제작 시작","Start crafting")
        callback=actions[r.id]
        tint=S.sea
    end
    S.button(footer,"Make",labelText,off(0,0),dim(1,0,1,0),tint,if callback then S.ink else S.sand,callback)
end
return table.freeze(Panels)
