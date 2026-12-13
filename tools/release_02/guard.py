"""Offline input check. No network, no credential handling. Source rows are one-based."""
from pathlib import Path
import csv,hashlib,json,struct,sys,re
LOCK={'01':'dba8e45cb5d21dfd163bda8cc30ad60ec7789da97f7c26581d1ed430eee5cf04',
'02':'fcd320669327ed813c107f214d288620a3d481aa68e07361e5cdd88124d9dc90',
'03':'6ade5e880451911f52b8863bea54cd02b4fc8dbe26d6c59cd35e686ad653ec73'}
def sha(data):return hashlib.sha256(data).hexdigest()
def read(path):return list(csv.DictReader(path.open(encoding='utf-8-sig')))
def plan(registry,roots,batch,row):
    if not __debug__:raise ValueError('assertions required')
    assert batch in LOCK and row>=1
    manifest=registry/(batch+'.csv')
    assert sha(manifest.read_bytes())==LOCK[batch]
    record=read(manifest)[row-1]
    assert record['batch']==batch and record['expectedPrice']=='0'
    assert [record[k] for k in ('owner','universe','place')]==['11384580889','10785089729','134180887388155']
    h=record['sha256']
    assert h not in {r['sha256'] for r in read(registry/'HOLD.csv')}
    assert h not in {r['uploadSHA256'] for r in read(registry/'existing70.csv')}
    root,path=record['source'].split('/',1)
    permitted=roots[root].resolve(strict=True)
    src=permitted/path
    assert src.resolve(strict=True)==src and src.is_relative_to(permitted) and src.stem==h
    src_data=src.read_bytes()
    assert sha(src_data)==h and len(src_data)==int(record['bytes'])<20_000_000
    context={"creator":{"userId":record["owner"]},"expectedPrice":0,"assetPrivacy":"Restricted"}
    childNames=[]
    if record['models']=='1':
        assert record['images']=='0' and src.suffix=='.glb' and src_data[:4]==b'glTF'
        assert struct.unpack_from('<II',src_data,4)==(2,len(src_data))
        content=json.loads(src_data[20:20+struct.unpack_from('<I',src_data,12)[0]])
        assert not content.get('images') and not content.get('textures') and not any(b.get('uri') for b in content['buffers'])
        assert len(content['meshes'])==int(record['meshes'])>0
        mesh_nodes=[x for x in content['nodes'] if 'mesh' in x]
        assert sorted(n['mesh'] for n in mesh_nodes)==list(range(len(content['meshes'])))
        childNames=[x.get('name','') for x in mesh_nodes]
        if record['area']=='WorldGroup':
            r=registry/'world/resources.csv'
            assert sha(r.read_bytes())=='530b9312d602ee446fda44e6e1a4491289e8b7b1137a9f65d1fe586551f6bc33'
            assert sorted(childNames)==sorted(x['childName'] for x in read(r) if x['containerSHA256']==h)
        else:
            assert record['area']=='Product' and len(mesh_nodes)==1
            if 'SIX_BODY_ROOT' in record['dependency']:
                assert len(content['skins'])==1 and len(content['skins'][0]['joints'])==6
                assert {content['nodes'][i]['name'] for i in content['skins'][0]['joints']}=={'Body','Head','ArmL','ArmR','Left','Right'}
        kind='Model'
    else:
        assert record['images']=='1' and record['meshes']=='0' and src.suffix=='.png'
        assert src_data[:8]==b'\x89PNG\r\n\x1a\n' and max(struct.unpack_from('>II',src_data,16))<8000
        kind='Image'
        context['assetPrivacy']='Restricted'
    label='District' if record['area']=='WorldGroup' else re.sub('[^a-zA-Z0-9 -]',' ',record['key'])[:30]
    request={'assetType':kind,'displayName':f'STR R02 {batch} {row:03d} {label}','description':'Private Survive the Ruins DEV review','creationContext':context}
    return dict(row=row,entry=record,request=request,parts=childNames,source=str(src),manifest=LOCK[batch])
if __name__=='__main__':
    r,a,b,k,n=sys.argv[1:]
    print(json.dumps(plan(Path(r),{'A03':Path(a),'B':Path(b)},k,int(n))))
