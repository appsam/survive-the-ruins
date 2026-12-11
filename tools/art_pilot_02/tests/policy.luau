local Scope=require("./Scope")
local Host=require("./PresentationHost")
local Files=require("./SourceHashes")
local Binding=require("./PilotBindings")
local Selection=require("./Selection")
local function count(t)local n=0;for _ in t do n+=1 end;return n end
local n=0
local function check(name,p)
    assert(p,name);n+=1;print("PASS",name)
end
local id={creatorId=101,gameId=202,placeId=303,creatorType="User"}
local function make()
    local b={enabled=true,profile="REGISTERED_PILOT",scopeApproved=true,rightsVerified=true,privateVerified=true,
        costRobux=0,rows={},target={ownerId="101",universeId="202",placeId="303",ownerType="User"}}
    local i=0
    for key,kind in Scope.expected do
        i+=1
        b.rows[key]={ownerType="User",ownerId="101",universeId="202",assetId=tostring(i),kind=kind,
            fileSHA256=Files[key],enabled=true,moderation="Approved",privacy="Restricted",permissionVerified=true}
    end
    return b
end
local b=make()
check("frozen asset key coverage",count(Files)==31 and count(Scope.expected)==31)
check("shipped registry off",not Scope.open(require("./Registry"),id,Files))
local function deny(name,edit)
    local a=make();local t=table.clone(id);edit(a,t);check(name,not Scope.open(a,t,Files))
end
deny("local place",function(_,t)t.gameId=0;t.placeId=0 end)
for key in id do deny("runtime mismatch "..key,function(_,t)t[key]=if key=="creatorType" then "Group" else 400 end) end
for _,key in {"rightsVerified","privateVerified","scopeApproved","enabled"} do deny("missing "..key,function(a)a[key]=false end) end
deny("cost beyond zero",function(a)a.costRobux=1 end)
deny("unknown addition",function(a)a.rows.other={} end)
deny("duplicate ID",function(a)a.rows["ui.slot.Page1"].assetId=a.rows["ui.detail.BOT-01"].assetId end)
for key,value in {ownerType="Group",universeId="201",ownerId="103",kind="Image",fileSHA256="wrong",
    permissionVerified=false,moderation="Pending",privacy="Open Use",assetId="rbxassetid://4"} do
    deny("invalid "..key,function(a)a.rows["model.BOT-01.LOD0"][key]=value end)
end
for _,value in {"0","00","-1","1.0","1e9","9223372036854775808"} do
    deny("reject ID "..value,function(a)a.rows["model.BOT-01.LOD0"].assetId=value end)
end
local context=assert(Scope.open(b,id,Files))
check("approved snapshot immutable",not pcall(function()context.rows["ui.slot.Page1"].enabled=false end))
local group=make()
group.target.ownerType="Group";for _,r in group.rows do r.ownerType="Group" end
check("group explicit only",Scope.open(group,{gameId=202,placeId=303,creatorId=101,creatorType="Group"},Files)~=nil)
for _,x in {{"FAC-17",1,5},{"BOT-01",1,5},{"DEFAULT_R15",15,5},{"S01-BL04.FrontWall",1,4}} do
    local a=Host.appearance(context.profile,context.rows,context.target,x[1])
    check(x[1].." mesh + channel dependency graph",a and count(a.meshes)==x[2] and count(a.channels)==x[3])
end
local p=make();p.rows["pbr.product.Game_Normal"].enabled=false
local missing=assert(Scope.open(p,id,Files))
check("partial surface not renderable",Host.appearance(missing.profile,missing.rows,missing.target,"BOT-01")==nil)
check("unrelated content unaffected",Host.appearance(missing.profile,missing.rows,missing.target,"S01-BL04.FrontWall")~=nil)
local u,rect=Host.slot(context.profile,context.rows,context.target,"BOT-01")
local v,other=Host.slot(context.profile,context.rows,context.target,"FAC-01")
check("slot atlas shared rectangles distinct",u and u==v and rect[1]==640 and other[1]==384)
check("instance id rejected",not Host.slot(context.profile,context.rows,context.target,"bot-instance-1"))
check("unregistered content rejected",not Host.appearance(context.profile,context.rows,context.target,"BOT-02"))
local requests,timers,seen={},{},{}
local transport={fetch=function(_,finish)table.insert(requests,finish);return function()end end,
 after=function(_,timeout)table.insert(timers,timeout);return function()end end}
local view=Host.nativeImages(context.profile,context.rows,context.target,{
    showSlot=function()end,showDetail=function(k)table.insert(seen,k)end},transport,3)
view.selectItem("BOT-01");timers[1]();view.selectItem("FAC-01");requests[1](true);requests[2](true);requests[2](true)
check("stalled request, timeout and late duplicate",#seen==1 and seen[1]=="FAC-01")
view.selectItem("BOT-01");view.selectItem("FAC-01");requests[3](true);requests[4](false)
check("superseded and network rejection",#seen==1)
view.selectItem("BOT-01");requests[5](true);check("detail recovery",#seen==2 and seen[2]=="BOT-01")
view.selectItem("FAC-01");view.close();requests[6](true)
check("closed image ignored",#seen==2)
local a=Host.appearance(context.profile,context.rows,context.target,"BOT-01")
local job=Selection.new(transport,2)
local state="old";local function install(ok)if ok then state="new" end end
job.start(a,install);local first=#requests;timers[#timers]();job.start(a,install);requests[first](true);requests[first+1](false)
check("model timeout and denied texture keep previous",state=="old")
job.start(a,install);for i=#requests-5,#requests-1 do requests[i](true) end
check("no partial mesh replacement",state=="old")
requests[#requests](true);check("retry publishes complete model",state=="new")
check("LOD downgrade missing, proxy and wrong level kept",not Selection.replace(true,true,"NATIVE_PROXY",false,"LOD1","LOD1")
    and not Selection.replace(true,true,"GLB_MESHPART",false,"LOD1","LOD1") and not Selection.replace(true,false,"GLB_MESHPART",true,"LOD0","LOD1"))
check("fallback first draw and recovered model",Selection.replace(false,false,"NATIVE_PROXY",false,"LOD0","LOD0")
    and Selection.replace(true,false,"GLB_MESHPART",true,"LOD0","LOD0"))
print("POLICY_TESTS",n)
