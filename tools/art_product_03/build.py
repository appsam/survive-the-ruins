"""Offline assembly on an immutable A02. See README for inputs. No publishing."""
import base64, csv, json, struct, sys, runpy, hashlib
from pathlib import Path
import xml.etree.ElementTree as ET
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'art_product_02'))
from assemble import children, name, item, digest, compact, src

LOCK={
    'normal':'3df69bbb8237f33352428956f2d074226f7fd4fb314f3d9e974171639e90851a',
    'bridge03.py':'ec020df09486021e04e8c92c9a8e54d6945f7af9742fce533aaa476f38205e23',
    'A/Models.rbxmx':'a93a247404534b6af002b4cb1fcbb0103fb1e63ae2d5795a9cee3fcf98197526',
    'A/model-packets.json':'e132db922cebe41549b5b9b8eb205b214b7ed23fdd3872130a2f40bcb9a46b2f',
    'catalog165.csv':'5f58a553d6c5ce06e6f18337376012d57f67321227b0070e1282c43c565b8def',
    'all165.csv':'7748c8f14929a0bed97eedcb589071d2c606be71ed49cd1431bc61a2882a8e13',
    'FieldPlates.rbxmx':'2808190f9f8090400d07de996358502e8da60c648d58229eda17c000bff03849',
    'DetailPlates.rbxmx':'d8e9675e0b2fa33799228925e9ac29f236d205e69c4d4592d78663de967be03c'
}
def value(i):
    return i.findtext("Properties/*[@name='Value']")

def read(file):
    with file.open(encoding='utf-8-sig',newline='') as f:
        rows=list(csv.DictReader(f))
    d={r['contentId']:r for r in rows}
    assert len(rows)==len(d)==165
    return d

def install(m,folder,d):
    products=m['ProductMeshes']
    surface=children(children(m['MeshLibrary'])['HeroSurface04'])['Models']
    models=children(ET.parse(folder/'A/Models.rbxmx').find('Item'))
    index=json.loads((folder/'A/model-packets.json').read_bytes())
    ids=read(folder/'catalog165.csv')
    pictures=read(d/'all165.csv')
    assert ids.keys()==pictures.keys()==children(m['Catalog']).keys()
    assert len({(i['page'],i['x'],i['y']) for i in pictures.values()})==165
    assert len(models)==103 and models.keys()==index.keys()==ids.keys()-children(products).keys()
    assert not models.keys() & children(surface).keys()
    for key,model in models.items():
        surface.append(model)
        marker=item(products,key)
        item(marker,'LocalSurface','C04')
        record=index[key]
        assert record['LOD0']['rest']==record['LOD1']['rest']
        for lod in ('LOD0','LOD1'):
            j=record[lod]
            assert len(j['rest'])==int(ids[key]['bones']) in (0,6)
            parts=children(children(model)[lod])
            data=base64.b64decode(''.join(value(parts[str(n)]) for n in range(len(parts))),validate=True)
            nv,ni=struct.unpack_from('<II',data)
            assert digest(data)==j['packetSha256'] and nv==j['vertices'] and ni==3*j['triangles']
            assert 0<ni and len(data)==20+nv*33+ni*2 and max(struct.unpack_from('<%dH'%ni,data,20+33*nv))<nv
            assert set(data[52:20+33*nv:33]) <= (set(range(1,7)) if j['rest'] else {0})
            assert value(children(model)[lod+'SHA'])==j['glbSha256']
            item(marker,lod,compact(dict(sourceSha256=j['glbSha256'],joints=j['rest'],geometry='')))
    bindings=children(products)
    assert bindings.keys()==ids.keys()
    rows=[]
    for key,row in sorted(ids.items()):
        for lod in ('LOD0','LOD1'):
            info=json.loads(value(children(bindings[key])[lod]))
            assert info['sourceSha256']==row[lod+'_SHA256'],(key,lod)
            assert len(info['joints'])==int(row['bones']),key
            rows.append(dict(id=key,batch=row['batch'],lod=lod,sha=info['sourceSha256'],
                        bones=int(row['bones']),tris=int(row[lod+'tris']),pbr=key in children(surface),
                        presentationOnly=key.startswith('THEME-'),**pictures[key]))
    for label in ('FieldPlates','DetailPlates'):
        old=m[label]
        new=ET.parse(d/'candidate/src/client/art'/(label+'.rbxmx')).find('Item')
        assert name(new)==label and old.get('class')==new.get('class')
        assert children(old).keys()==children(new).keys()
        for x in old.findall('Item'): old.remove(x)
        old.extend(new.findall('Item'))
    return rows

def build(normal,bridge,c,d,target):
    if not __debug__ or target.exists() or target.suffix!='.rbxlx': raise ValueError('fresh XML target required')
    for f,h in LOCK.items():
        path=normal if f=='normal' else (bridge if f.endswith('.py') else d/'candidate/src/client/art' if f.endswith('Plates.rbxmx') else d if f=='all165.csv' else c)/f
        assert digest(path.read_bytes())==h,f
    tree=ET.parse(normal)
    m={name(i):i for i in tree.iter('Item')}
    before={i.get('referent'):digest(src(i).text.encode()) for i in tree.iter('Item') if src(i) is not None}
    rows=install(m,c,d)
    audit=runpy.run_path(str(bridge/'bridge03.py'))['apply'](m['Art02Geometry'])
    extra=bridge.parent/'Details03'
    assert digest((extra/'details03.py').read_bytes())=='b942d094f865949ab19ea2aa3d586b1c745b52de1163acee3716fb3b89e15aa3'
    assert digest((extra/'edits.json').read_bytes())=='bd467ea3c91266ea43ea2f532a0e1a20f4204b368bc8466518dc51f9f545c956'
    audit['details']=runpy.run_path(str(extra/'details03.py'))['apply'](m['Art02Geometry'],bridge)
    edge=bridge.parent/'Edge03/edge03.py'
    assert digest(edge.read_bytes())=='4a9aaad5c8890b99d0fff37f168341dab9fd47b7ec4277601b0ecb051f55fdea'
    audit['edge']=runpy.run_path(str(edge))['apply'](m['Art02Geometry'],bridge)
    src(m['Art02Environment']).text=(HERE/'Districts.client.luau').read_text()
    import tempfile, subprocess
    patches={'Atlas':('art/Atlas.client.luau','64fe8e30aa70f6a9a9ca7298838762f6eca11e596169705732acbb79e62f0319'),
             'Bootstrap':('Bootstrap.client.luau','a8a93794e1872fdf625ca95aeb2c141ec31224cc87eeab588b6789d37a21eb30')}
    assert digest((HERE/'atlas.patch').read_bytes())=='56f5c76ac940eaf51f8fd0fb59ae4c6f808561202f4b7b0fb6c9f488eb21b7b1'
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'src/client'
        (path/'art').mkdir(parents=True)
        for key,(file,_) in patches.items():
            (path/file).write_text(src(m[key]).text)
        subprocess.run(['git','apply','--unidiff-zero',str(HERE/'atlas.patch')],cwd=tmp,check=True)
        for key,(file,sha) in patches.items():
            assert digest((path/file).read_bytes())==sha,key
            src(m[key]).text=(path/file).read_text()
    seen=set()
    for n,i in enumerate(tree.iter('Item')):
        ref=i.attrib.setdefault('referent','AP03_'+str(n))
        assert ref not in seen,ref
        seen.add(ref)
    scripts={i.get('referent'):[name(i),digest(src(i).text.encode())] for i in tree.iter('Item') if src(i) is not None}
    changed=[k for ref,(k,h) in scripts.items() if before[ref]!=h]
    assert len(scripts)==len(before)==112 and set(changed)=={'Art02Environment','Bootstrap','Atlas'}
    target.parent.mkdir(parents=True,exist_ok=True)
    tree.write(target,encoding='utf-8')
    report=dict(assets=LOCK,output=digest(target.read_bytes()),size=target.stat().st_size,
                bridge=audit,scripts=scripts,changed=changed)
    target.with_suffix('.json').write_text(json.dumps(report,indent=2,ensure_ascii=False))
    with target.with_suffix('.csv').open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    print(report['output'],len(rows),changed)

if __name__=='__main__':
    build(*map(Path,sys.argv[1:]))
