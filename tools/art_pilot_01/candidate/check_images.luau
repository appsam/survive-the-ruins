--!strict
local Catalog=require("./ApprovedCatalog")
local Host=require("./PresentationHost")
local binding=require("./PilotBindings")
local target={ownerType="Group",ownerId="1",universeId="2"}
-- Synthetic identifiers stay inside this headless process. The transport is an in-memory fake.
local function row(kind:string): Catalog.Row
    return {assetId="3",ownerType="Group",ownerId="1",universeId="2",enabled=true,permissionVerified=true,kind=kind}
end
local rows:{[string]: Catalog.Row}={}
for _,b in binding do
    if b.detail then rows[b.detail]=row("Image") end
    if b.slot then rows[b.slot]=row("Image") end
    for _,k in b.meshes do rows[k]=row("Mesh") end
    for _,key in b.channels do rows[key]=row("Image") end
end
local jobs:{(boolean)->()}={};local timers:{()->()}={};local details:{string}={};local canceled=0
local display={showSlot=function(_:string?)end,showDetail=function(id:string,_:string)table.insert(details,id)end}
local transport={
    after=function(_:number,f:()->()) table.insert(timers,f);return function() end end,
    fetch=function(_:string,f:(boolean)->()): (()->())?
        table.insert(jobs,f);return function() canceled+=1 end
    end,
}
assert(not Host.nativeImages("LOCAL",rows,target,display,transport,2))
local view=assert(Host.nativeImages("REGISTERED_PILOT",rows,target,display,transport,2))
view.selectItem("missing");assert(#jobs==0)
local r=rows["ui.detail.BOT-01"];r.permissionVerified=false;view.selectItem("BOT-01");assert(#jobs==0)
r.permissionVerified=true;r.ownerType="User";view.selectItem("BOT-01");assert(#jobs==0);r.ownerType="Group"
view.selectItem("BOT-01");timers[1]();assert(canceled==1)
view.selectItem("FAC-01");jobs[1](true);assert(#details==0);jobs[2](true);jobs[2](true);assert(#details==1 and details[1]=="FAC-01")
view.selectItem("BOT-01");view.selectItem("FAC-01");jobs[3](true);timers[3]();jobs[4](false)
assert(#details==1);view.selectItem("BOT-01");jobs[5](true);assert(details[2]=="BOT-01")
view.selectItem("BOT-01");view.close();jobs[6](true);assert(#details==2)
assert(Host.appearance("REGISTERED_PILOT",rows,target,"BOT-01"))
local slot,rect=Host.slot("REGISTERED_PILOT",rows,target,"BOT-01");assert(slot and rect and #rect==4)
rows[binding["BOT-01"].channels.NormalMap].permissionVerified=false
assert(not Host.material("REGISTERED_PILOT",rows,target,"BOT-01"))
assert(not Catalog.resolve(rows,{ownerType="Group",ownerId="1",universeId="4"},"ui.detail.BOT-01","Image"))
r.enabled=false;assert(not Catalog.resolve(rows,target,"ui.detail.BOT-01","Image"))
print("PASS unregistered, denied, owner-type, universe, timeout, stale callback, superseded timer, network failure, close, retry, duplicate completion, LOCAL separation, incomplete PBR")
