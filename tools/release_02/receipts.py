"""Build an offline import ledger only from the correlated receipts and detached DEV loads."""
from audit import parse,reconcile
from guard import read,sha
from pathlib import Path
import sys,json,collections

def verify_rig(part,spec):
    rest=spec['rest']
    if not rest:
        assert part['bones']==[]
        return 0
    assert len(rest)==len(part['bones'])==6
    max_err=0.
    for bone in part['bones']:
        name=bone['name']
        assert bone['part']==(part['part'] if name=='Body' else 'Body')
        if name=='Body':
            xyz=[(a-b)*c for a,b,c in zip(rest[name],spec['center'],[-.28,.28,-.28],strict=True)]
            rotation=[-1,0,0,0,1,0,0,0,-1]
        else:
            xyz=[(a-b)*.28 for a,b in zip(rest[name],rest['Body'],strict=True)]
            rotation=[1,0,0,0,1,0,0,0,1]
        max_err=max(max_err,max(abs(a-b)for a,b in zip(bone['frame'],xyz+rotation,strict=True)))
    return max_err

def main(reg,operations,evidence):
    if not __debug__:raise ValueError('checks disabled')
    report=evidence/'registration'
    reconcile(reg,operations,report)
    specs=parse(Path(__file__).parent/'c/products.json')['parts']
    old={r['assetId'] for r in read(reg/'existing70.csv')}
    rows=read(report/'registered.csv')
    assert all(r['batch']=='01' for r in rows)
    ids={r['assetId'] for r in rows}
    fetched={}
    errors=[]
    for file in sorted(evidence.glob('preload-*.json')):
        env=parse(file)
        assert env['place']=='134180887388155' and env['universe']=='10785089729' and env['studio'] is True
        for e in env['results']:
            if not e['ok'] or e['status']!='Success':
                errors.append([file.name,e['id'],e.get('status','TIMEOUT')]);continue
            if e['id'] in old:continue
            assert e['id'] in ids
            fetched[e['id']]=e
    confirmed=[];pending=[];rigs=[];modes=collections.Counter()
    for r in rows:
        h=r['assetId']
        f=operations/f"01-{int(r['row']):03d}-shape.json"
        approved=r['moderation']=='Approved' and r['creator']=='11384580889'
        private=r['privacy']==('Private / not distributed' if r['kind']=='Model' else 'Restricted')
        row={k:r[k] for k in ('key','kind','part','assetId','operationId','parent','uploadSHA256','creator','scope','place','moderation','privacy')}
        if r['kind']=='Model':
            row['privacy']='Private'
            ok=f.exists() and parse(f)['asset']==h and parse(f)['attached'] is False
        else:
            sample=fetched.get(h)
            ok=sample is not None and sample['kind']==r['kind']
            if r['kind']=='Mesh':
                model=parse(f)
                p,=[a for a in model['parts'] if a['mesh']==h and a['part']==r['part']]
                if ok:assert max(abs(a-b) for a,b in zip(p['size'],sample['size'],strict=True))<1e-4,(h,r['key'])
                assert model['asset']==row['parent'] and r['geometry']=='True'
                if p['bones']:
                    err=verify_rig(p,specs[r['key']])
                    rigs.append(dict(key=r['key'],mesh=h,parent=row['parent'],count=6,frameError=err))
                    assert err<1e-4,(h,err)
                # Check of imported pivot/size only. Visual yaw and in-scene occlusion remain separate QA.
                row.update(pivotVerified=True,sizeVerified=True)
        if approved and private and ok:
            row.update(verifiedInPlace=True,priceCapRobux=0)
            confirmed.append(row)
            modes[r['kind']]+=1
        else:pending.append([h,r['kind'],approved,private,ok])
    reportdoc=dict(context='Detached loading only, in owner DEV Studio Play. No display or published client assertion.',
        attemptsFailed=errors,actualDistinctClientFetches=len(fetched),confirmedReferences=modes,
        confirmedUnique=len({r['assetId'] for r in confirmed}),pending=pending,rigs=rigs,
        published=False,eligible=len(confirmed)==690 and len(ids)==683 and not pending)
    (report/'runtime.json').write_text(json.dumps(reportdoc,indent=2)+'\n')
    if reportdoc['eligible']:
        content=json.dumps(dict(assets=confirmed),sort_keys=True,indent=2)+'\n'
        file=report/'candidate-01.json'
        if file.exists():
            assert file.read_text()==content
        else:
            with file.open('x') as stream:stream.write(content)
        print('candidate digest',sha(file.read_bytes()))
    print('detached',len(fetched),'confirmed',modes,'pending',len(pending),'rigs',len(rigs))
if __name__=='__main__':main(*map(Path,sys.argv[1:]))
