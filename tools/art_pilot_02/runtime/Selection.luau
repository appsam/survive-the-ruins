--!strict
-- One request per visible slot. Cancellation invalidates the generation even if transport keeps running.
local Gate = require("./DependencyGate")
local function new(transport: any, timeout: number)
    local gate=Gate.new(transport.fetch,transport.after,timeout)
    local generation=0
    local function clear()
        generation+=1
        gate.cancel()
    end
    local function start(resources: any, deliver: (boolean)->())
        clear()
        if not resources then deliver(false); return end
        local ticket=generation
        gate.load(resources,function(ok)
            if ticket==generation then deliver(ok) end
        end)
    end
    return {start=start,clear=clear}
end
-- The presence of a candidate never justifies throwing away the current visible model.
local function replace(hasPrevious:boolean, previousIsRegistered:boolean, candidatePath:string?, nativeReady:boolean,
        wanted:string?, actual:string?):boolean
    if not candidatePath then return false end
    if not hasPrevious then return true end
    if candidatePath=="NATIVE_PROXY" or (wanted~=nil and wanted~=actual) then return false end
    return not previousIsRegistered or nativeReady
end
return table.freeze({new=new,replace=replace})
