-- Test harness only. The production files are evaluated unchanged in a local double of the instance API.
local modules={}
local function require(path) return assert(modules[string.gsub(path,"^%./","")],path) end
local Content={none="none",fromUri=function(uri)return uri end}
local Vector3={one=vector.create(1,1,1),new=vector.create}
local Vector2={new=function(x,y)return vector.create(x,y,0) end}
-- Positions only. This fixture does not certify orientations, GPU rendering or real skinning.
local CFrame={new=function(v)return v or 1 end,Angles=function()return 1 end}
local Enum={HumanoidRigType={R15="R15"}}
local game={}
local IF={}
IF.__index=IF
local function node(kind,name,parent)
    local self=setmetatable({ClassName=kind,Name=name,Parent=parent,Archivable=true,kids={},attrs={},
        Transparency=0,LocalTransparencyModifier=0,TextureContent=Content.none,CFrame=if kind=="Bone" then {Position=Vector3.one} else Vector3.one,Size=Vector3.one,
        CanTouch=true,CanQuery=true,CanCollide=true,Destroying={Once=function()end}},IF)
    if parent then table.insert(parent.kids,self) end
    return self
end
function IF:IsA(k)return k==self.ClassName or k=="BasePart" and (self.ClassName=="MeshPart" or self.ClassName=="Part") end
function IF:GetChildren()return self.kids end
function IF:GetDescendants()
    local v={}
    for _,c in self.kids do table.insert(v,c);for _,e in c:GetDescendants() do table.insert(v,e) end end
    return v
end
function IF:FindFirstChild(n,rec)
    for _,c in (if rec then self:GetDescendants() else self.kids) do if c.Name==n then return c end end
end
function IF:FindFirstChildOfClass(cl)
    for _,c in self.kids do if c:IsA(cl) then return c end end
end
function IF:IsDescendantOf(p)
    local u=self.Parent;while u do if u==p then return true end;u=u.Parent end;return false
end
function IF:Clone()
    local v=table.clone(self);v.Parent=nil;v.kids={};v.attrs=table.clone(self.attrs)
    for _,c in self.kids do local x=c:Clone(); x.Parent=v;table.insert(v.kids,x) end;return v
end
function IF:ScaleTo(s) self.scale=s end
function IF:PivotTo(cf) self.CFrame=cf end
function IF:Destroy()self.Parent=nil;self.gone=true end
function IF:GetAttribute(k)return self.attrs[k] end
function IF:SetAttribute(k,v)self.attrs[k]=v end
-- MODULES
local Scope=modules.Scope
local Runtime=modules.Runtime
local Host=modules.PresentationHost
local Native=modules.NativeVisual
local Appearance=modules.Appearance
local folder=node("Folder","Templates")
local fakeBook={profile="REGISTERED_PILOT",enabled=true,privateVerified=true,rightsVerified=true,scopeApproved=true,costRobux=0,
   target={ownerType="User",ownerId="1",universeId="2",placeId="3"},rows={}}
local seq=0
for k,kind in Scope.expected do
    seq+=1
    fakeBook.rows[k]={ownerType="User",ownerId="1",universeId="2",assetId=tostring(seq),kind=kind,enabled=true,
        fileSHA256=modules.SourceHashes[k],permissionVerified=true,moderation="Approved",privacy="Restricted"}
end
local scope=assert(Scope.open(fakeBook,{creatorType="User",creatorId=1,gameId=2,placeId=3},modules.SourceHashes))
local function template(id)
    local expect=Native.fromUris(Host.appearance(scope.profile,scope.rows,scope.target,id))
    local m=node("Model",id,folder)
    for name,uri in expect.meshes do
        local part=node("MeshPart",name,m);part.MeshContent=uri
        local s=node("SurfaceAppearance","PBR",part);s.EmissiveMaskContent=Content.none
        for key,value in expect.channels do s[key.."Content"]=value end
        if id=="BOT-01" then
            local body=node("Bone","Body",part)
            for _,k in {"Left","Right","ArmR","ArmL","Head"} do node("Bone",k,body) end
        end
    end
    return m,expect
end
local passed=0
local function test(title,p) assert(p,title);passed+=1;print("PASS",title) end
local bot,approved=template("BOT-01")
local fac,fp=template("FAC-17")
local r15,wear=template("DEFAULT_R15")
local wall,wp=template("S01-BL04.FrontWall")
local function reject(name,source,want,change)
    local tmp=source:Clone();change(tmp)
    test(name,Appearance.prepare(tmp,want,source.Name)==nil)
end
reject("missing arm",bot,approved,function(m)m:FindFirstChild("ArmR",true).Name="bad" end)
reject("extra bone",bot,approved,function(m)node("Bone","ArmR",m.kids[1])end)
reject("wrong rig parent",bot,approved,function(m)m:FindFirstChild("Left",true).Parent=m end)
reject("body mesh URI mismatch",r15,wear,function(m)m.kids[1].MeshContent="wrong" end)
reject("missing limb",r15,wear,function(m)table.remove(m.kids)end)
reject("missing normal",fac,fp,function(m)m.kids[1].kids[1].NormalMapContent="none" end)
reject("unexpected fifth channel",wall,wp,function(m)m.kids[1].kids[1].EmissiveMaskContent="extra" end)
reject("unapproved texture",fac,fp,function(m)m.kids[1].TextureContent="other" end)
reject("second surface",fac,fp,function(m)node("SurfaceAppearance","bad",m.kids[1]) end)
reject("script inside visual",fac,fp,function(m)node("ModuleScript","unexpected",m) end)
local function inert(model)
    local n=0
    for _,p in model:GetDescendants() do
        if p:IsA("BasePart") then
            n+=1
            if not p.Anchored or not p.Massless or p.CanQuery or p.CanTouch or p.CanCollide then return false end
        end
    end
    return n>0
end
local queue={};local timeouts={}; local online=false
local fake={fetch=function(_,done)
    if online then done(true) else table.insert(queue,done) end
    return function()end
end,after=function(_,callback)table.insert(timeouts,callback);return function()end end}
local host=Runtime.new(scope,folder,fake,0.01)
test("no native before dependencies",host.entity("BOT-01","LOD0",.65)==nil and #queue==6)
for i=1,5 do queue[i](true) end
test("pending final texture",host.entity("BOT-01","LOD0",.65)==nil)
queue[6](true)
local robot=host.entity("BOT-01","LOD0",.65)
test("six original bones, scale, inert clone",robot and robot.scale==.65 and inert(robot) and robot.attrs.BindCount==6)
test("robot motion on copy only",Native.robotArm(robot,42) and robot:FindFirstChild("ArmR",true).Transform==42 and not bot:FindFirstChild("ArmR",true).Transform)
test("unregistered far LOD not invented",not host.entity("BOT-01","LOD1",.65))
local ui=node("Folder","UI")
local tile=node("ImageLabel","Art",ui);tile.attrs.ContentId="BOT-01"
host.slot(tile,"BOT-01");tile.attrs.ContentId="FAC-01";queue[#queue](true)
test("slot refused stale contentId",not tile.Image)
host.slot(tile,"FAC-01");queue[#queue](true)
test("slot crop and atlas",tile.Image and tile.ImageRectOffset.X==384 and tile.ImageRectSize.X==128)
local detachCount=0;local paints={}
local function detail(id)
    return host.detail(id,function()return function()detachCount+=1 end end,function(uri)table.insert(paints,uri)end)
end
local cancel=detail("BOT-01");local delayed=queue[#queue];timeouts[#timeouts]();cancel()
local close=detail("FAC-01");delayed(true);queue[#queue](true);close()
test("detail recovery, one detach per view",#paints==1 and detachCount==2 and paints[1]=="rbxassetid://"..scope.rows["ui.detail.FAC-01"].assetId)
local off=detail("BOT-01");off();queue[#queue](true)
test("detail after destroy ignored",#paints==1)
online=true
local generator=host.entity("FAC-17","LOD0",1)
test("generator 5 maps, inert and source preserved",generator and inert(generator) and fac.kids[1].CanCollide)
local root=node("Folder","Root")
local rig=node("Model","Player",root)
node("Humanoid","Humanoid",rig).RigType="R15"
for name in wear.meshes do node("Part",name,rig) end
local torso=rig:FindFirstChild("UpperTorso");torso.LocalTransparencyModifier=.25
local face=node("Decal","face",rig:FindFirstChild("Head"))
local tool=node("Part","Handle",node("Tool","Tool",rig))
local hat=node("Part","Handle",node("Accessory","Hat",rig))
local hrp=node("Part","HumanoidRootPart",rig)
local skin=assert(Appearance.prepare(r15,wear,"DEFAULT_R15"));skin.Parent=root
local tick,restore=Appearance.character(skin,rig,modules.Layout.fit)
test("15 R15 segments bound",#skin.kids==15 and inert(skin) and tick() and face.LocalTransparencyModifier==1)
local shell=skin:FindFirstChild("UpperTorso")
local initial=shell.CFrame;torso.CFrame=Vector3.one*3;tick()
test("position follows source, collision unchanged",shell.CFrame~=initial and torso.CanCollide and torso.CanQuery and torso.CanTouch)
test("preserve Tool, Accessory and root",tool.LocalTransparencyModifier==0 and hat.LocalTransparencyModifier==0 and hrp.LocalTransparencyModifier==0)
torso.Parent=nil
test("replaced body invalidates binding",not tick() and face.LocalTransparencyModifier==0)
torso.Parent=rig;torso.LocalTransparencyModifier=.25
local district=node("Model","RuinsDistrict",root)
local s=node("Model","S01-BL04",node("Folder","Buildings",district))
local pier=node("Part","FrontPier",s);pier.Transparency=.2
node("Part","FrontPier",s);node("Part","Lintel",s)
host.scene(rig,false,district,root);host.step()
test("apparition and store facade after preparation",torso.LocalTransparencyModifier==1 and pier.Transparency==1 and pier.CanCollide and pier.CanTouch)
host.scene(rig,true,nil,root)
test("wardrobe and world restore",torso.LocalTransparencyModifier==.25 and pier.Transparency==.2 and face.LocalTransparencyModifier==0)
host.close()
test("closed prevents late load",host.entity("BOT-01","LOD0",1)==nil)
print("ADAPTER_TESTS",passed)
