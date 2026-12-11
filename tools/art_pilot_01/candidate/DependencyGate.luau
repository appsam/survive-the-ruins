--!strict
type Cancel=()->()
type Fetch=(string,(boolean)->())->Cancel?
-- Keep the previous visual until every approved mesh and texture has completed.
local function new(fetch: Fetch, after: (number,()->())->Cancel, seconds: number)
    assert(seconds>0 and seconds<math.huge)
    local generation=0
    local cleanup:{Cancel}={}
    local function cancel()
        generation+=1
        local old=cleanup;cleanup={}
        for _,stop in old do stop() end
    end
    local function load(resources:{meshes:{[string]:string},channels:{[string]:string}}, done:(boolean)->())
        cancel()
        local token=generation
        local pending:{[string]:boolean}={}
        local count=0
        for _,group in {resources.meshes,resources.channels} do
            for _,uri in group do if not pending[uri] then pending[uri]=true;count+=1 end end
        end
        if count==0 then done(false);return end
        local function finish(ok:boolean)
            if generation~=token then return end
            cancel();done(ok)
        end
        -- Do not cancel the timer from its own execution thread.
        local liveTimer=true
        local stopTimer=after(seconds,function()liveTimer=false;finish(false)end)
        table.insert(cleanup,function()if liveTimer then liveTimer=false;stopTimer() end end)
        local uris={}
        for uri in pending do table.insert(uris,uri) end
        for _,uri in uris do
            if generation~=token then break end
            local ok,stop=pcall(fetch,uri,function(succeeded:boolean)
                if generation~=token or not pending[uri] then return end
                if not succeeded then finish(false);return end
                pending[uri]=nil;count-=1
                if count==0 then finish(true) end
            end)
            if not ok then finish(false)
            elseif stop then
                if generation==token then table.insert(cleanup,stop) else stop() end
            end
        end
    end
    return {load=load,cancel=cancel}
end
return {new=new}
