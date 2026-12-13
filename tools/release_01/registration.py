"""Reconcile A04 receipts, B grouped geometry, C original game models and D pixel audit. Offline only."""
import csv, hashlib, json, struct, sys, collections
from pathlib import Path
from collections import Counter
from hashlib import sha256
def digest(blob):return sha256(blob).hexdigest()
def rows(path):return list(csv.DictReader(path.open(encoding="utf-8-sig")))
def save(path,records):
    with path.open('w',encoding='utf-8-sig',newline='') as stream:
        w=csv.DictWriter(stream,list(records[0]),lineterminator='\n')
        w.writeheader()
        w.writerows(records)
def main(a3,a4,b,c,d,out):
    if not __debug__:raise RuntimeError('Assertions are required')
    out.mkdir(parents=True,exist_ok=True)
    registered=json.loads((a4/'registered.json').read_text())
    old=registered['prior']+registered['new']
    ids={str(r['assetId']) for r in old}
    assert len(ids)==len(old)==70 and Counter(r['kind'] for r in old)==dict(Mesh=32,Image=20,Model=18)
    assert all(str(r['creator'])=='11384580889' and str(r['scope'])=='10785089729' and int(r['priceCapRobux'])==0 for r in old)
    save(out/'existing70.csv',[{k:r.get(k,'') for k in ('key','kind','assetId','parent','creator','scope','operationId','uploadSHA256','moderation','priceCapRobux')} for r in old])
    dependencies=rows(c/'dependencies.csv')
    bykey={r['key']:r for r in dependencies}
    models=rows(c/'native330.csv')
    assert len(models)==len(bykey)==330
    assert {x['imageId'] for x in rows(c/'shared-PBR.csv')}<=ids
    image=rows(d/'images168.csv')
    assert digest((d/'images168.csv').read_bytes())=='3f80360f9fb915c0b8f73778bb94b16be384b1c286571934f72942d952d207a1'
    assert digest((c/'native330.csv').read_bytes())=='fc1d1c74f50a720f16fea09aa54bec3dd05c2b5636029071e33e3f5bbc76d180'
    assert digest((b/'ledger/resources.csv').read_bytes())=='530b9312d602ee446fda44e6e1a4491289e8b7b1137a9f65d1fe586551f6bc33'
    bucket={}
    proposals=[]
    used=set()
    def verify(path,expected):
        blob=path.read_bytes()
        assert digest(blob)==expected,path
        return blob
    def add(stage,kind,key,root,path,sha,mesh,policy):
        assert sha not in used,(key,sha)
        used.add(sha)
        base={'A03':a3,'B':b}[root]
        blob=verify(base/path,sha)
        assert len(blob)<20_000_000
        if mesh:
            assert blob[:4]==b'glTF'
            gltf=json.loads(blob[20:20+struct.unpack_from('<I',blob,12)[0]])
            assert not gltf.get('images') and len(gltf['meshes'])==mesh,(key,len(gltf['meshes']),mesh)
            assert not any(x.get('uri') for x in gltf.get('buffers',[])),key
            assert sum('mesh' in n for n in gltf['nodes'])==mesh,key
        else:
            assert blob[:8]==b'\x89PNG\r\n\x1a\n' and max(struct.unpack_from('>II',blob,16))<8000
        proposals.append(dict(batch=stage,area=kind,key=key,source=root+'/'+path,sha256=sha,bytes=len(blob),models=int(mesh>0),
            meshes=mesh,images=int(mesh==0),dependency=policy,owner=11384580889,universe=10785089729,place=134180887388155,
            expectedPrice=0,privacy='Private Container + Restricted Mesh' if mesh else 'Restricted Image',
            status='NOT_REQUESTED' if stage=='HOLD' else 'PENDING_RIGHTS_AND_APPROVAL'))
    world=rows(b/'ledger/resources.csv')
    parts=collections.defaultdict(list)
    for r in world:
        verify(b/r['nativeFile'],r['nativeSHA'])
        if r['assetId']:
            assert r['assetId'] in ids
            if r['kind']=='Mesh':
                assert r['modelId'] in ids and any(x['assetId']==r['assetId'] and x['parent']==r['modelId'] for x in old)
            else: assert r['modelId'] in ('','None')
            continue
        if r['kind']=='Mesh':
            parts[r['containerSHA256']].append(r['childName'])
        else:
            add('01' if r['stage']=='start' else '02','WorldMap',r['firstUse'], 'B',r['nativeFile'],r['nativeSHA'],0,'World bindings by hash')
    for r in rows(b/'ledger/containers.csv'):
        children=parts.pop(r['sha256'])
        blob=verify(b/'multi'/r['file'],r['sha256'])
        data=json.loads(blob[20:20+struct.unpack_from('<I',blob,12)[0]])
        assert Counter(n['name'] for n in data['nodes'] if 'mesh' in n)==Counter(children)
        assert len(set(children))==int(r['parts'])
        add('01' if r['stage']=='start' else '02','WorldGroup',r['file'],'B','multi/'+r['file'],r['sha256'],len(children),'resources.csv childName + placements.csv')
    assert not parts
    for r in models:
        id=r['contentId']
        key=id+'/'+r['lod']
        dep=bykey[key]
        h=r['nativeSha256']
        assert dep['nativeSHA256']==h
        path='files/'+h+'.glb'
        verify(a3/path,h)
        stage='01' if r['batch'] in {'C04','B01','B02','B03','B04'} or id in {'ENEMY-RUNNER','ENEMY-BRUTE'} else ('03' if r['batch']=='B08' else '02')
        assert bucket.setdefault(id,stage)==stage
        if r['decision']=='REUSE_ONLY':
            assert r['meshId'] in ids and r['modelId'] in ids
            continue
        if r['decision']=='HOLD_DISPLAY':stage='HOLD'
        add(stage,'Product',key,'A03',path,h,1,dep['materialPolicy']+' / '+dep['jointDependency'])
    assert len(bucket)==165
    assert set(bucket)=={r['key'].split('/')[1] for r in image if r['key'].startswith('DetailPlates/')}
    for r in image:
        h=r['fileSHA256']
        path='files/'+h+'.png'
        verify(a3/path,h)
        if r['nativeId']:assert r['nativeId'] in ids
        if r['decision'] in ('EXACT','SAME_RGBA'):continue
        name=r['key'].split('/')[1]
        add(bucket.get(name,'01'),'UI',r['key'],'A03',path,h,0,'keep old Page1 only for two proven crops' if name=='Page1' else '128px cell or 512px detail')
    for x in json.loads((a3/'with-survivors.json').read_text())['survivors']:
        if not x['registered']:
            add('HOLD','Survivor',x['key'],'A03','files/'+x['geometry']+'.glb',x['geometry'],x['meshes'],'R6/R15 wear and bind validation required')
    summary={}
    for stage in ('01','02','03','HOLD'):
        records=sorted((r for r in proposals if r['batch']==stage),key=lambda r:(r['area'],r['key']))
        f=out/(stage+'.csv')
        save(f,records)
        s={k:sum(r[k] for r in records) for k in ['models','meshes','images','bytes']}
        summary[stage]={**s,'files':len(records),'resources':s['models']+s['meshes']+s['images'],'areas':dict(Counter(r['area'] for r in records)),'sha256':digest(f.read_bytes())}
    assert len(proposals)==565 and sum(x['resources'] for x in summary.values())==1805,summary
    (out/'batches.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(summary)
if __name__=='__main__':main(*map(Path,sys.argv[1:]))
