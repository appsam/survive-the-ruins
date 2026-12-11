"""Construct the minimal offline submission files. No Roblox connections."""
import argparse, csv, hashlib, json, shutil, struct
from pathlib import Path
from packets import lods

def sha(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def save(path,obj):
    path.write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n')
def glb_read(path):
    raw=path.read_bytes();size=struct.unpack_from('<I',raw,12)[0]
    assert raw[:4]==b'glTF' and len(raw)==struct.unpack_from('<I',raw,8)[0]
    return json.loads(raw[20:20+size]),raw[28+size:]
def glb_write(path,doc,buf):
    doc['buffers']=[{'byteLength':len(buf)}]
    raw=json.dumps(doc,separators=(',',':')).encode()
    raw+=b' '*(-len(raw)%4); buf+=b'\0'*(-len(buf)%4)
    path.write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(raw)+len(buf),len(raw),0x4e4f534a)+raw+struct.pack('<II',len(buf),0x004e4942)+buf)
def art_mesh(path,dest):
    doc,buf=glb_read(path);clips=[a['name'] for a in doc.pop('animations',[])]
    keep=set()
    for mesh in doc['meshes']:
        for p in mesh['primitives']:
            keep.update(p['attributes'].values());keep.add(p['indices']);p.pop('material',None)
            for target in p.get('targets',[]):keep.update(target.values())
    for skin in doc.get('skins',[]):
        if 'inverseBindMatrices' in skin:keep.add(skin['inverseBindMatrices'])
    index={old:new for new,old in enumerate(sorted(keep))}
    for mesh in doc['meshes']:
        for p in mesh['primitives']:
            p['indices']=index[p['indices']];p['attributes']={k:index[v]for k,v in p['attributes'].items()}
            if 'targets' in p:p['targets']=[{k:index[v]for k,v in t.items()}for t in p['targets']]
    for skin in doc.get('skins',[]):
        if 'inverseBindMatrices'in skin:skin['inverseBindMatrices']=index[skin['inverseBindMatrices']]
    access=[doc['accessors'][i] for i in sorted(keep)];assert all('sparse'not in a for a in access)
    viewIds=sorted({a['bufferView']for a in access});lookup={old:new for new,old in enumerate(viewIds)}
    compact=bytearray();views=[]
    for idx in viewIds:
        view=doc['bufferViews'][idx].copy();offset=view.get('byteOffset',0);data=buf[offset:offset+view['byteLength']]
        compact.extend(b'\0'*(-len(compact)%4));view['byteOffset']=len(compact);compact.extend(data);views.append(view)
    for a in access:a['bufferView']=lookup[a['bufferView']]
    doc.update(accessors=access,bufferViews=views)
    for key in ['materials','images','textures','samplers','extensionsUsed','extensionsRequired']:doc.pop(key,None)
    glb_write(dest,doc,bytes(compact));return clips
def environment(row,raw,dest):
    off=row['offset'];nv=row['nv'];nf=row['nf']
    target=bytearray();views=[];acc=[]
    def channel(data,typ,component,count,minmax=None):
        target.extend(b'\0'*(-len(target)%4));views.append({'buffer':0,'byteOffset':len(target),'byteLength':len(data)})
        acc.append({'bufferView':len(views)-1,'type':typ,'componentType':component,'count':count,**(minmax or {})});target.extend(data)
    vertices=list(struct.iter_unpack('<8f',raw[off:off+nv*32]));positions=[tuple(.28*c for c in v[:3]) for v in vertices]
    channel(b''.join(struct.pack('<3f',*v)for v in positions),'VEC3',5126,nv,{'min':list(map(min,zip(*positions))),'max':list(map(max,zip(*positions)))})
    channel(b''.join(struct.pack('<3f',*v[3:6])for v in vertices),'VEC3',5126,nv)
    channel(b''.join(struct.pack('<2f',*v[6:])for v in vertices),'VEC2',5126,nv)
    channel(raw[off+nv*32:off+nv*32+nf*12],'SCALAR',5125,nf*3)
    doc={'asset':{'version':'2.0'},'scene':0,'scenes':[{'nodes':[0]}],'nodes':[{'name':'Grocery-FrontWall','mesh':0}],'meshes':[{'primitives':[{'attributes':{'POSITION':0,'NORMAL':1,'TEXCOORD_0':2},'indices':3}]}],'bufferViews':views,'accessors':acc}
    glb_write(dest,doc,bytes(target))
def build(ready,dest):
    dest.mkdir(parents=True,exist_ok=True);files=dest/'files';files.mkdir(exist_ok=True)
    mapping=ready/'asset-mapping';reg={r['key']:r for r in json.loads((mapping/'registry.json').read_text())}
    mats={r['key']:r for r in json.loads((mapping/'model-materials.json').read_text())}
    sub=next(r for r in json.loads((mapping/'district-submeshes.json').read_text())if r['key']=='district.S01.near.094')
    data=json.loads((mapping/'content-to-assets.json').read_text());details=['BOT-01','FAC-01']
    slots={r['slotAtlas'] for r in data if r['id']in details};assert slots=={'ui.slot.Page1'}
    meshes=[sub['key'],'model.FAC-17.LOD0','model.BOT-01.LOD0','survivor.R15_LOD0']
    rows=[];images=set(slots)|{'ui.detail.'+id for id in details}
    for key in meshes:
        r=reg[key];src=ready/r['source'];assert sha(src)==r['sha256']
        out=files/(key+'.glb')
        if key==sub['key']:
            packet=ready/'kit/normal/models/Art02Environment.rbxmx'
            assert sha(packet)==json.loads((ready/'kit/lock.json').read_text())['files']['normal/models/Art02Environment.rbxmx']
            _,groups,raw=next(x for x in lods(packet)if x[0]=='Optimized');group=groups[93]
            assert group['owner']==sub['owner'] and group['layer']==sub['visibilityGroup'] and group['mat']==sub['material'] and group['nf']==sub['triangles']
            environment(group,raw,out);channels=sub['channels'];clips=[]
        else:
            clips=art_mesh(src,out);assert len(mats[key]['materials'])==1;channels=mats[key]['materials'][0]['channels']
        doc,raw=glb_read(out);assert 'images' not in doc and 'animations' not in doc
        n=sum(len(m['primitives']) for m in doc['meshes']);images.update(channels.values())
        rows.append({'key':key,'logicalSource':r['source'],'sourceSHA256':r['sha256'],'file':'files/'+out.name,'uploadSHA256':sha(out),'kind':'Mesh','expectedIDs':n,'channels':channels,'primitiveCount':n,'nodeNames':[x['name']for x in doc['nodes'] if 'mesh'in x],'joints':sum(len(s['joints'])for s in doc.get('skins',[])),'externalAnimationIDs':0,'excludedClips':clips,'steward':r['steward']})
        if key==sub['key']:rows[-1].update(packetSHA256=sha(packet),rowGeometrySHA256=group['geometrySHA256'],pivotStuds=group['center'],scaleMetersPerStud=0.28)
    for key in sorted(images):
        r=reg[key];src=ready/r['source'];assert sha(src)==r['sha256'];out=files/(key+'.png');shutil.copyfile(src,out)
        rows.append({'key':key,'logicalSource':r['source'],'sourceSHA256':r['sha256'],'file':'files/'+out.name,'uploadSHA256':sha(out),'kind':'Image','expectedIDs':1,'steward':r['steward']})
    for r in rows:
        r.update(ownerId=None,ownerType=None,universeId=None,assetId=None,permissions='creator can import for specified owner; restricted dependency use for target Universe',legalRights='PROJECT_HANDOFF_ONLY; legal publication rights pending',cost='Dashboard quote not verified; proposed ceiling 0 Robux',review='shape/scale, rights, native render, pivots, collision' if r['kind']=='Mesh' else 'rights, moderation, alpha/color and channel sampling')
    assert len({r['uploadSHA256'] for r in rows})==len(rows)
    manifest={'roots':meshes+sorted(slots)+['ui.detail.'+x for x in details],'units':rows,'inputFiles':len(rows),'expectedMeshIDs':sum(r['expectedIDs']for r in rows if r['kind']=='Mesh'),'expectedImageIDs':len(images),'modelContainerUploads':0,'animationUploads':0,'enabled':False,'ownerVerified':False,'universeVerified':False}
    save(dest/'manifest.json',manifest)
    with (dest/'registration.csv').open('w',encoding='utf-8-sig',newline='')as f:
        cols=['key','logicalSource','sourceSHA256','file','uploadSHA256','kind','expectedIDs','steward','legalRights','ownerType','ownerId','universeId','permissions','cost','review'];w=csv.DictWriter(f,fieldnames=cols,extrasaction='ignore',lineterminator='\n');w.writeheader();w.writerows(rows)
    approval={}
    for r in rows:
        keys=[r['key']]
        if r['kind']=='Mesh' and len(r['nodeNames'])>1:
            keys=[r['key']+'/'+name for name in r['nodeNames']]
        for key in keys:
            assert key not in approval
            approval[key]={'assetId':None,'kind':r['kind'],'ownerType':None,'ownerId':None,'universeId':None,'enabled':False,'permissionVerified':False}
    assert len(approval)==manifest['expectedMeshIDs']+manifest['expectedImageIDs']
    save(dest/'approval-template.json',dict(sorted(approval.items())))
    print('files, mesh IDs, image IDs:',len(rows),manifest['expectedMeshIDs'],len(images))
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--ready',type=Path,required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args();build(a.ready,a.out)
