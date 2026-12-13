--!strict
-- One user action starts one request. Only a matching, current server reply may advance it.
local Actions={}
local function find(items:any,id:string)
    for _,it in items or {} do if it.id==id then return it end end
    return nil
end
local function same(nextView:any,initial:any):boolean
    return nextView~=nil and nextView.sessionNonce==initial.sessionNonce and nextView.runId==initial.runId
end

-- E uses the same visible, server-approved station/storage as the inventory.
-- A node, drop or barrier already under the pointer has priority over a further bench.
function Actions.destination(view:any,context:any,held:string?):(string?,string?)
    if not view or (context and context.kind~="REPAIR") then return nil,nil end
    local direct=context and context.id
    if direct and (held=="TOOL-07" or held=="TOOL-08") then return nil,nil end
    local station,storage,robot=view.station,view.storage,view.robot
    if direct and robot and robot.id==direct then return "Robot",robot.definitionId end
    if storage and (storage.facilityId==direct or (not direct and (not station
        or (view.facility and view.facility.id==storage.facilityId)))) then
        return "Storage",storage.definitionId
    end
    if station and (not direct or direct==station.id) then return "Station",station.definitionId end
    if direct then return "Power",nil end
    return nil,nil
end

function Actions.new(api:any,facts:any)
    local self:any={pending={},taking=nil,using=nil,equipping=nil}
    local send=api.send
    local function prior(v:any)
        local now=api.view()
        return api.live() and v and same(now,v)
    end
    local function say(ko:string,en:string)
        api.tip(api.word(ko,en))
    end
    function self.clear()
        self.using=nil
        self.equipping=nil
        self.taking=nil
        table.clear(self.pending)
    end
    function self.take(pool:any,item:any)
        local data=api.view()
        if not pool or not item or not data or not api.live() or self.using or self.taking then return false end
        local stack=nil
        for _,near in data.ground or {} do
            if near.id==pool.id then stack=find(near.items,item.id) break end
        end
        if not stack or stack.quantity<1 or stack.contentId~=item.contentId then return false end
        local key=stack.id
        if self.pending[key] then return false end
        local op={id=key}
        self.taking=op
        local ok=send("Loot.Take",{sourceContainerId=pool.id,itemId=key,quantity=stack.quantity},function(reply:any)
            if self.taking~=op then return end
            self.taking=nil
            if not prior(data) then return end
            if not reply then say("줍는 중…","Checking pickup") return end
            local n=reply.ok and reply.result and reply.result.acceptedQuantity
            if type(n)=="number" and n>0 then
                api.picked(pool.siteId or pool.id)
                if find((function()
                    for _,p in api.view().ground or {} do if p.id==pool.id then return p.items end end
                    return nil
                end)(),key) then
                    self.pending[key]={site=pool.id,count=stack.quantity,untilTime=api.time()+2}
                end
                api.tip("+ "..api.name(stack.contentId).."  ×"..n)
            end
        end,true)
        if not ok then self.taking=nil end
        return ok
    end
    function self.first(pool:any)
        for _,it in (pool and pool.items or {}) do
            if not self.pending[it.id] then return it end
        end
        return nil
    end
    function self.equip(item:any,index:number?,close:boolean?)
        local data=api.view()
        if not item or not data or not api.live() or self.using or self.equipping then return false end
        if not find(data.items,item.id) then return false end
        if item.durability==0 then say("수리 필요","Repair first") return false end
        local already=table.find(data.quickslots,item.id)
        local selected=api.slot()
        local slot=index or already or (if data.quickslots[selected]=="" then selected else table.find(data.quickslots,"")) or selected
        if not slot or slot<1 or slot>5 then return false end
        local op={id=item.id,slot=slot}
        self.equipping=op
        local function done(reply:any)
            if self.equipping~=op then return end
            self.equipping=nil
            if reply and reply.ok and prior(data) then
                if close and api.page()=="Bag" then api.close() end
                api.tip("["..slot.."]  "..api.name(item.contentId))
            end
        end
        local function selectIt(reply:any)
            if self.equipping~=op then return end
            if not reply or not reply.ok or not prior(data) or not find(api.view().items,item.id) then
                self.equipping=nil
                return
            end
            if slot==api.slot() then done(reply)
            elseif not send("Inventory.SelectQuickslot",{index=slot},done,true) then self.equipping=nil end
        end
        if already==slot then selectIt({ok=true})
        elseif not send("Inventory.SetQuickslot",{index=slot,itemId=item.id},selectIt,true) then
            self.equipping=nil
            return false
        end
        return true
    end
    local function stop(op:any,release:boolean)
        if self.using~=op then return end
        self.using=nil
        op.cancelled=true
        if release and op.token and prior(op.view) then
            send("Action.End",{actionToken=op.token},nil,true,"INVALID_TARGET",true)
        end
    end
    function self.cancel()
        if not self.using then return false end
        stop(self.using,true)
        say("사용 취소","Cancelled")
        return true
    end
    function self.use(item:any)
        local data=api.view()
        if self.using or self.equipping or not item or not data or not prior(data) then return false end
        local actual=find(data.items,item.id)
        local info=actual and facts[actual.contentId]
        if not actual or not actual.usable or not info or not info.useMs then return false end
        local stats=api.stats()
        if stats and (info.hungerRestore and stats.hunger>=100 or info.hpRestore and stats.hp>=100) then
            if info.hpRestore then say("체력 가득 참","Health is full")
            else say("배가 부르다","Already full") end
            return false
        end
        api.stop()
        local op:any={view=data,id=item.id,content=actual.contentId,quantity=actual.quantity,
            began=api.time(),duration=info.useMs/1000,nextPulse=math.huge}
        self.using=op
        local started=send("Action.Begin",{intent="USE",itemId=item.id},function(reply:any)
            local token=reply and reply.ok and reply.result and reply.result.actionToken
            if self.using~=op or not prior(data) then
                if op.cancelled and type(token)=="string" and prior(data) then
                    send("Action.End",{actionToken=token},nil,true,"INVALID_TARGET",true)
                end
                return
            end
            if type(token)~="string" then stop(op,false) return end
            op.token=token
            op.began=api.time()
            op.nextPulse=op.began+.4
        end,false)
        if started and self.using==op then
            if api.page()=="Bag" then api.close() end
        else stop(op,false) end
        return started
    end
    function self.tick(now:number)
        local data=api.view()
        for key,entry in self.pending do
            local exists=false
            for _,pool in (data and data.ground or {}) do
                if pool.id==entry.site then
                    local it=find(pool.items,key)
                    exists=it and it.quantity==entry.count or false
                end
            end
            if not exists or now>=entry.untilTime then self.pending[key]=nil end
        end
        local op=self.using
        if not op then return end
        if not prior(op.view) then stop(op,false) return end
        local item=find(data.items,op.id)
        if not item or item.quantity<op.quantity then
            -- An inventory update, not a local timer, ends the progress animation.
            stop(op,false)
            return
        end
        if now>op.began+op.duration+5 then stop(op,true) return end
        if op.token and now>=op.nextPulse then
            op.nextPulse=now+.4
            send("Action.KeepAlive",{actionToken=op.token},function(reply:any)
                if self.using~=op or reply and reply.ok then return end
                if reply and reply.code=="INVALID_TARGET" then
                    op.nextPulse=math.huge
                    op.finished=api.time()
                else stop(op,true) end
            end,true,"INVALID_TARGET",true)
        end
        if op.finished and now>=op.finished+.7 then stop(op,false) end
    end
    return self
end
return table.freeze(Actions)
