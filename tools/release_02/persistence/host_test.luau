-- Appended to shutdown_spec.luau by check.py. Close/PlayerRemoving/BindToClose come from the candidate XML.
do
    local ShutdownDrain=Drain
    type Binding={
        player:number, controller:Session.Controller, closing:boolean, drain:Drain.Drain?,
        characterRemoving:{Disconnect:(any)->()}?, deathConnection:{Disconnect:(any)->()}?,
        spawnWorker:thread?, live:boolean?,
    }
    local binding:Binding?=nil
    local shuttingDown=false
    local closeClock=clock
    local delivered,cleanups,starts,warnings=0,0,0,0
    local parts:{number}={}
    local projected:boolean?=true
    local actors={ClearAllChildren=function(_self) cleanups+=1 end}
    local HttpService={JSONEncode=function(_self,r:Drain.Report)
        return r.status.." "..r.cause
    end}
    local attributes:{[string]:string}={}
    local script={SetAttribute=function(_self,key:string,value:string)
        attributes[key]=value;delivered+=1
    end}
    local function warn(_label:string, _audit:string) warnings+=1 end
    local task={
        cancel=function(_:thread) error("unexpected worker cancellation") end,
        spawn=function(work:()->()) starts+=1; work() end,
        wait=function(seconds:number) advance(math.round(seconds*1000)) end,
    }
    local onRemove:((number)->())?=nil
    local onShutdown:(()->())?=nil
    local Players={PlayerRemoving={Connect=function(_self,cb:(number)->()) onRemove=cb end}}
    local game={BindToClose=function(_self,cb:()->()) onShutdown=cb end}
    -- HOST_CALLBACKS_FROM_XML
    local remove=assert(onRemove)
    local shutdown=assert(onShutdown)
    local function newBinding(user:number):Binding
        local s,w=live(user)
        give(w,"MAT-01",1)
        return {player=user,controller=s,closing=false,live=true}
    end
    local entry=newBinding(201)
    binding=entry
    remove(999)
    assert(not entry.closing and starts==0)
    control.failWrites=3
    remove(201)
    assert(attributes.LastClose=="LEASE_RELEASED CONFIRMED" and warnings==0)
    assert(starts==1 and delivered==1 and cleanups==1 and not binding and not projected)
    close(entry)
    assert(starts==1 and delivered==1 and cleanups==1)
    binding=newBinding(202)
    control.failWrites=100
    local mark=now
    shutdown()
    assert(shuttingDown and now-mark==8000 and warnings==1 and not binding)
    assert(attributes.LastUnconfirmedSave=="SAVE_UNCONFIRMED TIMEOUT_RETRY_PENDING")
    assert(starts==2 and delivered==3 and cleanups==2)
    print("MAIN real close + PlayerRemoving + BindToClose bodies with synthetic scheduler and events, duplicate cleanup 0, failure persisted as LastUnconfirmedSave")
end
