"""Enumerate the actual assembled districts and final UI. Offline files only.
No keys, network, writes to the product, or approval flags.
"""
from pathlib import Path
import json,csv,sys,struct,base64,zlib
from compression import zstd
from collections import Counter
from xml.etree import ElementTree as ET
from build import HERE, children, name, value, digest, read
sys.path.insert(0,str(HERE.parent/'art_pilot_01'))
from pilot_inputs import environment,art_mesh,glb_read,glb_write

def png(w,h,raw):
    assert len(raw)==w*h*4 and max(w,h)<8000
    def chunk(k,v):
        return struct.pack('>I',len(v))+k+v+struct.pack('>I',zlib.crc32(k+v))
    scan=b''.join(b'\0'+raw[n:n+w*4] for n in range(0,len(raw),w*4))
    return (bytes.fromhex('89504e470d0a1a0a')+chunk(b'IHDR',struct.pack('>2I5B',w,h,8,6,0,0,0))+
            chunk(b'IDAT',zlib.compress(scan,4))+chunk(b'IEND',b''))

def decode(f):
    pieces={int(name(i)):value(i) for i in f.findall('Item') if name(i).isdigit()}
    return zstd.decompress(base64.b64decode(''.join(pieces[n] for n in sorted(pieces))))

def ui(group):
    lines=sorted([i for i in group.findall("Item") if i.get('class')=='StringValue'],key=name)
    raw=zstd.decompress(b''.join(base64.b64decode(value(i)) for i in lines))
    w,h=struct.unpack_from('<HH',raw)
    return w,h,raw[4:]

def run(normal,catalog,pilot,out):
    if not __debug__: raise ValueError('validation required')
    dest=out/'files'
    dest.mkdir(parents=True,exist_ok=True)
    old=json.loads((pilot/'evidence/resources.json').read_bytes())
    assert len(old)==35
    reuse={v['key']:v for v in old if v['kind'] in ('Image','Mesh')}
    m={name(o):o for o in ET.parse(normal).iter('Item')}
    pack=children(m['Art02Geometry'])
    pool=children(pack['DistrictPool'])
    shapes=children(pool['Shapes'])
    ix=json.loads(value(pool['Index']))
    rawImages=children(pack['Images'])
    more=children(pool['Images'])
    catalog=read(catalog/'catalog165.csv')
    prio=set('FAC-01 FAC-02 FAC-05 FAC-06 FAC-14 FAC-17 FAC-19 FAC-20 BOT-01 TOOL-01 TOOL-02 TOOL-05 TOOL-07 MELEE-08 MELEE-09 ENEMY-WALKER ENEMY-RUNNER MAT-01 MAT-03'.split())
    # Identical payloads may be shared. Keep pivots, LOD, binding and materials per use.
    uses=[]
    files={}
    def track(kind,key,b,early,owner='',channels='',pivot='',reuseKey='',role=''):
        sha=digest(b)
        ext='.png' if kind=='Image' else '.glb'
        file=sha+ext
        assert len(b)<20_000_000
        if sha not in files:
            (dest/file).write_bytes(b)
            files[sha]=dict(file=file,sha256=sha,bytes=len(b),kind=kind,first=key,early=False,uses=0,reuseKey='',
                rights='PENDING',costCap=0,registered=False)
        r=files[sha]
        r['early'] |= early
        r['uses']+=1
        if reuseKey:
            assert reuseKey in reuse and reuse[reuseKey]['kind']==kind
            r.update(reuseKey=reuseKey,rights='PILOT_ONLY',registered=True)
        uses.append(dict(kind=kind,key=key,sha256=sha,owner=owner,material=channels,pivot=pivot,role=role))
        return sha
    imageIds={}
    def materials(key,material,early):
        r={}
        for role,h in ix['blocks'][key]['materials'][material].items():
            if h not in imageIds:
                meta=ix['images'][h]
                src=meta.get('id')
                b=decode(rawImages[src] if src else more[h])
                prior='pbr.S01.'+src if src in ('I13','I14','I15','I16') else ''
                imageIds[h]=track('Image','material/'+h,png(meta['w'],meta['h'],b),early,key,role=role,reuseKey=prior)
            if early: files[imageIds[h]]['early']=True
            r[role]=imageIds[h]
        return json.dumps(r,sort_keys=True)
    groupIndex={}
    def group(key,lod,i,row,data):
        off=row['offset']
        raw=data[off:off+32*row['nv']+12*row['nf']]
        assert len(raw)==32*row['nv']+12*row['nf']
        h=digest(raw)
        if h not in groupIndex:
            path=out/'temporary.glb'
            environment(dict(row,offset=0),raw,path)
            doc,buf=glb_read(path)
            doc['nodes'][0]['name']='District-'+h[:16]
            glb_write(path,doc,buf)
            groupIndex[h]=path.read_bytes()
            path.unlink()
        early=key in ('S01','S02')
        dependencies=materials(key,row['mat'],early)
        prior=''
        if key=='S01' and lod=='Optimized' and i==94:
            assert row['owner']=='S01-BL04' and row['layer']=='FrontWall'
            prior='district.S01.near.094'
        track('Mesh',f'{key}/{lod}/{i:03}',groupIndex[h],early,row['owner'],dependencies,row['center'],prior,row['layer'])
    for key in sorted(ix['blocks'],key=lambda k:(k[0]!='S',k)):
        for lod in ['Optimized','Distant']:
            single=key=='S01'
            plan=json.loads(value(children(pack[lod])['Manifest'] if single else pool[key+lod]))
            data=decode(pack[lod]) if single else None
            for i,row in enumerate(plan,1):
                group(key,lod,i,row,data if single else decode(shapes[row['asset']]))
    bridge=pack['Bridge03']
    group('S01','Bridge',1,json.loads(value(children(bridge)['Manifest'])),decode(bridge))
    assert sum(u['kind']=='Mesh' for u in uses)==2209
    for key,r in sorted(catalog.items()):
        for lod in ('LOD0','LOD1'):
            path=Path(r['folder'])/r[lod]
            assert digest(path.read_bytes())==r[lod+'_SHA256']
            target=out/'temporary.glb'
            art_mesh(path,target)
            doc,buf=glb_read(target)
            assert 'images' not in doc and 'animations' not in doc
            assert sum(len(n['primitives']) for n in doc['meshes'])==1
            reg='model.'+key+'.'+lod
            track('Mesh',key+'/'+lod,target.read_bytes(),key in prio,r['batch'],'PILOT_PRODUCT_SHARED_5',
                'local origin',reg if reg in reuse else '', 'DISPLAY_ONLY' if key.startswith('THEME-') else 'GAME')
            target.unlink()
    for label in ['FieldPlates','DetailPlates']:
        for k,o in sorted(children(m[label]).items()):
            w,h,p=ui(o)
            assert (w,h)==((1024,640 if k=='Page3' else 1024) if label=='FieldPlates' else (512,512))
            oldKey='ui.detail.'+k if k in ('FAC-01','BOT-01') else ''
            track('Image',label+'/'+k,png(w,h,p),label=='FieldPlates' or k in prio,label,reuseKey=oldKey)
    def write(key,records):
        with (out/key).open('w',newline='') as f:
            writer=csv.DictWriter(f,fieldnames=list(records[0]))
            writer.writeheader();writer.writerows(records)
    write('uses.csv',uses)
    write('unique.csv',list(files.values()))
    def estimate(first):
        candidates=[r for r in files.values() if not r['reuseKey'] and (not first or r['early'])]
        if first: write('approval.csv',candidates)
        types=Counter(r['kind'] for r in candidates)
        return dict(files=len(candidates),mesh=types['Mesh'],container=types['Mesh'],image=types['Image'],
                    resources=len(candidates)+types['Mesh'],bytes=sum(i['bytes'] for i in candidates))
    report=dict(sha=digest(normal.read_bytes()),uses=len(uses),districtGeometry=len(groupIndex),
                districtImages=len(imageIds),modelIds=len(catalog),registeredInventory=len(old),
                first=estimate(True),all=estimate(False),early=sorted(prio),reuse=[r['reuseKey'] for r in files.values() if r['reuseKey']],
                upload=False,ownerRightsVerifiedForNew=False,cloudWrite=False)
    (out/'counts.json').write_text(json.dumps(report,indent=2))
    print(report)
if __name__=='__main__':run(*map(Path,sys.argv[1:]))
