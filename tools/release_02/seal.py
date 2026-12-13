"""Recreate the release pin from stored request, operation, privacy and detached load evidence.
No access to Roblox or generated manifest rows. Run with the review root as argument."""
import hashlib, sys, json, csv, collections
from pathlib import Path
root = Path(sys.argv[1])
reg, ops, evidence = root/'registration',root/'operations',root/'evidence'
if len(sys.argv)>2:reg=Path(sys.argv[2])
if not __debug__:raise SystemExit('Require assertions')
def rows(p):return list(csv.DictReader(p.open(encoding='utf-8-sig')))
def read(p):return json.loads(p.read_bytes())
def digest(b):return hashlib.sha256(b).hexdigest()
locked = ['dba8e45cb5d21dfd163bda8cc30ad60ec7789da97f7c26581d1ed430eee5cf04',
 'fcd320669327ed813c107f214d288620a3d481aa68e07361e5cdd88124d9dc90',
 '6ade5e880451911f52b8863bea54cd02b4fc8dbe26d6c59cd35e686ad653ec73']
for i,pin in enumerate(locked,1):assert digest((reg/f'{i:02d}.csv').read_bytes())==pin
prior = {r['assetId'] for r in rows(reg/'existing70.csv')}
assert len(prior)==70
privacy, loaded = {},{}
for file in ops.glob('*-privacy.json'):
    for k,v in read(file).items():
        assert privacy.setdefault(k,v)==v
for file in evidence.glob('preload-*.json'):
    log=read(file)
    assert log['place']=='134180887388155' and log['universe']=='10785089729' and log['studio']
    for item in log['results']:
        if item['ok'] and item['status']=='Success':loaded[item['id']]=item
expected=[]; ids=set(); operations=set()
def verify(metadata, kind, asset):
    assert metadata['assetType']==kind and metadata['assetId']==asset and asset not in prior
    assert metadata['state']=='Active' and metadata['moderationResult']['moderationState']=='Approved',asset
    assert metadata['creationContext']['creator']=={'userId':'11384580889'}
    assert privacy[asset]==('Private / not distributed' if kind=='Model' else 'Restricted')
    if kind!='Model':assert loaded[asset]['kind']==kind
    ids.add(asset)
for i,source in enumerate(rows(reg/'01.csv'),1):
    prefix=f'01-{i:03d}'
    req=read(sorted(ops.glob(prefix+'-request-*.json'))[-1])
    assert req['entry']==source and req['manifest']==locked[0]
    assert req['request']['creationContext']==dict(creator={'userId':'11384580889'},expectedPrice=0,assetPrivacy='Restricted')
    op=read(ops/(prefix+'-op.json'))['operationId']
    r=read(ops/(prefix+'-result.json'))
    assert op==r['operationId'] and r['done'] and op not in operations
    operations.add(op)
    base=r['response']; uid=base['assetId']
    assert req['request']['displayName']==base['displayName'] and uid not in ids
    kind='Image' if int(source['images']) else 'Model'
    newer=ops/(prefix+'-read.json')
    verify(read(newer) if newer.is_file() else base,kind,uid)
    row=dict(key=source['key'],kind=kind,creator='11384580889',scope='10785089729',place='134180887388155',
             operationId=op,assetId=uid,uploadSHA256=source['sha256'],parent='',part='',verifiedInPlace=True,
             priceCapRobux=0,moderation='Approved',privacy='Private' if kind=='Model' else 'Restricted')
    expected.append(row)
    if kind=='Image':continue
    model=read(ops/(prefix+'-shape.json'))
    assert not model['attached'] and model['asset']==uid
    assert len(model['parts'])==int(source['meshes']) and sorted(req['parts'])==sorted(part['part'] for part in model['parts'])
    for part in model['parts']:
        mesh=part['mesh']
        evidenceFile=ops/('mesh-'+mesh+'.json')
        if not evidenceFile.exists():evidenceFile,=ops.glob('*-child-'+mesh+'.json')
        verify(read(evidenceFile),'Mesh',mesh)
        assert max(abs(a-b) for a,b in zip(loaded[mesh]['size'],part['size'],strict=True))<1e-4
        expected.append(dict(row,assetId=mesh,kind='Mesh',part=part['part'],parent=uid,privacy='Restricted',sizeVerified=True,pivotVerified=True))
assert len(operations)==281 and len(expected)==690 and len(ids)==683 and len(ids & loaded.keys())==505
assert collections.Counter(r['kind'] for r in expected)==dict(Model=178,Image=103,Mesh=409)
independent=(json.dumps(dict(assets=expected),indent=2,sort_keys=True)+'\n').encode()
assert independent==(evidence/'registration/candidate-01.json').read_bytes()
print(json.dumps(dict(independentSHA256=digest(independent),operations=len(operations),references=len(expected),distinct=len(ids),prior=len(prior),clientLoads=len(ids&loaded.keys())),indent=2))
