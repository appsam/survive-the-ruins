"""Compare the exact, local-space mesh streams. Node translation is verified separately."""
from collections import defaultdict
import json,struct,hashlib
from pathlib import Path
def meshes(path,source_sha):
    raw=path.read_bytes()
    assert hashlib.sha256(raw).hexdigest()==source_sha
    n,typ=struct.unpack_from('<I4s',raw,12)
    assert typ==b'JSON'
    obj=json.loads(raw[20:20+n])
    size,typ=struct.unpack_from('<I4s',raw,20+n)
    assert typ==b'BIN\0'
    buf=memoryview(raw)[28+n:]
    assert len(buf)==size and len(obj['buffers'])==1 and not obj.get('skins') and not obj.get('images')
    def data(a):
        spec=obj['accessors'][a]
        info=obj['bufferViews'][spec['bufferView']]
        start=info.get('byteOffset',0)+spec.get('byteOffset',0)
        form={5125:'I',5123:'H',5126:'f'}[spec['componentType']]
        width={'VEC3':3,'VEC2':2,'SCALAR':1}[spec['type']]
        fmt='<'+form*width
        unit=struct.calcsize(fmt)
        assert info.get('buffer',0)==0 and info.get('byteStride',unit)==unit
        assert 'sparse' not in spec and not spec.get('normalized')
        return buf[start:start+unit*spec['count']].tobytes(),fmt
    for node in obj['nodes']:
        if 'mesh' not in node:continue
        assert not (set(node)-{'name','mesh','translation'})
        prim,=obj['meshes'][node['mesh']]['primitives']
        assert set(prim['attributes'])=={'POSITION','NORMAL','TEXCOORD_0'} and prim.get('mode',4)==4 and 'material' not in prim
        payload={k:data(i) for k,i in {**prim['attributes'],'indices':prim['indices']}.items()}
        hashes={k:hashlib.sha256(fmt.encode()+b'\0'+stream).hexdigest() for k,(stream,fmt) in payload.items()}
        yield node['name'],hashes,payload

def validate(reg,op,native):
    from guard import read
    groups=defaultdict(list)
    for f in sorted(op.glob('01-*-shape.json')):
        row=int(f.name[3:6])
        spec=read(reg/'01.csv')[row-1]
        if spec['area']!='WorldGroup':continue
        children={p['part']:p['mesh'] for p in json.loads(f.read_bytes())['parts']}
        for name,hashes,data in meshes(native/spec['source'][2:],spec['sha256']):
            groups[children[name]].append((row,name,hashes,data))
    collisions={}
    for uid,items in groups.items():
        if len(items)==1:continue
        a=items[0]
        samples=[]
        for row,name,hashes,b in items:
            diff={}
            for k,(stream,fmt) in b.items():
                if hashes[k]!=a[2][k]:
                    old,layout=a[3][k]
                    if len(old)!=len(stream) or layout!=fmt:diff[k]='layout'
                    else:diff[k]=max(abs(x-y) for u,v in zip(struct.iter_unpack(fmt,old),struct.iter_unpack(fmt,stream)) for x,y in zip(u,v))
            samples.append(dict(row=row,name=name,hashes=hashes,deltas=diff))
        collisions[uid]=samples
    return collisions
if __name__=='__main__':
    import sys
    reg,op,native,out=map(Path,sys.argv[1:])
    x=validate(reg,op,native)
    out.write_text(json.dumps(x,indent=2))
    print([(k,[p['deltas'] for p in v[1:]])for k,v in x.items()])
