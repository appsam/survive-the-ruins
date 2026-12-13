"""Luau CLI policy and lifetime tests. Synthetic engine objects, no player or Studio."""

import json
import subprocess
import tempfile
import sys
from pathlib import Path
from world02_shared import NEW, sha

here = Path(__file__).resolve().parent
p = json.loads(Path(sys.argv[1]).read_bytes())
module = here / "WorldNative.luau"
assert sha(module.read_bytes()) == NEW
subprocess.run(["luau-compile", module], check=True, stdout=subprocess.DEVNULL)


def lua(v):
    if type(v) is dict:
        return (
            "{"
            + ",".join("[" + json.dumps(k) + "]=" + lua(q) for k, q in v.items())
            + "}"
        )
    if type(v) is list:
        return "{" + ",".join(map(lua, v)) + "}"
    return json.dumps(v)


# Exercise the frozen decisions, not a Python port. Simplify only engine data types.
source = module.read_text().removesuffix("return World\n")
mock = """
local runningTask
local objects={}
local function make(class)
 local o={class=class,attrs={},Name="",children={}}
 function o:SetAttribute(k,v) self.attrs[k]=v end
 function o:GetAttribute(k) return self.attrs[k] end
 function o:GetChildren() return self.children end
 function o:FindFirstChild(k) return self[k] end
 function o:Destroy() self.Parent=nil self.dead=true end
 function o:IsA(k) return k==self.class or (self.class=="Part" and k=="BasePart") end
 table.insert(objects,o)
 return o
end
local function folder() return make("Folder") end
local Instance={new=make}
local script=make("ModuleScript")
local function value(...) return {...} end
local Color3={fromRGB=value}
local Vector3={new=value}
local cf={__mul=function(a,b)return b end}
local function frame(...)return setmetatable({...},cf)end
local CFrame={new=frame,Angles=frame}
local Enum={Material={Ground="Earth",Asphalt="Pitch",Wood="Timber"},PartType={}}
local function event()
 local e={}
 function e:Connect(f) e.f=f return {Disconnect=function()e.f=nil end} end
 return e
end
local map=folder()
map.Name="RuinsDistrict" map.Terrain=folder() map.Buildings=folder() map.ResourceNodes=folder()
local ground=make("Part") ground.Name="Ground" ground.Material="soil" ground.Color="old" ground.Parent=map.Terrain
map.Terrain.children={ground}
local workspace={ChildAdded=event(),ChildRemoved=event(),RuinsDistrict=map,CurrentCamera={CFrame={Position={X=-140,Z=-175}}}}
function workspace:FindFirstChild(k)return self[k]end
local task={spawn=function(f) runningTask=coroutine.create(f) end,wait=coroutine.yield}
local deferred={}
function task.defer(fn)
 local t=coroutine.create(fn)
 deferred[t]=true
 return t
end
function task.cancel(t)
 deferred[t]=nil
 coroutine.close(t)
end
local function drain()
 for thread in deferred do
  local ok,msg=coroutine.resume(thread)
  assert(ok,msg)
  if coroutine.status(thread)=="dead" then deferred[thread]=nil end
 end
end
local function lastMesh()
 for i=#objects,1,-1 do
  local o=objects[i]
  if o.class=="MeshPart" and o.attrs.MaterialMode then return o end
 end
 error("no displayed mesh")
end
local function noHost()
 for _,o in objects do if o.class=="ImageLabel" then assert(o.dead and not o.Parent) end end
 assert(not next(deferred))
end
local function step()
 local ok,msg=coroutine.resume(runningTask)
 assert(ok,msg)
end
local game={}
local service={IsClient=function()return true end,JSONDecode=function()return data end}
function game:GetService()return service end
"""
tests = """
local n,eligible,total=0,0,0
local real=data.assets
local function fill()
 data.assets={}
 for h in data.meshes do data.assets[h]=true end
 for _,m in data.materials do for _,h in m do data.assets[h]=true end end
end
for k,v in data.blocks do
 n+=1
 for _,mode in {"Distant","Optimized"} do
  local a=selection(data,k,mode)
  eligible+=#a
  total+=#v[mode]
  fill()
  local full,groups=selection(data,k,mode)
  local skip=0
  for _,r in v[mode] do
   if pilot[r.key] then skip+=1 end
  end
  assert(#full==#v[mode]-skip)
  assert(groups.terrain)
  data.assets[v[mode][1].geometry]=nil
  local partial,reduced=selection(data,k,mode)
  assert(#partial<#full and not reduced[v[mode][1].owner])
  data.assets=real
 end
end
assert(n==10 and total==2208 and eligible==0 and not ready(data,data.bridge))
local function sweep(mobile)
 local selected={}
 local visits={}
 for z=-990,990,45 do for x=-990,990,30 do
  local nextSet=targets(data.blocks,selected,{X=x,Z=z},mobile)
  assert(#nextSet<=2)
  selected={}
  for i,g in nextSet do
   visits[g.key]=true
   if i>1 or mobile then assert(g.mode=="Distant") end
   selected[g.key]=g
  end
 end end
 assert(count(visits)==10)
end
sweep(false) sweep(true)
local initial=targets(data.blocks,{},{X=0,Z=0},false)
assert(initial[1].key=="S01" and initial[1].mode=="Optimized" and initial[2].key=="S02")
assert(targets(data.blocks,{},{X=-92,Z=-38},false)[1].key=="S01")
local range={S01={bounds={{0,20},{0,0},{0,20}}}}
local previous={S01={mode="Optimized"}}
assert(targets(range,previous,{X=115,Z=0},false)[1].mode=="Optimized")
assert(targets(range,{}, {X=115,Z=0},false)[1].mode=="Distant")
assert(#targets(range,previous,{X=222,Z=0},false)==1 and #targets(range,{}, {X=222,Z=0},false)==0)
local input=make("StringValue")
input.Value="mock" input.Parent=folder()
local stop=World.start(input)
step() step()
assert(ground.Material=="Earth" and input.attrs.Blocks>=1 and input.attrs.Blocks<=2)
assert(input.attrs.Masked==1 and input.attrs.Shown==64 and input.attrs.NativeTemplates==0)
for _,o in objects do if o.Name=="WorldDetail" then assert(o.Anchored and not o.CanQuery and not o.CanCollide and not o.CanTouch) end end
workspace.CurrentCamera.CFrame.Position={X=990,Z=990}
step() step()
assert(input.attrs.Blocks==0)
workspace.RuinsDistrict=nil
workspace.ChildRemoved.f(map)
assert(ground.Color=="old" and ground.Material=="soil")
workspace.RuinsDistrict=map
step()
ground.Color="other owner"
stop() stop()
assert(ground.Color=="other owner" and ground.Material=="soil")
assert(input.attrs.Blocks==0 and input.attrs.Masked==0 and input.attrs.Shown==0)
-- Use the real receipt-backed wall URI as a mock network failure for one synthetic request.
-- No asset service runs here. A failed acquisition must not mask an old tile.
local saved=data.bridge
data.bridge=data.blocks.S01.Optimized[47]
assert(ready(data,data.bridge))
function service:CreateMeshPartAsync() error("unavailable") end
local stop2=World.start(input)
step() step()
assert(input.attrs.Error_Bridge and input.attrs.Masked==1 and input.attrs.NativeTemplates==0)
stop2()
assert(input.attrs.Masked==0)
local request=nil
function service:CreateMeshPartAsync()
 request=make("MeshPart")
 task.wait()
 return request
end
local stop3=World.start(input)
step() step()
assert(request and not request.dead)
stop3()
step()
assert(request.dead and input.attrs.NativeTemplates==0 and input.attrs.Masked==0)
local orig=data.bridge
data.bridge=table.clone(orig)
data.bridge.layer="static"
function service:CreateMeshPartAsync(url)
 local obj=make("MeshPart") obj.MeshId=url[1]
 function obj:Clone()return make("MeshPart")end
 return obj
end
local folderPBR=folder()
folderPBR.Parent=script
script.NativePBR=folderPBR
local key=orig.mat
local template=make("SurfaceAppearance")
template.Name=key
template.Parent=folderPBR
folderPBR[key]=template
for role,h in data.materials[key] do template[role.."Content"]={Uri="rbxassetid://"..data.assets[h]} end
local cloned=nil
local broken=false
function template:Clone()
 if broken=="throw" then error("clone") end
 local c=make("SurfaceAppearance")
 cloned=c
 c.Name=self.Name
 for role in data.materials[key] do c[role.."Content"]=self[role.."Content"] end
 if broken=="clone" then c.NormalMapContent=nil end
 return c
end
data.bridge.tint={77,94,101}
local stop4=World.start(input)
step() step()
assert(input.attrs.Shown==1 and input.attrs.NativeTemplates==1 and input.attrs.Images==0 and input.attrs.NativePBR==1 and input.attrs.Surfaces==1)
assert(input.attrs.PBR==1 and input.attrs.SolidColor==0 and input.attrs.ColorMapOnly==0 and lastMesh().attrs.MaterialMode=="PBR")
assert(cloned.Parent==lastMesh() and cloned.Color[1]==77 and not template.Color and not template.dead)
assert(lastMesh().attrs.NativeMaterialKey==key)
stop4()
assert(not template.dead and template.Parent==folderPBR and input.attrs.PBR==0)
assert(input.attrs.NativeTemplates==0 and input.attrs.Images==0 and input.attrs.Shown==0)
print("PASS Luau CLI mock: cancelled in-flight template destroyed, four-channel URI clone with no Editable APIs, tint on clone only")
local function ctrl(label)
 local p=make("Part")
 p.Name=label
 p.LocalTransparencyModifier=0
 p.ev=event()
 function p:GetPropertyChangedSignal(n) assert(n=="LocalTransparencyModifier") return self.ev end
 return p
end
local a,b,c=ctrl("FrontPier"),ctrl("FrontPier"),ctrl("Lintel")
local house=folder()
house.children={a,b,c}
local wall=make("MeshPart")
local tile={links={}}
bindVisibility(tile,wall,house,"FrontWall")
assert(wall.LocalTransparencyModifier==0 and #tile.links==3)
b.LocalTransparencyModifier=1 b.ev.f()
assert(wall.LocalTransparencyModifier==1)
a.LocalTransparencyModifier=1 a.ev.f()
b.LocalTransparencyModifier=0 b.ev.f()
assert(wall.LocalTransparencyModifier==1)
a.LocalTransparencyModifier=0 a.ev.f()
assert(wall.LocalTransparencyModifier==0)
for _,e in tile.links do e:Disconnect() end
assert(not a.ev.f and not b.ev.f and not c.ev.f)
local left,right=ctrl("SideWall"),ctrl("SideWall")
local function at(x)
 return setmetatable({x=x},{__sub=function(p,q)return {Magnitude=math.abs(p.x-q.x)} end})
end
left.Position=at(-18) right.Position=at(18) wall.Position=at(17)
house.children={left,right}
bindVisibility(tile,wall,house,"EastWall")
assert(not left.ev.f and right.ev.f)
local roof=ctrl("RoofSeam")
house.children={roof}
bindVisibility(tile,wall,house,"roof")
roof.LocalTransparencyModifier=1 roof.ev.f()
assert(wall.LocalTransparencyModifier==1)
local crossing={{key="S02",mode="Optimized"},{key="S01",mode="Distant"}}
assert(nextTile(crossing,{S01={mode="Optimized"}},{},0).key=="S01")
assert(nextTile(crossing,{S01={mode="Optimized"}},{S01=1},0)==nil)
assert(nextTile(crossing,{},{S02=1},0).key=="S01")
script.NativePBR=nil
Enum.AssetFetchStatus={Success=1}
local mode="Success"
local probeCount=0
function service:PreloadAsync(list,fn)
 local o=list[1]
 assert(#list==1 and o.class=="ImageLabel" and not o.Parent and o.Image:find("rbxassetid://",1,true)==1)
 probeCount+=1
 if mode=="Throw" then error("offline") end
 if mode=="Suspend" then task.wait() end
 if mode=="Empty" then return end
 fn(o.Image,if mode=="Failure" then 2 else 1)
end
local stop5=World.start(input)
step() step()
assert(input.attrs.Images==0 and input.attrs.Surfaces==0 and input.attrs.Shown==1)
assert(input.attrs.SolidColor==1 and input.attrs.PBR==0)
local beforeColor=lastMesh().Color
drain()
assert(input.attrs.ColorMapOnly==1 and input.attrs.SolidColor==0 and lastMesh().Color==beforeColor and lastMesh().TextureContent)
assert(probeCount==1 and lastMesh().attrs.MaterialMode=="ColorMapOnly")
noHost()
stop5()
data.bridge.tint={77,94,101}
for _,test in {"Throw","Failure","Empty","Suspend"} do
 mode=test
 local finish=World.start(input)
 step() step()
 local p=lastMesh()
 drain()
 assert(input.attrs.Shown==1 and input.attrs.SolidColor==1 and input.attrs.PBR==0 and input.attrs.ColorMapOnly==0)
 assert(not p.TextureContent and p.Color[1]==77 and not input.attrs.Error_Bridge)
 if mode=="Suspend" then assert(input.attrs.ImageHosts==1) end
 finish()
 drain()
 noHost()
 assert(input.attrs.ImageHosts==0 and input.attrs.Images==0 and input.attrs.Surfaces==0 and input.attrs.NativeTemplates==0 and not p.TextureContent)
end
mode="Success"
local assignFail=World.start(input)
step() step()
local locked=lastMesh()
setmetatable(locked,{__newindex=function(t,k,v)
 if k=="TextureContent" then error("denied") end
 rawset(t,k,v)
end})
drain()
assert(input.attrs.SolidColor==1 and input.attrs.ColorMapOnly==0 and locked.Color[1]==77 and not locked.TextureContent and input.attrs.Shown==1)
noHost()
assignFail()
print("PASS texture assignment error leaves original solid tint visible")
mode="Suspend"
local finish=World.start(input)
step() step() drain()
local departed=lastMesh()
assert(input.attrs.ImageHosts==1)
workspace.RuinsDistrict=nil
workspace.ChildRemoved.f(map)
noHost()
assert(input.attrs.ImageHosts==0 and not departed.TextureContent and input.attrs.NativeTemplates==0)
workspace.RuinsDistrict=map
finish()
mode="Success"
script.NativePBR=folderPBR
for _,case in {"clone","throw","original","child","wrong name","wrong type","missing"} do
 broken=case
 local normal=template.NormalMapContent
 if case=="original" then template.NormalMapContent=template.ColorMapContent end
 if case=="child" then template.children={make("Folder")} end
 if case=="wrong name" then template.Name="unrelated" end
 if case=="wrong type" then template.class="Part" end
 if case=="missing" then folderPBR[key]=nil end
 local bad=World.start(input)
 step() step() drain()
 assert(input.attrs.PBR==0 and input.attrs.NativePBR==0 and input.attrs.ColorMapOnly==1 and input.attrs.Images==0 and input.attrs.Surfaces==0,case)
 if case=="clone" then assert(cloned.dead) end
 assert(not template.dead and lastMesh().Color[1]==77)
 bad()
 template.NormalMapContent=normal
 template.children={}
 template.Name=key
 template.class="SurfaceAppearance"
 folderPBR[key]=template
end
broken=false
print("PASS missing/invalid template, wrong channel, corrupt clone, safe ImageLabel fallback, tint retention, in-flight stop and map removal")
local wrong=nil
function service:CreateMeshPartAsync()
 wrong=make("MeshPart")
 return wrong
end
local stop6=World.start(input)
step() step()
assert(wrong.dead and input.attrs.Shown==0 and input.attrs.NativeTemplates==0 and input.attrs.Error_Bridge)
stop6()
local calls=0
local colors=0
local clones=0
local originalBlocks=data.blocks
local rows={}
for i=1,96 do
 local row=table.clone(data.bridge)
 row.key="mock:"..i
 row.owner="streets"
 table.insert(rows,row)
end
data.bridge=saved
data.blocks={S01={bounds={{0,20},{0,0},{0,20}},Optimized=rows,Distant=rows,roads={}}}
function service:CreateMeshPartAsync(url)
 calls+=1
 local p=make("MeshPart")
 p.MeshId=url[1]
 function p:Clone()
  clones+=1
  return make("MeshPart")
 end
 return p
end
function service:CreateEditableImageAsync()
 colors+=1
 error("forbidden")
end
local stop7=World.start(input)
local maxBurst=0
local function untilClones(n)
 for _=1,105 do
  local before=clones
  step()
  maxBurst=math.max(maxBurst,clones-before)
  if clones==n then break end
 end
 assert(clones==n and input.attrs.NativeTemplates==1 and input.attrs.Images==0 and input.attrs.Surfaces==96 and input.attrs.NativePBR==96)
end
for i=1,10 do
 workspace.CurrentCamera.CFrame.Position={X=10,Z=0}
 untilClones((i-1)*192+96)
 workspace.CurrentCamera.CFrame.Position={X=145,Z=0}
 untilClones(i*192)
 assert(calls==i and colors==0 and input.attrs.Blocks==1 and input.attrs.Shown==160)
 workspace.CurrentCamera.CFrame.Position={X=450,Z=0}
 step()
 assert(input.attrs.Blocks==0 and input.attrs.NativeTemplates==0 and input.attrs.Images==0 and input.attrs.Surfaces==0)
end
stop7()
script.NativePBR=nil
mode="Suspend"
workspace.CurrentCamera.CFrame.Position={X=10,Z=0}
local finishTile=World.start(input)
local baseCount=probeCount
for _=1,105 do step() if input.attrs.Blocks==1 then break end end
drain()
assert(input.attrs.SolidColor==96 and input.attrs.ImageHosts==1 and probeCount==baseCount+1)
local stale=lastMesh()
workspace.CurrentCamera.CFrame.Position={X=450,Z=0}
step()
drain()
noHost()
assert(not stale.TextureContent and input.attrs.SolidColor==0 and input.attrs.ImageHosts==0 and input.attrs.NativeTemplates==0)
mode="Failure"
workspace.CurrentCamera.CFrame.Position={X=10,Z=0}
for _=1,105 do step() if input.attrs.Blocks==1 then break end end
drain()
assert(input.attrs.SolidColor==96 and input.attrs.Shown==160 and input.attrs.Blocks==1 and input.attrs.ColorMapOnly==0 and input.attrs.PBR==0)
assert(probeCount==baseCount+2)
noHost()
finishTile()
assert(not template.dead)
print("PASS mock 96-part tile remained mounted on texture failure, one host for shared color, tile departure released pending host")
assert(maxBurst<=4 and calls==12 and colors==0 and clones==2112)
print("PASS 10 simulated near/far/exit cycles plus 2 fallback tiles, clones",clones,"template builds",calls,"image builds",colors,"max clones per resume",maxBurst,"retained after exit",0)
-- Suspend creation exactly where AssetService yields. Resume out of order,
-- including after dropping a pending tile with completed and incomplete keys.
script.NativePBR=folderPBR
local originalGeometry=rows[1].geometry
for i,r in rows do
 local key="synthetic"..tostring(i%19)
 data.meshes[key]=data.meshes[originalGeometry]
 data.assets[key]=data.assets[originalGeometry]
 r.geometry=key
end
local suspended={}
local outstanding={}
local create=service.CreateMeshPartAsync
function service:CreateMeshPartAsync(uri)
 local obj=create(service,uri)
 table.insert(outstanding,obj)
 table.insert(suspended,coroutine.running())
 task.wait()
 return obj
end
local function finish(n)
 for _=1,n do assert(coroutine.resume(table.remove(suspended))) end
end
for _,mobile in {false,true} do
 service.TouchEnabled=mobile
 local cap=if mobile then 4 else 8
 local stopPending=World.start(input)
 step() step()
 assert(#suspended==cap)
 finish(2)
 step()
 assert(#suspended==cap)
 stopPending()
 finish(cap)
 step()
 for _,obj in outstanding do assert(obj.dead) end
 assert(input.attrs.NativeTemplates==0 and input.attrs.Blocks==0)
 table.clear(outstanding)
 local stopBuilt=World.start(input)
 for _=1,120 do
  step()
  assert(#suspended<=cap)
  finish(#suspended)
  if input.attrs.Blocks==1 then break end
 end
 assert(#outstanding==19 and input.attrs.NativeTemplates==19 and input.attrs.NativePBR==96)
 stopBuilt()
 for _,obj in outstanding do assert(obj.dead) end
 table.clear(outstanding)
end
print("PASS spawn prioritizes S01 and S02; 96 placements/19 unique, desktop cap 8, touch cap 4, cancel and late completion release")
data.blocks=originalBlocks
fill()
local skipped=0
local seen={}
for k,v in data.blocks do
 for _,mode in {"Optimized","Distant"} do
  local arr=selection(data,k,mode)
  for _,r in arr do seen[r.key]=true end
  skipped+=#v[mode]-#arr
 end
end
assert(skipped==6 and count(seen)==2202)
for _,k in {"S02/Optimized/058","A01/Optimized/054","B01/Optimized/054"} do assert(seen[k],k) end
for _,k in {"S01/Optimized/047","S01/Optimized/094","S01/Distant/045","S01/Distant/090","S02/Optimized/057","S02/Distant/055"} do assert(not seen[k],k) end
data.assets=real
print("PASS mock: 3 pilot near + 3 far skipped, light and two shared placements restored, roof, side and either pier occlusion, LOD priority, failed image rollback, unexpected mesh release")
data.bridge=saved
print("PASS Luau CLI mock: 2208 LOD rows + bridge, 10 districts, incomplete owner, mobile, hysteresis, restore, other owner, failed preparation")
"""
with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    script = folder / "cli.luau"
    script.write_text(
        "local data="
        + lua(p)
        + "\n"
        + mock
        + "\nlocal Content={fromUri=value}\nEnum.CollisionFidelity={Box=1} Enum.RenderFidelity={Automatic=1}\n"
        + source
        + tests
    )
    subprocess.run(["luau", script], check=True)
