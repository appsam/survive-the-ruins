"""Memory-only DEV build. Optional receipt input needs an independently pinned, complete batch."""
from pathlib import Path
from xml.etree import ElementTree as ET
import argparse, hashlib,json,runpy,sys
from guard import read, LOCK, sha

HERE=Path(__file__).resolve().parent
BASE='0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043'
def mod(rel):
    return runpy.run_path(str(HERE/rel))
def once(node,a,b):
    if node.text.count(a)!=1:
        raise ValueError('bad anchor '+a[:72])
    node.text=node.text.replace(a,b)

def find(root):
    out={}
    for it in root.iter('Item'):
        source=it.find("Properties/*[@name='Source']")
        if source is None:continue
        name=it.findtext("Properties/string[@name='Name']")
        if name in out:raise ValueError('ambiguous short key '+name)
        if it.findtext("Properties/bool[@name='Disabled']")=='true':raise ValueError('disabled '+name)
        out[name]=source
    return out

def pin(data,abc,folder):
    if (data is None)!=(abc is None):raise ValueError('both receipt and independent digest required')
    if data is None:return None
    if sha(data)!=abc:raise ValueError('invalid receipt digest')
    world=mod('b/world02_shared.py')
    receipt=json.loads(data,object_pairs_hook=world['unique_object'])
    _,world_rows,lookup,_=world['entries'](folder.parent)
    shared=world['check_shared'](receipt['assets'],world_rows,lookup)
    # Each batch must be complete before installation. B02 and B03 product imports are separate gates.
    files={}
    for k,h in LOCK.items():
        path=folder/(k+'.csv')
        if sha(path.read_bytes())!=h:raise ValueError(k)
        if k=='01':files.update({r["sha256"]:r for r in read(path)})
    if len(files)!=281:raise ValueError('manifest set')
    ids={r['assetId'] for r in read(folder/'existing70.csv')}
    ops={r['operationId'] for r in read(folder/'existing70.csv')}
    grouped={}
    for rec in receipt['assets']:
        h=rec['uploadSHA256']
        if h not in files or rec['key']!=files[h]['key']: raise ValueError('wrong source or key')
        if (rec['assetId'] in ids and rec['assetId'] not in shared) or rec['operationId'] in ops: raise ValueError('prior receipt reused')
        ids.add(rec['assetId'])
        grouped.setdefault(h,[]).append(rec)
    if set(grouped)!=set(files):raise ValueError('incomplete batch 01')
    for h,v in grouped.items():
        ids_here={r['operationId'] for r in v}
        if len(ids_here)!=1 or ids_here&ops:raise ValueError('operation collision')
        ops.update(ids_here)
        if sorted(x['kind'] for x in v)!=sorted(['Model']*int(files[h]['models'])+['Image']*int(files[h]['images'])+['Mesh']*int(files[h]['meshes'])):
            raise ValueError('unexpected children')
    return receipt

def perf(ns):
    # Present the resulting authoritative tick once. Keep the time/position sampling and AI intervals.
    m=ns['Main']
    once(m,'\t\tpublishView(current)\n\t\tif not current.saving','\t\tif not current.saving')
    once(m,'\t\tcurrent.controller.watchdog()\n\t\tpublishView(current)',
         '\t\tcurrent.controller.watchdog()\n\t\tif current == binding and not current.closing then publishView(current) end')
    once(m,'\t\thumanoid.Health = state.hp\n\t\thumanoid.WalkSpeed = entry.controller.speed()',
         '\t\tif humanoid.Health ~= state.hp then humanoid.Health = state.hp end\n\t\tlocal speed = entry.controller.speed()\n\t\tif humanoid.WalkSpeed ~= speed then humanoid.WalkSpeed = speed end')
    once(ns['NativeVisual'],'for _,b in bindings do b.shell.CFrame=b.body.CFrame*b.offset end',
        '''for _,b in bindings do
            local target=b.body.CFrame*b.offset
            if b.shell.CFrame~=target then b.shell.CFrame=target end
        end''')
    once(ns['Appearance'],'if node.Parent then node.LocalTransparencyModifier=1 end',
         'if node.Parent and node.LocalTransparencyModifier~=1 then node.LocalTransparencyModifier=1 end')
    # The light must still follow a moving player while the clock is stopped.
    once(ns['Night'],'local render=Run.RenderStepped:Connect(function(dt)',
         'local lastLightTime: number? = nil\nlocal render=Run.RenderStepped:Connect(function(dt)')
    once(ns['Night'],'then lamp.Enabled=false;return end\n\tlampAnchor.CFrame=CFrame.new(root.Position-Vector3.yAxis*1.05)',
         '''then lastLightTime=nil; if lamp.Enabled then lamp.Enabled=false end; return end
    local goal=CFrame.new(root.Position-Vector3.yAxis*1.05)
    if lampAnchor.CFrame~=goal then lampAnchor.CFrame=goal end''')
    once(ns['Night'],'\tlocal n=curve.night(t)','\tif lastLightTime==t then return end\n\tlastLightTime=t\n\tlocal n=curve.night(t)')

def assemble(base,reg,out,receipt=None,digest=None):
    if not __debug__:raise RuntimeError('assertions required')
    assert sha(base.read_bytes())==BASE
    tree=ET.parse(base)
    root=tree.getroot()
    ns=find(root)
    assert len(ns)==117
    raw=receipt.read_bytes() if receipt else None
    doc=pin(raw,digest,reg)
    audit=dict(input=BASE,configuredUniverse='10785089729',place='134180887388155',owner='11384580889',
               previousResources=70,additionalResources=len(doc['assets']) if doc else 0,
               cloud=False,payments=False,published=False)
    src={k:v.text for k,v in ns.items()}
    c=mod('c/batch01.py')
    accepted=c['selected'](doc)
    assert len(accepted)==(166 if doc else 0)
    audit['newProductSources']=len(accepted)
    for name,new in c['apply'](src,doc).items():ns[name].text=new
    audit['B']=mod('b/world02_shared.py')['apply'](tree,reg.parent,receipt,digest)
    # A and B have validated all 690 resource references. D accepts a unique list.
    # Keep both parent bindings in the world plan, but pass each foreign ID to D only once.
    ui_raw=raw
    if doc:
        by_uid={r['assetId']:r for r in doc['assets']}
        assert len(doc['assets'])==690 and len(by_uid)==683
        ui_raw=json.dumps({'assets':list(by_uid.values())},sort_keys=True).encode()
    audit['receiptDigest']=digest
    audit['UI']=mod('d/adapter.py')['apply'](root,reg,ui_raw,sha(ui_raw) if ui_raw else None)
    audit['drain']=mod('persistence/apply.py')['apply'](root)
    perf(ns)
    mod('connections.py')['apply'](ns,once)
    mod('telemetry.py')['apply'](ns,once)
    full=find(root)
    changed=sorted(k for k,v in full.items() if v.text!=src.get(k))
    assert set(changed)<=set('Camera Effects Appearance NativeVisual Night Bootstrap Main ServerSession SaveService ShutdownDrain Registry Runtime SourceHashes PilotBindings Scene WorldNative'.split())
    assert 'local store = MemoryDataStore(unixMs)' in full['Main'].text
    for key in ['EnemyService','RobotService','Motion','MotionPose','Atlas','CombatService','InventoryService']:
        assert full[key].text==src[key]
    audit['scripts']={k:sha(v.text.encode()) for k,v in sorted(full.items())}
    audit['changed']=changed
    audit['before']={k:sha(src[k].encode()) for k in changed if k in src}
    assert len(full)==118
    if out.exists():raise ValueError('Use a fresh filename')
    tree.write(out,encoding='utf-8',xml_declaration=False)
    assert audit['scripts']=={k:sha(v.text.encode()) for k,v in find(ET.parse(out).getroot()).items()}
    audit['output']=sha(out.read_bytes())
    out.with_suffix('.json').write_text(json.dumps(audit,indent=2,sort_keys=True)+'\n')
    print(audit['output'],changed)

if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('base',type=Path)
    ap.add_argument('reg',type=Path)
    ap.add_argument('out',type=Path)
    ap.add_argument('--receipt',type=Path)
    ap.add_argument('--digest')
    args=ap.parse_args()
    assemble(**vars(args))
