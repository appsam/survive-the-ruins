"""Exercise the actual final render transaction on native instances with no EditableMesh allocations."""
import argparse,json,sys
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('--source',required=True,type=Path);p.add_argument('--out',required=True,type=Path);p.add_argument('--id',required=True);p.add_argument('--bridge',type=Path,default=Path(__file__).resolve().parent);a=p.parse_args()
sys.path.insert(0,str(a.bridge));from studiomcp import Studio
s=Studio()
try:
    assert any(x['id']==a.id and x['file']=='Hero03-After.rbxlx' and x['mode']=='Play' and not x['persistedToCloud']for x in json.loads(s.call('list_roblox_studios')[0]['text'])['studios'])
    source=a.source.read_text()
    show=source[source.index('local function show(model)'):source.index('local ok,err=pcall(function()\n map=workspace:WaitForChild')]
    show=show.replace('model.Parent=workspace;active=model','if failShow then error("PILOT_REVEAL_FAULT") end;model.Parent=scope;active=model')
    restore=source[source.index('local function restore()'):source.index('local function surfaces()')]
    code='''local scope=Instance.new("Folder");local map=Instance.new("Folder");map.Parent=scope
local active=nil;local originals={};local connections={};local current="Original";local setMode
local failShow=false;local pack=Instance.new("Folder");pack.Parent=scope
local function child(c,n,p)local x=Instance.new(c);x.Name=n;x.Parent=p;return x end
child("Folder","Optimized",pack);child("Folder","Distant",pack)
local house=child("Folder","S01-BL04",child("Folder","Buildings",map));child("Folder","ResourceNodes",map);local wall=child("Part","RearWall",house);wall.Transparency=.25;wall.LocalTransparencyModifier=.3
local function build(mode)
 local m=Instance.new("Model");local keep={}
 if active then for _,p in active:GetChildren()do if p:GetAttribute("PilotRow")then table.insert(keep,p)end end end
 local target=if mode=="Optimized" then 95 else 90
 for i=#keep+1,target do local p=child("MeshPart","S01-BL04",m);p:SetAttribute("Layer","RearWall");if i<=45 then p:SetAttribute("PilotRow",i)end end
 m:SetAttribute("Triangles",target);return m,keep
end
'''+restore+show+'''
return function()
 setMode("Optimized");local old=active;local members=old:GetChildren();assert(#members==95 and wall.Transparency==1);failShow=true
 local ok=pcall(setMode,"Distant");assert(not ok and current=="Optimized" and active==old and #old:GetChildren()==95)
 for _,p in members do assert(p.Parent==old and math.abs(p.LocalTransparencyModifier-.3)<.001) end
 wall.LocalTransparencyModifier=.6;task.wait();for _,p in members do assert(math.abs(p.LocalTransparencyModifier-.6)<.001) end
 failShow=false;setMode("Distant");assert(current=="Distant" and #active:GetChildren()==90)
 local retained=0;for _,p in members do if p.Parent==active then retained+=1 end end;assert(retained==45)
 setMode("Original");assert(math.abs(wall.Transparency-.25)<.001 and active==nil);scope:Destroy()
 return {rollbackInstances=95,oldWallSignalsRestored=true,reused=retained,originalProxyOpacityRestored=true,scope="isolated native MeshParts, synthetic geometry construction, exact final show/restore/switch code"}
end'''
    host='local m=Instance.new("ModuleScript");m.Source='+json.dumps(code)+';local ok,r=pcall(function()return require(m)() end);m:Destroy();assert(ok,tostring(r));return game.HttpService:JSONEncode(r)'
    result=json.loads(s.call('execute_luau',studio_id=a.id,datamodel_type='Client',code=host)[0]['text']);a.out.write_text(json.dumps(result,indent=2)+'\n');print(result)
finally:s.p.stdin.close();s.p.wait(timeout=8)
