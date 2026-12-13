"""Rebuild the private *offline* release candidate from precisely the v5 input. No network."""
from pathlib import Path
import xml.etree.ElementTree as ET
import argparse,hashlib,json,subprocess,tempfile,sys
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from art_pilot_02.build import nodes,sources,readsrc,patch,ART,CLIENT,sha
V5='faf2ccc40114ce8d08864fccf65f6d3fdd9bbace7b9de8deb47393f178c0404d'
def read(name):return (HERE/name).read_text()
def add(parent,name,value,cls='ModuleScript'):
    ref='RBX'+sha(('release01/'+name).encode())[:32].upper()
    el=ET.SubElement(parent,'Item',{'class':cls,'referent':ref})
    props=ET.SubElement(el,'Properties')
    ET.SubElement(props,'string',name='Name').text=name
    if cls=='StringValue':ET.SubElement(props,'string',name='Value').text=value
    else:ET.SubElement(props,'ProtectedString',name='Source').text=value
    return el

def apply_scene(s):
    s=patch(s,'type Visual = {','''local Motion = require("./Motion")
local MotionPose = require("./MotionPose")
local ProxyFinish = require("./ProxyFinish")
type Visual = {
    path: Motion.State?,
    gait: MotionPose.State?,''')
    s=patch(s,'local function make(source:', '''local update: (Visual, number) -> ()
local function make(source:''')
    s=patch(s,'local function update(v: Visual, now: number)','update = function(v: Visual, now: number)')
    s=patch(s,'\t\t-- Place while detached; never display an actor at the template origin.\n\t\tmodel:PivotTo(source.CFrame)', '''        -- Bind the replacement off-tree, with the same clock and heading as its predecessor.
        if kind=="enemy" or kind=="robot" then
            if model:GetAttribute("RenderPath")=="NATIVE_PROXY" then
                local ok,applied=pcall(ProxyFinish.apply,model,key)
                model:SetAttribute("R01Finish",ok and applied==true)
            end
            local t=os.clock()
            local p=source.Position
            local old=active[source]
            if old and old.key==key then
                v.path,v.gait=old.path,old.gait
                v.pose,v.start,v.moved,v.heading=old.pose,old.start,old.moved,old.heading
                v.hit,v.hp,v.effect,v.effectAt=old.hit,old.hp,old.effect,old.effectAt
                v.sequence,v.activity=old.sequence,old.activity
                model:SetAttribute("Pose",v.pose)
            else
                v.path=Motion.new(p.X,p.Y,p.Z,t,source:GetAttribute("VisualAt"))
                v.gait=MotionPose.new(key)
            end
            local applied,reason=pcall(update,v,t)
            if not applied then
                model:Destroy()
                warn("[R01] presentation failed",key,reason)
                return
            end
        else
            model:PivotTo(source.CFrame)
        end''')
    s=patch(s,'\tlocal delta = (pos - v.previous) * Vector3.new(1, 0, 1)\n\tif delta.Magnitude > 0.045 then',
       '''    local path = v.path
    local dt = 0
    if path then
        local avatar = player.Character
        local root = avatar and avatar:FindFirstChild("HumanoidRootPart")
        local distance = if root and root:IsA("BasePart") then (root.Position-pos).Magnitude else math.huge
        local hp = marker:GetAttribute("HP")
        local seq = marker:GetAttribute("ActionSequence")
        local contact = (seq~=nil and seq~=v.sequence) or (v.hp~=nil and hp~=nil and hp<v.hp)
            or (kind=="robot" and marker:GetAttribute("Activity")=="WORKING" and v.activity~="WORKING")
        dt=Motion.step(path,now,pos.X,pos.Y,pos.Z,marker:GetAttribute("VisualAt"),distance,
            contact or now-v.hit<.10 or now-v.effectAt<.12,hp~=nil and hp<=0)
        pos=Vector3.new(path.x,path.y,path.z)
        v.heading=Vector3.new(math.sin(path.yaw),0,math.cos(path.yaw))
        if path.speed>.15 then v.moved=now end
    end
    local delta = (pos - v.previous) * Vector3.new(1, 0, 1)
    if not path and delta.Magnitude > 0.045 then''')
    s=patch(s,'elseif now - v.moved < 0.35 and kind ~= "facility" then',
            'elseif now - v.moved < (if path then .09 else .35) and kind ~= "facility" then')
    s=patch(s,'if not v.bind[1] or (pose == "IDLE"','if not v.bind[1] or (not path and pose == "IDLE"')
    s=patch(s,'local poses = samplePose(pose, t, v.scale)','''local gait = v.gait
    local poses = if gait and path then
        MotionPose.frames(MotionPose.step(gait,dt,path.speed,path.turn,pose,t,activity),v.scale)
        else samplePose(pose,t,v.scale)''')
    # Keep the old visual and its timing until the detached replacement is ready, even in LOCAL.
    s=patch(s,'                remove(source)\n            end\n        end\n        local v:', '            end\n        end\n        local v:')
    s=patch(s,'if registered.enabled and active[source] then remove(source) end','if active[source] then remove(source) end')
    # Animation of actors is on each frame. Non-moving objects retain their prior cap.
    s=patch(s,'if elapsed < 1 / 24 then\n\t\treturn\n\tend\n\telapsed = 0',
        '''local updateOther = elapsed >= 1 / 24
    if updateOther then elapsed=0 end''')
    s=patch(s,'\t\t\tupdate(visual, now)','            if visual.path or updateOther then update(visual, now) end')
    return s

def apply_camera(s):
    s=patch(s,"local function enter(b:Model?)",read("exterior.luau")+"\nlocal function enter(b:Model?)")
    return patch(s,"local b=currentBuilding(root.Position)",
        "local b=currentBuilding(root.Position) or exteriorObstruction(camera.CFrame.Position,root.Position)")

def apply_main(source):
    # Mark accepted position changes only. The server still projects the exact authoritative Part.
    s=patch(source,'\tlocal present: { [string]: boolean } = {}','''    local sampleAt = workspace:GetServerTimeNow()
    local present: { [string]: boolean } = {}''')
    s=patch(s,'\t\t\tpart:SetAttribute("EntityId", id)','''            part:SetAttribute("EntityId", id)
            if not collides and kind~="Drop" then part:SetAttribute("VisualAt",sampleAt) end''')
    s=patch(s,'\t\t\tpart.Position = vector(at)','''            part.Position = vector(at)
            if not collides and kind~="Drop" then part:SetAttribute("VisualAt",sampleAt) end''')
    s=patch(s,'map.Parent = workspace','''-- Recovery is a layout candidate without a loot contract. Never suggest an interaction here.
if not prototypeMode then
    for _,marker in map:GetDescendants() do
        if marker:IsA("BasePart") and marker:GetAttribute("CandidateKind")=="Recovery"
            and not marker:GetAttribute("LootSiteId") then marker.Transparency=1 end
    end
end
map.Parent = workspace''')
    return s

def stage(src,dest,partial=False):
    if not __debug__ or dest.exists():raise ValueError('New output required with assertions enabled')
    before=sha(src.read_bytes())
    if before!=V5:raise ValueError('Only the approved DEV v5 offline input is supported')
    tree=ET.parse(src)
    root=tree.getroot()
    orig=sources(root)
    idx=dict(nodes(root))
    main=next(path for path in orig if path.endswith('/Server/Main'))
    changes={main:apply_main(orig[main]),ART+'Scene':apply_scene(orig[ART+'Scene'])}
    for name in ('Motion','MotionPose','ProxyFinish'):
        assert ART+name not in idx
        add(idx[ART[:-1]],name,read(name+'.luau'))
    for k,v in changes.items():readsrc(idx[k]).text=v
    if not partial:
        from overlays import integrate
        integrate(root,idx,True)
        camera=CLIENT+'presentation/Camera'
        readsrc(idx[camera]).text=apply_camera(orig[camera])
    data=sources(root)
    changed=sorted(k for k in data if data[k]!=orig.get(k))
    assert orig.keys()<=data.keys()
    for k in changed:
        assert k.startswith(CLIENT) or k==main or k in ('/StarterPlayer/StarterPlayerScripts/ReleaseWorld','/StarterPlayer/StarterPlayerScripts/ReleaseWorld/WorldNative'),k
    assert 'MemoryDataStore(unixMs)' in data[main] and 'local prototypeMode = false' in data[main]
    assert all(x in data[main] for x in ['game.GameId==10785089729','game.PlaceId==134180887388155','player.UserId~=11384580889'])
    forbidden=['GetDataStore(', 'GetOrderedDataStore(', 'PromptProductPurchase','PromptGamePassPurchase','MarketplaceService','PostAsync(', 'GetAsync(']
    for key in changed:
        assert not any(word in data[key] for word in forbidden),key
    with tempfile.TemporaryDirectory() as d:
        for k,s in data.items():
            f=Path(d)/'check.luau'
            f.write_text(s)
            subprocess.run(['luau-compile',str(f)],stdout=subprocess.DEVNULL,check=True)
    dest.parent.mkdir(parents=True,exist_ok=True)
    tree.write(dest,encoding='utf-8')
    assert data==sources(ET.parse(dest).getroot())
    if not partial:
        assert len(data)==117
        assert len(changed)==21, changed
        assert sha(dest.read_bytes())=="0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043", "Release candidate drift"
    stamp=dict(input=before,profile='DEV_MEMORY_CANDIDATE',published=False,
        motionOnly=partial,bytes=dest.stat().st_size,sha256=sha(dest.read_bytes()),changed=changed,
        scripts={k:sha(v.encode()) for k,v in sorted(data.items())})
    dest.with_suffix('.json').write_text(json.dumps(stamp,indent=2)+'\n')
    print(stamp['sha256'],stamp['bytes'],len(data),changed)
if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('src',type=Path);ap.add_argument('dest',type=Path);ap.add_argument('--motion-only',action='store_true')
    a=ap.parse_args()
    stage(a.src,a.dest,a.motion_only)
