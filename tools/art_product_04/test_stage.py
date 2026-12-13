"""Offline checks against actual owner review exports. Does not contact Roblox."""
from collections import Counter
from pathlib import Path
import json, re, sys, tempfile, shutil
from unittest.mock import patch as substitute
from approved import obj, frozen, digest, OWNER, UNIVERSE, PLACE
from ledger import rows
from assemble04 import stage

FILE="STR-PRODUCT-04-DEV-MEMORY.rbxlx"

def validate(a03,prior,j,product):
    if not __debug__: raise ValueError("assertions must be enabled")
    result=rows(a03,j)
    assert result==obj(j/'evidence/registered.json')
    assert Counter(x['kind'] for x in result['new'])=={'Model':14,'Mesh':14,'Image':7}
    ids={e['assetId'] for e in result['new']+result['prior'] if e['kind']!='Model'}
    assert len(ids)==52
    originals=frozen(a03,j)
    with tempfile.TemporaryDirectory() as td:
        dest=Path(td)/FILE
        stage(a03,prior,j,dest)
        assert digest(dest.read_bytes())==digest(product.read_bytes())
        data=obj(dest.with_suffix('.json'))
        assert data==obj(product.with_suffix('.json'))
        assert len(data['scripts'])==112 and len(data['active'])==11 and len(data['imports'])==14
        assert not data['cloudStore'] and not data['purchases']
        assert (data['owner'],data['universe'],data['place'])==(OWNER,UNIVERSE,PLACE)
        test=Path(td)/'copy'
        shutil.copytree(j/'ledger',test/'ledger')
        def reject(name,modify):
            p=test/'ledger'/name
            saved=p.read_bytes()
            x=json.loads(saved)
            modify(x)
            p.write_text(json.dumps(x))
            try:
                with substitute('ledger.frozen',return_value=originals):
                    rows(a03,test)
            except (AssertionError,ValueError,KeyError):
                return
            finally:
                p.write_bytes(saved)
            raise AssertionError('accepted '+name)
        reject('1-try2.json',lambda x:x['request']['creationContext'].update(expectedPrice=1))
        reject('1-verified.json',lambda x:x['moderationResult'].update(moderationState="Reviewing"))
        reject('1-verified.json',lambda x:x['creationContext']['creator'].update(userId="1"))
        reject('1-issued.json',lambda x:x.update(done=False))
        reject('privacy.json',lambda x:x.update({next(iter(x)):'Open Use'}))
        reject('2-issued.json',lambda x:x.update(operationId=obj(j/'ledger/1-issued.json')['operationId']))
        mesh=next(x['sourceOrder'] for x in result['new'] if x['kind']=='Mesh')
        reject(f'{mesh}-shape.json',lambda x:x.update(total=2))
        walker=next(x['sourceOrder'] for x in result['new'] if x['kind']=='Mesh' and x['key'].startswith('ENEMY-WALKER/'))
        reject(f'{walker}-shape.json',lambda x:x.update(bones=[]))
        with substitute('ledger.frozen',return_value=originals):
            assert rows(a03,test)==result
    view=obj(j/'evidence/studio-final.json')
    assert view['status']=='SOLO_MEMORY_NATIVE' and view['sourceCount']==18 and view['version']==0
    assert view['retainsOld'] and len(view['fronts'])==3 and len(view['models'])==8
    for key,checks in view['models'].items():
        dual=key in data['aliases']
        assert [row['level'] for row in checks]==['LOD0','LOD1' if dual else 'LOD0','LOD0']
        for row in checks:
            assert row['anchored'] and not row['collides']
            assert row['bones']==(6 if key in ('ENEMY-WALKER','BOT-01') else 0)
            assert row['surface']==(key not in {'TOOL-07','FAC-06','FAC-14'})
            if dual:
                alias=data['aliases'][key][row['level']]
                asset=next(x['assetId'] for x in result['new'] if x['kind']=='Mesh' and x['key']==alias)
                assert row['id']=='rbxassetid://'+asset
    for k,v in view['fronts'].items():
        assert v['surface'] and not v['collides']
        if '/' in k:assert v['material']=='REGISTERED_IMAGE_PBR'
    assert set(view['slots'])=={'FAC-01','BOT-01','TOOL-07','TOOL-02'}
    for v in view['slots'].values():
        assert v['size']=='128, 128' and not v['fallback']
        assert all(v[slot].split('//')[-1] in ids for slot in ['atlas','detail'])
    log=(j/'evidence/studio-final.log').read_text()
    assert set(re.findall(r'\[STR04\] fetch rbxassetid://(\d+) true',log))==ids
    assert 'initialized ACTIVE day 1 bag 12 occupied 0' in log
    return dict(xml=data['sha256'],offlineRebuild=True,negativeReceiptsRejected=8,
                inputs=21,new=35,retained=35,studioFetch=len(ids),studioDualLodClones=6,
                studioSlotDetailClones=4,standaloneTestIncluded=False)
if __name__=='__main__':
    print(json.dumps(validate(*map(Path,sys.argv[1:])),indent=2))
