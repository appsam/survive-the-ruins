--!strict
-- Consumers inject the signed registration ledger and target experience when selecting the native profile.
local Catalog = require("./ApprovedCatalog")
local Images = require("./LazyImage")
local Bindings = require("./PilotBindings")
type Surface = {showSlot: (string?)->(), showDetail: (string,string)->()}
local function nativeImages(profile: string, rows: {[string]:Catalog.Row}, target: Catalog.Target,
    display: Surface, transport: {fetch: (string,(boolean)->())->(()->())?, after: (number,()->())->(()->())}, timeoutSeconds: number): {selectItem: (string?) -> (), close: () -> ()}?
    if profile ~= "REGISTERED_PILOT" then return nil end
    return Images.new({
        resolve=function(contentId)
            local binding=Bindings[contentId]
            return if binding and binding.detail then Catalog.resolve(rows,target,binding.detail,"Image") else nil
        end,
        fetch=transport.fetch, after=transport.after, showSlot=display.showSlot, showDetail=display.showDetail,
    },timeoutSeconds)
end
local function material(profile: string, rows: {[string]:Catalog.Row}, target: Catalog.Target, contentId: string): {[string]: string}?
    if profile ~= "REGISTERED_PILOT" then return nil end
    local binding=Bindings[contentId]
    if not binding or next(binding.meshes)==nil then return nil end
    for _,key in binding.meshes do
        if not Catalog.resolve(rows,target,key,"Mesh") then return nil end
    end
    local uris={}
    for channel,key in binding.channels do
        local uri=Catalog.resolve(rows,target,key,"Image")
        if not uri then return nil end
        uris[channel]=uri
    end
    return uris
end
local function slot(profile: string, rows: {[string]:Catalog.Row}, target: Catalog.Target, contentId: string): (string?, {number}?)
    local binding=Bindings[contentId]
    if profile~="REGISTERED_PILOT" or not binding or not binding.slot then return nil,nil end
    local uri=Catalog.resolve(rows,target,binding.slot,"Image")
    return uri, if uri then binding.rect else nil
end
local function appearance(profile: string, rows: {[string]:Catalog.Row}, target: Catalog.Target, contentId: string): {meshes:{[string]:string}, channels:{[string]:string}}?
    local channels=material(profile,rows,target,contentId)
    if not channels then return nil end
    local meshes={}
    for name,key in Bindings[contentId].meshes do
        local uri=Catalog.resolve(rows,target,key,"Mesh")
        if not uri then return nil end
        meshes[name]=uri
    end
    return {meshes=meshes,channels=channels}
end
return {nativeImages=nativeImages,slot=slot,appearance=appearance,material=material}
