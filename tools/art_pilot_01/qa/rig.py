import argparse,json,sys,time,base64,shutil
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('--ready',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--bridge',type=Path,default=Path(__file__).resolve().parent);p.add_argument('--id',required=True);p.add_argument('--shared-emissive',action='store_true');a=p.parse_args()
sys.path.insert(0,str(a.bridge));from studiomcp import Studio
s=Studio();r=Path(__file__).resolve().parent;dest=a.out.resolve();dest.mkdir(parents=True,exist_ok=True);records={};installed=False;cam=False
def call(c):return s.call('execute_luau',studio_id=a.id,datamodel_type='Client',code=c)[0]['text']
def snap(name):
    x=next(z for z in s.call('screen_capture',studio_id=a.id,capture_id='PilotPose'+name) if z['type']=='image')
    (dest/(name+'.jpg')).write_bytes(base64.b64decode(x['data']))
def video(start):
    result=s.call('video_capture',studio_id=a.id,datamodel_type='Client',is_start=start)
    if not start:
        path=Path(json.loads(result[0]['text'])['artifacts']['video']);shutil.copyfile(path if path.exists()else path.with_suffix('.mp4'),dest/'poses.mp4')
try:
    assert any(x['id']==a.id and x['file']=='Hero03-After.rbxlx' and x['mode']=='Play' and not x['persistedToCloud']for x in json.loads(s.call('list_roblox_studios')[0]['text'])['studios'])
    text=next((a.ready/'kit/normal/scripts').rglob('HeroWorkwear.client.luau')).read_text().split('local themed=false')[0]
    text=text.replace('local stage=Instance.new("Folder")','local stage=Instance.new("Folder");stage.Parent=script')
    text+='''\nscript.Destroying:Once(function()stage:Destroy();for _,look in looks do look:Destroy()end;for _,im in images do im:Destroy()end end)
return function(character)
material()
local template=Instance.new("Model");template.Parent=script;local offsets={}
for name,sz in sizes.R15 do
 if name=="HumanoidRootPart" then continue end
 local key="R15."..name;meshPart(key);local shell=parts[key];shell.Name=name;shell.Parent=template
 local scale=character[name].Size/Vector3.new(table.unpack(sz));if name=="Head" then scale=Vector3.one*math.min(scale.Y,scale.Z)end
 shell.Size*=scale;offsets[name]=CFrame.Angles(0,math.pi,0)*CFrame.new(Vector3.new(table.unpack(index[key].center))*scale)
end
return template,offsets,function()end
end'''
    code=(r/'rig_test.luau').read_text().replace('local includeEmission=true', 'local includeEmission='+('true' if a.shared_emissive else 'false'));native=(r.parent/'candidate/NativeVisual.luau').read_text()
    call('''assert(game.PlaceId==0 and game.GameId==0 and game.RunService:IsStudio());local p=game.Players.LocalPlayer.PlayerScripts;assert(not p:FindFirstChild("ArtPilotRigs") and not workspace:FindFirstChild("ArtPilotIsolatedRigs"));local f=Instance.new("Folder");f.Name="ArtPilotRigs";f.Parent=p;return true''');installed=True
    call('''local p=game.Players.LocalPlayer.PlayerScripts;local f=p.ArtPilotRigs;local function mod(n,src)local m=Instance.new("ModuleScript");m.Name=n;m.Source=src;m.Parent=f;return m end
local a=mod("NativeVisual",'''+json.dumps(native)+''');local w=mod("WorkwearInput",'''+json.dumps(text)+''');for _,n in p.HeroWorkwear:GetChildren()do n:Clone().Parent=w end;p.Client.art.MeshLibrary.HeroSurface04:Clone().Parent=f
local l=Instance.new("LocalScript");l.Name="Run";l.Source='''+json.dumps(code)+''';l.Parent=f;return true''')
    for i in range(55):
        if call('return game.Players.LocalPlayer.PlayerScripts.ArtPilotRigs:FindFirstChild("Pose")~=nil')=='true':break
        time.sleep(.4)
    call('''local f=game.Players.LocalPlayer.PlayerScripts.ArtPilotRigs;local c=workspace.CurrentCamera;f:SetAttribute("prior",c.CFrame);f:SetAttribute("focus",c.Focus);local target=Vector3.new(0,2003.6,0)
game.RunService:BindToRenderStep("ArtPilotRigCam",Enum.RenderPriority.Last.Value+610,function()c.CFrame=CFrame.lookAt(target+Vector3.new(0,4.4,8),target);c.Focus=CFrame.new(target)end);return true''');cam=True
    record=False
    try:
        for name,deg in [('rest',0),('posed',-55),('restored',0)]:
            records[name]=json.loads(call('return game.Players.LocalPlayer.PlayerScripts.ArtPilotRigs.Pose:Invoke('+str(deg)+')'));time.sleep(.3);snap(name)
            if name=='rest':
                try:video(True);record=True
                except Exception:records['video']='unavailable'
    finally:
        if record:video(False)
finally:
    try:
        if cam:call('''game.RunService:UnbindFromRenderStep("ArtPilotRigCam");local f=game.Players.LocalPlayer.PlayerScripts.ArtPilotRigs;workspace.CurrentCamera.CFrame=f:GetAttribute("prior");workspace.CurrentCamera.Focus=f:GetAttribute("focus");return true''')
        if installed:records['clean']=call('local f=game.Players.LocalPlayer.PlayerScripts:FindFirstChild("ArtPilotRigs");if f then f:Destroy()end;local w=workspace:FindFirstChild("ArtPilotIsolatedRigs");if w then w:Destroy()end;return not workspace:FindFirstChild("ArtPilotIsolatedRigs")')
    finally:
        (dest/'engine.json').write_text(json.dumps(records,indent=2)+'\n');s.p.stdin.close();s.p.wait(timeout=8)
print(records.get('posed')); assert records['posed']['setup'].get('robotReady') and records['posed']['setup'].get('avatarReady'), 'Fixture incomplete; see engine.json'
