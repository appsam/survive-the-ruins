"""Offline DEV assembly from the locked A03 base plus individually cleared registrations."""
from pathlib import Path
import sys,csv,json,subprocess,tempfile,xml.etree.ElementTree as ET
from ledger import rows, DARK
from approved import OWNER,UNIVERSE,PLACE,digest,obj,PIN
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from art_pilot_02.build import nodes,table,patch,readsrc
MEM="ad24f8afa063ea091486d4b8a794f59716087fae61cc2aeefbb02ab320821dba"
BASE_BOOK="a3e3ff04fa8fd1eac52985b5a2f5a41395a664abae4fce02fa5b54f9555ed05b"
def code(name):
    return (HERE/(name+'.luau')).read_text().strip()
def substitute(text,opener,closer,out):
    start=text.index(opener)
    stop=text.index(closer,start)
    return text[:start]+out+'\n'+text[stop:]
def inputs(a03,prior,result):
    assert digest(prior.read_bytes())==BASE_BOOK
    book=obj(prior)
    assert result['registered']==70 and result['render']==52
    imports=[]
    facade=[dict(house="S01-BL04",sections=[]),dict(house="S02-BL05",sections=[])]
    surfaces={}
    changes=[]
    shared={'ColorMap':'pbr.product.Game_BaseColor','MetalnessMap':'texture.bysha.79010c9449560a45536afbbc0a4a2e293748f359fe680a6f5d25d597bf65a045','RoughnessMap':'texture.bysha.16c34161d948593a96d450b55f54050eb191be029d0c34cded62839a3afd1cfb','NormalMap':'pbr.product.Game_Normal','EmissiveMask':'pbr.product.Game_Emissive'}
    assert all(k in book['rows'] for k in shared.values())
    img={e['uploadSHA256']:e['key'] for e in result['new'] if e['kind']=='Image'}
    lods={}
    for e in result['new']:
        uid,key,kind=e['assetId'],e['key'],e['kind']
        if kind=='Model':
            assert key not in book['containers']
            book['containers'][key]=uid
            continue
        assert key not in book['rows']
        book['rows'][key]=dict(ownerType='User',ownerId=OWNER,universeId=UNIVERSE,placeId=PLACE,
            kind=kind,enabled=True,permissionVerified=True,privacy='Restricted',moderation='Approved',fileSHA256=e['uploadSHA256'],assetId=uid)
        if kind=='Image':continue
        det=e['details']
        use=det['bindings']
        subject=key.split('/')[0]
        channels={}
        if subject in ['S01','S02']:
            assert use['role']=='FrontWall'
            channels={k:img[s] for k,s in json.loads(use['material']).items()}
            f=next(row for row in facade if row['house']==use['owner'])
            f['sections'].append(dict(alias=key,center=json.loads(use['pivot'])))
        else:
            assert key.split('/')[1] in ('LOD0','LOD1')
            lods.setdefault(subject,{})[key.split('/')[1]]=key
            if subject not in DARK:channels=shared
        assert det['name'] and e['parent']==book['containers'][key]
        surfaces[key]=dict(colorOnly=subject in DARK,color=DARK.get(subject,[]),district=subject in ['S01','S02'])
        imports.append(dict(alias=key,mesh=uid,model=e['parent'],part=det['name'],count=len(det['bones']),bones={name:True for name in det['bones']}))
        changes.append('bindings['+table(key)+']='+table(dict(meshes={det['name']:key},channels=channels)))
    assert len(book['rows'])==52 and len(imports)==14 and len(lods)==6 and all(len(t)==2 for t in lods.values())
    assert len(facade[0]['sections'])==len(facade[1]['sections'])==1
    with (a03/'review/registry/D/all165.csv').open(encoding='utf-8-sig') as inp:
        slots=[x for x in csv.DictReader(inp) if x['page']=='Page3']
    assert len(slots)==37
    for row in slots:
        k=row['contentId']
        assert k not in {'BOT-01','FAC-01'}
        spec=dict(meshes={},channels={},slot='FieldPlates/Page3',rect=[int(row['x']),int(row['y']),128,128])
        if k in {'TOOL-02','TOOL-07'}:spec['detail']='DetailPlates/'+k
        changes.append('bindings['+table(k)+']='+table(spec))
    return book,imports,facade,surfaces,lods,'\n'.join(changes)
def runtime(s,facade,surfaces,lods):
    s=patch(s,'local function new(scope:',code("NativeBridge")+'\n'+code("Facades")+'\n'+
        'local info:any='+table(surfaces)+'\nlocal levels:any='+table(lods)+'''
local function alias(id:string,level:string?):string?
    if not level then return nil end
    if levels[id] then return levels[id][level] end
    if id=="FAC-17" or id=="BOT-01" then return id end
    return nil
end
local function new(scope:''')
    s=patch(s,'state.busy=false\n            state.retry=os.clock()+deadline','state.retry=os.clock()+deadline')
    s=patch(s,'or not loaded or template.Parent~=root then return end','or not loaded or template.Parent~=root then state.busy=false;return end')
    s=patch(s,'return Appearance.prepare(template,Native.fromUris(resources),id)','return makeVisual(template,Native.fromUris(resources),id,info[id],Appearance)')
    s=patch(s,'if ok and model then state.ready=model end','''state.busy=false
            state.retry=os.clock()+deadline
            if not ok or not model then warn("[STR04] rejected template",id);return end
            if closed or models[id]~=state or template.Parent~=root then model:Destroy();return end
            state.ready=model
            print("[STR04] ready",id)''')
    s=substitute(s,'    -- Only the approved LOD0','        if not prototype then', '''    local function entity(id:string,level:string?,scale:number): Model?
        local key=alias(id,level)
        if not key then return nil end
        local prototype=prepare(key)''')
    s=patch(s,'model:SetAttribute("ProductMeshLOD","LOD0")','''model:SetAttribute("ProductMeshLOD",if levels[id] then level else "LOD0")
        model:SetAttribute("AssetMeshId",part.MeshId)''')
    s=patch(s,'if id=="BOT-01" then','if id=="BOT-01" or id=="ENEMY-WALKER" then')
    s=substitute(s,'    local wall:Model?','    local function clearBody()', '''    local walls=facadeHost(prepare,{
        {house="S01-BL04",sections={{alias="S01-BL04.FrontWall",center=Layout.pivot},'''+table(facade[0]['sections'][0])+'}},\n        '+table(facade[1])+'''\n    })''')
    s=substitute(s,'    local function clearWall()','    local function scene(','')
    s=substitute(s,'        -- Replace only','    local function close()', '''        walls.update(district,container)
    end
    local function step()
        if follow and not follow() then clearBody() end
    end''')
    s=patch(s,'clearBody();clearWall()','clearBody();walls.clear();releaseMaterial()')
    s=patch(s,'if closed then return nil end','if closed or (info[id] and info[id].district and loadingWall) then return nil end')
    s=patch(s,'return level=="LOD0" and (id=="FAC-17" or id=="BOT-01") and prepare(id)~=nil','''local key=alias(id,level)
            return key~=nil and prepare(key)~=nil''')
    s=patch(s,'replace=Select.replace,canUpgrade=', 'replace=Select.replace,dual=function(id:string) return levels[id]~=nil end,canUpgrade=')
    s=patch(s,'tile:SetAttribute("DisplayMode","RegisteredAtlas")','tile:SetAttribute("DisplayMode","RegisteredAtlas")\n            tile:SetAttribute("RegisteredSlot",uri)')
    return s
def diagnostic(s):
    s=patch(s,'local ranked: { [string]: number } = {}','''local ranked: { [string]: number } = {}
    local count=0
    local nearest=math.huge
    local rayInfo="NO_LIVE_CANDIDATE"''')
    s=patch(s,'if distance ~= nil and (barrier == nil or distance < barrier) then','''count+=1
        local dx,dy,dz=target.center[1]-trace.origin[1],target.center[2]-trace.origin[2],target.center[3]-trace.origin[3]
        local center=math.sqrt(dx*dx+dy*dy+dz*dz)
        if center<nearest then
            nearest=center
            local projection=dx*trace.direction[1]+dz*trace.direction[3]
            local lateral=math.sqrt(math.max(0,center*center-projection*projection))
            local reason=if distance~=nil then (if barrier and distance>=barrier then "BLOCKED" else "CONTACT")
                elseif projection<=0 then "BEHIND" elseif not sweep and lateral>target.radiusStuds then "OFF_RAY" else "RANGE"
            rayInfo=string.format("%s %s center=%.3f along=%.3f miss=%.3f y=%.3f cutoff=%.3f barrier=%.3f dir=%.3f,%.3f",
                target.id,reason,center,projection,lateral,dy,trace.rangeStuds,barrier or -1,trace.direction[1],trace.direction[3])
        end
        if distance ~= nil and (barrier == nil or distance < barrier) then''')
    s=patch(s,'return ids, obstructed','''if #ids==0 then print("[STR04] miss nearest",count,rayInfo) end
    return ids, obstructed''')
    s=patch(s,'if now < state.nextAttackAt then return nil, "COOLDOWN" end','if now < state.nextAttackAt then print("[STR04] cooldown_ms",state.nextAttackAt-now);return nil, "COOLDOWN" end')
    s=patch(s,'if heldAction(state, context, selected) or state.reload then return { code = "INVALID_STATE" } end',
        '''if heldAction(state, context, selected) or state.reload then
        print("[STR04] busy",context.activeTimeMs,if state.reload then "reload" else "held")
        return { code = "INVALID_STATE" }
    end''')
    return s

def stage(a03,prior,j,dest):
    assert not dest.exists() and dest.name.endswith('-DEV-MEMORY.rbxlx')
    src=a03/'build/STR-PRODUCT-03-DEV-MEMORY.rbxlx'
    assert digest(src.read_bytes())==MEM
    result=rows(a03,j)
    book,imports,facade,surfaces,lods,append=inputs(a03,prior/'evidence/dev-scope.json',result)
    tree=ET.parse(src)
    scripts={key.split('/')[-1]:el for key,el in nodes(tree.getroot()) if readsrc(el) is not None}
    assert len(scripts)==112
    before={k:readsrc(v).text for k,v in scripts.items()}
    def install(key,text):
        readsrc(scripts[key]).text=text
    assert before['Registry'].strip()=='return table.freeze('+table(obj(prior/'evidence/dev-scope.json'))+')'
    install('Registry','--!strict\nreturn table.freeze('+table(book)+')\n')
    install('SourceHashes','--!strict\nreturn table.freeze('+table({k:v['fileSHA256'] for k,v in book['rows'].items()})+')\n')
    install('PilotBindings',patch(before['PilotBindings'],'return table.freeze(bindings)',append+'\nreturn table.freeze(bindings)'))
    install('Runtime',runtime(before['Runtime'],facade,surfaces,lods))
    a=before['Appearance']
    a=patch(a,'    local count=0','    local rigged=id=="BOT-01" or id=="ENEMY-WALKER/LOD0" or id=="ENEMY-WALKER/LOD1"\n    local count=0')
    a=patch(a,'if id~="BOT-01" or not robot','if not rigged or not robot')
    a=patch(a,'if id=="BOT-01" and count~=6','if rigged and count~=6')
    a=patch(a,'elseif id=="BOT-01" then id','elseif rigged then (if id=="BOT-01" then "BOT-01" else "ENEMY-WALKER")')
    install("Appearance",a)
    n=patch(before['NativeVisual'],'rig~="BOT-01" and rig~="R15"','rig~="BOT-01" and rig~="ENEMY-WALKER" and rig~="R15"')
    n=patch(n,'elseif rig=="BOT-01" then','elseif rig=="BOT-01" or rig=="ENEMY-WALKER" then')
    install("NativeVisual",patch(n,'template:FindFirstChild("BOT-01",true)','template:FindFirstChild(rig,true)'))
    install("Entry",patch(before['Entry'],'-- This entry is linked only into the unpublished owner review file.','-- DEV or an isolated owner Studio Solo. No cross-universe activation.'))
    # Runtime owns facade position and LOS. Remove the obsolete Part masquerading as a MeshPart.
    install('Art02Environment',before['Art02Environment'].split('local player=')[0]+'-- Frontages are attached by the native presentation host.\nreturn\n')
    library=patch(before['MeshLibrary'],'if registered.enabled and (id=="FAC-17" or id=="BOT-01") then','if registered.enabled and (id=="FAC-17" or id=="BOT-01" or registered.dual(id)) then')
    install('MeshLibrary',library)
    scene=patch(before['Scene'],'local keep=registered.enabled and registeredNow and level=="LOD1"',
        '''local keep=registered.enabled and registeredNow and not registered.dual(wanted[1])''')
    scene=patch(scene,'local upgrade=registered.enabled and not registeredNow and registered.canUpgrade(wanted[1],level)',
        '''local upgrade=registered.enabled and (not registeredNow or previous~=level) and registered.canUpgrade(wanted[1],level)''')
    scene=patch(scene,'if level and not keep and (previous~=level or upgrade)', 'if level and not keep and (upgrade or (not registered.enabled and previous~=level))')
    scene=patch(scene,'if not wanted or not source.Parent or not script.Parent then','''local prior=active[source]
        if prior and registered.enabled and registered.dual(key)
            and heroLevel(source,key,prior.model:GetAttribute("ProductMeshLOD"))~=level then wanted=false end
        if not wanted or not source.Parent or not script.Parent then''')
    scene=patch(scene,'active[source] = v','''active[source] = v
        if model:GetAttribute("RegisteredPilot") then
            print("[STR04] mounted",key,model:GetAttribute("ProductMeshLOD"),model:GetAttribute("AssetMeshId"))
        end''')
    install('Scene',scene)
    install('DetailRenderer',patch(before['DetailRenderer'],'image.Image=uri','image.Image=uri\n                    holder:SetAttribute("RegisteredDetail",uri)'))
    install('CombatService',diagnostic(before['CombatService']))
    main=before['Main'].replace('[A03][MEMORY]','[STR04][MEMORY]')
    main=patch(main,'commandResult:FireClient(player, reply)','''commandResult:FireClient(player, reply)
        if type(raw)=="table" and raw.command=="Action.Begin" and type(raw.payload)=="table" and raw.payload.intent=="ATTACK" then
            print("[STR04] attack",tostring(reply.seq),tostring(reply.code))
        end''')
    main=patch(main,'local store = MemoryDataStore(unixMs)','local store = MemoryDataStore(unixMs)\n'+code('Import').replace('__APPROVED_IMPORTS__',table(imports)))
    install('Main',main)
    boot=patch(before['Bootstrap'],'local playerGui = player:WaitForChild("PlayerGui")','local playerGui = player:WaitForChild("PlayerGui")\n'+code('ClientMeasure'))
    boot=patch(boot,'end, os.clock, function(commandName, payload, reply)','''end, os.clock, function(commandName, payload, reply)
    print("[STR04] command",commandName,if commandName=="Action.Begin" then tostring(payload.intent) else "-",reply.ok,tostring(reply.code))''')
    install('Bootstrap',boot)
    fetch=patch(before['ImageFetch'],'local function meshFor(uri:', 'local seen:{[string]:boolean}={}\nlocal function meshFor(uri:')
    fetch=patch(fetch,'            done(ok and success)','''            if seen[uri]~=(ok and success) then
                seen[uri]=ok and success
                print("[STR04] fetch",uri,ok and success)
            end
            done(ok and success)''')
    install('ImageFetch',fetch)
    assert 'MemoryDataStore(unixMs)' in main and 'local prototypeMode = false' in main and 'player.UserId~='+OWNER in main
    assert 'game.GameId=='+UNIVERSE in main and 'game.PlaceId=='+PLACE in main
    assert not any(s in main+boot for s in ['GetDataStore(','GetAsync(','PostAsync(','PromptProductPurchase','PromptGamePassPurchase','MarketplaceService','localhost','127.0.0.1','ProgressDriver','WorkerChain'])
    active=[]
    fingerprints={}
    with tempfile.TemporaryDirectory() as tmp:
        for k,o in scripts.items():
            s=readsrc(o).text
            fingerprints[k]=digest(s.encode())
            if o.get('class')!='ModuleScript':
                assert o.findtext('Properties/*[@name="Disabled"]')!='true' and 'game.GameId=='+UNIVERSE in s,k
                active.append(k)
            f=Path(tmp)/(k+'.luau')
            f.write_text(s)
            subprocess.run(['luau-compile',str(f)],check=True,stdout=subprocess.DEVNULL)
    assert len(active)==11
    assert result['registered']==70 and len(set(e['assetId'] for e in book['rows'].values()))==52
    assert all(len(v['bones'])==v['count'] for v in imports)
    dest.parent.mkdir(parents=True,exist_ok=True)
    tree.write(dest,encoding='utf-8')
    assert dest.stat().st_size < 104857600
    reread=ET.parse(dest)
    assert {k.split('/')[-1]:digest(readsrc(o).text.encode()) for k,o in nodes(reread.getroot()) if readsrc(o) is not None}==fingerprints
    report=dict(baseline=PIN,baseXML=MEM,sha256=digest(dest.read_bytes()),bytes=dest.stat().st_size,
        owner=OWNER,place=PLACE,universe=UNIVERSE,mode='OWNER_PRIVATE_MEMORY',active=active,
        changed=[k for k in scripts if before[k]!=readsrc(scripts[k]).text],scripts=fingerprints,
        core='Server gameplay rules unchanged. Client and server diagnostics only; no persistence adapters enabled.',
        channelMode=surfaces,aliases=lods,walls=facade,imports=imports,cloudStore=False,purchases=False,
        operationCount=result['operations'],unique=result['registered'],renderIds=result['render'])
    dest.with_suffix('.json').write_text(json.dumps(report,indent=2))
    (dest.parent/'combined.json').write_text(json.dumps(result,indent=2))
    print(report['sha256'],report['bytes'],len(active),report['changed'])
if __name__=='__main__':
    stage(*map(Path,sys.argv[1:]))
