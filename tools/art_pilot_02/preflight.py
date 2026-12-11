"""Offline check of all frozen source files and all 17 proposed upload units. Reads no browser data."""
import argparse, csv, hashlib, json, subprocess, sys
from pathlib import Path
from build import REV,sha
def verify(repo,ready,pilot,dest):
    raw=(pilot/'manifest.json').read_bytes()
    for n in ['manifest.json','registration.csv','approval-template.json']:
        assert (pilot/n).read_bytes()==subprocess.check_output(['git','-C',repo,'show',REV+':tools/art_pilot_01/ledger/'+n])
    units=json.loads(raw)['units']
    certs=json.loads((pilot/'approval-template.json').read_bytes())
    assert len(units)==17 and len(certs)==31
    checked=json.loads(subprocess.check_output([sys.executable,'-B',repo/'tools/art_pilot_01/check_inputs.py',pilot]))
    total=0; links=[]
    for item in units:
        assert sha((ready/item['logicalSource']).read_bytes())==item['sourceSHA256']
        assert sha((pilot/item['file']).read_bytes())==item['uploadSHA256']
        keys=sorted(k for k in certs if k==item['key'] or k.startswith(item['key']+'/'))
        assert len(keys)==item['expectedIDs']
        for key in keys:
            assert certs[key]['kind']==item['kind']
            assert not any(v for k,v in certs[key].items() if k!='kind')
            links.append([key,item['file'],item['kind'],item['uploadSHA256'],item['logicalSource'],item['sourceSHA256'],
                          item['steward'],json.dumps(item.get('channels',{}),sort_keys=True),'Restricted','PENDING','UNVERIFIED','','','',''])
        total+=len(keys)
    assert total==31
    dest.mkdir(exist_ok=True,parents=True)
    with (dest/'bindings.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.writer(f)
        writer.writerow(['key','candidate','kind','candidateSHA256','source','sourceSHA256','steward','requiredChannels','requestedPrivacy','legalClearance','quote','approvedOwner','approvedUniverse','granted','assetId'])
        writer.writerows(links)
    checked.update(sourceHashes=len(units),referenceRevision=REV,expectedResourceKeys=total,approvalVerified=False)
    (dest/'preflight.json').write_text(json.dumps(checked,indent=2)+'\n')
    print(checked)
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for name in ('repo','ready','pilot','dest'):p.add_argument('--'+name,type=Path,required=True)
    c=p.parse_args();verify(c.repo,c.ready,c.pilot,c.dest)
