"""Cross-check the final normal XML against the authoritative data and Studio observations."""
import json,csv,sys,math
from pathlib import Path
import xml.etree.ElementTree as ET
from build import LOCK, children, digest, name, read, src
from verify import world,authority,scripts,load,readcsv

def verify(base,place,root,s02,c,pilot,evidence):
    assert __debug__ and digest(base.read_bytes())==LOCK['normal']
    t=ET.parse(place)
    previous=ET.parse(base)
    physical=digest(ET.tostring(authority(t)))
    assert physical==digest(ET.tostring(authority(previous)))
    before=scripts(previous)
    after=scripts(t)
    assert before.keys()==after.keys() and len(after)==112
    assert sorted(v[0] for k,v in after.items() if v!=before[k])==['Art02Environment','Atlas','Bootstrap']
    del previous
    blocks=world(t,root,s02)
    data=Path('docs/spec/data')
    ids={row['id'] for row in load(data/'content.json')['definitions']}
    rules=load(data/'rules.json')
    ids.update(row['id'] for row in rules['enemies']+rules['bosses'])
    for p in load(data/'products.json')['passes']:
        b=p.get('benefit',{})
        if isinstance(b,dict) and 'themeId' in b:
            ids.add(b['themeId'])
            ids.update(i+'_'+b['themeId'] for i in b['robotTypes'])
    installed=children(next(i for i in t.iter('Item') if name(i)=='ProductMeshes'))
    catalog=read(c/'catalog165.csv')
    assert ids==installed.keys()==catalog.keys()
    resources=load(pilot/'evidence/resources.json')
    assert len({v['assetId'] for v in resources})==35
    assert all(r['priceCapRobux']==0 for r in resources)
    prior={r['uploadSHA256'] for r in resources}
    assert all(v['sha256'] in prior for v in load(c/'A/channels.json').values())
    origins=0
    for key,r in catalog.items():
        for k in ('LOD0','LOD1','Blender'):
            f=Path(r['folder'])/r[k]
            assert digest(f.read_bytes())==r[k+'_SHA256'],(key,k)
            origins+=1
    poses=load(c/'A/pose_check.json')
    skin=load(c/'A/skin.json')
    nposes=0
    for id,v in skin.items():
        assert len(v['names'])==int(catalog[id]['bones'])==6
        for r in v['lods'].values():
            assert r['unweighted']==r['maxBindDiff']==0
        for k,p in poses[id].items():
            if isinstance(p,dict) and 'maxPoseMatrixDelta' in p:
                assert p['maxPoseMatrixDelta']==0
                nposes+=1
    assert len(skin)==27 and nposes==126
    # The model probe may be from the same model host before the final district-only UV delta.
    ref=ET.parse(place.parents[1]/place.name)
    folders=('MeshLibrary','ProductMeshes','MeshPackets','Catalog','Pilot02','Scene','FieldPlates','DetailPlates')
    for key in folders:
        def subtree(tree):
            from copy import deepcopy
            obj=deepcopy(next(i for i in tree.iter('Item') if name(i)==key))
            for i in obj.iter('Item'): i.attrib.pop('referent',None)
            return digest(ET.tostring(obj))
        assert subtree(t)==subtree(ref),key
    assert after==scripts(ref)
    report=load(evidence/'model-audit.json')
    assert {(v['id'],v['level']) for v in report}=={(k,l) for k in ids for l in ['LOD0','LOD1']}
    bad=[]
    for row in report:
        r=catalog[row['id']]
        if (row.get('source')!=r[row['level']+'_SHA256'] or row.get('lod')!=row['level'] or row['unsafe'] or
            row['bones']!=int(r['bones']) or row['visuals']!=1 or row['bones'] and not row.get('posed')):
            bad.append(row['id'])
    result=dict(sha=digest(place.read_bytes()),base=LOCK['normal'],worldSHA256=physical,blocks=blocks,
                sources=len(after),origins=origins,contentIds=len(ids),posesOffline=nposes,rigsOffline=len(skin),
                sameModelAndArtSources=True,engineChecks=len(report),bad=bad,registeredPreviously=35,
                pbr=sum(bool(i['surfaces']) for i in report),
                colorOnly=sorted({i['id'] for i in report if not i['surfaces']}))
    (evidence/'authority.json').write_text(json.dumps(result,indent=2))
    print({k:v for k,v in result.items() if k!='blocks'})
    assert not bad
if __name__=='__main__':
    if not __debug__: raise ValueError("Do not disable checks")
    verify(*map(Path,sys.argv[1:]))
