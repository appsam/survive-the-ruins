import argparse,base64,hashlib,json,re,shutil,sys,time
from pathlib import Path
from xml.etree import ElementTree as ET
p=argparse.ArgumentParser();p.add_argument('--ready',type=Path,required=True);p.add_argument('--report',type=Path,required=True);p.add_argument('--bridge',type=Path,default=Path(__file__).resolve().parent);p.add_argument('--id',required=True);args=p.parse_args()
sys.path.insert(0,str(args.bridge));from studiomcp import Studio
s=Studio();folder=args.report;kit=args.ready/'kit';ref=next((kit/'normal/scripts').rglob('Art02Environment.client.luau'))
assert any(a['id']==args.id and a['file']=='Hero03-After.rbxlx' and a['mode']=='Play' and not a['persistedToCloud'] for a in json.loads(s.call('list_roblox_studios')[0]['text'])['studios'])
def call(code):return s.call('execute_luau',studio_id=args.id,datamodel_type='Client',code=code)[0]['text']
def snap(name):
    data=next(r for r in s.call('screen_capture',studio_id=args.id,capture_id='Pilot'+name.replace('-','')) if r['type']=='image')
    file=folder/'screen'/(name+('.jpg' if data['mimeType']=='image/jpeg' else '.png'));file.write_bytes(base64.b64decode(data['data']))
def video(start,name):
    response=s.call('video_capture',studio_id=args.id,datamodel_type='Client',is_start=start)
    if not start:
        path=Path(json.loads(response[0]['text'])['artifacts']['video']);path=path if path.exists() else path.with_suffix('.mp4');shutil.copyfile(path,folder/'screen'/(name+'.mp4'))
def mark(text,needle,after):
    if text.count(needle)!=1:raise ValueError(needle)
    return text.replace(needle,after)
def instrument(text):
    text=text[:text.index('local ok,err=pcall(function()\n map=workspace:WaitForChild')]
    text=mark(text,'local function build(mode)','''local attempts,created,stagedTris,peak,peakParts,phase,frames=0,0,0,0,0,"",{}
local function sample()
 local parts=active and #active:GetChildren() or 0
 peakParts=math.max(peakParts,parts+created)
 peak=math.max(peak,game.Stats:GetTotalMemoryUsageMb())
end
local function build(mode)''')
    text=mark(text,'local mesh=assert','''attempts+=1
   if phase=="fault" and attempts==5 then error("PILOT_TEST_FAULT") end
   local mesh=assert''')
    text=mark(text,'part.Parent=model; total+=r.nf','part.Parent=model; total+=r.nf; created+=1;stagedTris+=r.nf;sample()')
    text=mark(text,'part.CFrame=CFrame.new(table.unpack(r.center))','part.CFrame=CFrame.new(0,2000,0)*CFrame.new(table.unpack(r.center))')
    text=mark(text,'model.Parent=workspace;active=model','model.Parent=script.Parent:FindFirstChild("PilotRoot").Value;active=model')
    text=mark(text,'model.Parent=script.Parent:FindFirstChild("PilotRoot").Value;active=model','if phase=="showfault" then error("PILOT_TEST_FAULT") end;model.Parent=script.Parent:FindFirstChild("PilotRoot").Value;active=model')
    return text+'''
map=Instance.new("Folder");map.Parent=script
for _,n in {"Buildings","ResourceNodes"} do local f=Instance.new("Folder");f.Name=n;f.Parent=map end
local invoke=Instance.new("BindableFunction");invoke.Name="Measure"
invoke.OnInvoke=function(label,mode)
 phase=label;attempts,created,stagedTris,peak,peakParts=0,0,0,0,0
 local old={};if active then for _,p in active:GetChildren() do old[p]=true end end
 local st=game.Stats;local before=st:GetTotalMemoryUsageMb();local begin=os.clock();sample()
 local ok,err=pcall(function()
  if label=="init" then surfaces()
  elseif label=="cleanup" then restore();for _,v in appearances do v:Destroy() end;for _,i in liveImages do i:Destroy() end
  else setMode(mode) end
 end)
 local ids,count,retained,collision={},0,0,0
 if active then for _,p in active:GetChildren() do
  count+=1;if old[p] then retained+=1 end
  if p.CanCollide or p.CanQuery or p.CanTouch then collision+=1 end
  table.insert(ids,p.Name.."/"..p:GetAttribute("Layer").."/"..tostring(p.Position))
 end end
 table.sort(ids)
 return http:JSONEncode({ok=ok,reason=if ok then nil else if string.find(tostring(err),"PILOT_TEST_FAULT") then "PILOT_TEST_FAULT" else tostring(err):match("[^:]+$"),mode=current,visible=count,retained=retained,newParts=created,triangles=active and active:GetAttribute("Triangles"),peakParts=peakParts,peakMB=peak,beforeMB=before,afterMB=st:GetTotalMemoryUsageMb(),ms=(os.clock()-begin)*1000,visualCollision=collision,layout=http:JSONEncode(ids),sizes=script:GetAttribute("TextureSizes")})
end
invoke.Parent=script
'''
def packet_hashes(node,prefix=''):
    result={}
    for c in node.findall('Item'):
        path=prefix+'/'+c.findtext("Properties/string[@name='Name']")
        if c.get('class')=='StringValue':result[path]=hashlib.sha256(c.findtext("Properties/string[@name='Value']").encode()).hexdigest()
        result.update(packet_hashes(c,path))
    return result
tree=ET.parse(kit/'normal/models/Art02Environment.rbxmx')
geo=next(x for x in tree.iter('Item')if x.findtext("Properties/string[@name='Name']")=='Art02Geometry')
records={};cam=False;installed=False
try:
    hashes=packet_hashes(geo)
    records['packetValues']=int(call('''local a=game.Players.LocalPlayer.PlayerScripts.Art02Environment.Art02Geometry;local n=0
for path,hash in game.HttpService:JSONDecode([==['''+json.dumps(hashes)+''']==]) do local x=a;for seg in path:gmatch("[^/]+")do x=assert(x:FindFirstChild(seg))end;local raw=game.EncodingService:ComputeStringHash(x.Value,Enum.HashAlgorithm.Sha256);assert(raw:gsub(".",function(c)return string.format("%02x",string.byte(c))end)==hash);n+=1 end;return n'''))
    assert records['packetValues']==len(hashes)
    call('''local ps=game.Players.LocalPlayer.PlayerScripts;assert(not ps:FindFirstChild("PilotRoot") and not workspace:FindFirstChild("ArtPilotLOD") and not ps:FindFirstChild("PilotCompare"));local f=Instance.new("Folder");f.Name="ArtPilotLOD";f.Parent=workspace;local root=Instance.new("ObjectValue");root.Name="PilotRoot";root.Value=f;root.Parent=ps
local cam=workspace.CurrentCamera;root:SetAttribute("prior",cam.CFrame);root:SetAttribute("focus",cam.Focus);local target=Vector3.new(-144,2004,-175);local offset=Vector3.new(0,math.sin(math.rad(55)),math.cos(math.rad(55)))*35
game.RunService:BindToRenderStep("ArtPilotOwnedCamera",Enum.RenderPriority.Last.Value+610,function() cam.CFrame=CFrame.lookAt(target+offset,target);cam.Focus=CFrame.new(target)end);return true''');cam=True
    time.sleep(7)
    for variant,path in [('before',ref),('after',folder/'Candidate.client.luau')]:
        src=instrument(path.read_text());call('''local p=game.Players.LocalPlayer.PlayerScripts;local f=Instance.new("LocalScript");f.Name="PilotCompare";f.Source='''+json.dumps(src)+''';p.Art02Environment.Art02Geometry:Clone().Parent=f;f.Parent=p;return true''');installed=True
        rows={};records[variant]=rows
        def invoke(label,mode):
            r=json.loads(call('return game.Players.LocalPlayer.PlayerScripts.PilotCompare:WaitForChild("Measure",10):Invoke("'+label+'","'+mode+'")'));r['layoutSHA']=hashlib.sha256(r.pop('layout').encode()).hexdigest();rows[label]=r
            print(variant,label,r['ok'],r.get('reason'),r['visible'],r['peakParts'],round(r['peakMB'],2),flush=True)
            return r
        recording=False
        try:
            for label,mode in [('init',''),('near','Optimized'),('fault','Distant'),*([('showfault','Distant')] if variant=='after' else []),('far','Distant'),('return','Optimized')]:
                r=invoke(label,mode);assert r['ok']==(label not in ('fault','showfault')),r
                if label!='init':
                    time.sleep(.3);snap(variant+'-'+label)
                if label=='near':
                    try:video(True,variant);recording=True
                    except Exception:rows['video']='unavailable'
            assert rows['fault']['retained']==95 and rows['fault']['mode']=='Optimized'
            if variant=='after':assert rows['showfault']['retained']==95 and rows['showfault']['layoutSHA']==rows['near']['layoutSHA']
            assert rows['return']['visible']==95 and rows['far']['visible']==90
        finally:
            if recording:
                try:video(False,variant)
                except Exception:rows['video']='capture stopped, file unavailable'
            invoke('cleanup','');call('game.Players.LocalPlayer.PlayerScripts.PilotCompare:Destroy();return true');installed=False
finally:
    try:
        if installed:call('local p=game.Players.LocalPlayer.PlayerScripts.PilotCompare;local fn=p:FindFirstChild("Measure");if fn then pcall(fn.Invoke,fn,"cleanup","")end;p:Destroy();return true')
        if cam:
            records['restored']=call('''game.RunService:UnbindFromRenderStep("ArtPilotOwnedCamera");local p=game.Players.LocalPlayer.PlayerScripts.PilotRoot;workspace.CurrentCamera.CFrame=p:GetAttribute("prior");workspace.CurrentCamera.Focus=p:GetAttribute("focus");p.Value:Destroy();p:Destroy();return not workspace:FindFirstChild("ArtPilotLOD")''')
    finally:
        (folder/'studio.json').write_text(json.dumps(records,indent=2)+'\n');s.p.stdin.close();s.p.wait(timeout=8)
