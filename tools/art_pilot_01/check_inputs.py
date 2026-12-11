"""Verify the pilot's dependencies, glTF payload accessors and per-primitive ID budget offline."""
import argparse, collections, hashlib, json, struct
from pathlib import Path
from pilot_inputs import glb_read,sha

def check(directory):
    manifest=json.loads((directory/'manifest.json').read_text())
    approvals=json.loads((directory/'approval-template.json').read_text())
    rows={r['key']:r for r in manifest['units']};counts=collections.Counter()
    for row in rows.values():
        path=directory/row['file'];assert sha(path)==row['uploadSHA256']
        if row['kind']=='Image':
            assert path.read_bytes()[:8]==b'\x89PNG\r\n\x1a\n';counts['Image']+=1;continue
        doc,buf=glb_read(path)
        assert not doc.get('images') and not doc.get('animations') and not doc.get('textures')
        for view in doc['bufferViews']:
            assert view.get('byteOffset',0)+view['byteLength']<=len(buf)
        for mesh in doc['meshes']:
            for prim in mesh['primitives']:
                assert {'POSITION','NORMAL','TEXCOORD_0'}<=prim['attributes'].keys()
                pos=doc['accessors'][prim['attributes']['POSITION']]
                a=doc['accessors'][prim['indices']];v=doc['bufferViews'][a['bufferView']]
                c={5123:'H',5125:'I',5121:'B'}[a['componentType']];sz=struct.calcsize(c)
                off=v.get('byteOffset',0)+a.get('byteOffset',0)
                ints=struct.unpack_from('<'+str(a['count'])+c,buf,off)
                assert len(ints)%3==0 and min(ints)>=0 and max(ints)<pos['count']
                if row['key']=='model.BOT-01.LOD0':assert {'WEIGHTS_0','JOINTS_0'}<=prim['attributes'].keys() and len(doc['skins'][0]['joints'])==6
                counts['Mesh']+=1
        for k in row['channels'].values():assert rows[k]['kind']=='Image'
    assert dict(counts)=={'Image':13,'Mesh':18} and len(rows)==17
    assert all(not r['enabled'] and not r['permissionVerified'] and not r['assetId'] and not r['ownerId'] and not r['universeId'] for r in approvals.values())
    assert collections.Counter(r['kind']for r in approvals.values())==counts
    return {'fileHashes':len(rows),'geometryPrimitives':counts['Mesh'],'distinctImages':counts['Image'],'openDependencies':0,'enabledRegistrations':0,'actualUploads':0}
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('pilot',type=Path);print(json.dumps(check(p.parse_args().pilot)))
