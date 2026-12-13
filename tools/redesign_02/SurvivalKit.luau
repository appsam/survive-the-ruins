--!strict
local S=require("./FieldStyle")
local Panels=require("./PocketPages")
local Notes=require("./FieldNotes")
local Actions=require("./FieldActions")
local Facts:any=require("./FieldFacts")
local Floor=require("./FloorItems")
local Kit={}
local input=game:GetService("UserInputService")
local tween=game:GetService("TweenService")
local off,dim=UDim2.fromOffset,UDim2.new
local function compactKey(parent:any,key:string)
    local keycap=S.key(parent,key,0,0,16,15,S.amber)
    keycap.Position=dim(1,-13,1,-13)
    keycap.ZIndex=14
    keycap.Visible=input.KeyboardEnabled
    return keycap
end
local function edgeFx(gui:any)
    local layer=S.box(gui,"HitVignette",off(0,0),dim(1,0,1,0),nil)
    layer.ZIndex=22
    local edges={}
    for i=1,4 do
        local side=i<=2
        local e=S.box(layer,"Edge"..i,dim(if i==2 then 1 else 0,0,if i==4 then 1 else 0,0),
            dim(if side then .104 else 1,0,if side then 1 else .136,0),Color3.fromRGB(247,31,29))
        e.AnchorPoint=Vector2.new(if i==2 then 1 else 0,if i==4 then 1 else 0)
        e.BackgroundTransparency=1
        local g=Instance.new("UIGradient")
        g.Rotation=({0,180,90,270})[i]
        g.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,0),NumberSequenceKeypoint.new(.3,.51),NumberSequenceKeypoint.new(1,1)})
        g.Parent=e
        table.insert(edges,{part=e,fade=tween:Create(e,TweenInfo.new(.6,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{BackgroundTransparency=1})})
    end
    return function(loss:number)
        for _,v in edges do
            v.fade:Cancel()
            v.part.BackgroundTransparency=math.clamp(.58-loss*.034,.22,.54)
            v.fade:Play()
        end
    end
end
local function heldTool(guide:any,id:string)
    for _,it in guide.items do
        if it.contentId==id and (it.durability or 0)>0 then return it end
    end
    return nil
end
local function pool(data:any,context:any)
    if not data or not context then return nil end
    for _,row in data.ground or {} do
        if (row.siteId or row.id)==context.id then return row end
    end
    return nil
end
local function nearItems(data:any,context:any)
    local result={}
    local nearest=pool(data,context)
    local function add(group:any)
        for _,it in group.items do table.insert(result,{item=it,group=group}) end
    end
    if nearest then add(nearest) end
    for _,group in data.ground or {} do if group~=nearest then add(group) end end
    return result
end
local function controls(gui:any,w:any)
    local rail=S.box(gui,"Controls",off(0,0),off(230,25),S.ink,6)
    rail.BackgroundTransparency=.13
    rail.ZIndex=4
    rail.Visible=false
    rail.AnchorPoint=Vector2.new(0,1)
    local keys={"E","I","F","H"}
    local labels={}
    for i,key in keys do
        local x=(i-1)*55+4
        S.key(rail,key,x,4,17,17,if i==1 then S.sea else S.sand)
        labels[i]=S.text(rail,key,"",off(x+21,0),off(if i==4 then 42 else 33,25),12,S.paper)
    end
    -- Refresh the short captions after a language change without rebuilding the HUD.
    local last=""
    local function refresh()
        local locale=w("ko","en")
        if locale==last then return end
        last=locale
        labels[1].Text=w("줍기","Take")
        labels[2].Text=w("가방","Bag")
        labels[3].Text=w("제작","Craft")
        labels[4].Text=w("도움말","Help")
    end
    return rail,refresh
end
function Kit.new(api:any)
    local self:any={}
    local gui,w,guide=api.gui,api.word,api.guide
    local act=Actions.new(api,Facts)
    local floor=Floor.new(script.Parent:FindFirstChild("art"))
    local st:any={trail={}}
    self.act=act
    self.damage=edgeFx(gui)
    local focus=S.box(gui,"FieldPrompt",off(10,94),off(184,38),S.ink,8)
    focus.Visible=false
    focus.ZIndex=4
    focus.BackgroundTransparency=.09
    S.line(focus,S.edge,.22)
    local symbol=S.box(focus,"Tool",off(4,3),off(31,31),nil)
    local wording=S.text(focus,"Verb","",off(39,0),dim(1,-74,1,0),13,S.paper,false,true)
    wording.Font=Enum.Font.GothamBold
    local eKey=S.key(focus,"E",153,7,24,24,S.sea)
    local keyLabel=eKey:FindFirstChild("Label")
    local promptTap=S.button(focus,"Interact","",off(0,0),dim(1,0,1,0),nil,nil,nil)
    promptTap.BackgroundTransparency=1
    promptTap.Selectable=true
    local interact=api.interact
    -- A drawn mouse, left switch in ochre. No font glyph or imported asset.
    local attack=S.box(api.action,"LeftMouse",off(-4,-15),off(23,31),S.ink,11)
    attack.ZIndex=15
    attack.Active=false
    attack.Visible=false
    S.line(attack,S.paper,.03)
    S.box(attack,"RightSwitch",off(13,2),off(8,11),S.steel,5)
    S.box(attack,"RightBase",off(13,7),off(8,6),S.steel)
    local leftCap=S.box(attack,"LeftSwitch",off(2,2),off(9,11),S.amber,5)
    local leftBase=S.box(attack,"LeftBase",off(2,7),off(9,6),S.amber)
    S.box(attack,"WheelWell",off(9,6),off(4,8),S.ink,2)
    S.box(attack,"Wheel",off(10,7),off(2,5),S.sand,1)
    S.box(attack,"Seam",off(2,14),off(19,1),S.edge)
    local harvestMeter=S.box(focus,"Work",off(39,31),off(77,3),S.steel,1)
    local workFill=S.box(harvestMeter,"Progress",off(0,0),off(0,3),S.sea,1)
    harvestMeter.Visible=false
    local teach,refreshHelp=controls(gui,w)
    for i,b in api.menu do compactKey(b,({"I","F","M"})[i]) end
    local nearby=S.box(gui,"Vicinity",off(10,80),off(178,110),nil)
    nearby.ZIndex=3
    nearby.Visible=false
    local cards={}
    local counter=S.text(nearby,"More","",off(0,0),off(165,20),12,S.paper,true)
    counter.BackgroundColor3=S.ink
    counter.BackgroundTransparency=.14
    S.round(counter,5)
    for i=1,3 do
        local row:any={item=nil,group=nil,id=nil}
        local b=S.button(nearby,"Pick"..i,"",off(0,(i-1)*39),off(191,36),S.ink,nil,function()
            if api.live() and not api.page() and row.group and row.item then act.take(row.group,row.item) end
        end)
        b.BackgroundTransparency=.07
        row.b=b
        row.line=S.line(b,S.edge,.45)
        row.face=S.box(b,"Icon",off(3,2),off(32,32),nil)
        row.label=S.text(b,"Title","",off(39,0),dim(1,-69,1,0),13,S.paper,false,true)
        row.key=S.key(b,w("E  줍기","E  Take"),133,7,52,22,S.sea)
        cards[i]=row
    end
    local progress=S.button(gui,"Consume","",dim(.5,0,1,-77),off(183,28),S.ink,nil,function()act.cancel()end)
    progress.AnchorPoint=Vector2.new(.5,1)
    progress.ZIndex=4
    progress.Visible=false
    local fill=S.box(progress,"Progress",dim(0,4,1,-4),off(0,3),S.sea,1)
    local reading=S.text(progress,"Readout","",off(5,0),dim(1,-10,1,-3),12,S.paper,true)
    local icon=nil
    local awakeAt=nil
    local help:boolean?=nil
    local harvest:any=nil
    local function amount(view:any,id:string)
        local n=0
        for _,item in view.items do
            if item.contentId==id then n+=item.quantity end
        end
        return n
    end
    local function hint(id:string?,label:string,key:string,tint:Color3,verb:string?,done:number?)
        focus.Visible=true
        if icon~=id then
            symbol:ClearAllChildren()
            if id then S.art(api,symbol,id,0,0,31) end
            icon=id
        end
        wording.Text=label
        wording.Position=off(if id then 39 else 9,0)
        local keyboard=input.KeyboardEnabled
        local width=if verb then (if keyboard then 58 else 44) else 24
        local inset=if id then 39 else 9
        wording.Size=dim(1,-inset-width-11,1,if done then -4 else 0)
        eKey.Visible=key~=""
        eKey.Size=off(width,22)
        eKey.Position=dim(1,-width-7,0,8)
        eKey.BackgroundColor3=tint
        keyLabel.Text=if verb then (if keyboard then key.." "..verb else verb) elseif keyboard then key else "›"
        harvestMeter.Visible=done~=nil
        if done then workFill.Size=dim(done,0,1,0) end
    end
    function self.emptyHand()
        local label,recipe=Notes.emptyHand(api.view(),Facts,w,input.KeyboardEnabled)
        st.stickUntil=if recipe then api.time()+5 else nil
        api.tip(label)
    end
    function self.wantStick():boolean
        local untilTime=st.stickUntil
        st.stickUntil=nil
        return untilTime~=nil and api.time()<untilTime
    end
    function self.toggle()
        help=not teach.Visible
    end
    function self.bag(list:any,data:any,redraw:any)
        Panels.bag(api,st,act,list,data,redraw)
    end
    function self.recipes(list:any,data:any,redraw:any,inset:number,rows:any,actions:any,placements:any,instant:any)
        Panels.recipes(api,st,list,data,redraw,inset,rows,actions,placements,instant)
    end
    function self.reset()
        act.clear()
        st={trail={}}
        awakeAt=nil
        help=nil
        harvest=nil
        floor.update(nil)
    end
    function self.contextual(context:any,root:any):boolean
        if act.using then act.cancel() return true end
        if act.equipping then return true end
        local destination=Actions.destination(api.view(),context,guide.hand and guide.hand.contentId)
        if destination then
            if destination=="Storage" then st.near=true st.nearY=0 end
            api.access(destination)
            return true
        end
        if context and (context.kind=="LOOT" or context.kind=="DROP") then
            local group=pool(api.view(),context)
            if group then act.take(group,act.first(group)) end
            return true
        elseif context and context.kind=="HARVEST" then
            local need=guide.need(context.id)
            if need then
                local found=heldTool(guide,need)
                if found then act.equip(found,nil,false)
                else api.workshop(need) end
                return true
            end
            if not root or (root.Position-context.at).Magnitude>4 then
                api.tip(w("조금 더 가까이","Move closer"))
                return true
            end
            local tool=guide.hand and Facts[guide.hand.contentId]
            local view=api.view()
            local resource=context.id:match("%-([A-Z]+)%-%d+$")
            local reward=tool and tool.rewards and tool.rewards[resource]
            if reward and view and view.gatherHealth and view.gatherHealth[context.id] then
                harvest={site=context.id,reward=reward,before=amount(view,reward),at=api.time(),
                    nonce=view.sessionNonce,run=view.runId}
            end
        elseif not context then
            if guide.hand and guide.hand.usable then act.use(guide.hand)
            else api.tip(w("주변에 물건 없음","E  ·  Interact nearby")) end
            return true
        end
        return false
    end
    function self.tick(root:any,context:any,now:number,build:any,ready:boolean)
        act.tick(now)
        local live=api.live() and root~=nil and ready
        local view=if live then api.view() else nil
        floor.update(view)
        if harvest then
            if not view or view.sessionNonce~=harvest.nonce or view.runId~=harvest.run or now-harvest.at>22 then
                harvest=nil
            elseif view.spent and view.spent[harvest.site] then
                local delta=amount(view,harvest.reward)-harvest.before
                if delta>0 then api.tip("+ "..api.name(harvest.reward).."  ×"..delta) end
                harvest=nil
            elseif not view.gatherHealth or not view.gatherHealth[harvest.site] then
                harvest=nil
            end
        end
        local open=api.page()~=nil
        local show=live and not open and not build
        focus.Visible=false
        nearby.Visible=false
        teach.Visible=false
        attack.Visible=false
        progress.Visible=false
        if not show then return end
        if not awakeAt then awakeAt=now end
        local height,width=gui.AbsoluteSize.Y,gui.AbsoluteSize.X
        local kb=input.KeyboardEnabled
        local running=act.using
        local dest,facility=Actions.destination(view,context,guide.hand and guide.hand.contentId)
        if running then
            progress.Visible=true
            reading.Text=api.name(running.content).."   ·   "..w("취소","Cancel")
            fill.Size=off(math.floor(175*math.clamp((now-running.began)/running.duration,0,.98)),3)
        end
        if kb then
            attack.Visible=input.MouseEnabled and input:GetLastInputType()~=Enum.UserInputType.Touch
            if attack.Visible then
                local tint=if input:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then S.paper else S.amber
                leftCap.BackgroundColor3,leftBase.BackgroundColor3=tint,tint
            end
            local showHelp=if help~=nil then help else now-awakeAt<9
            teach.Visible=showHelp and width>=475 and not running and not context
                and not dest and #(view.ground or {})==0 and api.notice.Text==""
            if teach.Visible then
                refreshHelp()
                teach.Position=off(10,math.max(106,height-82))
            end
        end
        local top=math.max(71,api.vitals.Position.Y.Offset+api.vitals.Size.Y.Offset+6)
        if running then
            interact.Visible=false
            return
        end
        local list=nearItems(view,context)
        if #list>0 then
            nearby.Visible=true
            nearby.Position=off(10,top)
            local limit=math.clamp(math.floor((height-top-101)/39),1,3)
            local n=math.min(#list,limit)
            for i,row in cards do
                row.b.Visible=i<=n
                if i>n then row.group=nil row.item=nil continue end
                local item=list[i].item
                row.item,row.group=item,list[i].group
                if row.id~=item.contentId then
                    row.face:ClearAllChildren()
                    S.art(api,row.face,item.contentId,0,0,32)
                    row.id=item.contentId
                end
                row.label.Text=api.name(item.contentId)..(if item.quantity>1 then " ×"..item.quantity else "")
                local hot=context and (context.kind=="LOOT" or context.kind=="DROP") and i==1 and pool(view,context)==row.group
                row.key.Visible=hot==true
                row.key.Label.Text=if kb then w("E  줍기","E  Take") else api.tx("ui.common.take")
                row.line.Color=if hot then S.sea else S.edge
                row.label.Size=dim(1,if row.key.Visible then -101 else -45,1,0)
            end
            top+=n*39
            counter.Visible=#list>n
            if counter.Visible then
                counter.Position=off(0,n*39)
                counter.Text="+"..(#list-n).."   ·   "..w("가방에서 보기","See in bag")..(if kb then "  [I]" else "")
                top+=23
            end
        end
        focus.Position=off(10,math.min(top,height-53))
        if dest then
            local label=if dest=="Storage" then w("보관함","Storage")
                elseif dest=="Robot" then w("로봇","Robot")
                elseif dest=="Station" then (if facility then api.name(facility) else w("제작대","Workbench"))
                else w("시설 관리","Facilities")
            hint(facility,label,"E",S.sea,w("열기","Open"))
        elseif context and context.kind=="HARVEST" then
            local need=guide.need(context.id)
            if need then
                local carried=heldTool(guide,need)
                hint(need,api.name(need)..(if carried then "" else w(" 필요"," needed")),"E",
                    if carried then S.sea else S.amber,if carried then w("장착","Equip") else w("제작법","Recipe"))
            else
                local id=guide.hand and guide.hand.contentId or nil
                if (root.Position-context.at).Magnitude>4 then
                    hint(id,w("조금 더 가까이","Move closer"),"",S.sand)
                else
                    local hp=view.gatherHealth and view.gatherHealth[context.id]
                    local text,done=Notes.harvest(context.id,id and Facts[id],hp,w)
                    hint(id,text,"E",S.sea,w("길게","Hold"),done)
                end
            end
        elseif context and context.kind=="REPAIR" then
            hint(guide.hand and guide.hand.contentId,w("시설 수리","Repair"),"E",S.sea,w("길게","Hold"))
        elseif context and context.kind=="EXPLORE" then
            hint(nil,w("장벽 조사","Explore"),"E",S.sea,w("길게","Hold"))
        elseif not context and guide.hand and guide.hand.usable then
            hint(guide.hand.contentId,api.name(guide.hand.contentId),"E",S.sea,Notes.verb(guide.hand.contentId,Facts[guide.hand.contentId],w))
        end
    end
    function self.wire(press:any)
        promptTap.InputBegan:Connect(function(ev:any)
            if ev.UserInputType==Enum.UserInputType.Touch or ev.UserInputType==Enum.UserInputType.MouseButton1 then press(ev,true) end
        end)
    end
    api.owner.Destroying:Once(function()floor.destroy()end)
    return self
end
return table.freeze(Kit)
