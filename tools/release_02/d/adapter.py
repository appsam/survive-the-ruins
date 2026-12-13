"""Offline adapter. The approved receipt digest is a trusted input from A, never read from the receipt."""
import csv, hashlib, io, json, re, runpy
from pathlib import Path

HERE=Path(__file__).resolve().parent
BASE='0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043'
PINS={
    '01.csv':'dba8e45cb5d21dfd163bda8cc30ad60ec7789da97f7c26581d1ed430eee5cf04',
    '02.csv':'fcd320669327ed813c107f214d288620a3d481aa68e07361e5cdd88124d9dc90',
    '03.csv':'6ade5e880451911f52b8863bea54cd02b4fc8dbe26d6c59cd35e686ad653ec73',
    'existing70.csv':'83cf0f28becebcd9bc9637772db1872c766f9cc3631a1477fdd5476a7629f5f5',
    'images168.csv':'3f80360f9fb915c0b8f73778bb94b16be384b1c286571934f72942d952d207a1',
    'all165.csv':'7748c8f14929a0bed97eedcb589071d2c606be71ed49cd1431bc61a2882a8e13'}
OWNER='11384580889'
SCOPE='10785089729'
PLACE='134180887388155'
LEGACY={'BOT-01','FAC-01'}
def digest(b):return hashlib.sha256(b).hexdigest()
def require(test,why):
    if not test:raise ValueError(why)
def rows(path):
    b=path.read_bytes()
    require(digest(b)==PINS[path.name],'manifest differs: '+path.name)
    return list(csv.DictReader(io.StringIO(b.decode('utf-8-sig'))))
def manifest(folder):
    folder=Path(folder)
    prev=rows(folder/'existing70.csv')
    icons=rows(HERE/'all165.csv')
    originals=rows(folder/'images/images168.csv')
    table={r['key']:r for r in originals if r['decision'].startswith('LOCAL')}
    targets={}
    for batch,count in [('01',88),('02',54),('03',21)]:
        data=[r for r in rows(folder/(batch+'.csv')) if r['area']=='UI']
        require(len(data)==count,'batch count')
        for r in data:
            k=r['key']
            require(k in table and k not in targets and r['batch']==batch,k)
            require((r['owner'],r['universe'],r['place'],r['expectedPrice'],r['images'],r['privacy'])==
                    (OWNER,SCOPE,PLACE,'0','1','Restricted Image'),k)
            require(r['sha256']==table[k]['fileSHA256'] and r['bytes']==table[k]['bytes'],k)
            targets[k]=r
    require(len(targets)==163 and len(set(x['sha256'] for x in targets.values()))==163,'duplicate files')
    require(len(prev)==70 and len(icons)==165 and len({r['contentId'] for r in icons})==165,'catalog shape')
    return targets,prev,icons

def unique(pairs):
    result={}
    for key,value in pairs:
        require(key not in result,'duplicate JSON property')
        result[key]=value
    return result

def authorized(raw,pin,targets,prev):
    if raw is None and pin is None:return {}
    require(isinstance(raw,bytes) and isinstance(pin,str) and digest(raw)==pin,'independently pinned receipt required')
    obj=json.loads(raw,object_pairs_hook=unique)
    require(type(obj) is dict and type(obj.get('assets')) is list,'receipt shape')
    oldids={r['assetId'] for r in prev}
    oldops={r['operationId'] for r in prev}
    allocated=set();usedops=set();out={}
    for record in obj['assets']:
        require(type(record) is dict,'receipt row')
        k=record.get('key')
        uid=record.get('assetId')
        op=record.get('operationId')
        require(isinstance(k,str) and isinstance(uid,str) and isinstance(op,str),'row identity')
        require(uid not in allocated,'duplicate receipt ID')
        allocated.add(uid)
        if k not in targets:
            require(not k.startswith(('FieldPlates/','DetailPlates/','ui.slot.','ui.detail.')),'unexpected UI key')
            continue
        require(k not in out and re.fullmatch('[1-9][0-9]{0,18}',uid) and int(uid)<2**63 and uid not in oldids,'invalid/duplicate UI ID')
        require(op.strip()==op and op and op not in oldops and op not in usedops,'invalid or reused UI operation')
        require(record.get('kind')=='Image' and record.get('creator')==OWNER and record.get('scope')==SCOPE and record.get('place')==PLACE,k+' target')
        require(record.get('moderation')=='Approved' and record.get('privacy')=='Restricted' and record.get('verifiedInPlace') is True,k+' review')
        require(type(record.get('priceCapRobux')) is int and record['priceCapRobux']==0,k+' price')
        require(record.get('uploadSHA256')==targets[k]['sha256'],k+' source')
        usedops.add(op);out[k]=uid
    for record in obj['assets']:
        if record['key'] not in targets:
            require(record['operationId'] not in usedops,'UI and non-UI operation collision')
    return out

def plan(icons,keys):
    links={}
    for r in icons:
        k=r['contentId'];detail='DetailPlates/'+k;slot='FieldPlates/'+r['page']
        add={}
        if detail in keys:add['detail']=detail
        if slot in keys and k not in LEGACY:add.update(slot=slot,rect=[int(r['x']),int(r['y']),128,128])
        if add:links[k]=add
    return links

def literal(v):
    if type(v) is str:return json.dumps(v)
    if type(v) is bool:return 'true' if v else 'false'
    if type(v) is int:return str(v)
    if type(v) is list:return '{'+','.join(literal(i) for i in v)+'}'
    if type(v) is dict:return '{'+','.join('['+literal(k)+']='+literal(v[k]) for k in sorted(v))+'}'
    raise TypeError(type(v))

def extend(original,add,which):
    # Keep the incoming C module intact including all model/channel bindings and any frozen tables.
    require('-- STR02D image bindings' not in original and original.startswith('--!strict'),'unexpected '+which)
    fragment='''--!strict
-- STR02D image bindings
local function upstream():any
'''+original.removeprefix('--!strict')+'\nend\nlocal out:any=table.clone(upstream())\nlocal additions:any='+literal(add)+'\n'
    if which=='Registry':
        fragment+='''out.rows=table.clone(out.rows)
for key,row in additions do
    assert(not out.rows[key],"duplicate approved image")
    out.rows[key]=row
end
'''
    elif which=='SourceHashes':
        fragment+='''for key,value in additions do
    assert(not out[key],"duplicate approved digest")
    out[key]=value
end
'''
    else:
        fragment+='''for id,fields in additions do
    local row:any=if out[id] then table.clone(out[id]) else {meshes={},channels={}}
    for key,value in fields do
        assert(row[key]==nil,"existing image field")
        row[key]=value
    end
    out[id]=row
end
'''
    return fragment+'return table.freeze(out)\n'

def child(n,k):
    found=[i for i in n.findall('Item') if i.findtext("Properties/string[@name='Name']")==k]
    require(len(found)==1,'ambiguous or missing '+k)
    return found[0]
def source(n,k):
    value=child(n,k).find("Properties/*[@name='Source']")
    require(value is not None and value.text,'missing script '+k)
    return value
NAMES=('Bootstrap','Registry','SourceHashes','PilotBindings')

def _prepare(sources,registration_dir,receipt_bytes,approved_sha256):
    targets,prev,icons=manifest(registration_dir)
    accepted=authorized(receipt_bytes,approved_sha256,targets,prev)
    replacements={'Bootstrap':runpy.run_path(str(HERE/'hud.py'))['patch'](sources['Bootstrap'])}
    links=plan(icons,accepted)
    if accepted:
        rows={k:dict(kind='Image',assetId=uid,ownerType='User',ownerId=OWNER,universeId=SCOPE,placeId=PLACE,
                    enabled=True,moderation='Approved',privacy='Restricted',permissionVerified=True,
                    fileSHA256=targets[k]['sha256']) for k,uid in accepted.items()}
        for key,new in [('Registry',rows),('SourceHashes',{k:r['fileSHA256'] for k,r in rows.items()}),('PilotBindings',links)]:
            prior=sources[key]
            if key!='PilotBindings':
                for tag in accepted:
                    require(literal(tag) not in prior,'previously assigned '+tag)
            if key=='Registry':
                for uid in accepted.values():require(literal(uid) not in prior,'existing registration ID')
            replacements[key]=extend(prior,new,key)
    return replacements,dict(approvedDigest=approved_sha256,addedFiles=len(accepted),
        slots=sum('slot' in i for i in links.values()),details=sum('detail' in i for i in links.values()),
        changed={k:digest(v.encode()) for k,v in replacements.items()})

def apply_sources(sources,registration_dir,receipt_bytes=None,approved_sha256=None):
    """Pure short-key contact point for A after C. Return a new dictionary."""
    changes,_=_prepare(sources,registration_dir,receipt_bytes,approved_sha256)
    return {**sources,**changes}

def apply(root,registration_dir,receipt_bytes=None,approved_sha256=None):
    """Validate the full batch before modifying an offline XML tree in memory."""
    client=root
    for k in ('StarterPlayer','StarterPlayerScripts','Client'):client=child(client,k)
    pilot=child(child(client,'art'),'Pilot02')
    nodes={k:source(client if k=='Bootstrap' else pilot,k) for k in NAMES}
    changes,summary=_prepare({k:n.text for k,n in nodes.items()},registration_dir,receipt_bytes,approved_sha256)
    for key,text in changes.items():nodes[key].text=text
    return summary
