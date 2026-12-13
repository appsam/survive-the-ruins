"""ART-PRODUCT-04 offline input gate. No network, uploads or token handling."""
import hashlib, json, csv, struct, sys, zipfile
from pathlib import Path
from collections import Counter

OWNER="11384580889"
UNIVERSE="10785089729"
PLACE="134180887388155"
CSV="b4f03f5d9b81d4b697d7ac924505f456c431c1995e09e480c6ca91af817daa03"
ROOT="ababf18726318db5b4a5db663d3e7282c44f5b66429095daf2b11d60294e470b"
PIN="774421781c93977e7b58469c789da45174e8190f"
def obj(path):return json.loads(path.read_bytes())
def digest(data):return hashlib.sha256(data).hexdigest()
def frozen(a03, out):
    if not __debug__:raise ValueError("validation required")
    u=obj(out/'backup/universe-before.json')
    assert u["user"]=="users/"+OWNER and u["visibility"]=="PRIVATE" and u["rootPlace"]==f"universes/{UNIVERSE}/places/{PLACE}"
    v=obj(out/'backup/published-v4.json')
    assert v['path']==f'assets/{PLACE}/versions/4' and v['published'] and v['creationContext']['creator']=={'userId':OWNER}
    dash=obj(out/'evidence/dashboard.json')
    assert dash['newImagesDecalsMeshesRestricted'] and dash['owner']=='hochoru12'
    assert dash['collaboration']=='공동 작업자 없음' and dash['earlyTesters']=='얼리 테스터 없음'
    z=a03/'ART-PRODUCT-03-REVIEW.zip'
    assert digest(z.read_bytes())==ROOT
    folder=a03/'review/registration'
    registry=folder/'first-only.csv'
    assert digest(registry.read_bytes())==CSV
    entries=list(csv.DictReader(registry.open()))
    assert len(entries)==len(set(v['sha256'] for v in entries))==21
    assert Counter(i['kind'] for i in entries)=={'Image':7,'Mesh':14}
    uses=list(csv.DictReader((folder/'uses.csv').open()))
    items=[]
    with zipfile.ZipFile(z) as base:
        assert base.read('registration/first-only.csv')==registry.read_bytes()
        old=json.loads(base.read('registry/previous/pilot35.json'))
        assert len({r['assetId'] for r in old})==35
        assert {r["uploadSHA256"] for r in old}.isdisjoint({r["sha256"] for r in entries})
        for i,e in enumerate(entries,1):
            f=folder/'proposed'/e['file']
            data=f.read_bytes()
            assert f.name==e['sha256']+f.suffix and digest(data)==e['sha256']
            assert data==base.read('registration/proposed/'+f.name)==(a03/'registration/files'/f.name).read_bytes()
            assert len(data)==int(e['bytes'])<20000000 and e['costCap']=='0' and e['registered']=='False'
            model=e['kind']=='Mesh'
            key=e['first']
            if model:
                assert f.suffix=='.glb' and data[:4]==b'glTF' and struct.unpack_from('<I',data,8)[0]==len(data)
                gltf=json.loads(data[20:20+struct.unpack_from('<I',data,12)[0]])
                assert len(gltf['meshes'])==len(gltf['meshes'][0]['primitives'])==1 and not gltf.get('images') and not gltf.get('textures')
                assert not any('uri' in b for b in gltf['buffers'])
                assert len(gltf.get('skins',[]))==int(key.startswith('ENEMY-WALKER'))
                if gltf.get('skins'):assert len(gltf['skins'][0]['joints'])==6
            else:
                assert f.suffix=='.png' and data[:8]==b'\x89PNG\r\n\x1a\n'
            label=key.replace('/',' ').replace('Optimized','Near')
            if key.startswith('material/'):
                role=next(x['role'] for x in uses if x['sha256']==e['sha256'])
                label='District '+role
            context={'creator':{'userId':OWNER},'expectedPrice':0}
            if not model:context['assetPrivacy']='Restricted'
            items.append(dict(order=i,key=key,file=f.name,sha256=e['sha256'],size=len(data),
              meshChildren=int(model),universe=UNIVERSE,place=PLACE,request=dict(assetType='Model' if model else 'Image',
              displayName='STR A04 '+label,description='Private Survive the Ruins DEV review',creationContext=context)))
    assert len(set(v['request']['displayName'] for v in items))==21
    assert sum(v['size'] for v in items)==4090606
    return items
if __name__=='__main__':
    print(json.dumps(frozen(*map(Path,sys.argv[1:]))))
