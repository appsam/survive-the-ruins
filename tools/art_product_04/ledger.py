"""Offline, fail-closed reconciliation of A03's 21 approved inputs and A04 receipts."""
import json,csv,sys
from pathlib import Path
from approved import frozen, OWNER,UNIVERSE,PLACE,obj,digest

BONES={'Body','Head','ArmL','ArmR','Left','Right'}
DARK={'FAC-06':[98,69,46],'FAC-14':[133,144,137],'TOOL-07':[67,96,99]}
def rows(a03,j):
    ledger=j/'ledger'
    private=obj(ledger/'privacy.json')
    items=frozen(a03,j)
    assert items==obj(ledger/'inputs.json')
    assert digest((a03/'review/registry/D/all165.csv').read_bytes())=='7748c8f14929a0bed97eedcb589071d2c606be71ed49cd1431bc61a2882a8e13'
    usage={x['key']:x for x in csv.DictReader((a03/'registration/uses.csv').open())}
    prior=obj(a03/'review/registry/previous/pilot35.json')
    seen={e['assetId'] for e in prior}
    operations={e['operationId'] for e in prior}
    assert len(seen)==35 and len(operations)==17
    issued=[]
    for item in items:
        i=item['order']
        key=item['key']
        pending=obj(ledger/f'{i}-operation.json')
        request=obj(ledger/f'{i}-try{2 if i==1 else 1}.json')
        assert request==item and request['request']['creationContext']['expectedPrice']==0
        result=obj(ledger/f'{i}-issued.json')
        assert pending['path']==result['path']=='operations/'+result['operationId'] and result['done'] and not result.get('error')
        op=result['operationId']
        assert op not in operations
        operations.add(op)
        assert result['response']['displayName']==request['request']['displayName']
        root=result['response']['assetId']
        for child in range(1+item['meshChildren']):
            a=obj(ledger/f'{i}{"-child" if child else ""}-verified.json')
            uid=a['assetId']
            kind='Mesh' if child else request['request']['assetType']
            assert uid.isdecimal() and uid not in seen and a['assetType']==kind
            assert a['state']=='Active' and a['moderationResult']['moderationState']=='Approved'
            assert a['creationContext']['creator']=={'userId':OWNER}
            assert a['creationContext'].get('expectedPrice',0)==0
            assert private[uid]==('Private / not distributed' if kind=='Model' else 'Restricted')
            seen.add(uid)
            details={}
            if child:
                s=obj(ledger/f'{i}-shape.json')
                assert s['asset']==root and s['mesh']==uid and s['total']==1 and not s['attached']
                expectedClasses=({'Model':1,'MeshPart':1,'AnimationController':1,'CFrameValue':27,'Folder':1,'Bone':6}
                                 if key.startswith('ENEMY-WALKER/') else {'Model':2,'MeshPart':1})
                assert s['classes']==expectedClasses,(key,s['classes'])
                names=[x['name'] for x in s['bones']]
                assert len(names)==len(set(names)) and set(names)==(BONES if key.startswith('ENEMY-WALKER/') else set())
                if names:assert all(x['part']==('ENEMY-WALKER' if x['name']=='Body' else 'Body') for x in s['bones'])
                assert usage[key]['sha256']==item['sha256']
                details={'name':s['part'],'bindings':usage[key],'bones':names}
            else:
                assert uid==root and a['revisionId']==result['response']['revisionId']
                assert a['displayName']==request['request']['displayName']
            issued.append(dict(key=key,sourceOrder=i,assetId=uid,kind=kind,creator=OWNER,scope=UNIVERSE,place=PLACE,
                parent=root if child else None,operationId=op,uploadSHA256=item['sha256'],
                moderation='Approved',privacy=private[uid],revision=a['revisionId'],priceCapRobux=0,
                costBasis='Creation accepted with expectedPrice=0. No separate billing receipt.',
                explicitGrant=False,details=details))
    assert len(seen)==70 and len(operations)==38 and len(issued)==35 and set(private)=={e['assetId'] for e in issued}
    return dict(prior=prior,new=issued,registered=len(seen),operations=len(operations),render=len([e for e in issued+prior if e['kind']!='Model']))
if __name__=='__main__':
    print(json.dumps(rows(*map(Path,sys.argv[1:])),ensure_ascii=False,indent=2))
