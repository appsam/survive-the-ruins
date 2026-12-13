--!strict
-- Read-only as to gameplay. Invoke only on local owner Play. All transient view clones stay detached.
assert(game.GameId==0 and game.PlaceId==0 and game:GetService("RunService"):IsStudio())
local player=game:GetService("Players").LocalPlayer
assert(player.UserId==11384580889)
local art=player.PlayerScripts.Client.art
local entry=art.Pilot02.Entry
local host=require(entry)
assert(host.enabled,entry:GetAttribute("Status") or "not active")
local templates=game.ReplicatedStorage.PilotTemplates
local report:any={models={},pilot={},fronts={},client="Studio Solo · isolated presentation request",slots={},load={},sourceCount=#templates:GetChildren()}
local function inspect(m: Model)
    local p=assert(m:FindFirstChildWhichIsA("MeshPart",true))
    local mat=p:FindFirstChildOfClass("SurfaceAppearance")
    local boneCount=0
    for _,b in p:GetDescendants() do
        if b:IsA("Bone") then boneCount+=1 end
    end
    return {id=p.MeshId,level=m:GetAttribute("ProductMeshLOD"),surface=mat~=nil,bones=boneCount,
        material=p:GetAttribute("MaterialPath"),collides=p.CanCollide or p.CanTouch or p.CanQuery,
        size=tostring(p.Size),pivot=tostring(p.Position),anchored=p.Anchored}
end
for _,key in {"FAC-01","FAC-14","FAC-06","TOOL-02","TOOL-07","ENEMY-WALKER","BOT-01","FAC-17"} do
    for _,level in {"LOD0","LOD1"} do host.canUpgrade(key,level) end
end
local function observe()
    local remain=0
    for _,key in {"FAC-01","FAC-14","FAC-06","TOOL-02","TOOL-07","ENEMY-WALKER","BOT-01","FAC-17"} do
        local display=report.models[key] or {}
        report.models[key]=display
        if #display>=3 then continue end
        local desired=if #display==1 then "LOD1" else "LOD0"
        local m=host.entity(key,desired,1)
        if m then
            local sample=inspect(m)
            if not host.dual(key) or host.replace(#display>0,true,m:GetAttribute("RenderPath"),true,desired,sample.level) then
                table.insert(display,sample)
            end
            m:Destroy()
        end
        if #display<3 then remain+=1 end
    end
    return remain
end
local t=os.clock()
repeat
    if observe()==0 then break end
    task.wait(.2)
until os.clock()-t>12
report.waitMs=(os.clock()-t)*1000
for _,o in workspace.Content05LocalArt:GetChildren() do
    if string.match(o.Name,"^Registered_") then
        for _,f in o:GetChildren() do report.fronts[f.Name]=inspect(f) end
    elseif o:GetAttribute("RegisteredPilot") then report.pilot[o.Name]=#o:GetDescendants() end
end
local holder=Instance.new("Folder")
local jobs={}
for _,key in {"TOOL-02","TOOL-07","FAC-01","BOT-01"} do
    local tile=Instance.new("ImageLabel",holder)
    tile:SetAttribute("ContentId",key)
    host.slot(tile,key)
    local status:any={tile=tile,fallback=false}
    status.cancel=host.detail(key,function()status.fallback=true;return function()status.fallback=false end end,function(uri) status.detail=uri end)
    jobs[key]=status
end
local pending
local start=os.clock()
repeat
    task.wait(0.1)
    pending=false
    for _,v in jobs do if not v.detail or not v.tile:GetAttribute("RegisteredSlot") then pending=true end end
until not pending or os.clock()-start>7
for id,v in jobs do
    report.slots[id]={rect=tostring(v.tile.ImageRectOffset),size=tostring(v.tile.ImageRectSize),
        atlas=v.tile.Image,detail=v.detail,fallback=v.fallback}
    v.cancel()
end
holder:Destroy()
report.retainsOld=not host.replace(true,true,"NATIVE_PROXY",false,"LOD1",nil)
report.version=game.PlaceVersion
report.status=entry:GetAttribute("Status")
report.viewport=tostring(workspace.CurrentCamera.ViewportSize)
return game.HttpService:JSONEncode(report)
