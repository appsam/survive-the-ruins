"""Pure C -> D composition for R01-Playable. No Studio/network/file writes.
A alone authenticates receipts. Never call this with a client-supplied table.
"""
from collections import Counter, defaultdict
from pathlib import Path
import hashlib,json,re

PIN="3b2193053882bf534057ef3ea704a36dda65b7381c82b4b020924fc93d133505"
TARGET={"creator":"11384580889","scope":"10785089729","place":"134180887388155"}
def _data():
    data=Path(__file__).with_name("products.json").read_bytes()
    if hashlib.sha256(data).hexdigest()!=PIN:raise ValueError("C02 manifest mismatch")
    return json.loads(data)

def _id(x):
    return isinstance(x,str) and re.fullmatch("[1-9][0-9]{0,15}",x) and int(x)<2**53

def _select(data,receipts):
    if receipts is None:return {}
    if not isinstance(receipts,dict) or not isinstance(receipts.get("assets"),list):raise ValueError("expected A verified assets")
    groups=defaultdict(list)
    ids=Counter(data["existingIds"])
    operations=defaultdict(set)
    for row in receipts["assets"]:
        if not isinstance(row,dict) or not isinstance(row.get("key"),str):raise ValueError("malformed asset row")
        if _id(row.get("assetId")):ids[row["assetId"]]+=1
        if isinstance(row.get("operationId"),str):operations[row["operationId"]].add(row["key"])
        if row["key"] in data["parts"]:groups[row["key"]].append(row)
    out={}
    for key,items in sorted(groups.items()):
        spec=data["parts"][key]
        def valid(r,kind,privacy):
            uid=r.get("assetId");op=r.get("operationId");price=r.get("priceCapRobux")
            return (r.get("kind")==kind and _id(uid) and ids[uid]==1
                and isinstance(op,str) and bool(op.strip()) and len(operations[op])==1
                and all(r.get(n)==v for n,v in TARGET.items())
                and r.get("uploadSHA256")==spec["sha256"] and r.get("moderation")=="Approved"
                and r.get("privacy")==privacy and type(price) in (int,float) and price==0
                and r.get("verifiedInPlace") is True)
        if len(items)!=2:continue
        model,mesh=sorted(items,key=lambda r:r.get('kind')!='Model')
        if not valid(model,"Model","Private") or not valid(mesh,"Mesh","Restricted"):continue
        if (model.get('parent') not in (None,'') or mesh.get("parent")!=model["assetId"]
            or mesh["operationId"]!=model["operationId"] or mesh.get("part")!=spec['part']
            or mesh.get("pivotVerified") is not True or mesh.get("sizeVerified") is not True):continue
        out[key]=(model['assetId'],mesh['assetId'])
    return out

def selected(receipts):
    return sorted(_select(_data(),receipts))

def _lua(value):
    if isinstance(value,dict):
        return '{'+','.join('['+_lua(k)+']='+_lua(v)for k,v in sorted(value.items()))+'}'
    if isinstance(value,list):return '{'+','.join(map(_lua,value))+'}'
    return json.dumps(value,allow_nan=False)
def _patch(src,token,replacement):
    if src.count(token)!=1:raise ValueError("unexpected R01 anchor: "+token[:76])
    return src.replace(token,replacement,1)
def _entries(s,start,rows):
    return _patch(s,start,start+_lua(rows)[1:-1]+',')

def apply(sources,receipts=None):
    """Input and output are maps of short script name to exact Source text. No mutation."""
    data=_data()
    enabled=_select(data,receipts)
    result=dict(sources)
    if not enabled:return result
    for name in ('Registry','SourceHashes','PilotBindings','Runtime','NativeVisual','Appearance'):
        if hashlib.sha256(sources[name].encode()).hexdigest()!=data['sourceHashes'][name]:
            raise ValueError("apply C to R01 first: "+name)
    imports=[];containers={};catalog={};hashes={};bindings=[];levels={};info={};actors={}
    for key,(parent,uid) in enabled.items():
        record=data['parts'][key];part=record['part'];id=record['id']
        bones={n:True for n in record['rest']}
        channels={} if record['color'] else data['channels']
        imports.append(dict(alias=key,mesh=uid,model=parent,part=part,count=len(bones),bones=bones,c02=True))
        containers[key]=parent
        hashes[key]=record['sha256']
        catalog[key]=dict(assetId=uid,kind='Mesh',enabled=True,moderation='Approved',privacy='Restricted',
                          permissionVerified=True,ownerType='User',ownerId=TARGET['creator'],universeId=TARGET['scope'],
                          placeId=TARGET['place'],fileSHA256=record['sha256'])
        bindings.append('bindings['+_lua(key)+']='+_lua(dict(meshes={part:key},channels=channels)))
        levels.setdefault(id,{})[record['lod']]=key
        if id in ('BOT-01','FAC-17'):levels[id]['LOD0']=id
        info[key]=dict(colorOnly=bool(record['color']),color=record['color'],district=False)
        if bones:actors[key]=part
    # Preserve the two established LOD0 aliases, all existing UI keys and other sessions' tables.
    book=_entries(result['Registry'],'["containers"]={',containers)
    result['Registry']=_entries(book,'["rows"]={',catalog)
    result['SourceHashes']=_entries(result['SourceHashes'],'return table.freeze({',hashes)
    end='return table.freeze(bindings)'
    result['PilotBindings']=_patch(result['PilotBindings'],end,'\n'.join([*bindings,end]))
    # Append after the prior approved rows so the existing importer still services them first.
    main=result['Main']
    gate=main[main.index('local ownerReview ='):main.index('Players.CharacterAutoLoads=false')]
    if hashlib.sha256(gate.encode()).hexdigest()!='c5c3c1be0b64c15aa81127502e9340401db097f43e34f2206b9d326a22c900b2':
        raise ValueError('unexpected Main target gate')
    lines=[x for x in main.splitlines()if x.startswith('loadApprovedVisuals({') and x.endswith('})')]
    if len(lines)!=1:raise ValueError('expected one approved import call')
    call=lines[0]
    importer=main[main.index('local function loadApprovedVisuals('):main.index(call)+len(call)]
    if hashlib.sha256(importer.encode()).hexdigest()!='2ae54e029aacf7839436d283e976d6819a182e27a1a7797c4bb9b2d2247c7a50':
        raise ValueError('unknown R01 importer')
    main=_patch(main,call,call[:-2]+','+_lua(imports)[1:-1]+'})')
    anchor='            assert(count == row.count,"BIND_COUNT")'
    main=_patch(main,anchor,anchor+"""
            if row.c02 and count==6 then
                local body=part:FindFirstChild("Body")
                assert(body and body:IsA("Bone"),"C02_ROOT")
                for name in row.bones do
                    if name~="Body" then
                        local child=body:FindFirstChild(name)
                        assert(child and child:IsA("Bone"),"C02_PARENT")
                    end
                end
            end""")
    result['Main']=main
    runtime=_entries(result['Runtime'],'local info:any={',info)
    runtime=_entries(runtime,'local levels:any={',levels)
    if actors:
        # Restrict new rig checks to the exact verified aliases and exact mesh names.
        table='local c02Actors:{[string]:string}='+_lua(actors)+'\n'
        entry='local function entity(id:string,level:string?,scale:number): Model?'
        runtime=_patch(runtime,entry,table+'    '+entry)
        cond='if id=="BOT-01" or id=="ENEMY-WALKER" then'
        runtime=_patch(runtime,cond,'if c02Actors[key] or id=="BOT-01" or id=="ENEMY-WALKER" then')
        ap=result['Appearance']
        ap=_patch(ap,'local function prepare(',table+'local function prepare(')
        ap=_patch(ap,'local rigged=id==','local rigged=c02Actors[id]~=nil or id==')
        ap=_patch(ap,'elseif rigged then (if id==','elseif c02Actors[id] then c02Actors[id] elseif rigged then (if id==')
        result['Appearance']=ap
        nv=result['NativeVisual']
        nv=_patch(nv,'local function prepare(','local c02Rigs:{[string]:boolean}='+_lua({p:True for p in actors.values()})+'\nlocal function prepare(')
        nv=_patch(nv,'if rig~="STATIC"','if not c02Rigs[rig] and rig~="STATIC"')
        nv=_patch(nv,'elseif rig=="BOT-01"','elseif c02Rigs[rig] or rig=="BOT-01"')
        result['NativeVisual']=nv
    # R01's surface list omits untextured products. Let only verified native
    # aliases enter the original camera selector. Runtime still gates each LOD.
    colors=sorted({data['parts'][k]['id'] for k in enabled if data['parts'][k]['color']})
    if colors:
        scene=result['Scene']
        selector=scene[scene.index('local function heroLevel('):scene.index('local retryAt:')]
        if hashlib.sha256(selector.encode()).hexdigest()!='b49fad5e11d36dfb4892b3e903b34ab44b62cc7dbb82d49c1e6b505b872ddb4d':
            raise ValueError('unexpected R01 heroLevel')
        match=' or '.join('key=='+_lua(k) for k in colors)
        cond='if not heroModels:FindFirstChild(key) then return nil end'
        result['Scene']=_patch(scene,cond,'if not heroModels:FindFirstChild(key) and not (registered.enabled and ('+match+') and registered.dual(key)) then return nil end')
    result['Runtime']=runtime
    return result
