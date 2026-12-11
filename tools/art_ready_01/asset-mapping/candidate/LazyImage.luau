--!strict
-- Candidate only. Key lookup is performed against a reviewed, per-experience allowlist.
export type Ports = {
    resolve: (contentId: string) -> string?,
    fetch: (uri: string, done: (boolean) -> ()) -> (),
    showSlot: (contentId: string?) -> (),
    showDetail: (contentId: string, uri: string) -> (),
}

local function new(ports: Ports)
    local revision = 0
    local desired: string? = nil
    local desiredUri: string? = nil
    local inflight = false
    local pending = false
    local pump: () -> ()
    pump = function()
        if inflight or not pending then return end
        pending = false
        local key, uri, token = desired, desiredUri, revision
        if key == nil or uri == nil then return end
        inflight = true
        local completed = false
        local function finish(ok: boolean)
            if completed then return end
            completed = true
            inflight = false
            if ok and token == revision then ports.showDetail(key, uri) end
            pump()
        end
        local ok = pcall(ports.fetch, uri, finish)
        if not ok then finish(false) end
    end
    local function selectItem(contentId: string?)
        revision += 1
        desired = contentId
        desiredUri = if contentId then ports.resolve(contentId) else nil
        ports.showSlot(contentId)
        pending = desiredUri ~= nil
        pump()
    end
    return {selectItem=selectItem, close=function() selectItem(nil) end}
end

return {new=new}
