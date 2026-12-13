"""Ephemeral assembly test. Never export the temporary Place or its simulated IDs."""
import sys,json,copy,tempfile,subprocess
from xml.etree import ElementTree as ET
from pathlib import Path
from assemble import assemble,mod,HERE,read,sha,pin
from verify import run

def exercise(base,reg,out):
    shared=mod('b/world02_shared.py')['shared_slots']()
    known={key[0]:(v[1],v[2]) for key,v in shared.items()}
    _,_,children,_=mod('b/world02_shared.py')['entries'](reg.parent)
    targets=json.loads((HERE/'c/products.json').read_text())['parts']
    rows=[]
    for i,s in enumerate(read(reg/'01.csv'),1):
        h=s['sha256']
        uid,operation=known.get(h,(str(900000000000+i),'mock-test-'+str(i)))
        common=dict(key=s['key'],assetId=uid,creator=s['owner'],scope=s['universe'],place=s['place'],
             operationId=operation,uploadSHA256=h,priceCapRobux=0,verifiedInPlace=True,moderation='Approved')
        if s['images']=='1':
            rows.append(dict(common,kind='Image',privacy='Restricted'));continue
        rows.append(dict(common,kind='Model',privacy='Private'))
        names=[targets[s['key']]['part']] if s['area']=='Product' else sorted(children[h])
        for index,name in enumerate(names):
            mesh=shared.get((h,name),(str(910000000000+len(rows)),))[0]
            child=dict(common,kind='Mesh',privacy='Restricted',parent=uid,part=name,sizeVerified=True,pivotVerified=True)
            child['assetId']=mesh
            rows.append(child)
    def encoded(x):return json.dumps(dict(assets=x)).encode()
    negative=0
    for what in ('missing','dupID','dupOp','mismatch','extra','unknown','parentMismatch','unsigned'):
        bad=copy.deepcopy(rows)
        if what=='missing':bad.pop()
        elif what=='dupID':bad[1]['assetId']=bad[0]['assetId']
        elif what=='dupOp':bad[-1]['operationId']=bad[-2]['operationId']
        elif what=='mismatch':bad[1]['key']='different'
        elif what=='extra':bad.append(bad[-1])
        elif what=='unknown':bad[1]['uploadSHA256']='0'*64
        elif what=='parentMismatch':next(x for x in bad if (x['uploadSHA256'],x.get('part')) in shared)['parent']='1000'
        data=encoded(bad)
        try:pin(data,'0'*64 if what=='unsigned' else sha(data),reg)
        except ValueError:negative+=1
        else:raise AssertionError(what)
    with tempfile.TemporaryDirectory() as tmp:
        temp=Path(tmp)
        receipt=temp/'mock.json';receipt.write_bytes(encoded(rows))
        place=temp/'DO-NOT-USE.rbxlx'
        assemble(base,reg,place,receipt,sha(receipt.read_bytes()))
        run(base,place,temp/'traces.json',Path.cwd())
        report=json.loads(place.with_suffix('.json').read_text())
        assert report['newProductSources']==166 and report['UI']['addedFiles']==88 and report['B']['changed']
        assert report['UI']['slots']==126 and report['UI']['details']==86,report['UI']
        nodes=mod('assemble.py')['find'](ET.parse(place).getroot())
        for name in ['Registry','Scope','SourceHashes','PilotBindings']:
            (temp/(name+'.luau')).write_text(nodes[name].text)
        (temp/'test.luau').write_text('''
local b=require("./PilotBindings")
local book=require("./Registry")
local t=book.target
local v,why=require("./Scope").open(book,{creatorType=t.ownerType,creatorId=tonumber(t.ownerId),gameId=tonumber(t.universeId),placeId=tonumber(t.placeId)},require("./SourceHashes"))
assert(v,why)
local slots,details,n=0,0,0
for k in v.rows do n+=1 end
for k,r in b do
 if r.slot then assert(r.rect[3]==128 and r.rect[4]==128 and v.rows[r.slot]);slots+=1 end
 if r.detail then assert(v.rows[r.detail]);details+=1 end
end
print(slots,details,n)
assert(slots==165 and details==90 and n==306)
''')
        subprocess.run(['luau','test.luau'],cwd=temp,check=True)
        summary=dict(testOnly=True,actualNewBindings=0,published=False,resourceReferences=len(rows),
            expectedUnique=len({x['assetId']for x in rows}),negative=negative,modelFiles=report['newProductSources'],
            worldBindings=report['B']['registered'],ui=report['UI']['addedFiles'],slots=165,
            details=90,scriptsCompiled=len(report['scripts']),edits=report['changed'])
        out.write_text(json.dumps(summary,indent=2)+'\n')
        print(summary)

if __name__=='__main__':exercise(*map(Path,sys.argv[1:]))
