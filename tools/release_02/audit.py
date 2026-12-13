"""Reconcile immutable submission attempts and positive evidence. Never grant access or call a service."""
import csv,json,sys
from pathlib import Path
from collections import Counter
from guard import read,LOCK,sha
HERE=Path(__file__).resolve().parent

def parse(p):return json.loads(p.read_text())
def validate(obj,uid,kind):
    assert obj['assetId']==uid and obj['path']=='assets/'+uid and obj['assetType']==kind,(uid,kind)
    assert obj['creationContext']['creator']=={'userId':'11384580889'}
    assert obj['creationContext'].get('expectedPrice',0)==0 and obj['state']=='Active'
    return obj.get('moderationResult',{}).get('moderationState','Unknown')

def reconcile(reg,op,out):
    if not __debug__:raise ValueError('Assertions required')
    out.mkdir(exist_ok=True,parents=True)
    priv={}
    for p in op.glob('*-privacy.json'):
        for asset,val in parse(p).items():
            assert priv.get(asset,val)==val
            priv[asset]=val
    exceptions=read(HERE/'crosslinks.csv')
    allowed={(e['mesh'],int(e['row']),e['part'],e['op'],e['model'],e['sha256']) for e in exceptions}
    prev=read(reg/'existing70.csv')
    assert len(prev)==len({r['assetId'] for r in prev})==70
    used={r['assetId'] for r in prev}
    operations={r['operationId'] for r in prev}
    world={r['childName']:r for r in read(reg/'world/resources.csv') if r['childName']}
    prods=parse(HERE/'c/products.json')['parts']
    files=[]; resources=[]; shapes=[]; alerts=[];unknown=[]
    for batch in LOCK:
        p=reg/(batch+'.csv')
        assert sha(p.read_bytes())==LOCK[batch]
        for i,row in enumerate(read(p),1):
            key=f'{batch}-{i:03d}'
            target=op/(key+'-op.json')
            entry=dict(batch=batch,row=i,key=row['key'],area=row['area'],sha256=row['sha256'],expected=sum(int(row[k]) for k in ['images','meshes','models']),state='NOT_SENT',operationId='',root='',childMeshes=0)
            files.append(entry)
            if not target.exists():
                if list(op.glob(key+'-request-*.json')):entry['state']='CHECK_JOURNAL'
                continue
            issued=parse(target)
            operation=issued['operationId']
            assert operation and operation not in operations
            operations.add(operation)
            assert issued['path']=='operations/'+operation
            req=parse(sorted(op.glob(key+'-request-*.json'))[-1])
            assert req['entry']==row and req['manifest']==LOCK[batch]
            assert req['request']['creationContext']=={'creator':{'userId':row['owner']},'expectedPrice':0,'assetPrivacy':'Restricted'}
            entry.update(operationId=operation,state='ISSUED')
            result=op/(key+'-result.json')
            if not result.exists():continue
            r=parse(result)
            assert r['operationId']==operation
            if not r.get('done') or not r.get('response'):
                entry['state']='ERROR' if r.get('error') else 'UNRESOLVED'
                continue
            asset=r['response'];root=asset['assetId']
            kind=req['request']['assetType']
            assert asset['displayName']==req['request']['displayName'] and asset['revisionId']=='1'
            validate(asset,root,kind)
            entry.update(root=root,state='REGISTERED')
            def add(uid,typ,part='',geometry=None):
                if uid in used and not (typ=='Mesh' and row['area']=='WorldGroup' and (uid,i,part,operation,root,row['sha256']) in allowed):
                    alerts.append(key+' duplicate '+uid)
                used.add(uid)
                evidence=op/(key+('-read' if typ!='Mesh' else '-child-'+uid)+'.json')
                if typ=='Mesh':
                    child=op/('mesh-'+uid+'.json')
                    if child.exists():evidence=child
                    elif not evidence.exists():
                        again=list(op.glob('*-child-'+uid+'.json'))
                        if len(again)==1:evidence=again[0]
                newer=sorted(op.glob(evidence.stem+'-refresh*.json'))
                if newer:evidence=newer[-1]
                current=validate(parse(evidence),uid,typ) if evidence.exists() else validate(asset,uid,typ) if typ!='Mesh' else 'Unknown'
                privacy=priv.get(uid,'UNVERIFIED')
                if current not in ('Unknown','Approved','Reviewing','Pending'):alerts.append(key+' moderation '+current)
                if privacy not in ('UNVERIFIED','Private / not distributed' if typ=='Model' else 'Restricted'):alerts.append(key+' privacy '+uid)
                if current=='Unknown':unknown.append([i,uid])
                verified=typ!='Mesh' or evidence.exists()
                resources.append(dict(batch=batch,row=i,key=row['key'],kind=typ,assetId=uid,operationId=operation,creator=row['owner'] if verified else '',scope=row['universe'],place=row['place'],parent=root if typ=='Mesh' else '',part=part,uploadSHA256=row['sha256'],priceCapRobux=0,moderation=current,privacy=privacy,evidence='cloud' if verified else 'detached child only',geometry=geometry if geometry is not None else '',verifiedInPlace=False))
            add(root,kind)
            if kind=='Image':continue
            layout=op/(key+'-shape.json')
            if not layout.exists():
                entry['state']='AWAIT_CHILDREN';continue
            model=parse(layout)
            assert model['asset']==root and not model['attached']
            assert sorted(v['part'] for v in model['parts'])==sorted(req['parts'])
            assert len(model['parts'])==int(row['meshes'])
            entry['childMeshes']=len(model['parts'])
            for v in model['parts']:
                name=v['part']
                if row['area']=='WorldGroup':
                    record=world[name]
                    assert record['containerSHA256']==row['sha256']
                    center=json.loads(record['sampleCenterStuds'])
                    size=json.loads(record['nativeSize'])
                    if record['nativeNode']=='S01-soil-backed':
                        # The pinned GLB adds 0.1 stud of thickness below its specified plane.
                        assert name=='W_a4b663b98ec5dc2dfeef' and size[1]==.1 and json.loads(record['size'])[1]==0
                        center[1]-=size[1]/2
                    joints={}
                else:
                    spec=prods[row['key']]
                    assert spec['sha256']==row['sha256'] and name==spec['part']
                    center,size,joints=spec['center'],spec['size'],spec['rest']
                xyz=[a*b for a,b in zip(center,[-.28,.28,-.28])]
                err=max(abs(a-b) for a,b in zip(v['frame'],xyz+[1,0,0,0,1,0,0,0,1],strict=True))
                delta=max(abs(a-.28*b) for a,b in zip(v['size'],size,strict=True))
                bones=sorted(b['name'] for b in v['bones'])==sorted(joints)
                bones=bones and all(b['part']==(name if b['name']=='Body' else 'Body') for b in v['bones'])
                ok=err<.0001 and delta<.0001 and bones and not v['texture']
                shapes.append(dict(row=i,name=name,mesh=v['mesh'],maxFrameError=err,maxSizeError=delta,rig=bones,ok=ok))
                if not ok:alerts.append(key+' import geometry '+name)
                add(v['mesh'],'Mesh',name,ok)
    for name,rows in [('rows',files),('registered',resources),('shapes',shapes)]:
        with (out/(name+'.csv')).open('w',encoding='utf-8-sig',newline='') as f:
            if not rows:continue
            w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
    unique={r['assetId']:r for r in resources}
    report=dict(files=Counter(x['state'] for x in files),resourceReferences=len(resources),distinctResources=len(unique),kinds=Counter(x['kind'] for x in unique.values()),moderation=Counter(x['moderation'] for x in unique.values()),privacy=Counter(x['privacy'] for x in unique.values()),alerts=alerts,verifiedInPlace=0,previousResources=70)
    (out/'audit.json').write_text(json.dumps(report,indent=2))
    (out/'unread.json').write_text(json.dumps(unknown))
    print(str(report)[:650])
    if alerts:raise ValueError('review discrepancies before proceeding')
if __name__=='__main__':reconcile(*map(Path,sys.argv[1:]))
