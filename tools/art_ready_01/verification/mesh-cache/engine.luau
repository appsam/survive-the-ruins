-- Headless ports for Roblox objects. Counters describe mocked ownership, not device memory.
local clock = 100
local queued = {}
local function flush()
    while #queued > 0 do
        local batch = queued
        queued = {}
        for _, f in batch do f() end
    end
end
local task = {wait=function() clock+=.02; flush() end, defer=function(f) table.insert(queued,f) end}
local os = {clock=function() return clock end}
local function signal()
    local listeners = {}
    local s = {}
    function s:Connect(f) table.insert(listeners,f) end
    function s:Once(f) self:Connect(f) end
    function s:Fire() for _, f in listeners do table.insert(queued, f) end end
    return s
end
local function object(class,name)
    local o = {ClassName=class,Name=name or class,attrs={},children={},Destroying=signal()}
    function o:IsA(kind) return self.ClassName==kind end
    function o:GetChildren() return self.children end
    function o:FindFirstChild(n,deep)
        for _,c in self.children do
            if c.Name==n then return c end
            if deep then local match=c:FindFirstChild(n,true);if match then return match end end
        end
        return nil
    end
    function o:WaitForChild(n) return assert(self:FindFirstChild(n),n) end
    function o:FindFirstChildOfClass(n)
        for _,c in self.children do if c.ClassName==n then return c end end
        return nil
    end
    function o:GetAttribute(k) return self.attrs[k] end
    function o:SetAttribute(k,v) self.attrs[k]=v end
    function o:ScaleTo(v) self.scale=v end
    function o:Clone()
        local copy=object(self.ClassName,self.Name);copy.attrs=table.clone(self.attrs)
        for _,c in self.children do c:Clone().Parent=copy end
        return copy
    end
    function o:Destroy()
        assert(not self.dead, self.Name.." double destroy")
        self.dead=true;self.Destroying:Fire()
        for _,c in self.children do if not c.dead then c:Destroy() end end
    end
    function o:Fire() end
    return setmetatable(o,{__newindex=function(t,k,v)
        rawset(t,k,v)
        if k=="Parent" and v then table.insert(v.children,t) end
    end})
end
local Instance = {new=object}
local function child(parent,class,name,value)
    local n=object(class,name);n.Value=value;n.Parent=parent;return n
end
local art=object("Folder","art")
local catalog=child(art,"Folder","Catalog")
local packets=child(art,"Folder","MeshPackets")
local products=child(art,"Folder","ProductMeshes")
local host=child(art,"LocalScript","MeshLibrary")
local heroModule=child(host,"ModuleScript","HeroSurface04")
heroModule.Maps=child(heroModule,"Folder","Maps")
heroModule.Models=child(heroModule,"Folder","Models")
local parsed={}
-- run.py inserts only test-selected fields/packets extracted from the pinned Place here.
--@PACKETS
local vec={}
local function xyz(x,y,z) return setmetatable({X=x,Y=y,Z=z},vec) end
vec.__index=function(v,k)
    if k=="Magnitude" then return math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z) end
    if k=="Unit" then return v/v.Magnitude end
    return vec[k]
end
vec.__add=function(a,b) return xyz(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
vec.__sub=function(a,b) return xyz(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vec.__mul=function(a,b) return xyz(a.X*b,a.Y*b,a.Z*b) end
vec.__div=function(a,b) return a*(1/b) end
function vec:Min(b) return xyz(math.min(self.X,b.X),math.min(self.Y,b.Y),math.min(self.Z,b.Z)) end
function vec:Max(b) return xyz(math.max(self.X,b.X),math.max(self.Y,b.Y),math.max(self.Z,b.Z)) end
function vec:Cross(b) return xyz(self.Y*b.Z-self.Z*b.Y,self.Z*b.X-self.X*b.Z,self.X*b.Y-self.Y*b.X) end
local Vector3={new=xyz,one=xyz(1,1,1)}
local Vector2={new=function(x,y) return {X=x,Y=y} end,zero={X=0,Y=0}}
local CFrame={identity={},new=function(v) return {position=v,ToObjectSpace=function(_,other)return other end} end}
local Color3={new=function(...)return {...}end,fromRGB=function(...)return {...}end}
local Enum={CreateContentResult={Success="Success"}}
local Content={fromObject=function(o) assert(not o.dead);return {value=o} end}
local mode={}
local tally={meshAttempts=0,meshes=0,meshDrops=0,imageAttempts=0,images=0,imageDrops=0,
    bakes=0,staticBakes=0,skinBakes=0,parts=0,partDrops=0,styled=0}
local lastPart=nil
local function owned(kind,onDrop)
    local o=object(kind)
    local destroy=o.Destroy
    function o:Destroy() destroy(self);onDrop() end
    return o
end
local assets={}
function assets:CreateEditableImage(opts)
    tally.imageAttempts+=1
    if mode.failImageAt==tally.imageAttempts then return nil end
    local im=owned("EditableImage",function()tally.imageDrops+=1 end)
    im.Size=opts.Size;tally.images+=1
    function im:WritePixelsBuffer(_,size,b) assert(buffer.len(b)==size.X*size.Y*4) end
    return im
end
function assets:CreateSurfaceAppearanceAsync(maps)
    assert(maps.ColorMap and maps.MetalnessMap and maps.NormalMap and maps.RoughnessMap and maps.EmissiveMask)
    tally.styled+=1;return object("SurfaceAppearance")
end
function assets:CreateEditableMesh()
    tally.meshAttempts+=1
    if mode.mesh=="nil" then return nil end
    if mode.mesh=="once" then mode.mesh=nil;return nil end
    if mode.mesh=="denied" then error("Permission denied",0) end
    local m=owned("EditableMesh",function()tally.meshDrops+=1 end);tally.meshes+=1
    for _,pair in {{"AddVertex","verts"},{"AddNormal","normals"},{"AddUV","uvs"},{"AddColor","colors"},{"AddTriangle","faces"},{"AddBone","bones"}} do
        local k=pair[2]
        m[k]=0;m[pair[1]]=function(self,...) self[k]+=1;return self[k] end
    end
    function m:SetFaceColors(face,c) assert(face<=self.faces and c[1]) end
    function m:SetFaceNormals(face,n) assert(face<=self.faces and n[1]) end
    function m:SetFaceUVs(face,u) assert(face<=self.faces and u[1]) end
    function m:SetVertexBones(v,b) assert(v<=self.verts and b[1] and b[1]<=self.bones) end
    function m:SetVertexBoneWeights(v,w) assert(v<=self.verts and w[1]==1) end
    return m
end
function assets:CreateDataModelContentAsync(content)
    local m=content.value;assert(not m.dead and m.verts>0 and m.faces>0)
    tally.bakes+=1
    if m.bones>0 then tally.skinBakes+=1 else tally.staticBakes+=1 end
    if mode.bake then return "BAKE_DENIED",nil end
    return "Success",{baked=true,faces=m.faces,bones=m.bones}
end
function assets:CreateMeshPartAsync(content)
    assert(content.baked and content.faces>0)
    if mode.failPart then error("PART_ALLOCATION_DENIED",0) end
    local p=owned("MeshPart",function()tally.partDrops+=1 end)
    tally.parts+=1;lastPart=p;return p
end
local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local symbols={}
for i=1,#alphabet do symbols[string.byte(alphabet,i)]=i-1 end
local function decode64(_,data)
    local s=buffer.tostring(data)
    local padding=if s:sub(-2)=="==" then 2 elseif s:sub(-1)=="=" then 1 else 0
    local length=#s/4*3-padding
    local b=buffer.create(length);local w=0
    for i=1,#s,4 do
        local a,c,d,e=s:byte(i,i+3)
        local word=symbols[a]*262144+symbols[c]*4096+(symbols[d] or 0)*64+(symbols[e] or 0)
        buffer.writeu8(b,w,math.floor(word/65536));w+=1
        if w<length then buffer.writeu8(b,w,math.floor(word/256)%256);w+=1 end
        if w<length then buffer.writeu8(b,w,word%256);w+=1 end
    end
    return b
end
local gui=object("PlayerGui")
local player=object("Player");gui.Parent=player
local services={Players={LocalPlayer=player},UserInputService={TouchEnabled=false},RunService={IsStudio=function()return true end},
    AssetService=assets,EncodingService={Base64Decode=decode64},HttpService={JSONDecode=function(_,text)return assert(parsed[text]) end}}
local game={PlaceId=0,GetService=function(_,n) return assert(services[n],n) end}
local function loadHero(script)
--@HERO
end
local function startLibrary(script)
    local function require(module) assert(module==heroModule);return loadHero(module) end
--@LIBRARY
end
startLibrary(host)
local acquire=art:WaitForChild("AcquireVisual")
