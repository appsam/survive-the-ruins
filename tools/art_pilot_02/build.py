"""Link only the reviewed normal Place. Inputs are immutable and the output must be new."""
from pathlib import Path
import json, hashlib, argparse, subprocess, xml.etree.ElementTree as ET
from difflib import unified_diff

HERE=Path(__file__).resolve().parent
REV='2cf70088e8e902bc999dcbb91f37871d927d9f8b'
SOURCE='a227b3a2bc380a369a85d86800307a66fb45c3223f2bc4bc181fddb78e9c4121'
EXPAND='a87f27ebf7222c0772bf527d462065e783f635dd0602474a1f2150affffc88da'
UI_REV='cdf308596b73d95be1ef85516d4e49b97039c267'
CLIENT='/StarterPlayer/StarterPlayerScripts/Client/'
ART=CLIENT+'art/'
REUSE=['ApprovedCatalog','PresentationHost','PilotBindings','DependencyGate','LazyImage','ImageFetch','NativeVisual']
def sha(b): return hashlib.sha256(b).hexdigest()
def itemname(el): return el.findtext('Properties/*[@name="Name"]',el.get('class'))
def nodes(root,parent=''):
    for el in root.findall('Item'):
        name=parent+'/'+itemname(el)
        yield name,el
        yield from nodes(el,name)
def table(v):
    if type(v) is list: return '{'+','.join(map(table,v))+'}'
    if type(v) is dict: return '{'+','.join('['+json.dumps(k)+']='+table(v[k]) for k in sorted(v))+'}'
    return json.dumps(v)
def readsrc(node): return node.find('Properties/*[@name="Source"]')
def sources(root):
    entries=[(k,readsrc(i).text or '') for k,i in nodes(root) if readsrc(i) is not None]
    assert len(dict(entries))==len(entries)
    return dict(entries)
def patch(src,old,new):
    assert src.count(old)==1,old
    return src.replace(old,new)
def hooks(name,s):
    if name=='Bootstrap':
        return patch(s,'local markup=plate:GetAttribute("FieldMarkup")','''local registered:any = require("./art/Pilot02/Entry")
                if registered.enabled then registered.slot(tile,id) end
                local markup=plate:GetAttribute("FieldMarkup")''')
    s=patch(s,'--!strict\n','--!strict\nlocal registered:any = require("./Pilot02/Entry")\n')
    if name=='DetailRenderer':
        return patch(s,'if visible and not detach then detach=cache.attach(id,paint)','''if visible and not detach then
            if registered.enabled then
                detach=registered.detail(id,function() return cache.attach(id,paint) end,function(uri:string)
                    if gone or not holder.Parent or holder:GetAttribute("ContentId")~=id then return end
                    edge=512
                    image.Image=uri
                    image.Visible,compact.Visible=true,false
                    holder:SetAttribute("SourcePixels",edge)
                    fit()
                end)
            else detach=cache.attach(id,paint) end''')
    if name=='MeshLibrary':
        s=patch(s,'local cacheKey = if lod', '''if registered.enabled and (id=="FAC-17" or id=="BOT-01") then
        local native=registered.entity(id,requestedLevel,scale)
        if native then return native end
        -- No network wait in the acquisition queue. Leave markers visible until we have a proxy.
        local proxy=template:Clone()
        proxy:SetAttribute("RenderPath","NATIVE_PROXY")
        proxy:SetAttribute("ContentId",id)
        proxy:SetAttribute("ProductMeshLOD",requestedLevel)
        proxy.WorldPivot=CFrame.identity
        if scale~=1 then proxy:ScaleTo(scale) end
        return proxy
    end
    local cacheKey = if lod''')
        return s
    assert name=='Scene'
    s=patch(s,'and not p:FindFirstAncestorOfClass("Tool") then','and not p:FindFirstAncestorOfClass("Tool") and (not registered.enabled or not p:FindFirstAncestorOfClass("Accessory")) then')
    s=patch(s,'if active[source] then\n            if model:GetAttribute("RenderPath")=="NATIVE_PROXY" then model:Destroy();return end\n            remove(source)\n        end','''if active[source] then
            if registered.enabled then
                local previous=active[source].model
                if not registered.replace(true,previous:GetAttribute("RegisteredPilot")==true,
                    model:GetAttribute("RenderPath"),model:GetAttribute("RegisteredPilot")==true,
                    level,model:GetAttribute("ProductMeshLOD")) then model:Destroy();return end
            else
                if model:GetAttribute("RenderPath")=="NATIVE_PROXY" then model:Destroy();return end
                remove(source)
            end
        end''')
    s=patch(s,'model.Parent = folder','''model.Parent = folder
        if registered.enabled and active[source] then remove(source) end''')
    s=patch(s,'if level and previous~=level and not loading', '''local registeredNow=old.model:GetAttribute("RegisteredPilot")==true
            local upgrade=registered.enabled and not registeredNow and registered.canUpgrade(wanted[1],level)
            local keep=registered.enabled and registeredNow and level=="LOD1"
            if level and not keep and (previous~=level or upgrade) and not loading''')
    s=patch(s,'for source, wanted in desired do','''if registered.enabled then
        registered.scene(avatar,theme("PLAYER")~=nil,Workspace:FindFirstChild("RuinsDistrict"),folder)
    end
    for source, wanted in desired do''')
    s=patch(s,'local connection = RunService.PreSimulation:Connect(function(dt)','''local connection = RunService.PreSimulation:Connect(function(dt)
    if registered.enabled then registered.step() end''')
    return patch(s,'connection:Disconnect()','connection:Disconnect()\n    if registered.enabled then registered.close() end')

def build(repo,local,out):
    if not __debug__: raise RuntimeError('Never skip validation')
    def git(path):
        return subprocess.check_output(['git','-C',repo,'show',REV+':tools/art_pilot_01/'+path])
    digest=sha(local.read_bytes())
    assert digest in (SOURCE,EXPAND), 'only frozen normal Places are supported'
    xml=ET.parse(local)
    old=sources(xml)
    assert len(old)==(97 if digest==EXPAND else 95)
    if digest==EXPAND:
        for stem in ['Bootstrap.client','interface/FieldFinish','interface/FieldSwitchboard']:
            path='src/client/'+stem+'.luau'
            pinned=subprocess.check_output(['git','-C',repo,'show',UI_REV+':'+path])
            assert pinned == (repo/path).read_bytes() == old[CLIENT+stem.split('.')[0]].encode(), path
    refs=[i.get('referent') for _,i in nodes(xml)]
    index=dict(nodes(xml))
    manifest=json.loads(git('ledger/manifest.json'))
    approval=json.loads(git('ledger/approval-template.json'))
    hashes={}
    for row in manifest['units']:
        for key in approval:
            if key==row['key'] or key.startswith(row['key']+'/'): hashes[key]=row['uploadSHA256']
    assert len(hashes)==len(approval)==31 and len(set(hashes.values()))==17
    work=index['/StarterPlayer/StarterPlayerScripts/HeroWorkwear']
    def data(k): return json.loads(next(c for c in work.findall('Item') if itemname(c)==k).findtext('Properties/*[@name="Value"]'))
    sizes=data('Fit')['R15']; centers=data('Index')
    fit={k:{'center':centers['R15.'+k]['center'],'size':v} for k,v in sizes.items() if k!='HumanoidRootPart'}
    assert len(fit)==15
    layout={'fit':fit,'pivot':next(r['pivotStuds'] for r in manifest['units'] if r['key']=='district.S01.near.094')}
    src={k:git('candidate/'+k+'.luau').decode() for k in REUSE}
    if digest==EXPAND:
        src['ImageFetch']=(HERE.parent/'art_pilot_04'/'TypedFetch.luau').read_text()
    for f in sorted((HERE/'runtime').glob('*.luau')):
        assert f.stem not in src
        src[f.stem]=f.read_text()
    src['Layout']='--!strict\nreturn table.freeze('+table(layout)+')\n'
    src['SourceHashes']='--!strict\nlocal hashes: {[string]: string} = '+table(hashes)+'\nreturn table.freeze(hashes)\n'
    assert 'enabled=false' in src['Registry'] and 'rbxassetid://' not in src['Registry']
    dest=out/'linked'
    out.mkdir(parents=True,exist_ok=False);dest.mkdir()
    def put(parent,cls,name):
        ref='RBX'+sha(('pilot02/'+name).encode())[:32].upper()
        assert ref not in refs
        child=ET.SubElement(parent,'Item',{'class':cls,'referent':ref})
        properties=ET.SubElement(child,'Properties')
        ET.SubElement(properties,'string',name='Name').text=name
        return child
    folder=put(index[ART[:-1]],'Folder','Pilot02')
    for k,v in src.items():
        (dest/(k+'.luau')).write_text(v)
        mod=put(folder,'ModuleScript',k)
        ET.SubElement(mod.find('Properties'),'ProtectedString',name='Source').text=v
    change=[];expected=set()
    for name in ['Bootstrap','DetailRenderer','MeshLibrary','Scene']:
        path=(CLIENT if name=='Bootstrap' else ART)+name
        expected.add(path)
        revised=hooks(name,old[path])
        readsrc(index[path]).text=revised
        (dest/(name+'.client.luau')).write_text(revised)
        change+=unified_diff(old[path].splitlines(True),revised.splitlines(True),'a'+path+'.luau','b'+path+'.luau')
    (out/'client-hooks.diff').write_text(''.join(change))
    file=out/'S01-PILOT02-DISABLED.rbxlx'
    xml.write(file,encoding='utf-8')
    saved=ET.parse(file)
    actual=sources(saved)
    assert {k for k,v in old.items() if v!=actual[k]}==expected
    assert len(actual)==len(old)+len(src)
    for k,v in src.items(): assert actual[ART+'Pilot02/'+k]==v
    # Compare the complete hierarchy and all properties apart from the four linked sources.
    final=dict(nodes(saved))
    final[ART[:-1]].remove(final[ART+'Pilot02'])
    for path in expected: readsrc(final[path]).text=old[path]
    assert ET.tostring(saved.getroot())==ET.tostring(ET.parse(local).getroot())
    for f in sorted(dest.glob('*.luau')):
        subprocess.run(['luau-compile','--null',f],check=True,stdout=subprocess.DEVNULL)
    receipt={'revision':REV,'normal':digest,'candidate':sha(file.read_bytes()),'originalScripts':len(old),
        'sourceCount':len(actual),'linkedModules':len(src),'entryPoints':sorted(expected),'newOrModifiedCompiled':len(src)+4,
        'preservedOtherProperties':True,'serverChanges':0,'permanentIds':0,'active':False,
        'sources':{k:sha(v.encode()) for k,v in sorted(actual.items())}}
    if digest==EXPAND: receipt['uiRevision']=UI_REV
    (out/'link.json').write_text(json.dumps(receipt,indent=2)+'\n')
    print({k:v for k,v in receipt.items() if k!='sources'})
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for k in ('repo','local','out'): p.add_argument('--'+k,type=Path,required=True)
    a=p.parse_args(); build(a.repo,a.local,a.out)
