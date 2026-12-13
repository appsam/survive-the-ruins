"""Account for survivor multi-part GLBs separately from one-primitive files."""
from pathlib import Path
import sys,json,csv,hashlib
from registration import glb_read, art_mesh

def check(root,ready,pilot):
    prior=json.loads((pilot/'evidence/resources.json').read_bytes())
    keys={i['key']:i for i in prior if i['kind']=='Image'}
    origins={i['key']:i for i in json.loads((ready/'asset-mapping/registry.json').read_bytes())}
    materials=json.loads((ready/'asset-mapping/model-materials.json').read_bytes())
    old={i['key']:i for i in prior if i['kind']=='Model'}
    rows=[]
    for r in materials:
        k=r['key']
        if not k.startswith('survivor.'):continue
        src=ready/origins[k]['source']
        h=hashlib.sha256(src.read_bytes()).hexdigest()
        assert h==origins[k]['sha256']
        channels=r['materials'][0]['channels']
        assert len(channels)==5 and set(channels.values())<=keys.keys()
        temp=root/(k+'.glb')
        art_mesh(src,temp)
        doc,_=glb_read(temp)
        n=sum(len(v['primitives']) for v in doc['meshes'])
        assert n==(15 if 'R15' in k else 6)
        sha=hashlib.sha256(temp.read_bytes()).hexdigest()
        f=root/'files'/(sha+'.glb')
        temp.replace(f)
        if k in old:assert old[k]['sourceSHA256']==h
        rows.append(dict(key=k,source=origins[k]['source'],sourceSHA256=h,geometry=sha,meshes=n,
            newFiles=int(k not in old),newContainers=int(k not in old),newMeshes=n if k not in old else 0,
            registered=k in old,channels=channels))
    assert len(rows)==4 and sum(r['newMeshes'] for r in rows)==27
    with (root/'unique.csv').open() as f:
        entries=list(csv.DictReader(f))
    existing={x['sha256'] for x in entries}
    assert not existing & {x['geometry'] for x in rows}
    assert len({x['geometry'] for x in rows})==4
    allrows=json.loads((root/'counts.json').read_bytes())['all']
    result=dict(survivors=rows,files=allrows['files']+3,mesh=allrows['mesh']+27,
        images=allrows['image'],containers=allrows['container']+3,resources=allrows['resources']+30,
        pilotRetained=len(prior),newPermissions=False,estimated=True,upload=False)
    (root/'with-survivors.json').write_text(json.dumps(result,indent=2))
    print({k:v for k,v in result.items() if k!='survivors'})
if __name__=='__main__':
    if not __debug__:raise ValueError('No optimized mode')
    check(*map(Path,sys.argv[1:]))
