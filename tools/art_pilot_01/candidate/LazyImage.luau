--!strict
type Cancel = () -> ()
export type Ports = {
    resolve: (string) -> string?, showSlot: (string?) -> (), showDetail: (string,string) -> (),
    fetch: (string,(boolean) -> ()) -> Cancel?, after: (number,() -> ()) -> Cancel,
}
-- A timer bounds the logical request. Native caches may continue a previously issued fetch.
local function new(ports: Ports, timeoutSeconds: number)
    assert(timeoutSeconds > 0 and timeoutSeconds < math.huge)
    local revision = 0
    local timer: Cancel? = nil
    local request: Cancel? = nil
    local function invalidate()
        revision += 1
        local cancelTimer, cancelRequest = timer, request
        timer, request = nil, nil
        if cancelTimer then cancelTimer() end
        if cancelRequest then cancelRequest() end
    end
    local function selectItem(id: string?)
        invalidate()
        ports.showSlot(id)
        if not id then return end
        local key: string = id
        local uri = ports.resolve(key)
        if not uri then return end
        local token = revision
        timer = ports.after(timeoutSeconds, function()
            if token ~= revision then return end
            timer = nil
            invalidate()
        end)
        local function finish(ok: boolean)
            if revision ~= token then return end
            revision += 1
            request = nil
            if timer then timer(); timer = nil end
            if ok then ports.showDetail(key, uri) end
        end
        local ok, cancel = pcall(ports.fetch, uri, finish)
        if not ok then finish(false)
        elseif token == revision then request = cancel
        elseif cancel then cancel() end
    end
    return {selectItem=selectItem, close=function() selectItem(nil) end}
end
return {new=new}
